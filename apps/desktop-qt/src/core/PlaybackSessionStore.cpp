#include "PlaybackSessionStore.h"

#include "LibraryStore.h"

#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QStandardPaths>

#include <algorithm>
#include <utility>

namespace irisonic {
namespace {

constexpr int kSessionVersion = 1;
constexpr qsizetype kMaxQueueSize = 500;
constexpr int kQueueSaveDelayMs = 500;
constexpr qint64 kPositionSaveIntervalMs = 5000;
constexpr qint64 kMinPositionChangeMs = 1000;
constexpr qint64 kRestartNearEndMs = 3000;

QString sessionFilePath() {
  return QDir(QStandardPaths::writableLocation(QStandardPaths::AppDataLocation))
      .filePath(QStringLiteral("playback_session.json"));
}

QJsonObject toJson(const PlaybackSessionSnapshot& snapshot) {
  QJsonArray queue;
  for (const MusicTrack& track : snapshot.queue) {
    auto map = track.toVariantMap();
    map.remove(QStringLiteral("coverImageUrl"));
    queue.append(QJsonObject::fromVariantMap(map));
  }
  return {{QStringLiteral("version"), kSessionVersion},
          {QStringLiteral("queue"), queue},
          {QStringLiteral("queueIndex"), snapshot.queueIndex},
          {QStringLiteral("positionMs"), snapshot.positionMs},
          {QStringLiteral("durationMs"), snapshot.durationMs},
          {QStringLiteral("playMode"), snapshot.playMode},
          {QStringLiteral("savedAtMs"), QDateTime::currentMSecsSinceEpoch()}};
}

PlaybackSessionSnapshot invalidSession(const QString& path) {
  qWarning() << "Invalid playback session:" << path;
  return {};
}

} // namespace

qint64 PlaybackSessionSnapshot::resumePositionMs() const {
  return durationMs > 0 && positionMs >= durationMs - kRestartNearEndMs ? 0 : positionMs;
}

PlaybackSessionStore::PlaybackSessionStore(QObject* parent) : QObject(parent) {
  m_saveTimer.setSingleShot(true);
  m_saveTimer.setTimerType(Qt::PreciseTimer);
  connect(&m_saveTimer, &QTimer::timeout, this, &PlaybackSessionStore::flushNow);
  m_sinceSave.start();
}

PlaybackSessionSnapshot PlaybackSessionStore::load() const {
  QFile file(sessionFilePath());
  if (!file.exists()) {
    return {};
  }
  if (!file.open(QIODevice::ReadOnly)) {
    qWarning() << "Could not read playback session:" << file.fileName() << file.errorString();
    return {};
  }
  const auto root = QJsonDocument::fromJson(file.readAll()).object();
  const auto queueValue = root.value(QStringLiteral("queue"));
  const auto queue = queueValue.toArray();
  const int index = root.value(QStringLiteral("queueIndex")).toInt(-2);
  if (root.value(QStringLiteral("version")).toInt() != kSessionVersion || !queueValue.isArray() ||
      queue.size() > kMaxQueueSize || index < -1 || index >= queue.size()) {
    return invalidSession(file.fileName());
  }

  PlaybackSessionSnapshot snapshot;
  snapshot.queue.reserve(queue.size());
  for (const auto entry : queue) {
    auto track = LibraryStore::trackFromMap(entry.toObject().toVariantMap());
    if (track.id.isEmpty()) return invalidSession(file.fileName());
    snapshot.queue.append(std::move(track));
  }
  snapshot.queueIndex = index;
  snapshot.positionMs = std::max<qint64>(0, root.value(QStringLiteral("positionMs")).toInteger());
  snapshot.durationMs = std::max<qint64>(0, root.value(QStringLiteral("durationMs")).toInteger());
  snapshot.playMode = root.value(QStringLiteral("playMode")).toString(snapshot.playMode);
  snapshot.savedAtMs = root.value(QStringLiteral("savedAtMs")).toInteger();
  return snapshot;
}

void PlaybackSessionStore::scheduleSave(const PlaybackSessionSnapshot& snapshot) {
  m_pending = snapshot;
  if (snapshot.queue.size() > kMaxQueueSize) {
    const qsizetype start = std::clamp<qsizetype>(snapshot.queueIndex - kMaxQueueSize / 2, 0,
                                                 snapshot.queue.size() - kMaxQueueSize);
    m_pending.queue = snapshot.queue.sliced(start, kMaxQueueSize);
    if (snapshot.queueIndex >= 0) m_pending.queueIndex -= static_cast<int>(start);
  }
  m_dirty = true;
  m_saveTimer.start(kQueueSaveDelayMs);
}

void PlaybackSessionStore::updatePosition(qint64 positionMs, qint64 durationMs) {
  if (m_pending.queueIndex < 0 ||
      (m_pending.positionMs == positionMs && m_pending.durationMs == durationMs)) return;
  m_pending.positionMs = positionMs;
  m_pending.durationMs = durationMs;
  m_dirty = true;
  if (!m_saveTimer.isActive() && m_sinceSave.elapsed() >= kPositionSaveIntervalMs &&
      qAbs(positionMs - m_lastSavedPositionMs) >= kMinPositionChangeMs) flushNow();
}

void PlaybackSessionStore::flushNow() {
  m_saveTimer.stop();
  if (!m_dirty) return;

  const QString path = sessionFilePath();
  if (!QDir().mkpath(QFileInfo(path).absolutePath())) {
    qWarning() << "Could not create playback session directory:" << path;
    return;
  }
  const QByteArray data = QJsonDocument(toJson(m_pending)).toJson(QJsonDocument::Compact);
  QSaveFile file(path);
  if (!file.open(QIODevice::WriteOnly) || file.write(data) != data.size() || !file.commit()) {
    qWarning() << "Could not write playback session:" << path << file.errorString();
    return;
  }
  m_dirty = false;
  m_lastSavedPositionMs = m_pending.positionMs;
  m_sinceSave.restart();
}

void PlaybackSessionStore::clear() {
  m_saveTimer.stop();
  m_pending = {};
  m_dirty = false;
  m_lastSavedPositionMs = 0;
  m_sinceSave.restart();
  QFile file(sessionFilePath());
  if (file.exists() && !file.remove()) {
    qWarning() << "Could not clear playback session:" << file.fileName() << file.errorString();
  }
}

} // namespace irisonic
