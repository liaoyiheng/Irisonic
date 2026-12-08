#include "LocalLoudnessAnalyzer.h"
#include "LocalLoudnessCache.h"

#include <QCoreApplication>
#include <QDebug>
#include <QDir>
#include <QEventLoop>
#include <QFile>
#include <QSemaphore>
#include <QStandardPaths>
#include <QStringList>
#include <QTemporaryDir>
#include <QThreadPool>
#include <QTimer>
#include <QUuid>

#include <atomic>
#include <memory>

namespace {

constexpr int kWaitMs = 1500;
constexpr double kLufs = -19.0;
constexpr double kPeak = -2.0;
std::atomic_int analyzeCalls{0};
std::atomic_bool holdNextAnalysis{false};
QSemaphore analysisStarted;
QSemaphore finishAnalysis;

#define CHECK(condition)                                               \
  do {                                                                 \
    if (!(condition)) {                                                \
      qCritical() << "Line" << __LINE__ << "failed:" << #condition;     \
      return false;                                                    \
    }                                                                  \
  } while (false)

struct Signals {
  explicit Signals(irisonic::LocalLoudnessCache& cache) {
    QObject::connect(&cache, &irisonic::LocalLoudnessCache::measurementReady, &loop,
                     [this](const QString& path, double lufs, double peak) {
      ready.append(path);
      valuesMatch = valuesMatch && lufs == kLufs && peak == kPeak;
      loop.quit();
    });
    QObject::connect(&cache, &irisonic::LocalLoudnessCache::measurementFailed, &loop,
                     [this](const QString& path) {
      failed.append(path);
      loop.quit();
    });
  }

  bool expectReady(const QString& path) {
    QTimer timeout;
    timeout.setSingleShot(true);
    QObject::connect(&timeout, &QTimer::timeout, &loop, &QEventLoop::quit);
    timeout.start(kWaitMs);
    loop.exec();
    // Drain after the worker exits so an unexpected second notification isn't missed.
    const bool drained = drainWorker();
    const bool matched = drained && ready == QStringList{path} && failed.isEmpty() && valuesMatch;
    ready.clear();
    failed.clear();
    return matched;
  }

  static bool drainWorker() {
    if (!QThreadPool::globalInstance()->waitForDone(kWaitMs)) return false;
    QCoreApplication::processEvents();
    return true;
  }

  bool silent() const { return ready.isEmpty() && failed.isEmpty(); }

  QEventLoop loop;
  QStringList ready;
  QStringList failed;
  bool valuesMatch = true;
};

bool writeFile(const QString& path, QIODevice::OpenMode mode, const QByteArray& bytes) {
  QFile file(path);
  return file.open(QIODevice::WriteOnly | mode) && file.write(bytes) == bytes.size() && file.flush();
}

bool cacheHitsAndIdentityChanges(const QString& path) {
  const int before = analyzeCalls.load();
  {
    irisonic::LocalLoudnessCache cache;
    Signals signalsSeen(cache);
    cache.request(path);
    CHECK(signalsSeen.expectReady(path));
    CHECK(analyzeCalls.load() == before + 1);

    cache.request(path);
    CHECK(signalsSeen.expectReady(path));
    CHECK(analyzeCalls.load() == before + 1);
  }
  irisonic::LocalLoudnessCache cache;
  Signals signalsSeen(cache);
  cache.request(path);
  CHECK(signalsSeen.expectReady(path));
  CHECK(analyzeCalls.load() == before + 1); // A fresh instance loads the persisted hit.

  CHECK(writeFile(path, QIODevice::Append, "larger"));
  cache.request(path);
  CHECK(signalsSeen.expectReady(path));
  CHECK(analyzeCalls.load() == before + 2);
  return true;
}

bool cancellationAndReplacement(const QString& first, const QString& second) {
  auto cache = std::make_unique<irisonic::LocalLoudnessCache>();
  Signals signalsSeen(*cache);
  const int before = analyzeCalls.load();
  holdNextAnalysis.store(true);
  cache->request(first);
  CHECK(analysisStarted.tryAcquire(1, kWaitMs));
  cache->request(second);
  finishAnalysis.release();
  CHECK(signalsSeen.expectReady(second));
  CHECK(analyzeCalls.load() == before + 2);

  // Cancel a cache hit after the worker finished but before its queued callback runs.
  cache->request(second);
  CHECK(QThreadPool::globalInstance()->waitForDone(kWaitMs));
  cache->cancel();
  QCoreApplication::processEvents();
  CHECK(signalsSeen.silent());

  // Destroy the receiver during a miss, while the analyzer is still running.
  holdNextAnalysis.store(true);
  cache->request(first);
  CHECK(analysisStarted.tryAcquire(1, kWaitMs));
  cache.reset();
  finishAnalysis.release();
  CHECK(Signals::drainWorker());
  CHECK(signalsSeen.silent());
  return true;
}

} // namespace

std::optional<irisonic::LocalLoudnessMeasurement> irisonic::LocalLoudnessAnalyzer::analyze(
    const QString&, const std::function<bool()>&, std::chrono::milliseconds) {
  ++analyzeCalls;
  if (holdNextAnalysis.exchange(false)) {
    analysisStarted.release();
    if (!finishAnalysis.tryAcquire(1, kWaitMs)) return std::nullopt;
  }
  // Deliberately ignore cancellation: delivery must still be suppressed by the service.
  return LocalLoudnessMeasurement{kLufs, kPeak};
}

int main(int argc, char** argv) {
  QCoreApplication app(argc, argv);
  QStandardPaths::setTestModeEnabled(true);
  const auto name = QStringLiteral("LocalLoudnessCacheTest-") +
                    QUuid::createUuid().toString(QUuid::WithoutBraces);
  app.setApplicationName(name);
  const QString cachePath = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
  const QString cacheSuffix = u'/' + name + QStringLiteral("/cache");
  if (!cachePath.endsWith(cacheSuffix)) {
    qCritical() << "Cannot isolate test cache directory:" << cachePath;
    return 1;
  }
  QDir cacheRoot(cachePath.chopped(6)); // Remove only this run's UUID-named directory.
  const QTemporaryDir files;
  if (!files.isValid()) {
    qCritical() << "Cannot create fixture directory:" << files.errorString();
    return 1;
  }
  const auto a = files.filePath(QStringLiteral("a.audio"));
  const auto b = files.filePath(QStringLiteral("b.audio"));
  const auto c = files.filePath(QStringLiteral("c.audio"));
  for (const auto& path : {a, b, c}) {
    if (!writeFile(path, QIODevice::Truncate, "fixture")) {
      qCritical() << "Cannot create fixture:" << path;
      return 1;
    }
  }
  const bool passed = cacheHitsAndIdentityChanges(a) && cancellationAndReplacement(b, c);
  const bool drained = Signals::drainWorker();
  const bool removed = drained && cacheRoot.removeRecursively();
  if (!removed) qCritical() << "Could not clean up fixture cache:" << cacheRoot.path();
  if (passed && removed) qInfo() << "LocalLoudnessCacheTest passed";
  return passed && removed ? 0 : 1;
}
