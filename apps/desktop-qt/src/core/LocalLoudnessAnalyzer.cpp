#include "core/LocalLoudnessAnalyzer.h"

#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QLibrary>
#include <QRegularExpression>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <limits>
#include <memory>
#include <type_traits>

#ifdef Q_OS_WIN
#include <qt_windows.h>
#endif

namespace irisonic {
#ifdef Q_OS_WIN
namespace {

// Subset of the stable libmpv client.h ABI used by the bundled DLL.
struct mpv_handle;
enum EventId : int { None = 0, Shutdown = 1, LogMessage = 2, CommandReply = 5, EndFile = 7,
               FileLoaded = 8, QueueOverflow = 24 };
enum EndReason : int { Eof = 0 };
struct Event {
  EventId id;
  int error;
  std::uint64_t replyUserdata;
  void* data;
};
struct EndFileData {
  EndReason reason;
  int error;
};
struct LogData {
  const char* prefix;
  const char* level;
  const char* text;
  int logLevel;
};

struct MpvApi {
  mpv_handle* (*create)();
  int (*initialize)(mpv_handle*);
  void (*destroy)(mpv_handle*);
  int (*setOption)(mpv_handle*, const char*, const char*);
  int (*requestLogs)(mpv_handle*, const char*);
  int (*commandAsync)(mpv_handle*, std::uint64_t, const char**);
  Event* (*waitEvent)(mpv_handle*, double);

  bool resolve(QLibrary& library) {
    auto load = [&library](const char* name, auto& target) {
      using Function = std::decay_t<decltype(target)>;
      target = reinterpret_cast<Function>(library.resolve(name));
      return target != nullptr;
    };
    return load("mpv_create", create) && load("mpv_initialize", initialize) &&
           load("mpv_terminate_destroy", destroy) && load("mpv_set_option_string", setOption) &&
           load("mpv_request_log_messages", requestLogs) && load("mpv_command_async", commandAsync) &&
           load("mpv_wait_event", waitEvent);
  }
};

bool configure(const MpvApi& api, mpv_handle* handle) {
  constexpr const char* options[][2] = {
      {"config", "no"}, {"load-scripts", "no"}, {"ytdl", "no"}, {"osc", "no"},
      {"load-stats-overlay", "no"}, {"load-osd-console", "no"},
      {"load-auto-profiles", "no"}, {"load-select", "no"},
      {"autoload-files", "no"}, {"access-references", "no"},
      {"demuxer", "+lavf"}, {"demuxer-lavf-o", "protocol_whitelist=none"},
      {"vid", "no"}, {"sid", "no"}, {"audio-display", "no"},
      {"ao", "null"}, {"mute", "yes"}, {"ao-null-untimed", "yes"}, {"untimed", "yes"},
      {"audio-channels", "auto"}, {"ad-lavc-downmix", "no"}, {"replaygain", "no"},
      {"keep-open", "no"}, {"idle", "yes"},
      {"af", "lavfi=[ebur128=peak=sample:framelog=verbose]"},
  };
  for (const auto& option : options) {
    if (api.setOption(handle, option[0], option[1]) < 0) return false;
  }
  // mpv routes the one final FFmpeg summary to 'v' and per-frame logs to 'debug'.
  return api.initialize(handle) >= 0 && api.requestLogs(handle, "v") >= 0;
}

QString regularLocalPath(const QString& input) {
  const QString path = QDir::fromNativeSeparators(input);
  static const QRegularExpression drivePath(QStringLiteral("\\A[A-Za-z]:/[^:\\x00]+\\z"));
  if (!drivePath.match(path).hasMatch()) return {};
  const QString root = QDir::toNativeSeparators(path.left(3));
  const UINT driveType = GetDriveTypeW(reinterpret_cast<LPCWSTR>(root.utf16()));
  if (driveType != DRIVE_FIXED && driveType != DRIVE_REMOVABLE && driveType != DRIVE_RAMDISK &&
      driveType != DRIVE_CDROM) return {};

  // Check every ancestor before descending; a junction/symlink could lead to a network path.
  QString checked = path.left(3);
  const auto components = path.mid(3).split(QLatin1Char('/'));
  for (qsizetype i = 0; i < components.size(); ++i) {
    const QString& part = components[i];
    if (part.isEmpty() || part.endsWith(QLatin1Char('.')) || part.endsWith(QLatin1Char(' '))) return {};
    checked += part;
    const QString native = QDir::toNativeSeparators(checked);
    const DWORD flags = GetFileAttributesW(reinterpret_cast<LPCWSTR>(native.utf16()));
    if (flags == INVALID_FILE_ATTRIBUTES || (flags & (FILE_ATTRIBUTE_REPARSE_POINT |
                                                       FILE_ATTRIBUTE_DEVICE))) return {};
    const bool isDirectory = (flags & FILE_ATTRIBUTE_DIRECTORY) != 0;
    if (isDirectory != (i + 1 < components.size())) return {};
    if (isDirectory) checked += QLatin1Char('/');
  }
  return QFileInfo(checked).isFile() ? checked : QString{};
}

class Summary {
public:
  bool consume(const LogData& log) {
    // A warning can be an I/O or decode error even when mpv later reports EOF.
    if (log.logLevel <= 30) return false; // MPV_LOG_LEVEL_WARN
    if (std::strcmp(log.prefix, "ffmpeg") != 0) return true;
    const QString line = QString::fromUtf8(log.text).trimmed();
    if (line == QStringLiteral("Parsed_ebur128_0: Summary:")) return ++count_ == 1;
    if (count_ != 1) return true;
    if (line == QStringLiteral("Integrated loudness:")) section_ = Integrated;
    if (line == QStringLiteral("Loudness range:")) section_ = Other;
    if (line == QStringLiteral("Sample peak:")) section_ = SamplePeak;
    if (section_ == Integrated && line.startsWith(QStringLiteral("I:"))) {
      loudness_ = number(line.mid(2), QStringLiteral(" LUFS"));
    } else if (section_ == Integrated && line.startsWith(QStringLiteral("Threshold:"))) {
      threshold_ = number(line.mid(10), QStringLiteral(" LUFS"));
    } else if (section_ == SamplePeak && line.startsWith(QStringLiteral("Peak:"))) {
      const QString peak = line.mid(5).trimmed();
      peak_ = peak == QStringLiteral("-inf dBFS") ? -std::numeric_limits<double>::infinity()
                                                   : number(peak, QStringLiteral(" dBFS"));
    }
    return true;
  }

  std::optional<LocalLoudnessMeasurement> result() const {
    if (count_ != 1 || !loudness_ || !threshold_ || !peak_) return std::nullopt;
    // ebur128 uses I=-70 and Threshold=0 when no block passed the absolute gate.
    const bool noGatedBlocks = *loudness_ == -70.0 && *threshold_ == 0.0;
    return LocalLoudnessMeasurement{noGatedBlocks ? std::nullopt : loudness_, *peak_};
  }

private:
  static std::optional<double> number(const QString& field, const QString& unit) {
    if (!field.endsWith(unit)) return std::nullopt;
    bool ok = false;
    const double value = field.left(field.size() - unit.size()).trimmed().toDouble(&ok);
    return ok && std::isfinite(value) ? std::optional<double>(value) : std::nullopt;
  }

  enum Section { Other, Integrated, SamplePeak } section_ = Other;
  int count_ = 0;
  std::optional<double> loudness_;
  std::optional<double> threshold_;
  std::optional<double> peak_;
};

using Clock = std::chrono::steady_clock;
constexpr std::uint64_t kLoadRequest = 1;

std::optional<LocalLoudnessMeasurement> waitForMeasurement(
    const MpvApi& api, mpv_handle* handle, Clock::time_point deadline,
    const std::function<bool()>& isCancelled) {
  Summary summary;
  bool acceptedLoad = false;
  bool fileLoaded = false;
  bool cleanEof = false;
  for (;;) {
    if (isCancelled && isCancelled()) return std::nullopt;
    const double remaining = std::chrono::duration<double>(deadline - Clock::now()).count();
    if (remaining <= 0) return std::nullopt;
    // libmpv can deliver queued lifecycle events ahead of log messages. After EOF,
    // keep draining until the complete summary and any accompanying logs are read.
    const auto result = cleanEof && acceptedLoad && fileLoaded ? summary.result() : std::nullopt;
    const Event& event = *api.waitEvent(handle, result ? 0.0 : std::min(remaining, 0.025));
    switch (event.id) {
      case None:
        if (result && Clock::now() < deadline) return result;
        break;
      case LogMessage:
        if (!summary.consume(*static_cast<const LogData*>(event.data))) return std::nullopt;
        break;
      case CommandReply:
        if (event.replyUserdata != kLoadRequest || event.error < 0) return std::nullopt;
        acceptedLoad = true;
        break;
      case FileLoaded:
        if (fileLoaded) return std::nullopt;
        fileLoaded = true;
        break;
      case EndFile: {
        const auto& end = *static_cast<const EndFileData*>(event.data);
        if (cleanEof || end.reason != Eof || end.error != 0) return std::nullopt;
        cleanEof = true;
        break;
      }
      case Shutdown:
      case QueueOverflow:
        return std::nullopt;
      default:
        break;
    }
  }
}

} // namespace
#endif

std::optional<LocalLoudnessMeasurement> LocalLoudnessAnalyzer::analyze(
    const QString& localPath, const std::function<bool()>& isCancelled,
    std::chrono::milliseconds timeout) {
#ifdef Q_OS_WIN
  if (timeout.count() <= 0 || (isCancelled && isCancelled())) return std::nullopt;
  const auto start = Clock::now();
  const auto maxWait = std::chrono::duration_cast<std::chrono::milliseconds>(Clock::time_point::max() - start);
  const auto deadline = start + std::min(timeout, maxWait);
  const QString path = regularLocalPath(localPath);
  if (path.isEmpty()) return std::nullopt;

  QLibrary library(QDir(QCoreApplication::applicationDirPath()).filePath(QStringLiteral("libmpv-2.dll")));
  if (!library.load()) return std::nullopt;
  const auto unloadLibrary = [](QLibrary* loaded) { loaded->unload(); };
  const std::unique_ptr<QLibrary, decltype(unloadLibrary)> loaded(&library, unloadLibrary);
  MpvApi api{};
  if (!api.resolve(library)) return std::nullopt;
  const std::unique_ptr<mpv_handle, decltype(api.destroy)> handle(api.create(), api.destroy);
  if (!handle || !configure(api, handle.get())) return std::nullopt;
  if ((isCancelled && isCancelled()) || Clock::now() >= deadline) return std::nullopt;

  const QByteArray utf8 = path.toUtf8();
  const char* command[] = {"loadfile", utf8.constData(), "replace", nullptr};
  if (api.commandAsync(handle.get(), kLoadRequest, command) < 0) return std::nullopt;
  return waitForMeasurement(api, handle.get(), deadline, isCancelled);
#else
  Q_UNUSED(localPath);
  Q_UNUSED(isCancelled);
  Q_UNUSED(timeout);
  return std::nullopt;
#endif
}

} // namespace irisonic
