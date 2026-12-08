#pragma once

#include "MusicModels.h"

#include <QElapsedTimer>
#include <QObject>
#include <QTimer>

namespace irisonic {

struct PlaybackSessionSnapshot {
  QVector<MusicTrack> queue;
  int queueIndex = -1;
  qint64 positionMs = 0;
  qint64 durationMs = 0;
  QString playMode = QStringLiteral("repeatAll");
  qint64 savedAtMs = 0;

  qint64 resumePositionMs() const;
};

class PlaybackSessionStore : public QObject {
public:
  explicit PlaybackSessionStore(QObject* parent = nullptr);

  PlaybackSessionSnapshot load() const;
  void scheduleSave(const PlaybackSessionSnapshot& snapshot);
  void updatePosition(qint64 positionMs, qint64 durationMs);
  void flushNow();
  void clear();

private:
  PlaybackSessionSnapshot m_pending;
  QTimer m_saveTimer;
  QElapsedTimer m_sinceSave;
  qint64 m_lastSavedPositionMs = 0;
  bool m_dirty = false;
};

} // namespace irisonic
