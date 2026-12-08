#include "LibraryStore.h"

#include "CoverImageProvider.h"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUuid>
#include <algorithm>

namespace irisonic {
namespace {

constexpr int kMaxRecentlyPlayed = 60;
constexpr int kMaxRecentlyAdded = 120;
QString newPlaylistId() { return QStringLiteral("pl_") + QUuid::createUuid().toString(QUuid::Id128).left(12); }
QString mapStr(const QVariantMap& map, const QLatin1String& key) { return map.value(key).toString().trimmed(); }
QJsonArray tracksToJsonArray(const QVector<MusicTrack>& tracks) {
  QJsonArray arr;
  for (const MusicTrack& track : tracks) {
    auto fields = track.toVariantMap(); fields.remove(QStringLiteral("coverImageUrl"));
    arr.append(QJsonObject::fromVariantMap(fields));
  }
  return arr;
}
QVector<MusicTrack> tracksFromJsonArray(const QJsonArray& arr) {
  QVector<MusicTrack> out; out.reserve(arr.size());
  for (const QJsonValue& val : arr) {
    if (!val.isObject()) continue;
    MusicTrack track = LibraryStore::trackFromMap(val.toObject().toVariantMap());
    if (!track.id.isEmpty()) out.append(std::move(track));
  }
  return out;
}
QVariantList tracksToVariantList(const QVector<MusicTrack>& tracks) {
  QVariantList out; out.reserve(tracks.size());
  for (const MusicTrack& t : tracks) out.append(t.toVariantMap());
  return out;
}
QVariantList canonicalTracksToVariantList(const QVector<MusicTrack>& tracks) {
  QVariantList out; out.reserve(tracks.size());
  for (const MusicTrack& t : tracks) out.append(LibraryStore::canonicalTrackMap(t));
  return out;
}
QVector<MusicTrack> tracksFromVariantList(const QVariantList& list) {
  QVector<MusicTrack> out; QSet<QString> seen; out.reserve(list.size());
  for (const QVariant& v : list) {
    MusicTrack t = LibraryStore::trackFromMap(v.toMap());
    if (!t.id.isEmpty() && !seen.contains(t.id)) { seen.insert(t.id); out.append(std::move(t)); }
  }
  return out;
}
QVariantMap playlistSyncPayload(const LocalPlaylist& pl) {
  return {{QStringLiteral("id"), pl.id}, {QStringLiteral("name"), pl.name}, {QStringLiteral("description"), pl.description},
          {QStringLiteral("sourceKey"), pl.sourceKey}, {QStringLiteral("createdAtMs"), pl.createdAtMs},
          {QStringLiteral("updatedAtMs"), pl.updatedAtMs}, {QStringLiteral("tracks"), canonicalTracksToVariantList(pl.tracks)}};
}
QString trackCoverUrl(const MusicTrack& t) { return t.picUrl.isEmpty() ? QString{} : CoverImageProvider::makeImageUrl(t.source, t.picUrl); }
QString firstCoverUrl(const QVector<MusicTrack>& tracks) {
  const auto it = std::find_if(tracks.cbegin(), tracks.cend(), [](const MusicTrack& t) { return !t.picUrl.isEmpty(); });
  return it == tracks.cend() ? QString{} : trackCoverUrl(*it);
}
bool patchCoverInList(QVector<MusicTrack>& list, const QString& trackId, const QString& picUrl) {
  bool changed = false;
  for (MusicTrack& t : list) if (t.id == trackId && t.picUrl != picUrl) { t.picUrl = picUrl; changed = true; }
  return changed;
}
struct GroupEntry { QString name; QString artist; int trackCount = 0; QString coverImageUrl; };
QVariantList aggregateGroups(const QVector<MusicTrack>& tracks, bool byAlbum) {
  QVector<GroupEntry> groups; QHash<QString, int> keyToIdx;
  for (const MusicTrack& t : tracks) {
    const QString name = (byAlbum ? t.albumName : t.singer).trimmed();
    if (name.isEmpty()) continue;
    const QString key = name.toLower();
    auto it = keyToIdx.constFind(key);
    if (it == keyToIdx.constEnd()) {
      keyToIdx.insert(key, static_cast<int>(groups.size()));
      groups.append(GroupEntry{name, t.singer.trimmed(), 1, trackCoverUrl(t)}); continue;
    }
    GroupEntry& g = groups[*it]; ++g.trackCount;
    if (byAlbum && g.artist.isEmpty() && !t.singer.trimmed().isEmpty()) g.artist = t.singer.trimmed();
    if (g.coverImageUrl.isEmpty() && !t.picUrl.isEmpty()) g.coverImageUrl = trackCoverUrl(t);
  }
  std::sort(groups.begin(), groups.end(), [](const GroupEntry& a, const GroupEntry& b) {
    return a.trackCount != b.trackCount ? a.trackCount > b.trackCount : a.name.compare(b.name, Qt::CaseInsensitive) < 0;
  });
  QVariantList out; out.reserve(groups.size());
  for (const GroupEntry& g : groups) {
    QVariantMap item{{QStringLiteral("name"), g.name}, {QStringLiteral("trackCount"), g.trackCount}, {QStringLiteral("coverImageUrl"), g.coverImageUrl}};
    if (byAlbum) item.insert(QStringLiteral("artist"), g.artist);
    out.append(item);
  }
  return out;
}
QVariantList filterTracksByField(const QVector<MusicTrack>& tracks, const QString& target, bool byAlbum) {
  const QString trimmed = target.trimmed();
  if (trimmed.isEmpty()) return {};
  QVariantList out;
  for (const MusicTrack& t : tracks) if ((byAlbum ? t.albumName : t.singer).trimmed().compare(trimmed, Qt::CaseInsensitive) == 0) out.append(t.toVariantMap());
  return out;
}
} // namespace

LibraryStore::LibraryStore(QObject* parent) : QObject(parent) { load(); }
MusicTrack LibraryStore::trackFromMap(const QVariantMap& map) {
  const bool isSerializedTrack = map.contains(QStringLiteral("id")) && map.contains(QStringLiteral("source")) &&
      !map.contains(QStringLiteral("meta")) &&
      (map.contains(QStringLiteral("rawJson")) || map.contains(QStringLiteral("qualityMap")) || map.contains(QStringLiteral("songId")));
  if (!isSerializedTrack) return MusicTrack::fromSdkJson(map, map.value(QStringLiteral("source")).toString());
  MusicTrack t;
  t.id = mapStr(map, QLatin1String("id")); t.source = mapStr(map, QLatin1String("source")).toLower(); t.songId = mapStr(map, QLatin1String("songId"));
  if (t.id.isEmpty() && !t.source.isEmpty() && !t.songId.isEmpty()) t.id = t.source + QLatin1Char('_') + t.songId;
  if (t.id.isEmpty()) return MusicTrack::fromSdkJson(map, t.source);
  t.name = mapStr(map, QLatin1String("name")); t.singer = mapStr(map, QLatin1String("singer"));
  t.albumName = mapStr(map, QLatin1String("albumName")); t.albumId = mapStr(map, QLatin1String("albumId"));
  t.interval = mapStr(map, QLatin1String("interval")); t.durationMs = map.value(QStringLiteral("durationMs")).toInt();
  t.picUrl = mapStr(map, QLatin1String("picUrl")); t.hash = mapStr(map, QLatin1String("hash"));
  t.strMediaMid = mapStr(map, QLatin1String("strMediaMid")); t.albumMid = mapStr(map, QLatin1String("albumMid"));
  t.copyrightId = mapStr(map, QLatin1String("copyrightId")); t.lrcUrl = mapStr(map, QLatin1String("lrcUrl"));
  t.mrcUrl = mapStr(map, QLatin1String("mrcUrl")); t.trcUrl = mapStr(map, QLatin1String("trcUrl"));
  t.qualitys = map.value(QStringLiteral("qualitys")).toList();
  t.qualityMap = map.value(QStringLiteral("qualityMap")).toMap();
  t.rawJson = map.value(QStringLiteral("rawJson")).toMap();
  return t;
}
QString LibraryStore::libraryFilePath() const {
  return QDir(QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)).filePath(QStringLiteral("library.json"));
}
void LibraryStore::load() {
  QFile file(libraryFilePath());
  if (!file.exists() || !file.open(QIODevice::ReadOnly)) return;
  const QJsonDocument doc = QJsonDocument::fromJson(file.readAll()); file.close();
  if (!doc.isObject()) return;
  const QJsonObject root = doc.object();
  m_favorites = tracksFromJsonArray(root.value(QStringLiteral("favorites")).toArray());
  m_favoriteIds.clear(); for (const MusicTrack& t : m_favorites) m_favoriteIds.insert(t.id);
  m_recentlyPlayed = tracksFromJsonArray(root.value(QStringLiteral("recentlyPlayed")).toArray());
  if (m_recentlyPlayed.size() > kMaxRecentlyPlayed) m_recentlyPlayed.resize(kMaxRecentlyPlayed);
  m_playlists.clear();
  for (const QJsonValue& val : root.value(QStringLiteral("playlists")).toArray()) {
    if (!val.isObject()) continue;
    const QJsonObject obj = val.toObject();
    LocalPlaylist pl{obj.value(QStringLiteral("id")).toString().trimmed(), obj.value(QStringLiteral("name")).toString().trimmed(),
                     obj.value(QStringLiteral("description")).toString(), obj.value(QStringLiteral("createdAtMs")).toInteger(),
                     obj.value(QStringLiteral("updatedAtMs")).toInteger(), tracksFromJsonArray(obj.value(QStringLiteral("tracks")).toArray()),
                     obj.value(QStringLiteral("sourceKey")).toString().trimmed()};
    if (!pl.id.isEmpty() && !pl.name.isEmpty()) m_playlists.append(std::move(pl));
  }
  m_trackAddedAt.clear();
  const QJsonObject addedObj = root.value(QStringLiteral("trackAddedAt")).toObject();
  for (auto it = addedObj.constBegin(); it != addedObj.constEnd(); ++it) m_trackAddedAt.insert(it.key(), it.value().toInteger());
}
void LibraryStore::save() const {
  const QString path = libraryFilePath(); QDir().mkpath(QFileInfo(path).absolutePath());
  QJsonArray plArray;
  for (const LocalPlaylist& pl : m_playlists) {
    plArray.append(QJsonObject{{QStringLiteral("id"), pl.id}, {QStringLiteral("name"), pl.name}, {QStringLiteral("description"), pl.description},
                               {QStringLiteral("sourceKey"), pl.sourceKey}, {QStringLiteral("createdAtMs"), pl.createdAtMs},
                               {QStringLiteral("updatedAtMs"), pl.updatedAtMs}, {QStringLiteral("tracks"), tracksToJsonArray(pl.tracks)}});
  }
  QJsonObject addedObj;
  for (auto it = m_trackAddedAt.constBegin(); it != m_trackAddedAt.constEnd(); ++it) addedObj.insert(it.key(), it.value());
  const QJsonObject root{{QStringLiteral("version"), 1}, {QStringLiteral("favorites"), tracksToJsonArray(m_favorites)},
                         {QStringLiteral("recentlyPlayed"), tracksToJsonArray(m_recentlyPlayed)}, {QStringLiteral("playlists"), plArray},
                         {QStringLiteral("trackAddedAt"), addedObj}};
  QSaveFile out(path);
  if (out.open(QIODevice::WriteOnly)) { out.write(QJsonDocument(root).toJson(QJsonDocument::Indented)); out.commit(); }
}
QVariantList LibraryStore::favoriteTracks() const { return tracksToVariantList(m_favorites); }
QVariantList LibraryStore::recentlyPlayed() const { return tracksToVariantList(m_recentlyPlayed); }
QVariantList LibraryStore::artists() const { return aggregateGroups(collectLibraryTracks(), false); }
QVariantList LibraryStore::albums() const { return aggregateGroups(collectLibraryTracks(), true); }
QVariantList LibraryStore::allSongs() const { return tracksToVariantList(collectLibraryTracks()); }
bool LibraryStore::isFavorite(const QString& trackId) const { return !trackId.isEmpty() && m_favoriteIds.contains(trackId); }
void LibraryStore::recordPlayed(const QVariantMap& trackMap) { recordPlayedTrack(trackFromMap(trackMap)); }
QVariantList LibraryStore::getTracksByArtist(const QString& artistName) const { return filterTracksByField(collectLibraryTracks(), artistName, false); }
QVariantList LibraryStore::getTracksByAlbum(const QString& albumName) const { return filterTracksByField(collectLibraryTracks(), albumName, true); }
QVariantList LibraryStore::playlists() const {
  QVariantList out; out.reserve(m_playlists.size());
  for (const LocalPlaylist& pl : m_playlists) {
    out.append(QVariantMap{{QStringLiteral("id"), pl.id}, {QStringLiteral("name"), pl.name}, {QStringLiteral("description"), pl.description},
                           {QStringLiteral("sourceKey"), pl.sourceKey}, {QStringLiteral("trackCount"), static_cast<int>(pl.tracks.size())},
                           {QStringLiteral("coverImageUrl"), firstCoverUrl(pl.tracks)}, {QStringLiteral("createdAtMs"), pl.createdAtMs},
                           {QStringLiteral("updatedAtMs"), pl.updatedAtMs}});
  }
  return out;
}
QVector<MusicTrack> LibraryStore::collectLibraryTracks() const {
  QVector<MusicTrack> result; QHash<QString, int> seenIndex;
  auto collect = [&](const QVector<MusicTrack>& source) {
    for (const MusicTrack& t : source) {
      if (t.id.isEmpty()) continue;
      auto it = seenIndex.constFind(t.id);
      if (it == seenIndex.constEnd()) { seenIndex.insert(t.id, static_cast<int>(result.size())); result.append(t); }
      else if (result[*it].picUrl.isEmpty() && !t.picUrl.isEmpty()) result[*it].picUrl = t.picUrl;
    }
  };
  collect(m_favorites); for (const LocalPlaylist& pl : m_playlists) collect(pl.tracks);
  return result;
}
QVariantList LibraryStore::recentlyAdded() const {
  QVector<MusicTrack> tracks = collectLibraryTracks();
  std::stable_sort(tracks.begin(), tracks.end(), [this](const MusicTrack& a, const MusicTrack& b) {
    return m_trackAddedAt.value(a.id, 0) > m_trackAddedAt.value(b.id, 0);
  });
  if (tracks.size() > kMaxRecentlyAdded) tracks.resize(kMaxRecentlyAdded);
  return tracksToVariantList(tracks);
}
QVariantMap LibraryStore::canonicalTrackMap(const MusicTrack& t) {
  return {{QStringLiteral("id"), t.id}, {QStringLiteral("source"), t.source}, {QStringLiteral("songId"), t.songId},
          {QStringLiteral("name"), t.name}, {QStringLiteral("singer"), t.singer}, {QStringLiteral("albumName"), t.albumName},
          {QStringLiteral("albumId"), t.albumId}, {QStringLiteral("interval"), t.interval}, {QStringLiteral("durationMs"), t.durationMs},
          {QStringLiteral("picUrl"), t.picUrl}, {QStringLiteral("hash"), t.hash}, {QStringLiteral("strMediaMid"), t.strMediaMid},
          {QStringLiteral("albumMid"), t.albumMid}, {QStringLiteral("copyrightId"), t.copyrightId}, {QStringLiteral("lrcUrl"), t.lrcUrl},
          {QStringLiteral("mrcUrl"), t.mrcUrl}, {QStringLiteral("trcUrl"), t.trcUrl},
          {QStringLiteral("qualitys"), t.qualitys}, {QStringLiteral("qualityMap"), t.qualityMap}};
}
bool LibraryStore::toggleFavorite(const QVariantMap& trackMap) {
  MusicTrack track = trackFromMap(trackMap);
  if (track.id.isEmpty()) return false;
  if (m_favoriteIds.contains(track.id)) {
    m_favoriteIds.remove(track.id);
    m_favorites.erase(std::remove_if(m_favorites.begin(), m_favorites.end(), [&](const MusicTrack& t) { return t.id == track.id; }), m_favorites.end());
    pruneTimestampIfUnused(track.id); save(); emit libraryChanged();
    if (!m_suppressSync) emit syncMutation(QStringLiteral("favorite"), track.id, {}, true);
    return false;
  }
  const QString addedId = track.id;
  m_favoriteIds.insert(addedId);
  m_trackAddedAt.insert(addedId, QDateTime::currentMSecsSinceEpoch());
  m_favorites.prepend(std::move(track));
  save(); emit libraryChanged();
  if (!m_suppressSync) emit syncMutation(QStringLiteral("favorite"), addedId, canonicalTrackMap(m_favorites.first()), false);
  return true;
}
void LibraryStore::recordPlayedTrack(const MusicTrack& track) {
  if (track.id.isEmpty()) return;
  MusicTrack entry = track;
  for (int i = 0; i < m_recentlyPlayed.size(); ++i) {
    if (m_recentlyPlayed[i].id == entry.id) {
      if (entry.picUrl.isEmpty()) entry.picUrl = m_recentlyPlayed[i].picUrl;
      m_recentlyPlayed.removeAt(i); break;
    }
  }
  m_recentlyPlayed.prepend(std::move(entry));
  if (m_recentlyPlayed.size() > kMaxRecentlyPlayed) m_recentlyPlayed.resize(kMaxRecentlyPlayed);
  save(); emit recentlyPlayedChanged();
  if (!m_suppressSync) {
    emit syncMutation(QStringLiteral("recent"), QStringLiteral("recent_list"),
                      {{QStringLiteral("tracks"), canonicalTracksToVariantList(m_recentlyPlayed)}}, false);
  }
}
bool LibraryStore::isOnlinePlaylistSaved(const QString& sourceKey) const {
  const QString key = sourceKey.trimmed();
  return !key.startsWith(QStringLiteral("leaderboard:")) && findOnlinePlaylistIndex(key) >= 0;
}
bool LibraryStore::toggleSaveOnlinePlaylist(const QString& sourceKey, const QString& name,
                                            const QString& description, const QVariantList& tracks) {
  const QString key = sourceKey.trimmed();
  if (key.isEmpty() || key.startsWith(QStringLiteral("leaderboard:"))) return false;
  const int idx = findOnlinePlaylistIndex(key);
  if (idx >= 0) { deletePlaylist(m_playlists.at(idx).id); return false; }
  const QString title = name.trimmed();
  const qint64 now = QDateTime::currentMSecsSinceEpoch();
  LocalPlaylist pl{newPlaylistId(), title.isEmpty() ? QStringLiteral("收藏歌单") : title, description.trimmed(), now, now, tracksFromVariantList(tracks), key};
  for (const MusicTrack& t : pl.tracks) m_trackAddedAt.insert(t.id, now);
  m_playlists.append(std::move(pl));
  save(); emit playlistsChanged(); emit libraryChanged();
  emitPlaylistMutation(m_playlists.last(), false);
  return true;
}
QString LibraryStore::createPlaylist(const QString& name, const QString& description) {
  if (name.trimmed().isEmpty()) return {};
  return importPlaylistWithTracks(name, description, {});
}
QString LibraryStore::importPlaylistWithTracks(const QString& name, const QString& description, const QVariantList& tracks) {
  const QString title = name.trimmed().isEmpty() ? QStringLiteral("分享歌单") : name.trimmed();
  const qint64 now = QDateTime::currentMSecsSinceEpoch();
  LocalPlaylist pl{newPlaylistId(), title, description.trimmed(), now, now, tracksFromVariantList(tracks), {}};
  for (const MusicTrack& t : pl.tracks) m_trackAddedAt.insert(t.id, now);
  const QString createdId = pl.id;
  m_playlists.append(std::move(pl));
  save(); emit playlistsChanged(); emit libraryChanged();
  emitPlaylistMutation(m_playlists.last(), false);
  return createdId;
}
bool LibraryStore::renamePlaylist(const QString& playlistId, const QString& newName) {
  const QString trimmed = newName.trimmed();
  const int idx = findPlaylistIndex(playlistId);
  if (trimmed.isEmpty() || idx < 0) return false;
  if (m_playlists[idx].name == trimmed) return true;
  m_playlists[idx].name = trimmed;
  m_playlists[idx].updatedAtMs = QDateTime::currentMSecsSinceEpoch();
  save(); emit playlistsChanged();
  emitPlaylistMutation(m_playlists.at(idx), false);
  return true;
}
bool LibraryStore::deletePlaylist(const QString& playlistId) {
  const int idx = findPlaylistIndex(playlistId);
  if (idx < 0) return false;
  const auto removed = m_playlists.takeAt(idx);
  for (const MusicTrack& t : removed.tracks) pruneTimestampIfUnused(t.id);
  save(); emit playlistsChanged();
  if (!removed.tracks.isEmpty() || !removed.sourceKey.isEmpty()) emit libraryChanged();
  emitPlaylistMutation(removed, true);
  return true;
}
bool LibraryStore::addTrackToPlaylist(const QString& playlistId, const QVariantMap& trackMap) {
  const int idx = findPlaylistIndex(playlistId);
  if (idx < 0) return false;
  MusicTrack track = trackFromMap(trackMap);
  if (track.id.isEmpty()) return false;
  LocalPlaylist& pl = m_playlists[idx];
  for (const MusicTrack& existing : pl.tracks) if (existing.id == track.id) return false;
  const qint64 now = QDateTime::currentMSecsSinceEpoch();
  m_trackAddedAt.insert(track.id, now);
  pl.tracks.append(std::move(track));
  pl.updatedAtMs = now;
  save(); emit playlistsChanged(); emit libraryChanged();
  emitPlaylistMutation(pl, false);
  return true;
}
bool LibraryStore::removeTrackFromPlaylist(const QString& playlistId, const QString& trackId) {
  const int idx = findPlaylistIndex(playlistId);
  if (idx < 0 || trackId.isEmpty()) return false;
  LocalPlaylist& pl = m_playlists[idx];
  const auto beforeSize = pl.tracks.size();
  pl.tracks.erase(std::remove_if(pl.tracks.begin(), pl.tracks.end(), [&](const MusicTrack& t) { return t.id == trackId; }), pl.tracks.end());
  if (pl.tracks.size() == beforeSize) return false;
  pl.updatedAtMs = QDateTime::currentMSecsSinceEpoch();
  pruneTimestampIfUnused(trackId);
  save(); emit playlistsChanged(); emit libraryChanged();
  emitPlaylistMutation(pl, false);
  return true;
}
void LibraryStore::emitPlaylistMutation(const LocalPlaylist& pl, bool deleted) {
  if (m_suppressSync) return;
  if (pl.sourceKey.isEmpty()) {
    emit syncMutation(QStringLiteral("playlist"), pl.id, deleted ? QVariantMap{} : playlistSyncPayload(pl), deleted);
  } else if (!pl.sourceKey.startsWith(QStringLiteral("leaderboard:"))) {
    emit syncMutation(QStringLiteral("online_playlist"), pl.sourceKey, deleted ? QVariantMap{} : playlistSyncPayload(pl), deleted);
  }
}
int LibraryStore::localSyncableItemCount() const {
  int count = static_cast<int>(m_favorites.size()) + (m_recentlyPlayed.isEmpty() ? 0 : 1);
  for (const LocalPlaylist& pl : m_playlists) {
    if (pl.sourceKey.isEmpty() || !pl.sourceKey.startsWith(QStringLiteral("leaderboard:"))) ++count;
  }
  return count;
}
QVariantList LibraryStore::exportSyncItems() const {
  QVariantList items;
  const qint64 now = QDateTime::currentMSecsSinceEpoch();
  for (const MusicTrack& t : m_favorites) {
    items.append(QVariantMap{{QStringLiteral("entity_type"), QStringLiteral("favorite")}, {QStringLiteral("entity_id"), t.id},
                             {QStringLiteral("payload"), canonicalTrackMap(t)}, {QStringLiteral("deleted"), false},
                             {QStringLiteral("updated_at"), m_trackAddedAt.value(t.id, now)}});
  }
  for (const LocalPlaylist& pl : m_playlists) {
    if (!pl.sourceKey.isEmpty() && pl.sourceKey.startsWith(QStringLiteral("leaderboard:"))) continue;
    const bool isOnline = !pl.sourceKey.isEmpty();
    items.append(QVariantMap{{QStringLiteral("entity_type"), isOnline ? QStringLiteral("online_playlist") : QStringLiteral("playlist")},
                             {QStringLiteral("entity_id"), isOnline ? pl.sourceKey : pl.id}, {QStringLiteral("payload"), playlistSyncPayload(pl)},
                             {QStringLiteral("deleted"), false}, {QStringLiteral("updated_at"), pl.updatedAtMs > 0 ? pl.updatedAtMs : now}});
  }
  if (!m_recentlyPlayed.isEmpty()) {
    items.append(QVariantMap{{QStringLiteral("entity_type"), QStringLiteral("recent")}, {QStringLiteral("entity_id"), QStringLiteral("recent_list")},
                             {QStringLiteral("payload"), QVariantMap{{QStringLiteral("tracks"), canonicalTracksToVariantList(m_recentlyPlayed)}}},
                             {QStringLiteral("deleted"), false}, {QStringLiteral("updated_at"), now}});
  }
  return items;
}
void LibraryStore::applySyncItems(const QVariantList& items, bool replaceAll) {
  struct SuppressGuard { bool& f; ~SuppressGuard() { f = false; } };
  m_suppressSync = true; SuppressGuard guard{m_suppressSync};
  bool favChanged = replaceAll, plChanged = replaceAll, recentChanged = replaceAll;
  if (replaceAll) {
    m_favorites.clear(); m_favoriteIds.clear(); m_recentlyPlayed.clear();
    m_playlists.removeIf([](const LocalPlaylist& pl) { return !pl.sourceKey.startsWith(QStringLiteral("leaderboard:")); });
    m_trackAddedAt.removeIf([this](auto it) { return !isTrackInAnyCollection(it.key()); });
  }
  const qint64 now = QDateTime::currentMSecsSinceEpoch();
  for (const QVariant& v : items) {
    const QVariantMap item = v.toMap();
    const QString type = item.value(QStringLiteral("entity_type")).toString();
    const QString entityId = item.value(QStringLiteral("entity_id")).toString().trimmed();
    if (type.isEmpty() || entityId.isEmpty()) continue;
    const QVariantMap payload = item.value(QStringLiteral("payload")).toMap();
    const bool deleted = item.value(QStringLiteral("deleted")).toBool() ||
                         (!item.value(QStringLiteral("deleted_at")).isNull() && item.value(QStringLiteral("deleted_at")).toLongLong() > 0);
    const qint64 updatedAt = item.value(QStringLiteral("updated_at")).toLongLong() > 0 ? item.value(QStringLiteral("updated_at")).toLongLong() : now;
    if (type == QStringLiteral("favorite")) {
      if (deleted) {
        if (m_favoriteIds.remove(entityId)) {
          m_favorites.erase(std::remove_if(m_favorites.begin(), m_favorites.end(), [&](const MusicTrack& t) { return t.id == entityId; }), m_favorites.end());
          pruneTimestampIfUnused(entityId); favChanged = true;
        }
      } else {
        const QVariantMap trackMap = payload.value(QStringLiteral("track")).typeId() == QMetaType::QVariantMap ? payload.value(QStringLiteral("track")).toMap() : payload;
        MusicTrack t = trackFromMap(trackMap);
        if (t.id.isEmpty()) t.id = entityId;
        m_trackAddedAt.insert(t.id, updatedAt);
        if (m_favoriteIds.contains(t.id)) {
          for (MusicTrack& existing : m_favorites) if (existing.id == t.id) { existing = std::move(t); break; }
        } else {
          m_favoriteIds.insert(t.id);
          if (replaceAll) m_favorites.append(std::move(t)); else m_favorites.prepend(std::move(t));
        }
        favChanged = true;
      }
    } else if (type == QStringLiteral("playlist") || type == QStringLiteral("online_playlist")) {
      const bool isOnline = (type == QStringLiteral("online_playlist"));
      if (isOnline && entityId.startsWith(QStringLiteral("leaderboard:"))) continue;
      const int idx = isOnline ? findOnlinePlaylistIndex(entityId) : findPlaylistIndex(entityId);
      if (deleted) {
        if (idx >= 0) {
          const auto rem = m_playlists.takeAt(idx);
          for (const MusicTrack& t : rem.tracks) pruneTimestampIfUnused(t.id);
          plChanged = true;
        }
      } else {
        LocalPlaylist pl;
        pl.id = isOnline ? (payload.value(QStringLiteral("id")).toString().trimmed().isEmpty() ? newPlaylistId() : payload.value(QStringLiteral("id")).toString().trimmed()) : entityId;
        pl.sourceKey = isOnline ? entityId : QString();
        pl.name = payload.value(QStringLiteral("name")).toString().trimmed();
        if (pl.name.isEmpty()) pl.name = isOnline ? QStringLiteral("收藏歌单") : QStringLiteral("同步歌单");
        pl.description = payload.value(QStringLiteral("description")).toString();
        pl.createdAtMs = payload.value(QStringLiteral("createdAtMs")).toLongLong() > 0 ? payload.value(QStringLiteral("createdAtMs")).toLongLong() : updatedAt;
        pl.updatedAtMs = payload.value(QStringLiteral("updatedAtMs")).toLongLong() > 0 ? payload.value(QStringLiteral("updatedAtMs")).toLongLong() : updatedAt;
        pl.tracks = tracksFromVariantList(payload.value(QStringLiteral("tracks")).toList());
        for (const MusicTrack& t : pl.tracks) m_trackAddedAt.insert(t.id, pl.updatedAtMs);
        if (idx >= 0) { pl.id = m_playlists[idx].id; m_playlists[idx] = std::move(pl); }
        else m_playlists.append(std::move(pl));
        plChanged = true;
      }
    } else if (type == QStringLiteral("recent")) {
      m_recentlyPlayed = deleted ? QVector<MusicTrack>{} : tracksFromVariantList(payload.value(QStringLiteral("tracks")).toList());
      if (m_recentlyPlayed.size() > kMaxRecentlyPlayed) m_recentlyPlayed.resize(kMaxRecentlyPlayed);
      recentChanged = true;
    }
  }
  if (!favChanged && !plChanged && !recentChanged) return;
  save();
  if (favChanged || plChanged) emit libraryChanged();
  if (plChanged) emit playlistsChanged();
  if (recentChanged) emit recentlyPlayedChanged();
}
QVariantMap LibraryStore::getPlaylistDetail(const QString& playlistId) const {
  const int idx = findPlaylistIndex(playlistId);
  if (idx < 0) return {};
  const LocalPlaylist& pl = m_playlists.at(idx);
  return {{QStringLiteral("id"), pl.id}, {QStringLiteral("name"), pl.name},
          {QStringLiteral("description"), pl.description}, {QStringLiteral("sourceKey"), pl.sourceKey},
          {QStringLiteral("coverImageUrl"), firstCoverUrl(pl.tracks)},
          {QStringLiteral("trackCount"), static_cast<int>(pl.tracks.size())},
          {QStringLiteral("tracks"), tracksToVariantList(pl.tracks)}};
}
void LibraryStore::updateTrackCover(const QString& trackId, const QString& picUrl) {
  if (trackId.isEmpty() || picUrl.isEmpty()) return;
  const bool favChanged = patchCoverInList(m_favorites, trackId, picUrl);
  const bool recentChanged = patchCoverInList(m_recentlyPlayed, trackId, picUrl);
  bool playlistChanged = false;
  for (LocalPlaylist& pl : m_playlists) {
    if (patchCoverInList(pl.tracks, trackId, picUrl)) playlistChanged = true;
  }
  if (!favChanged && !recentChanged && !playlistChanged) return;
  save();
  if (favChanged || playlistChanged) emit libraryChanged();
  if (playlistChanged) emit playlistsChanged();
  if (recentChanged) emit recentlyPlayedChanged();
}
int LibraryStore::findPlaylistIndex(const QString& playlistId) const {
  for (int i = 0; i < m_playlists.size(); ++i) if (m_playlists.at(i).id == playlistId) return i;
  return -1;
}
int LibraryStore::findOnlinePlaylistIndex(const QString& sourceKey) const {
  if (sourceKey.isEmpty()) return -1;
  const auto it = std::ranges::find(m_playlists, sourceKey, &LocalPlaylist::sourceKey);
  return it == m_playlists.end() ? -1 : static_cast<int>(it - m_playlists.begin());
}
bool LibraryStore::isTrackInAnyCollection(const QString& trackId) const {
  if (m_favoriteIds.contains(trackId)) return true;
  for (const LocalPlaylist& pl : m_playlists) {
    for (const MusicTrack& t : pl.tracks) if (t.id == trackId) return true;
  }
  return false;
}
void LibraryStore::pruneTimestampIfUnused(const QString& trackId) {
  if (!isTrackInAnyCollection(trackId)) m_trackAddedAt.remove(trackId);
}
} // namespace irisonic
