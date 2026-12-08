#include "LocalLoudnessCache.h"

#include "LocalLoudnessAnalyzer.h"

#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QList>
#include <QSaveFile>
#include <QStandardPaths>
#include <QThreadPool>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <mutex>
#include <optional>
#include <utility>

#ifdef Q_OS_WIN
#include <qt_windows.h>
#endif

namespace irisonic {
namespace {

// Increment when the measurement semantics change.
constexpr auto kAnalysisVersion = "1";
constexpr qsizetype kCapacity = 256;
constexpr qint64 kMaxCacheBytes = 128 * 1024;

QString localPath(const QString& requestedPath) {
#ifdef Q_OS_WIN
  const auto input = QDir::fromNativeSeparators(requestedPath);
  if (input.size() < 4 || input[1] != u':' || input[2] != u'/' ||
      input.indexOf(u':', 2) >= 0 || input.contains(QChar(u'\0'))) {
    return {};
  }
  return QDir::cleanPath(input);
#else
  Q_UNUSED(requestedPath);
  return {};
#endif
}

QByteArray sourceKey(const QString& path) {
#ifdef Q_OS_WIN
  if (path.size() < 4) return {};
  const auto native = QDir::toNativeSeparators(path);
  const auto drive = GetDriveTypeW(reinterpret_cast<LPCWSTR>(native.left(3).utf16()));
  if (drive != DRIVE_FIXED && drive != DRIVE_REMOVABLE &&
      drive != DRIVE_CDROM && drive != DRIVE_RAMDISK) {
    return {};
  }

  // Check every component before resolving the canonical path. A local drive can
  // contain junctions or symlinks that lead to remote or incomplete files.
  WIN32_FILE_ATTRIBUTE_DATA data{};
  for (qsizetype end = 3;; ++end) {
    end = native.indexOf(u'\\', end);
    const auto prefix = end < 0 ? native : native.left(end);
    if (!GetFileAttributesExW(reinterpret_cast<LPCWSTR>(prefix.utf16()),
                              GetFileExInfoStandard, &data) ||
        (data.dwFileAttributes & (FILE_ATTRIBUTE_REPARSE_POINT | FILE_ATTRIBUTE_OFFLINE))) {
      return {};
    }
    if (end < 0) break;
  }
  const auto size = (quint64(data.nFileSizeHigh) << 32) | data.nFileSizeLow;
  if (size == 0 || (data.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)) return {};
  const auto canonical = QFileInfo(path).canonicalFilePath();
  if (canonical.isEmpty()) return {};
  const auto mtime = (quint64(data.ftLastWriteTime.dwHighDateTime) << 32) |
                     data.ftLastWriteTime.dwLowDateTime;
  const auto identity = canonical.toUtf8() + '\0' + QByteArray::number(size) + '\0' +
                        QByteArray::number(mtime) + '\0' + kAnalysisVersion;
  return QCryptographicHash::hash(identity, QCryptographicHash::Sha256).toHex();
#else
  Q_UNUSED(path);
  return {};
#endif
}

struct Values {
  double lufs;
  double peak;

  bool usable() const { return std::isfinite(lufs) && std::isfinite(peak); }
};

class DiskCache {
public:
  std::optional<Values> find(const QByteArray& key) {
    if (!loaded_) load();
    const auto entry = std::find_if(entries_.cbegin(), entries_.cend(),
                                    [&key](const auto& item) { return item.first == key; });
    if (entry == entries_.cend()) return {};
    return entry->second;
  }

  void insert(const QByteArray& key, Values values) {
    append(key, values);
    if (filePath_.isEmpty() || !QDir().mkpath(QFileInfo(filePath_).absolutePath())) return;
    QJsonArray rows;
    for (const auto& [id, result] : entries_) {
      rows.append(QJsonArray{QString::fromLatin1(id), result.lufs, result.peak});
    }
    QSaveFile file(filePath_);
    if (!file.open(QIODevice::WriteOnly)) return;
    const auto bytes = QJsonDocument(rows).toJson(QJsonDocument::Compact);
    if (file.write(bytes) == bytes.size()) file.commit();
  }

private:
  void load() {
    loaded_ = true;
    const auto directory = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
    if (directory.isEmpty()) return;
    filePath_ = QDir(directory).filePath(QStringLiteral("local-loudness-v%1.json")
                                         .arg(QString::fromLatin1(kAnalysisVersion)));
    QFile file(filePath_);
    if (!file.open(QIODevice::ReadOnly)) return;
    const auto bytes = file.read(kMaxCacheBytes + 1);
    if (bytes.size() > kMaxCacheBytes) return;
    const auto rows = QJsonDocument::fromJson(bytes).array();
    for (const auto& row : rows) {
      const auto fields = row.toArray();
      if (fields.size() != 3 || !fields[1].isDouble() || !fields[2].isDouble()) continue;
      const auto key = fields[0].toString().toLatin1();
      const Values values{fields[1].toDouble(), fields[2].toDouble()};
      if (key.size() == 64 && values.usable()) append(key, values);
    }
  }

  void append(const QByteArray& key, Values values) {
    entries_.removeIf([&key](const auto& item) { return item.first == key; });
    if (entries_.size() == kCapacity) entries_.removeFirst();
    entries_.append(std::make_pair(key, values));
  }

  bool loaded_ = false;
  QString filePath_;
  QList<std::pair<QByteArray, Values>> entries_;
};

struct Request {
  explicit Request(QString source) : path(std::move(source)) {}

  const QString path;
  std::atomic_bool cancelled{false};
};

} // namespace

struct LocalLoudnessCache::State {
  explicit State(LocalLoudnessCache* owner) : receiver(owner) {}

  void cancelLocked() {
    if (active) active->cancelled.store(true);
    active.reset();
    pending.reset();
  }

  void run() {
    for (;;) {
      std::shared_ptr<Request> job;
      {
        std::lock_guard lock(mutex);
        job = std::exchange(pending, nullptr);
        if (!job) {
          running = false;
          return;
        }
      }
      const auto result = measure(*job);
      std::lock_guard lock(mutex);
      if (!receiver || job->cancelled.load()) continue;
      auto* owner = receiver;
      QMetaObject::invokeMethod(owner, [owner, job, result] {
        // The queued callback runs on the receiver thread and may outlive a switch.
        if (job->cancelled.load()) return;
        if (result) {
          emit owner->measurementReady(job->path, result->lufs, result->peak);
        } else {
          emit owner->measurementFailed(job->path);
        }
      }, Qt::QueuedConnection);
    }
  }

  std::optional<Values> measure(const Request& job) {
    if (job.cancelled.load()) return {};
    const auto path = localPath(job.path);
    const auto key = sourceKey(path);
    if (key.isEmpty() || job.cancelled.load()) return {};
    const auto cached = cache.find(key);
    if (cached) return sourceKey(path) == key ? cached : std::nullopt;
    if (job.cancelled.load()) return {};
    const auto measured = LocalLoudnessAnalyzer::analyze(path, [&job] { return job.cancelled.load(); });
    if (!measured || !measured->integratedLufs || job.cancelled.load()) return {};
    const Values values{*measured->integratedLufs, measured->samplePeakDbfs};
    if (!values.usable() || sourceKey(path) != key || job.cancelled.load()) return {};
    cache.insert(key, values);
    return sourceKey(path) == key ? std::optional{values} : std::nullopt;
  }

  // No filesystem or decoder operations while holding the lifecycle lock.
  std::mutex mutex;
  LocalLoudnessCache* receiver;
  std::shared_ptr<Request> active;
  std::shared_ptr<Request> pending;
  bool running = false;
  DiskCache cache; // Worker-only; run() serializes accesses within the service.
};

LocalLoudnessCache::LocalLoudnessCache(QObject* parent)
    : QObject(parent), state_(std::make_shared<State>(this)) {}

LocalLoudnessCache::~LocalLoudnessCache() {
  std::lock_guard lock(state_->mutex);
  state_->cancelLocked();
  state_->receiver = nullptr;
}

void LocalLoudnessCache::request(const QString& absoluteLocalPath) {
  const auto state = state_;
  {
    std::lock_guard lock(state->mutex);
    state->cancelLocked();
    state->active = std::make_shared<Request>(absoluteLocalPath);
    state->pending = state->active;
    if (state->running) return;
    state->running = true;
  }
  QThreadPool::globalInstance()->start([state] { state->run(); });
}

void LocalLoudnessCache::cancel() {
  std::lock_guard lock(state_->mutex);
  state_->cancelLocked();
}

} // namespace irisonic
