#pragma once

#include "core/MpvReplayGainMetadata.h"

#include <QLibrary>
#include <QObject>
#include <QSet>
#include <QString>
#include <QVariantMap>

#include <atomic>
#include <memory>

namespace irisonic {

class MpvAudioEngine : public QObject {
  Q_OBJECT

public:
  explicit MpvAudioEngine(QObject* parent = nullptr);
  ~MpvAudioEngine() override;

  bool initialize(QString* errorOut = nullptr);
  bool isAvailable() const;

  bool openUrl(const QString& url, qint64 startPosMs = 0);
  bool hasActiveFile() const;
  bool openUrl(const QString& url, const QVariantMap& headers, bool autoPlay = true, qint64 startPosMs = 0);
  void play();
  void pause();
  void togglePlayPause();
  void stop();
  void seekMs(qint64 positionMs);
  void setVolume(int percent); // 0..100

  // Accepted before initialization and retained across tracks.
  bool setAudioFilters(const QString& afChain);
  bool setPlaybackSpeed(double speed);

  qint64 positionMs() const;
  qint64 durationMs() const;
  bool isPlaying() const;
  int volume() const;
  int inputSampleRate() const { return inputSampleRate_; } // Hz; 0 when unknown
  int inputChannelCount() const { return inputChannelCount_; } // 0 when unknown
  QString loadedLocalAudioPath() const { return loadedLocalAudioPath_; }

  // Explicit file-level ReplayGain tags; missing or invalid values are empty.
  std::optional<double> replayGainTrackDb() const { return replayGain_.trackDb; }
  std::optional<double> replayGainAlbumDb() const { return replayGain_.albumDb; }
  std::optional<double> replayGainTrackPeak() const { return replayGain_.trackPeak; }
  std::optional<double> replayGainAlbumPeak() const { return replayGain_.albumPeak; }

signals:
  void playingChanged(bool playing);
  void positionChanged(qint64 positionMs);
  void durationChanged(qint64 durationMs);
  void bufferingChanged(bool buffering);
  void inputSampleRateChanged(int rate);
  void inputChannelCountChanged(int count);
  void replayGainChanged();
  void loadedLocalAudioPathChanged();
  void trackEnded();
  void playbackError(const QString& message);

private:
  struct MpvApi;

  static void onMpvWakeup(void* ctx);
  void processEvents();
  void handlePropertyChange(const char* name, int format, void* data);
  void refreshInputAudioFormat();
  void setInputAudioFormat(int rate, int channels);
  bool isCurrentEntry(qint64 entryId) const;
  void updateFileLoadState();
  void finishCurrentEntry(int reason, int error);
  void refreshReplayGain();
  void setReplayGain(const detail::MpvReplayGainMetadata& value);
  void setLoadedLocalAudioPath(const QString& path);
  void setBuffering(bool buffering);
  void updatePlayingState();
  void applyHeaders(const QVariantMap& headers);
  bool applyAudioFilterChain(const QString& chain);
  void applyPendingAudioFilters();
  void shutdownMpv();

  QLibrary library_;
  std::unique_ptr<MpvApi> api_;
  void* mpvHandle_ = nullptr;
  std::atomic<bool> wakeupPending_{false};

  bool initialized_ = false;
  bool hasActiveFile_ = false;
  bool loadRequested_ = false;
  quint64 loadRequestId_ = 0;
  bool paused_ = true;
  bool idleActive_ = true;
  bool isPlaying_ = false;
  bool buffering_ = false;
  qint64 positionMs_ = 0;
  qint64 durationMs_ = 0;
  int volume_ = 80;
  int inputSampleRate_ = 0;
  int inputChannelCount_ = 0;
  detail::MpvReplayGainMetadata replayGain_;
  qint64 requestedEntryId_ = 0;
  QString requestedLocalAudioPath_;
  QString loadedLocalAudioPath_;
  // Cursor in the event stream, independent of the newest loadfile request.
  qint64 startedEntryId_ = 0;
  bool fileLoaded_ = false;
  std::optional<int> endReason_;
  int endError_ = 0;
  QString m_audioFilters;
  QString appliedAudioFilters_;
  QSet<QString> rejectedAudioFilters_;
  bool audioFiltersPending_ = false;
  double m_playbackSpeed = 1.0;
};

} // namespace irisonic
