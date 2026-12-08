#pragma once

#include "../core/LibraryStore.h"
#include "../core/LyricParser.h"
#include "../core/MpvAudioEngine.h"
#include "../core/MusicModels.h"
#include "../core/MusicSdkService.h"
#include "../core/PlaybackSessionStore.h"
#include "../core/RenderCapability.h"
#include "../core/TrackPlaybackResolver.h"
#include "../core/UserApiService.h"

#include <QHash>
#include <QObject>
#include <QSet>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>
#include <QVector>

class QTimer;

namespace irisonic {

class MediaCacheDownloadService;

class AppController : public QObject {
  Q_OBJECT
  Q_PROPERTY(bool darkMode READ darkMode WRITE setDarkMode NOTIFY darkModeChanged)
  Q_PROPERTY(QString activeSource READ activeSource WRITE setActiveSource NOTIFY activeSourceChanged)
  Q_PROPERTY(bool sdkReady READ sdkReady NOTIFY sdkReadyChanged)
  Q_PROPERTY(QString statusBanner READ statusBanner NOTIFY statusBannerChanged)
  Q_PROPERTY(bool statusIsError READ statusIsError NOTIFY statusBannerChanged)

  Q_PROPERTY(bool discoverLoading READ discoverLoading NOTIFY discoverLoadingChanged)
  Q_PROPERTY(QVariantList leaderboards READ leaderboards NOTIFY leaderboardsChanged)
  Q_PROPERTY(QString activeLeaderboardId READ activeLeaderboardId NOTIFY activeLeaderboardIdChanged)
  Q_PROPERTY(QVariantList discoverTracks READ discoverTracks NOTIFY discoverTracksChanged)
  Q_PROPERTY(QStringList hotKeywords READ hotKeywords NOTIFY hotKeywordsChanged)

  Q_PROPERTY(bool searchLoading READ searchLoading NOTIFY searchLoadingChanged)
  Q_PROPERTY(QString searchQuery READ searchQuery NOTIFY searchQueryChanged)
  Q_PROPERTY(QVariantList searchResults READ searchResults NOTIFY searchResultsChanged)

  Q_PROPERTY(QVariantMap currentTrack READ currentTrack NOTIFY currentTrackChanged)
  Q_PROPERTY(bool hasCurrentTrack READ hasCurrentTrack NOTIFY currentTrackChanged)
  Q_PROPERTY(bool currentTrackFavorited READ currentTrackFavorited NOTIFY currentTrackFavoritedChanged)
  Q_PROPERTY(bool isPlaying READ isPlaying NOTIFY isPlayingChanged)
  Q_PROPERTY(bool isBuffering READ isBuffering NOTIFY isBufferingChanged)
  Q_PROPERTY(qint64 positionMs READ positionMs NOTIFY positionMsChanged)
  Q_PROPERTY(qint64 durationMs READ durationMs NOTIFY durationMsChanged)
  Q_PROPERTY(int volume READ volume WRITE setVolume NOTIFY volumeChanged)
  Q_PROPERTY(QString playMode READ playMode WRITE setPlayMode NOTIFY playModeChanged)
  Q_PROPERTY(QVariantList queue READ queue NOTIFY queueChanged)
  Q_PROPERTY(int queueIndex READ queueIndex NOTIFY queueChanged)
  Q_PROPERTY(QVariantList lyricLines READ lyricLines NOTIFY lyricLinesChanged)
  Q_PROPERTY(int activeLyricIndex READ activeLyricIndex NOTIFY activeLyricIndexChanged)

  Q_PROPERTY(QVariantList userScripts READ userScripts NOTIFY userScriptsChanged)
  Q_PROPERTY(QString activeScriptId READ activeScriptId NOTIFY userSourceChanged)
  Q_PROPERTY(QString activeScriptName READ activeScriptName NOTIFY userSourceChanged)
  Q_PROPERTY(bool userSourceInitialized READ userSourceInitialized NOTIFY userSourceChanged)
  Q_PROPERTY(QString userSourceStatusText READ userSourceStatusText NOTIFY userSourceChanged)
  Q_PROPERTY(bool scriptImporting READ scriptImporting NOTIFY scriptImportingChanged)

public:
  explicit AppController(RenderCapability* renderCapability,
                         LibraryStore* libraryStore = nullptr,
                         QObject* parent = nullptr);
  ~AppController() override;
  void flushPlaybackSession();

  bool darkMode() const { return m_darkMode; }
  void setDarkMode(bool dark);
  QString activeSource() const { return m_activeSource; }
  void setActiveSource(const QString& source);
  bool sdkReady() const { return m_sdk.isReady(); }
  QString statusBanner() const { return m_statusBanner; }
  bool statusIsError() const { return m_statusIsError; }

  bool discoverLoading() const { return m_discoverLoading; }
  QVariantList leaderboards() const { return m_leaderboards; }
  QString activeLeaderboardId() const { return m_activeLeaderboardId; }
  QVariantList discoverTracks() const { return m_discoverTrackVariants; }
  QStringList hotKeywords() const { return m_hotKeywords; }

  bool searchLoading() const { return m_searchLoading; }
  QString searchQuery() const { return m_searchQuery; }
  QVariantList searchResults() const { return m_searchResultVariants; }

  QVariantMap currentTrack() const { return m_currentTrackVariant; }
  bool hasCurrentTrack() const { return m_hasCurrentTrack; }
  bool currentTrackFavorited() const { return m_currentTrackFavorited; }
  bool isPlaying() const { return m_isPlaying; }
  bool isBuffering() const { return m_isBuffering; }
  qint64 positionMs() const { return m_positionMs; }
  qint64 durationMs() const { return m_durationMs; }
  int volume() const { return m_volume; }
  QString playMode() const { return m_playMode; }
  void setPlayMode(const QString& mode);
  QVariantList queue() const { return m_queueVariants; }
  int queueIndex() const { return m_queueIndex; }
  QVariantList lyricLines() const { return m_lyricLineVariants; }
  int activeLyricIndex() const { return m_activeLyricIndex; }

  QVariantList userScripts() const { return m_userApi.scriptVariantList(); }
  QString activeScriptId() const { return m_userApi.activeScriptId(); }
  QString activeScriptName() const { return m_userApi.activeScriptName(); }
  bool userSourceInitialized() const { return m_userApi.isInitialized(); }
  QString userSourceStatusText() const { return m_userApi.statusText(); }
  bool scriptImporting() const { return m_userApi.isImporting(); }

  MusicSdkService* sdkService() { return &m_sdk; }
  UserApiService* userApiService() { return &m_userApi; }
  void setMediaCacheService(MediaCacheDownloadService* service) { m_mediaCache = service; }
  MpvAudioEngine* audioEngine() { return &m_audio; }
  void resolveCoversForTracks(const QVector<MusicTrack>& tracks, int maxBatch = 12);

  Q_INVOKABLE void loadDiscover(const QString& source = QString());
  Q_INVOKABLE void selectLeaderboard(const QString& bangId);
  Q_INVOKABLE void search(const QString& keyword, const QString& source = QString());
  Q_INVOKABLE void playTrackFromList(const QVariantList& list, int index);
  Q_INVOKABLE void playShuffledList(const QVariantList& list);
  Q_INVOKABLE void playTrackAtPosition(const QVariantMap& trackMap, qint64 positionMs,
                                       const QVariantList& queuePreview = QVariantList());
  Q_INVOKABLE void playQueueIndex(int index) { playQueueTrack(index); }
  Q_INVOKABLE void addNextToQueue(const QVariantMap& trackMap);
  Q_INVOKABLE void appendToQueue(const QVariantMap& trackMap);
  Q_INVOKABLE void moveQueueIndex(int index, int step);
  Q_INVOKABLE void removeQueueIndex(int index);
  Q_INVOKABLE void clearQueue();
  Q_INVOKABLE void togglePlayPause();
  Q_INVOKABLE void nextTrack();
  Q_INVOKABLE void previousTrack();
  Q_INVOKABLE void cyclePlayMode();
  Q_INVOKABLE void toggleShuffle();
  Q_INVOKABLE void toggleRepeat();
  Q_INVOKABLE void toggleCurrentFavorite();
  Q_INVOKABLE void seekMs(qint64 ms);
  Q_INVOKABLE void setVolume(int percent);
  Q_INVOKABLE void importLocalScript(const QString& filePathOrFileUrl);
  Q_INVOKABLE void importOnlineScript(const QString& url);
  Q_INVOKABLE void activateScript(const QString& scriptId);
  Q_INVOKABLE void deleteScript(const QString& scriptId);
  Q_INVOKABLE void unloadScript();
  Q_INVOKABLE void notifyBanner(const QString& message, bool isError = false);
  Q_INVOKABLE void clearBanner();
  Q_INVOKABLE QString formatTime(qint64 ms) const;

signals:
  void darkModeChanged();
  void activeSourceChanged();
  void sdkReadyChanged();
  void statusBannerChanged();
  void discoverLoadingChanged();
  void leaderboardsChanged();
  void activeLeaderboardIdChanged();
  void discoverTracksChanged();
  void hotKeywordsChanged();
  void searchLoadingChanged();
  void searchQueryChanged();
  void searchResultsChanged();
  void currentTrackChanged();
  void currentTrackFavoritedChanged();
  void isPlayingChanged();
  void isBufferingChanged();
  void positionMsChanged();
  void durationMsChanged();
  void volumeChanged();
  void playModeChanged();
  void queueChanged();
  void lyricLinesChanged();
  void activeLyricIndexChanged();
  void userScriptsChanged();
  void userSourceChanged();
  void scriptImportingChanged();
  void trackCoverResolved(const QString& trackId, const QString& picUrl);

private:
  QString settingsFilePath() const;
  void loadSettings();
  void saveSettings() const;
  void bindAudioSignals();
  void bindServiceSignals();
  void showBanner(const QString& message, bool isError);
  void cacheTracks(const QVector<MusicTrack>& tracks);
  void applyResolvedCover(const QString& trackId, const QString& picUrl);
  void fetchTrackLyric(quint64 playGen, const MusicTrack& track);
  void updateActiveLyricIndex(qint64 posMs);
  void handleTrackEnded();
  void syncCurrentTrackFavorited();
  void resetPlaybackState();
  void restorePlaybackSession();
  void schedulePlaybackSessionSave();
  void playQueueTrack(int index, qint64 initialSeekMs = 0);
  int pickRandomNextIndex() const;
  MusicTrack resolveTrack(const QVariantMap& map);
  QVector<MusicTrack> resolveTrackList(const QVariantList& list);

  static QVariantList toVariantList(const QVector<MusicTrack>& tracks);
  static bool isValidSource(const QString& source);
  static bool isValidPlayMode(const QString& mode);

  RenderCapability* m_renderCapability = nullptr;
  LibraryStore* m_libraryStore = nullptr;
  MusicSdkService m_sdk;
  UserApiService m_userApi;
  MpvAudioEngine m_audio;
  PlaybackSessionStore m_sessionStore;
  TrackPlaybackResolver m_resolver;
  MediaCacheDownloadService* m_mediaCache = nullptr;
  QTimer* m_bannerTimer = nullptr;

  bool m_darkMode = true;
  QString m_activeSource = QStringLiteral("wy");
  QString m_statusBanner;
  bool m_statusIsError = false;

  bool m_discoverLoading = false;
  QVariantList m_leaderboards;
  QString m_activeLeaderboardId;
  QVector<MusicTrack> m_discoverTrackModels;
  QVariantList m_discoverTrackVariants;
  QStringList m_hotKeywords;

  bool m_searchLoading = false;
  QString m_searchQuery;
  QVector<MusicTrack> m_searchResultModels;
  QVariantList m_searchResultVariants;

  QHash<QString, MusicTrack> m_trackCache;
  QSet<QString> m_resolvingCovers;

  MusicTrack m_currentTrackModel;
  QVariantMap m_currentTrackVariant;
  bool m_hasCurrentTrack = false;
  bool m_currentTrackFavorited = false;
  bool m_isPlaying = false;
  bool m_isBuffering = false;
  bool m_resolvingPlayback = false;
  qint64 m_pendingRestorePosMs = 0;
  qint64 m_positionMs = 0;
  qint64 m_durationMs = 0;
  int m_volume = 80;
  QString m_playMode = QStringLiteral("repeatAll");
  QVector<MusicTrack> m_queueModels;
  QVariantList m_queueVariants;
  int m_queueIndex = -1;
  QVector<LyricLine> m_parsedLyrics;
  QVariantList m_lyricLineVariants;
  int m_activeLyricIndex = -1;
  bool m_queueFinished = false;

  quint64 m_discoverGen = 0;
  quint64 m_boardDetailGen = 0;
  quint64 m_searchGen = 0;
  quint64 m_playGen = 0;
};

} // namespace irisonic
