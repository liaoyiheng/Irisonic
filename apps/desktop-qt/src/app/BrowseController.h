#pragma once

#include "../core/CatalogService.h"
#include "../core/LibraryStore.h"
#include "../core/MusicModels.h"
#include "AppController.h"

#include <QObject>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>
#include <QVector>

class QTimer;

namespace irisonic {

class BrowseController : public QObject {
  Q_OBJECT

  // Home (主页)
  Q_PROPERTY(bool homeLoading READ homeLoading NOTIFY homeLoadingChanged)
  Q_PROPERTY(QVariantList homeTopPicks READ homeTopPicks NOTIFY homeDataChanged)
  Q_PROPERTY(QVariantList homePlaylists READ homePlaylists NOTIFY homeDataChanged)
  Q_PROPERTY(QVariantList homeLeaderboards READ homeLeaderboards NOTIFY homeDataChanged)

  // New / Discover (新发现)
  Q_PROPERTY(QString browseSource READ browseSource WRITE setBrowseSource NOTIFY browseSourceChanged)
  Q_PROPERTY(bool browseLoading READ browseLoading NOTIFY browseLoadingChanged)
  Q_PROPERTY(QVariantList browseSorts READ browseSorts NOTIFY browseMetaChanged)
  Q_PROPERTY(QVariantList browseHotTags READ browseHotTags NOTIFY browseMetaChanged)
  Q_PROPERTY(QString selectedSortId READ selectedSortId NOTIFY browseFilterChanged)
  Q_PROPERTY(QString selectedTagId READ selectedTagId NOTIFY browseFilterChanged)
  Q_PROPERTY(QVariantList browseSongLists READ browseSongLists NOTIFY browseSongListsChanged)
  Q_PROPERTY(QVariantList browseLeaderboards READ browseLeaderboards NOTIFY browseLeaderboardsChanged)

  // Unified Detail View + Back Stack
  Q_PROPERTY(bool detailOpen READ detailOpen NOTIFY detailChanged)
  Q_PROPERTY(int detailDepth READ detailDepth NOTIFY detailChanged)
  Q_PROPERTY(bool detailLoading READ detailLoading NOTIFY detailLoadingChanged)
  Q_PROPERTY(QVariantMap detailHeader READ detailHeader NOTIFY detailChanged)
  Q_PROPERTY(QVariantList detailTracks READ detailTracks NOTIFY detailTracksChanged)
  Q_PROPERTY(QString detailFilter READ detailFilter WRITE setDetailFilter NOTIFY detailFilterChanged)
  Q_PROPERTY(QVariantList filteredDetailTracks READ filteredDetailTracks NOTIFY filteredDetailTracksChanged)

  // Upgraded Streaming Search
  Q_PROPERTY(QString searchQuery READ searchQuery WRITE setSearchQuery NOTIFY searchQueryChanged)
  Q_PROPERTY(QString searchSource READ searchSource WRITE setSearchSource NOTIFY searchSourceChanged)
  Q_PROPERTY(bool searchInLibrary READ searchInLibrary WRITE setSearchInLibrary NOTIFY searchInLibraryChanged)
  Q_PROPERTY(QString searchTab READ searchTab WRITE setSearchTab NOTIFY searchTabChanged)
  Q_PROPERTY(bool searchLoading READ searchLoading NOTIFY searchLoadingChanged)
  Q_PROPERTY(bool searchStreaming READ searchStreaming NOTIFY searchStreamingChanged)
  Q_PROPERTY(QVariantList searchTracks READ searchTracks NOTIFY searchTracksChanged)
  Q_PROPERTY(QVariantList searchPlaylists READ searchPlaylists NOTIFY searchPlaylistsChanged)
  Q_PROPERTY(QVariantList searchGroups READ searchGroups NOTIFY searchGroupsChanged)
  Q_PROPERTY(QVariantList detailAlbums READ detailAlbums NOTIFY detailTracksChanged)
  Q_PROPERTY(QStringList searchTips READ searchTips NOTIFY searchTipsChanged)
  Q_PROPERTY(QStringList searchHistory READ searchHistory NOTIFY searchHistoryChanged)
  Q_PROPERTY(QStringList hotKeywords READ hotKeywords NOTIFY hotKeywordsChanged)

public:
  BrowseController(AppController* appController,
                   LibraryStore* libraryStore,
                   QObject* parent = nullptr);
  ~BrowseController() override = default;

  bool homeLoading() const { return m_homeLoading; }
  QVariantList homeTopPicks() const { return m_homeTopPicks; }
  QVariantList homePlaylists() const { return m_homePlaylists; }
  QVariantList homeLeaderboards() const { return m_homeLeaderboards; }

  QString browseSource() const { return m_browseSource; }
  void setBrowseSource(const QString& source);
  bool browseLoading() const { return m_browseLoading; }
  QVariantList browseSorts() const { return m_browseSorts; }
  QVariantList browseHotTags() const { return m_browseHotTags; }
  QString selectedSortId() const { return m_selectedSortId; }
  QString selectedTagId() const { return m_selectedTagId; }
  QVariantList browseSongLists() const { return m_browseSongLists; }
  QVariantList browseLeaderboards() const { return m_browseLeaderboards; }

  bool detailOpen() const { return !m_detailStack.isEmpty(); }
  int detailDepth() const { return static_cast<int>(m_detailStack.size()); }
  bool detailLoading() const { return m_detailLoading; }
  QVariantMap detailHeader() const;
  QVariantList detailTracks() const;
  QVariantList detailAlbums() const;
  QString detailFilter() const { return m_detailFilter; }
  void setDetailFilter(const QString& filter);
  QVariantList filteredDetailTracks() const { return m_filteredDetailTracks; }

  QString searchQuery() const { return m_searchQuery; }
  void setSearchQuery(const QString& query);
  QString searchSource() const { return m_searchSource; }
  void setSearchSource(const QString& source);
  bool searchInLibrary() const { return m_searchInLibrary; }
  void setSearchInLibrary(bool enabled);
  QString searchTab() const { return m_searchTab; }
  void setSearchTab(const QString& tab);
  bool searchLoading() const { return m_searchLoading; }
  bool searchStreaming() const { return m_searchStreaming; }
  QVariantList searchTracks() const { return m_searchTrackVariants; }
  QVariantList searchPlaylists() const { return m_searchPlaylists; }
  QVariantList searchGroups() const { return m_searchGroups; }
  QStringList searchTips() const { return m_searchTips; }
  QStringList searchHistory() const { return m_searchHistory; }
  QStringList hotKeywords() const { return m_hotKeywords; }

  Q_INVOKABLE void loadHome(bool force = false);
  Q_INVOKABLE void loadBrowse(const QString& source = QString());
  Q_INVOKABLE void selectBrowseFilter(const QString& sortId, const QString& tagId);

  Q_INVOKABLE void openSongListDetail(const QString& source, const QString& id,
                                      const QVariantMap& preview = QVariantMap());
  Q_INVOKABLE void openLeaderboardDetail(const QString& source, const QString& bangId,
                                         const QVariantMap& preview = QVariantMap());
  Q_INVOKABLE void openFavoritesDetail();
  Q_INVOKABLE void openLocalPlaylistDetail(const QString& playlistId);
  Q_INVOKABLE void openArtistDetail(const QString& artistName);
  Q_INVOKABLE void openAlbumDetail(const QString& albumName);
  Q_INVOKABLE void openSearchGroup(const QVariantMap& group);
  Q_INVOKABLE void openDetailAlbum(const QVariantMap& group);
  Q_INVOKABLE void openTrackInfo(const QVariantMap& track, bool album, bool inDetail, bool inLibrary,
                                const QString& artist);
  Q_INVOKABLE void closeDetail();
  Q_INVOKABLE void closeAllDetails();
  Q_INVOKABLE void playCardItem(const QVariantMap& item);

  Q_INVOKABLE void requestSearchTips(const QString& keyword);
  Q_INVOKABLE void clearSearchTips();
  Q_INVOKABLE void submitSearch(const QString& keyword,
                                const QString& source = QString(),
                                const QString& tab = QString());
  Q_INVOKABLE void clearSearchHistory();
  Q_INVOKABLE void removeSearchHistoryItem(const QString& keyword);

signals:
  void homeLoadingChanged();
  void homeDataChanged();
  void browseSourceChanged();
  void browseLoadingChanged();
  void browseMetaChanged();
  void browseFilterChanged();
  void browseSongListsChanged();
  void browseLeaderboardsChanged();
  void detailChanged();
  void detailLoadingChanged();
  void detailTracksChanged();
  void detailFilterChanged();
  void filteredDetailTracksChanged();
  void searchQueryChanged();
  void searchSourceChanged();
  void searchInLibraryChanged();
  void searchTabChanged();
  void searchLoadingChanged();
  void searchStreamingChanged();
  void searchTracksChanged();
  void searchPlaylistsChanged();
  void searchGroupsChanged();
  void searchTipsChanged();
  void searchHistoryChanged();
  void hotKeywordsChanged();

private:
  struct DetailFrame {
    QString kind; // "songlist" | "leaderboard" | "favorites" | "localPlaylist" | "artist" | "album"
    QString source;
    QString id;
    QString localPlaylistId;
    QVariantMap header;
    QVector<MusicTrack> tracks;
    QVariantList trackVariants;
    QVariantMap catalogGroup;
    quint64 catalogRequest = 0;
    QString savedFilter;
  };

  void fetchBrowseSongLists();
  void rebuildHomeTopPicks();
  void pushDetailFrame(DetailFrame frame);
  void applyDetailResult(quint64 gen, const SongListDetail& detail, const QString& error);
  void refreshLocalDetailIfActive();
  void rebuildFilteredDetailTracks();
  void applyTrackCoverUpdate(const QString& trackId, const QString& picUrl);
  void loadHotKeywords();
  void refreshLibrarySearch();
  void resetSearchResults();
  void rebuildSearchGroups();
  void openCatalogGroup(const QVariantMap& group, const QVariantList& pool);
  void loadCatalogGroup(quint64 request, const QVariantMap& group);
  void applyCatalogTracks(quint64 request, const QVariantList& tracks, const SongListDetail* album = nullptr);
  static QVariantList catalogGroups(const QVariantList& tracks, bool album, bool local,
                                    const QString& query = {});
  static QVariantList matchingCatalogTracks(const QVariantList& tracks, const QVariantMap& group);
  void addSearchHistory(const QString& keyword);
  QString searchHistoryPath() const;
  void loadSearchHistory();
  void saveSearchHistory() const;

  static QVariantList toVariantList(const QVector<MusicTrack>& tracks);
  static QVariantList songListsToVariantList(const QVector<SongListCard>& cards);
  static QVariantList normalizeLeaderboards(const QVariantList& boards, const QString& fallbackSource);
  static bool isSingleSource(const QString& source);
  static QString sourceDisplayName(const QString& source);
  static QString firstNonEmpty(const QVariantMap& map, const QStringList& keys);
  static QString resolvePreviewCover(const QVariantMap& preview, const QString& source);

  AppController* m_app = nullptr;
  LibraryStore* m_library = nullptr;
  MusicSdkService* m_sdk = nullptr;
  CatalogService m_catalog;
  QTimer* m_tipsTimer = nullptr;

  bool m_homeLoaded = false;
  qint64 m_homeRefreshedAt = 0;
  qint64 m_browseRefreshedAt = 0;
  bool m_homeLoading = false;
  int m_homePendingOps = 0;
  QVariantList m_homeTopPicks;
  QVariantList m_homePlaylists;
  QVariantList m_homeLeaderboards;

  QString m_browseSource = QStringLiteral("wy");
  bool m_browseLoading = false;
  int m_browsePendingOps = 0;
  QVariantList m_browseSorts;
  QVariantList m_browseHotTags;
  QString m_selectedSortId;
  QString m_selectedTagId;
  QVariantList m_browseSongLists;
  QVariantList m_browseLeaderboards;

  QVector<DetailFrame> m_detailStack;
  bool m_detailLoading = false;
  QString m_detailFilter;
  QVariantList m_filteredDetailTracks;

  QString m_searchQuery;
  QString m_searchSource = QStringLiteral("all");
  bool m_searchInLibrary = false;
  QString m_searchTab = QStringLiteral("tracks");
  bool m_searchLoading = false;
  bool m_searchStreaming = false;
  QVector<MusicTrack> m_searchTrackModels;
  QVariantList m_searchTrackVariants;
  QVariantList m_searchPlaylists;
  QVariantList m_searchGroups;
  QStringList m_searchTips;
  QString m_pendingTipsQuery;
  QStringList m_searchHistory;
  QStringList m_hotKeywords;

  quint64 m_homeGen = 0;
  quint64 m_browseGen = 0;
  quint64 m_browseListGen = 0;
  quint64 m_detailGen = 0;
  quint64 m_searchGen = 0;
  quint64 m_tipsGen = 0;
};

} // namespace irisonic
