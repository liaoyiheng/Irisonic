#pragma once

#include "MusicModels.h"

#include <QHash>
#include <QObject>
#include <QSet>
#include <QString>
#include <QVariantList>
#include <QVariantMap>
#include <QVector>

namespace irisonic {

struct LocalPlaylist {
  QString id;
  QString name;
  QString description;
  qint64 createdAtMs = 0;
  qint64 updatedAtMs = 0;
  QVector<MusicTrack> tracks;
  QString sourceKey;
};

class LibraryStore : public QObject {
  Q_OBJECT
  Q_PROPERTY(QVariantList favoriteTracks READ favoriteTracks NOTIFY libraryChanged)
  Q_PROPERTY(int favoriteCount READ favoriteCount NOTIFY libraryChanged)
  Q_PROPERTY(QVariantList recentlyPlayed READ recentlyPlayed NOTIFY recentlyPlayedChanged)
  Q_PROPERTY(QVariantList playlists READ playlists NOTIFY playlistsChanged)
  Q_PROPERTY(QVariantList recentlyAdded READ recentlyAdded NOTIFY libraryChanged)
  Q_PROPERTY(QVariantList artists READ artists NOTIFY libraryChanged)
  Q_PROPERTY(QVariantList albums READ albums NOTIFY libraryChanged)
  Q_PROPERTY(QVariantList allSongs READ allSongs NOTIFY libraryChanged)

public:
  explicit LibraryStore(QObject* parent = nullptr);
  ~LibraryStore() override = default;

  QVariantList favoriteTracks() const;
  int favoriteCount() const { return static_cast<int>(m_favorites.size()); }
  QVariantList recentlyPlayed() const;
  QVariantList playlists() const;
  QVariantList recentlyAdded() const;
  QVariantList artists() const;
  QVariantList albums() const;
  QVariantList allSongs() const;

  Q_INVOKABLE bool isFavorite(const QString& trackId) const;
  Q_INVOKABLE bool toggleFavorite(const QVariantMap& trackMap);
  Q_INVOKABLE void recordPlayed(const QVariantMap& trackMap);
  Q_INVOKABLE bool isOnlinePlaylistSaved(const QString& sourceKey) const;
  Q_INVOKABLE bool toggleSaveOnlinePlaylist(const QString& sourceKey, const QString& name,
                                            const QString& description, const QVariantList& tracks);
  Q_INVOKABLE QString createPlaylist(const QString& name, const QString& description = QString());
  Q_INVOKABLE bool renamePlaylist(const QString& playlistId, const QString& newName);
  Q_INVOKABLE bool deletePlaylist(const QString& playlistId);
  Q_INVOKABLE bool addTrackToPlaylist(const QString& playlistId, const QVariantMap& trackMap);
  Q_INVOKABLE bool removeTrackFromPlaylist(const QString& playlistId, const QString& trackId);
  Q_INVOKABLE QVariantMap getPlaylistDetail(const QString& playlistId) const;
  Q_INVOKABLE QVariantList getTracksByArtist(const QString& artistName) const;
  Q_INVOKABLE QVariantList getTracksByAlbum(const QString& albumName) const;

  // C++ convenience overloads
  void recordPlayedTrack(const MusicTrack& track);
  void updateTrackCover(const QString& trackId, const QString& picUrl);
  QString importPlaylistWithTracks(const QString& name, const QString& description, const QVariantList& tracks);
  QVariantList exportSyncItems() const;
  void applySyncItems(const QVariantList& items, bool replaceAll = false);
  int localSyncableItemCount() const;
  static MusicTrack trackFromMap(const QVariantMap& map);
  static QVariantMap canonicalTrackMap(const MusicTrack& track);

signals:
  void libraryChanged();
  void recentlyPlayedChanged();
  void playlistsChanged();
  void syncMutation(const QString& entityType, const QString& entityId, const QVariantMap& payload, bool deleted);

private:
  QString libraryFilePath() const;
  void load();
  void save() const;
  int findPlaylistIndex(const QString& playlistId) const;
  int findOnlinePlaylistIndex(const QString& sourceKey) const;
  bool isTrackInAnyCollection(const QString& trackId) const;
  void pruneTimestampIfUnused(const QString& trackId);
  QVector<MusicTrack> collectLibraryTracks() const;
  void emitPlaylistMutation(const LocalPlaylist& pl, bool deleted);

  QVector<MusicTrack> m_favorites;
  QSet<QString> m_favoriteIds;
  QVector<MusicTrack> m_recentlyPlayed;
  QVector<LocalPlaylist> m_playlists;
  QHash<QString, qint64> m_trackAddedAt;
  bool m_suppressSync = false;
};

} // namespace irisonic
