#include "AppController.h"
#include "../core/MediaCacheDownloadService.h"
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRandomGenerator>
#include <QSaveFile>
#include <QStandardPaths>
#include <QTimer>

#include <algorithm>

namespace irisonic {

AppController::AppController(RenderCapability* renderCapability, LibraryStore* libraryStore, QObject* parent)
    : QObject(parent), m_renderCapability(renderCapability), m_libraryStore(libraryStore),
      m_sdk(this), m_userApi(&m_sdk, this), m_audio(this), m_resolver(&m_sdk, &m_userApi, this),
      m_bannerTimer(new QTimer(this)) {
  m_bannerTimer->setSingleShot(true);
  connect(m_bannerTimer, &QTimer::timeout, this, &AppController::clearBanner);
  loadSettings();
  restorePlaybackSession();
  bindAudioSignals();
  bindServiceSignals();
  QString audioErr;
  if (m_audio.initialize(&audioErr)) m_audio.setVolume(m_volume);
  else showBanner(QStringLiteral("音频引擎初始化失败: ") + audioErr, true);
  const auto fetchRestoredMetadata = [this](bool ready) {
    if (!ready || !m_hasCurrentTrack || m_playGen != 0) return;
    fetchTrackLyric(m_playGen, m_currentTrackModel);
    resolveCoversForTracks({m_currentTrackModel}, 1);
  };
  connect(&m_sdk, &MusicSdkService::readyChanged, this, fetchRestoredMetadata);
  fetchRestoredMetadata(m_sdk.isReady());
  m_userApi.loadPersistedScripts();
  m_sdk.initialize([this](bool ok, const QString& err) {
    emit sdkReadyChanged();
    if (!ok) showBanner(QStringLiteral("内置音乐 SDK 初始化失败: ") + err, true);
  });
}
AppController::~AppController() { flushPlaybackSession(); }
void AppController::flushPlaybackSession() { m_sessionStore.flushNow(); }
void AppController::schedulePlaybackSessionSave() {
  if (m_queueModels.isEmpty()) return;
  m_sessionStore.scheduleSave({m_queueModels, m_queueIndex, m_positionMs, m_durationMs, m_playMode});
}
void AppController::restorePlaybackSession() {
  auto snapshot = m_sessionStore.load();
  if (snapshot.queue.isEmpty()) return;
  m_queueModels = std::move(snapshot.queue); m_queueVariants = toVariantList(m_queueModels);
  m_queueIndex = snapshot.queueIndex;
  if (isValidPlayMode(snapshot.playMode)) m_playMode = snapshot.playMode;
  cacheTracks(m_queueModels);
  if (m_queueIndex < 0) return;
  m_currentTrackModel = m_queueModels.at(m_queueIndex); m_currentTrackVariant = m_currentTrackModel.toVariantMap();
  m_hasCurrentTrack = true; m_durationMs = snapshot.durationMs; m_pendingRestorePosMs = m_positionMs = snapshot.resumePositionMs();
  syncCurrentTrackFavorited(); schedulePlaybackSessionSave();
}
void AppController::bindAudioSignals() {
  connect(&m_audio, &MpvAudioEngine::playingChanged, this, [this](bool playing) {
    if (m_isPlaying == playing) return;
    m_isPlaying = playing;
    if (!playing && m_hasCurrentTrack && !m_resolvingPlayback) flushPlaybackSession();
    emit isPlayingChanged();
  });
  connect(&m_audio, &MpvAudioEngine::bufferingChanged, this, [this](bool buffering) {
    if (m_isBuffering != buffering) { m_isBuffering = buffering; emit isBufferingChanged(); }
  });
  connect(&m_audio, &MpvAudioEngine::positionChanged, this, [this](qint64 posMs) {
    if (!m_audio.hasActiveFile()) return;
    m_positionMs = posMs; m_sessionStore.updatePosition(posMs, m_durationMs); emit positionMsChanged(); updateActiveLyricIndex(posMs);
  });
  connect(&m_audio, &MpvAudioEngine::durationChanged, this, [this](qint64 durMs) {
    if (durMs <= 0 || durMs == m_durationMs) return;
    m_durationMs = durMs; m_sessionStore.updatePosition(m_positionMs, durMs); emit durationMsChanged();
  });
  connect(&m_audio, &MpvAudioEngine::trackEnded, this, &AppController::handleTrackEnded);
  connect(&m_audio, &MpvAudioEngine::playbackError, this, [this](const QString& msg) {
    if (m_hasCurrentTrack && !m_audio.hasActiveFile()) m_pendingRestorePosMs = m_positionMs;
    showBanner(QStringLiteral("播放失败: ") + msg, true);
  });
}
void AppController::bindServiceSignals() {
  connect(&m_userApi, &UserApiService::scriptsChanged, this, &AppController::userScriptsChanged);
  connect(&m_userApi, &UserApiService::stateChanged, this, &AppController::userSourceChanged);
  connect(&m_userApi, &UserApiService::importingChanged, this, &AppController::scriptImportingChanged);
  connect(&m_userApi, &UserApiService::updateAlert, this, [this](const QString& name, const QString& log, const QString&) {
    showBanner(QStringLiteral("音源「%1」更新提示: %2").arg(name, log), false);
  });
  if (m_renderCapability) connect(m_renderCapability, &RenderCapability::renderModeChanged, this, &AppController::saveSettings);
  if (m_libraryStore) connect(m_libraryStore, &LibraryStore::libraryChanged, this, &AppController::syncCurrentTrackFavorited);
  connect(this, &AppController::queueChanged, this, &AppController::schedulePlaybackSessionSave);
  connect(this, &AppController::playModeChanged, this, &AppController::schedulePlaybackSessionSave);
}
QString AppController::settingsFilePath() const {
  return QDir(QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)).filePath(QStringLiteral("settings.json"));
}
void AppController::loadSettings() {
  QFile file(settingsFilePath());
  if (!file.exists() || !file.open(QIODevice::ReadOnly)) return;
  const QJsonDocument doc = QJsonDocument::fromJson(file.readAll());
  file.close();
  if (!doc.isObject()) return;
  const QJsonObject obj = doc.object();
  if (obj.contains(QStringLiteral("darkMode"))) m_darkMode = obj.value(QStringLiteral("darkMode")).toBool(true);
  const QString src = obj.value(QStringLiteral("activeSource")).toString();
  if (isValidSource(src)) m_activeSource = src;
  if (obj.contains(QStringLiteral("volume"))) m_volume = std::clamp(obj.value(QStringLiteral("volume")).toInt(80), 0, 100);
  const QString pm = obj.value(QStringLiteral("playMode")).toString();
  if (isValidPlayMode(pm)) m_playMode = pm;
  const QString mode = obj.value(QStringLiteral("renderMode")).toString();
  if (m_renderCapability && !mode.isEmpty()) m_renderCapability->setRenderMode(mode);
}
void AppController::saveSettings() const {
  const QString path = settingsFilePath();
  QDir().mkpath(QFileInfo(path).absolutePath());
  QJsonObject obj{{QStringLiteral("darkMode"), m_darkMode}, {QStringLiteral("activeSource"), m_activeSource},
                  {QStringLiteral("volume"), m_volume}, {QStringLiteral("playMode"), m_playMode}};
  if (m_renderCapability) obj.insert(QStringLiteral("renderMode"), m_renderCapability->renderMode());
  QSaveFile out(path);
  if (out.open(QIODevice::WriteOnly)) { out.write(QJsonDocument(obj).toJson(QJsonDocument::Indented)); out.commit(); }
}
bool AppController::isValidSource(const QString& source) {
  return source == QStringLiteral("all") || source == QStringLiteral("wy") || source == QStringLiteral("tx") ||
         source == QStringLiteral("kw") || source == QStringLiteral("kg") || source == QStringLiteral("mg");
}
bool AppController::isValidPlayMode(const QString& mode) {
  return mode == QStringLiteral("sequence") || mode == QStringLiteral("repeatAll") ||
         mode == QStringLiteral("repeatOne") || mode == QStringLiteral("shuffle");
}
void AppController::setDarkMode(bool dark) { if (m_darkMode != dark) { m_darkMode = dark; saveSettings(); emit darkModeChanged(); } }
void AppController::setActiveSource(const QString& source) { if (isValidSource(source) && m_activeSource != source) { m_activeSource = source; saveSettings(); emit activeSourceChanged(); } }
void AppController::setPlayMode(const QString& mode) { if (isValidPlayMode(mode) && m_playMode != mode) { m_playMode = mode; saveSettings(); emit playModeChanged(); } }
void AppController::notifyBanner(const QString& message, bool isError) { showBanner(message, isError); }
void AppController::showBanner(const QString& message, bool isError) {
  m_statusBanner = isError && !message.isEmpty() ? TrackPlaybackResolver::formatFriendlyError(message) : message;
  m_statusIsError = isError; emit statusBannerChanged();
  if (message.isEmpty()) m_bannerTimer->stop();
  else m_bannerTimer->start(isError ? 9000 : 6000);
}
void AppController::clearBanner() {
  if (m_statusBanner.isEmpty() && !m_statusIsError) return;
  m_bannerTimer->stop(); m_statusBanner.clear(); m_statusIsError = false; emit statusBannerChanged();
}
void AppController::loadDiscover(const QString& source) {
  const QString effective = isValidSource(source) ? source : m_activeSource;
  const bool sourceChanged = (effective != m_activeSource);
  if (sourceChanged) setActiveSource(effective);
  if (!m_sdk.isReady()) return;
  const quint64 gen = ++m_discoverGen;
  m_discoverLoading = true;
  if (sourceChanged && !m_discoverTrackModels.isEmpty()) {
    m_discoverTrackModels.clear(); m_discoverTrackVariants.clear(); emit discoverTracksChanged();
  }
  emit discoverLoadingChanged();

  m_sdk.hotSearch(effective, [this, gen](const QStringList& keywords, const QString&) {
    if (m_discoverGen == gen) { m_hotKeywords = keywords; emit hotKeywordsChanged(); }
  });
  m_sdk.getLeaderboards(effective, [this, gen](const QVariantList& boards, const QString& err) {
    if (m_discoverGen != gen) return;
    if (!err.isEmpty()) { m_discoverLoading = false; emit discoverLoadingChanged(); showBanner(QStringLiteral("加载榜单失败: ") + err, true); return; }
    m_leaderboards = boards; emit leaderboardsChanged();
    if (boards.isEmpty()) {
      m_activeLeaderboardId.clear(); m_discoverTrackModels.clear(); m_discoverTrackVariants.clear();
      m_discoverLoading = false; emit activeLeaderboardIdChanged(); emit discoverTracksChanged(); emit discoverLoadingChanged();
      return;
    }
    selectLeaderboard(boards.first().toMap().value(QStringLiteral("bangid")).toString());
  });
}
void AppController::selectLeaderboard(const QString& bangId) {
  if (bangId.isEmpty() || !m_sdk.isReady()) return;
  QString boardSource = (m_activeSource == QStringLiteral("all")) ? QStringLiteral("wy") : m_activeSource;
  for (const QVariant& item : m_leaderboards) {
    const QVariantMap m = item.toMap();
    if (m.value(QStringLiteral("bangid")).toString() == bangId || m.value(QStringLiteral("id")).toString() == bangId) {
      const QString src = m.value(QStringLiteral("source")).toString();
      if (!src.isEmpty()) boardSource = src;
      break;
    }
  }
  m_activeLeaderboardId = bangId; emit activeLeaderboardIdChanged();
  const quint64 gen = ++m_boardDetailGen;
  m_discoverLoading = true; emit discoverLoadingChanged();
  m_sdk.getLeaderboardDetail(boardSource, bangId, 1, [this, gen](const QVector<MusicTrack>& tracks, const QString& err) {
    if (m_boardDetailGen != gen) return;
    m_discoverLoading = false; emit discoverLoadingChanged();
    if (!err.isEmpty()) { showBanner(QStringLiteral("加载榜单曲目失败: ") + err, true); return; }
    cacheTracks(tracks);
    m_discoverTrackModels = tracks; m_discoverTrackVariants = toVariantList(tracks);
    emit discoverTracksChanged();
    resolveCoversForTracks(tracks);
  });
}
void AppController::search(const QString& keyword, const QString& source) {
  const QString trimmed = keyword.trimmed();
  m_searchQuery = trimmed; emit searchQueryChanged();
  if (trimmed.isEmpty()) { m_searchResultModels.clear(); m_searchResultVariants.clear(); emit searchResultsChanged(); return; }
  const QString effective = isValidSource(source) ? source : m_activeSource;
  if (effective != m_activeSource) setActiveSource(effective);
  if (!m_sdk.isReady()) { showBanner(QStringLiteral("音乐 SDK 仍在初始化，请稍后再试"), false); return; }

  const quint64 gen = ++m_searchGen;
  m_searchLoading = true; emit searchLoadingChanged();
  m_sdk.searchMusic(effective, trimmed, 1, 30, [this, gen](const QVector<MusicTrack>& tracks, const QString& err) {
    if (m_searchGen != gen) return;
    m_searchLoading = false; emit searchLoadingChanged();
    if (!err.isEmpty()) { showBanner(QStringLiteral("搜索失败: ") + err, true); return; }
    cacheTracks(tracks);
    m_searchResultModels = tracks; m_searchResultVariants = toVariantList(tracks);
    emit searchResultsChanged();
    resolveCoversForTracks(tracks);
  });
}
MusicTrack AppController::resolveTrack(const QVariantMap& map) {
  const QString id = map.value(QStringLiteral("id")).toString();
  if (!id.isEmpty() && m_trackCache.contains(id)) {
    MusicTrack cached = m_trackCache.value(id);
    const QString incomingPic = map.value(QStringLiteral("picUrl")).toString().trimmed();
    if (cached.picUrl.isEmpty() && !incomingPic.isEmpty()) { cached.picUrl = incomingPic; m_trackCache.insert(id, cached); }
    return cached;
  }
  MusicTrack track = LibraryStore::trackFromMap(map);
  if (!track.id.isEmpty()) m_trackCache.insert(track.id, track);
  return track;
}
QVector<MusicTrack> AppController::resolveTrackList(const QVariantList& list) {
  QVector<MusicTrack> tracks;
  tracks.reserve(list.size());
  for (const QVariant& item : list) tracks.append(resolveTrack(item.toMap()));
  return tracks;
}
void AppController::playTrackFromList(const QVariantList& list, int index) {
  if (index < 0 || index >= list.size()) return;
  m_queueModels = resolveTrackList(list); m_queueVariants = toVariantList(m_queueModels);
  playQueueIndex(index);
}
void AppController::playShuffledList(const QVariantList& list) {
  QVector<MusicTrack> tracks = resolveTrackList(list);
  tracks.erase(std::remove_if(tracks.begin(), tracks.end(), [](const MusicTrack& t) { return t.id.isEmpty(); }), tracks.end());
  if (tracks.isEmpty()) return;
  std::shuffle(tracks.begin(), tracks.end(), *QRandomGenerator::global());
  m_queueModels = std::move(tracks); m_queueVariants = toVariantList(m_queueModels);
  playQueueIndex(0);
}
void AppController::playTrackAtPosition(const QVariantMap& trackMap, qint64 positionMs, const QVariantList& queuePreview) {
  const MusicTrack target = resolveTrack(trackMap);
  if (target.id.isEmpty()) return;
  QVector<MusicTrack> queue = resolveTrackList(queuePreview);
  queue.erase(std::remove_if(queue.begin(), queue.end(), [](const MusicTrack& t) { return t.id.isEmpty(); }), queue.end());
  int idx = -1;
  for (int i = 0; i < queue.size(); ++i) {
    if (queue[i].id == target.id) { queue[i] = target; idx = i; break; }
  }
  if (idx < 0) { queue.prepend(target); idx = 0; }
  m_queueModels = std::move(queue); m_queueVariants = toVariantList(m_queueModels);
  playQueueTrack(idx, std::max<qint64>(0, positionMs));
}
void AppController::addNextToQueue(const QVariantMap& trackMap) {
  const MusicTrack track = resolveTrack(trackMap);
  if (track.id.isEmpty()) return;
  const int insertAt = m_queueIndex + 1;
  m_queueModels.insert(insertAt, track); m_queueVariants.insert(insertAt, track.toVariantMap());
  if (m_queueModels.size() == 1) playQueueIndex(0);
  else emit queueChanged();
}
void AppController::appendToQueue(const QVariantMap& trackMap) {
  const MusicTrack track = resolveTrack(trackMap);
  if (track.id.isEmpty()) return;
  m_queueModels.append(track); m_queueVariants.append(track.toVariantMap());
  emit queueChanged();
}
void AppController::moveQueueIndex(int index, int step) {
  if ((step != -1 && step != 1) || index < 0 || index >= m_queueModels.size()) return;
  const int target = index + step;
  if (target < 0 || target >= m_queueModels.size()) return;

  m_queueModels.swapItemsAt(index, target);
  m_queueVariants.swapItemsAt(index, target);
  if (m_queueIndex == index) m_queueIndex = target;
  else if (m_queueIndex == target) m_queueIndex = index;
  emit queueChanged();
}
void AppController::removeQueueIndex(int index) {
  if (index < 0 || index >= m_queueModels.size()) return;
  if (m_queueModels.size() == 1) { clearQueue(); return; }
  m_queueModels.removeAt(index); m_queueVariants.removeAt(index);
  if (index < m_queueIndex) { --m_queueIndex; emit queueChanged(); return; }
  if (index == m_queueIndex) {
    const int nextIdx = std::min(index, static_cast<int>(m_queueModels.size()) - 1);
    if (m_isPlaying) { playQueueIndex(nextIdx); return; }
    resetPlaybackState();
  }
  emit queueChanged();
}
void AppController::clearQueue() {
  m_sessionStore.clear();
  if (m_queueModels.isEmpty() && !m_hasCurrentTrack) return;
  m_queueModels.clear(); m_queueVariants.clear();
  resetPlaybackState(); emit queueChanged();
}
void AppController::resetPlaybackState() {
  ++m_playGen;
  m_resolver.cancelPending();
  m_hasCurrentTrack = false;
  m_audio.stop();
  m_resolvingPlayback = false;
  m_pendingRestorePosMs = 0;
  m_queueIndex = -1;
  m_currentTrackModel = {}; m_currentTrackVariant.clear();
  m_positionMs = 0; m_durationMs = 0;
  m_parsedLyrics.clear(); m_lyricLineVariants.clear(); m_activeLyricIndex = -1;
  syncCurrentTrackFavorited();
  emit currentTrackChanged(); emit positionMsChanged(); emit durationMsChanged();
  emit lyricLinesChanged(); emit activeLyricIndexChanged();
}
void AppController::playQueueTrack(int index, qint64 initialSeekMs) {
  if (index < 0 || index >= m_queueModels.size()) return;
  m_queueFinished = false;
  const quint64 gen = ++m_playGen;
  const bool preserveDuration = m_hasCurrentTrack && !m_audio.hasActiveFile() &&
      m_currentTrackModel.id == m_queueModels.at(index).id && index == m_queueIndex;
  m_resolvingPlayback = true;
  m_audio.stop();
  m_pendingRestorePosMs = 0;
  m_queueIndex = index;
  m_currentTrackModel = m_queueModels.at(index);
  m_currentTrackVariant = m_currentTrackModel.toVariantMap();
  m_hasCurrentTrack = true;
  m_positionMs = initialSeekMs;
  if (!preserveDuration) m_durationMs = m_currentTrackModel.durationMs;
  m_parsedLyrics.clear(); m_lyricLineVariants.clear(); m_activeLyricIndex = -1;
  syncCurrentTrackFavorited();
  if (m_libraryStore) m_libraryStore->recordPlayedTrack(m_currentTrackModel);
  emit queueChanged();
  flushPlaybackSession();
  emit currentTrackChanged(); emit positionMsChanged(); emit durationMsChanged();
  emit lyricLinesChanged(); emit activeLyricIndexChanged();
  resolveCoversForTracks({m_currentTrackModel}, 1); fetchTrackLyric(gen, m_currentTrackModel);
  const QString cachedPath = m_mediaCache ? m_mediaCache->cachedAudioPath(m_currentTrackModel.source, m_currentTrackModel.id) : QString();
  if (!cachedPath.isEmpty() || !m_userApi.isInitialized()) {
    m_resolver.cancelPending();
    m_resolvingPlayback = false;
    m_pendingRestorePosMs = m_positionMs;
    if (cachedPath.isEmpty()) {
      showBanner(QStringLiteral("尚未启用自定义音源，请前往「音源与设置」导入本地或在线 .js 音源脚本"), false);
    } else {
      clearBanner();
      if (m_playGen == gen && m_audio.openUrl(cachedPath, m_pendingRestorePosMs) && m_playGen == gen) m_pendingRestorePosMs = 0;
    }
    return;
  }
  m_resolver.resolve(m_currentTrackModel, QStringLiteral("320k"),
      [this, gen](const QString& statusText) {
        if (m_playGen == gen) showBanner(statusText, false);
      },
      [this, gen](const PlaybackResolveResult& res) {
        if (m_playGen != gen) return;
        m_resolvingPlayback = false;
        m_pendingRestorePosMs = m_positionMs;
        if (!res.error.isEmpty() || res.url.isEmpty()) {
          showBanner(res.error.isEmpty() ? QStringLiteral("无法获取播放链接") : res.error, true);
          return;
        }
        if (!m_audio.isAvailable()) { showBanner(QStringLiteral("音频引擎 libmpv 未就绪，无法播放"), true); return; }
        if (res.fallbackUsed) showBanner(QStringLiteral("已自动换源至 %1 播放")
                                            .arg(TrackPlaybackResolver::sourceDisplayName(res.resolvedSource)), false);
        else clearBanner();
        if (m_playGen != gen || !m_audio.openUrl(res.url, m_pendingRestorePosMs)) return;
        if (m_playGen != gen) return;
        m_pendingRestorePosMs = 0;
        if (m_mediaCache) m_mediaCache->cacheTrackUrlInBackground(m_currentTrackModel, res.url, res.resolvedQuality);
      });
}
void AppController::fetchTrackLyric(quint64 playGen, const MusicTrack& track) {
  if (!m_sdk.isReady()) return;
  m_sdk.getLyric(track, [this, playGen](const QVariantMap& data, const QString&) {
    if (m_playGen != playGen) return;
    m_parsedLyrics = LyricParser::parse(data.value(QStringLiteral("lyric")).toString(),
                                        data.value(QStringLiteral("tlyric")).toString(),
                                        data.value(QStringLiteral("rlyric")).toString(),
                                        data.value(QStringLiteral("lxlyric")).toString());
    m_lyricLineVariants = LyricParser::toVariantList(m_parsedLyrics);
    emit lyricLinesChanged();
    updateActiveLyricIndex(m_positionMs);
  });
}
void AppController::updateActiveLyricIndex(qint64 posMs) {
  const int nextIdx = m_queueFinished || m_parsedLyrics.isEmpty()
      ? -1 : LyricParser::activeLineIndex(m_parsedLyrics, static_cast<int>(posMs));
  if (nextIdx != m_activeLyricIndex) { m_activeLyricIndex = nextIdx; emit activeLyricIndexChanged(); }
}
void AppController::handleTrackEnded() {
  if (m_queueModels.isEmpty() || m_queueIndex < 0) return;
  if (m_playMode == QStringLiteral("repeatOne")) { playQueueIndex(m_queueIndex); return; }
  if (m_playMode == QStringLiteral("shuffle")) { playQueueIndex(pickRandomNextIndex()); return; }
  if (m_playMode == QStringLiteral("repeatAll")) { playQueueIndex((m_queueIndex + 1) % static_cast<int>(m_queueModels.size())); return; }
  if (m_queueIndex + 1 < m_queueModels.size()) { playQueueIndex(m_queueIndex + 1); return; }
  m_queueFinished = true;
  updateActiveLyricIndex(m_positionMs);
}
int AppController::pickRandomNextIndex() const {
  const int n = static_cast<int>(m_queueModels.size());
  if (n <= 1) return 0;
  int pick = QRandomGenerator::global()->bounded(n - 1);
  if (m_queueIndex >= 0 && pick >= m_queueIndex) ++pick;
  return pick;
}
void AppController::syncCurrentTrackFavorited() {
  const bool fav = m_hasCurrentTrack && m_libraryStore && m_libraryStore->isFavorite(m_currentTrackModel.id);
  if (m_currentTrackFavorited != fav) { m_currentTrackFavorited = fav; emit currentTrackFavoritedChanged(); }
}
void AppController::togglePlayPause() {
  if (!m_hasCurrentTrack || m_resolvingPlayback || (!m_audio.hasActiveFile() && m_isBuffering)) return;
  if (!m_audio.hasActiveFile() && m_queueIndex >= 0) playQueueTrack(m_queueIndex, m_pendingRestorePosMs);
  else m_audio.togglePlayPause();
}
void AppController::seekMs(qint64 ms) {
  if (!m_hasCurrentTrack) return;
  if (m_audio.hasActiveFile()) { m_audio.seekMs(std::max<qint64>(0, ms)); return; }
  m_positionMs = std::clamp<qint64>(ms, 0, m_durationMs);
  m_pendingRestorePosMs = m_positionMs;
  updateActiveLyricIndex(m_positionMs);
  emit positionMsChanged();
  m_sessionStore.updatePosition(m_positionMs, m_durationMs);
}
void AppController::toggleCurrentFavorite() { if (m_hasCurrentTrack && m_libraryStore) m_libraryStore->toggleFavorite(m_currentTrackModel.toVariantMap()); }
void AppController::toggleShuffle() { setPlayMode(m_playMode == QStringLiteral("shuffle") ? QStringLiteral("repeatAll") : QStringLiteral("shuffle")); }

void AppController::nextTrack() {
  if (m_queueModels.isEmpty()) return;
  if (m_playMode == QStringLiteral("shuffle")) { playQueueIndex(pickRandomNextIndex()); return; }
  playQueueIndex((m_queueIndex + 1) % static_cast<int>(m_queueModels.size()));
}
void AppController::previousTrack() {
  if (m_queueModels.isEmpty()) return;
  const int n = static_cast<int>(m_queueModels.size());
  playQueueIndex(m_queueIndex < 0 ? 0 : (m_queueIndex - 1 + n) % n);
}
void AppController::cyclePlayMode() {
  if (m_playMode == QStringLiteral("repeatAll")) setPlayMode(QStringLiteral("repeatOne"));
  else if (m_playMode == QStringLiteral("repeatOne")) setPlayMode(QStringLiteral("shuffle"));
  else if (m_playMode == QStringLiteral("shuffle")) setPlayMode(QStringLiteral("sequence"));
  else setPlayMode(QStringLiteral("repeatAll"));
}
void AppController::toggleRepeat() {
  if (m_playMode == QStringLiteral("sequence")) setPlayMode(QStringLiteral("repeatAll"));
  else if (m_playMode == QStringLiteral("repeatAll")) setPlayMode(QStringLiteral("repeatOne"));
  else if (m_playMode == QStringLiteral("repeatOne")) setPlayMode(QStringLiteral("sequence"));
  else setPlayMode(QStringLiteral("repeatAll"));
}
void AppController::setVolume(int percent) {
  const int clamped = std::clamp(percent, 0, 100);
  if (m_volume == clamped) return;
  m_volume = clamped; m_audio.setVolume(clamped); saveSettings(); emit volumeChanged();
}
void AppController::importLocalScript(const QString& filePathOrFileUrl) { m_userApi.importLocalScript(filePathOrFileUrl, [this](bool ok, const QString& msg) { showBanner(msg, !ok); }); }
void AppController::importOnlineScript(const QString& url) { m_userApi.importOnlineScript(url, [this](bool ok, const QString& msg) { showBanner(msg, !ok); }); }
void AppController::activateScript(const QString& scriptId) { m_userApi.activateScript(scriptId); }
void AppController::deleteScript(const QString& scriptId) { m_userApi.deleteScript(scriptId); showBanner(QStringLiteral("已删除音源脚本"), false); }
void AppController::unloadScript() { m_userApi.unloadScript(); showBanner(QStringLiteral("已停用当前自定义音源"), false); }
QString AppController::formatTime(qint64 ms) const {
  const qint64 totalSec = std::max<qint64>(0, ms) / 1000;
  return QStringLiteral("%1:%2").arg(totalSec / 60, 2, 10, QLatin1Char('0')).arg(totalSec % 60, 2, 10, QLatin1Char('0'));
}
void AppController::cacheTracks(const QVector<MusicTrack>& tracks) {
  if (m_trackCache.size() > 2000) m_trackCache.clear();
  for (const MusicTrack& t : tracks) if (!t.id.isEmpty()) m_trackCache.insert(t.id, t);
}
void AppController::resolveCoversForTracks(const QVector<MusicTrack>& tracks, int maxBatch) {
  int scheduled = 0;
  for (const MusicTrack& t : tracks) {
    if (scheduled >= maxBatch) break;
    if (!t.picUrl.isEmpty() || t.id.isEmpty() || m_resolvingCovers.contains(t.id)) continue;
    if (t.source != QStringLiteral("kg") && maxBatch > 1) continue;
    m_resolvingCovers.insert(t.id); ++scheduled;
    const QString trackId = t.id;
    m_sdk.resolveCover(t, [this, trackId](const QString& picUrl) {
      m_resolvingCovers.remove(trackId);
      if (!picUrl.isEmpty()) applyResolvedCover(trackId, picUrl);
    });
  }
}
void AppController::applyResolvedCover(const QString& trackId, const QString& picUrl) {
  if (m_trackCache.contains(trackId)) m_trackCache[trackId].picUrl = picUrl;
  auto patchList = [&](QVector<MusicTrack>& models, QVariantList& variants) -> bool {
    bool changed = false;
    for (int i = 0; i < models.size(); ++i) {
      if (models[i].id == trackId && models[i].picUrl != picUrl) {
        models[i].picUrl = picUrl;
        if (i < variants.size()) variants[i] = models[i].toVariantMap();
        changed = true;
      }
    }
    return changed;
  };
  if (patchList(m_discoverTrackModels, m_discoverTrackVariants)) emit discoverTracksChanged();
  if (patchList(m_searchResultModels, m_searchResultVariants)) emit searchResultsChanged();
  if (patchList(m_queueModels, m_queueVariants)) emit queueChanged();
  if (m_hasCurrentTrack && m_currentTrackModel.id == trackId && m_currentTrackModel.picUrl != picUrl) {
    m_currentTrackModel.picUrl = picUrl; m_currentTrackVariant = m_currentTrackModel.toVariantMap(); emit currentTrackChanged();
  }
  if (m_libraryStore) m_libraryStore->updateTrackCover(trackId, picUrl);
  emit trackCoverResolved(trackId, picUrl);
}
QVariantList AppController::toVariantList(const QVector<MusicTrack>& tracks) {
  QVariantList out; out.reserve(tracks.size());
  for (const MusicTrack& t : tracks) out.append(t.toVariantMap());
  return out;
}
} // namespace irisonic
