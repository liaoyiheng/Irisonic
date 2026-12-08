#include "BrowseController.h"

#include "../core/CoverImageProvider.h"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QPointer>
#include <QSaveFile>
#include <QStandardPaths>
#include <QTimer>

namespace irisonic {

namespace {

constexpr int kMaxSearchHistory = 16;

QString normalizedSearchTab(const QString& tab) {
  if (tab == QLatin1String("albums") || tab == QLatin1String("artists") ||
      tab == QLatin1String("playlists")) return tab;
  return QStringLiteral("tracks");
}

QString editorialTintAt(int index) {
  static const char* kTints[] = {
      "#FA2D48", "#5E5CE6", "#1D8CF8", "#FF9F0A", "#30B0C7", "#BF5AF2",
  };
  return QString::fromLatin1(kTints[index % 6]);
}

QVariantMap makeEditorialItem(const QVariantMap& base, const QString& kind, int tintIdx,
                              const QString& sourceLabel, const QString& subtitle) {
  QVariantMap card = base;
  card[QStringLiteral("kind")] = kind;
  if (card.value(QStringLiteral("title")).toString().isEmpty()) {
    card[QStringLiteral("title")] = card.value(QStringLiteral("name")).toString();
  }
  card[QStringLiteral("eyebrow")] = (kind == QLatin1String("leaderboard"))
                                        ? QStringLiteral("官方热榜 · %1").arg(sourceLabel)
                                        : QStringLiteral("编辑精选 · %1").arg(sourceLabel);
  card[QStringLiteral("subtitle")] = subtitle.isEmpty() ? sourceLabel : subtitle;
  card[QStringLiteral("tintColor")] = editorialTintAt(tintIdx);
  return card;
}

} // namespace

BrowseController::BrowseController(AppController* appController,
                                   LibraryStore* libraryStore,
                                   QObject* parent)
    : QObject(parent),
      m_app(appController),
      m_library(libraryStore),
      m_sdk(appController ? appController->sdkService() : nullptr),
      m_catalog(m_sdk, this),
      m_tipsTimer(new QTimer(this)) {
  m_tipsTimer->setSingleShot(true);
  m_tipsTimer->setInterval(180);
  connect(m_tipsTimer, &QTimer::timeout, this, [this]() {
    const QString kw = m_pendingTipsQuery.trimmed();
    if (kw.isEmpty()) return;
    const quint64 gen = ++m_tipsGen;
    const QString src = isSingleSource(m_searchSource) ? m_searchSource : QStringLiteral("wy");
    QPointer<BrowseController> self(this);
    m_catalog.searchTips(src, kw, [self, gen](const QStringList& tips, const QString&) {
      if (!self || gen != self->m_tipsGen) return;
      self->m_searchTips = tips;
      emit self->searchTipsChanged();
    });
  });

  loadSearchHistory();

  if (m_library) {
    connect(m_library, &LibraryStore::libraryChanged, this,
            &BrowseController::refreshLocalDetailIfActive);
    connect(m_library, &LibraryStore::playlistsChanged, this,
            &BrowseController::refreshLocalDetailIfActive);
    connect(m_library, &LibraryStore::libraryChanged, this, [this]() {
      if (m_searchTab != QLatin1String("playlists")) refreshLibrarySearch();
    });
    connect(m_library, &LibraryStore::playlistsChanged, this, [this]() {
      if (m_searchTab == QLatin1String("playlists")) refreshLibrarySearch();
    });
  }
  if (m_app) {
    connect(m_app, &AppController::trackCoverResolved, this,
            &BrowseController::applyTrackCoverUpdate);
  }
  if (m_sdk) {
    connect(m_sdk, &MusicSdkService::readyChanged, this, [this](bool ready) {
      if (!ready) return;
      if (!m_homeLoaded) loadHome(false);
      if (m_hotKeywords.isEmpty()) loadHotKeywords();
    });
    if (m_sdk->isReady()) {
      loadHome(false);
      loadHotKeywords();
    }
  }
}

void BrowseController::setBrowseSource(const QString& source) {
  if (!isSingleSource(source) || source == m_browseSource) return;
  loadBrowse(source);
}

void BrowseController::setSearchQuery(const QString& query) {
  if (m_searchQuery == query) return;
  m_searchQuery = query;
  emit searchQueryChanged();
  if (m_searchQuery.trimmed().isEmpty()) resetSearchResults();
  else refreshLibrarySearch();
}

void BrowseController::setSearchSource(const QString& source) {
  if (m_searchInLibrary) return;
  const QString s = (source == QLatin1String("all") || isSingleSource(source)) ? source : QStringLiteral("all");
  if (m_searchSource == s) return;
  m_searchSource = s;
  emit searchSourceChanged();
  if (!m_searchQuery.trimmed().isEmpty()) {
    submitSearch(m_searchQuery, m_searchSource, m_searchTab);
  }
}

void BrowseController::setSearchInLibrary(bool enabled) {
  if (m_searchInLibrary == enabled) return;
  m_searchInLibrary = enabled;
  clearSearchTips();
  resetSearchResults();
  emit searchInLibraryChanged();
  if (enabled) refreshLibrarySearch();
  else if (!m_searchQuery.trimmed().isEmpty()) submitSearch(m_searchQuery);
}

void BrowseController::setSearchTab(const QString& tab) {
  const QString t = normalizedSearchTab(tab);
  if (m_searchTab == t) return;
  m_searchTab = t;
  emit searchTabChanged();
  if (!m_searchQuery.trimmed().isEmpty()) {
    submitSearch(m_searchQuery, m_searchSource, m_searchTab);
  }
}

void BrowseController::loadHome(bool force) {
  constexpr qint64 refreshIntervalMs = 15 * 60 * 1000;
  if (!m_sdk || m_homeLoading || (!force && m_homeRefreshedAt > 0 &&
      QDateTime::currentMSecsSinceEpoch() - m_homeRefreshedAt < refreshIntervalMs)) return;
  const quint64 gen = ++m_homeGen;
  m_homeLoading = true;
  m_homePendingOps = 2;
  emit homeLoadingChanged();

  QPointer<BrowseController> self(this);
  auto finishOne = [self, gen]() {
    if (!self || gen != self->m_homeGen) return;
    self->m_homePendingOps = qMax(0, self->m_homePendingOps - 1);
    self->rebuildHomeTopPicks();
    emit self->homeDataChanged();
    if (self->m_homePendingOps == 0) {
      self->m_homeLoaded = true;
      self->m_homeLoading = false;
      emit self->homeLoadingChanged();
    }
  };

  m_catalog.getSongList(QStringLiteral("all"), QString(), QString(), 1,
                        [self, gen, finishOne](const QVector<SongListCard>& items, int, const QString& error) {
                          if (!self || gen != self->m_homeGen) return;
                          if (error.isEmpty()) {
                            self->m_homePlaylists = songListsToVariantList(items);
                            self->m_homeRefreshedAt = QDateTime::currentMSecsSinceEpoch();
                          }
                          finishOne();
                        });

  m_sdk->getLeaderboards(QStringLiteral("wy"), [self, gen, finishOne](const QVariantList& boards, const QString& error) {
    if (!self || gen != self->m_homeGen) return;
    if (error.isEmpty()) self->m_homeLeaderboards = normalizeLeaderboards(boards, QStringLiteral("wy"));
    finishOne();
  });
}

void BrowseController::loadBrowse(const QString& source) {
  constexpr qint64 refreshIntervalMs = 15 * 60 * 1000;
  const bool force = !source.trimmed().isEmpty();
  const QString src = isSingleSource(source) ? source : m_browseSource;
  const bool changingSource = src != m_browseSource;
  if (!m_sdk || (!changingSource && (m_browseLoading || (!force && m_browseRefreshedAt > 0 &&
      QDateTime::currentMSecsSinceEpoch() - m_browseRefreshedAt < refreshIntervalMs)))) return;
  if (changingSource) {
    m_browseSource = src;
    m_browseRefreshedAt = 0;
    m_browseSongLists.clear();
    emit browseSourceChanged();
    emit browseSongListsChanged();
  }

  const quint64 gen = ++m_browseGen;
  if (changingSource || m_selectedSortId.isEmpty()) {
    m_selectedSortId = CatalogService::defaultSortIdForSource(src);
    m_selectedTagId.clear();
    emit browseFilterChanged();
  }

  m_browseLoading = true;
  m_browsePendingOps = 3;
  emit browseLoadingChanged();

  QPointer<BrowseController> self(this);
  auto tickDone = [self, gen]() {
    if (!self || gen != self->m_browseGen) return;
    self->m_browsePendingOps = qMax(0, self->m_browsePendingOps - 1);
    if (self->m_browsePendingOps == 0) {
      self->m_browseLoading = false;
      emit self->browseLoadingChanged();
    }
  };

  m_catalog.getSongListSorts(src, [self, gen, tickDone](const QVariantList& sorts, const QString&) {
    if (!self || gen != self->m_browseGen) return;
    self->m_browseSorts = sorts;
    if (!sorts.isEmpty() && self->m_selectedSortId.isEmpty()) {
      self->m_selectedSortId = sorts.first().toMap().value(QStringLiteral("id")).toString();
      emit self->browseFilterChanged();
    }
    emit self->browseMetaChanged();
    tickDone();
  });

  m_catalog.getSongListTags(src, [self, gen, tickDone](const QVariantList& hotTags, const QVariantList&, const QString&) {
    if (!self || gen != self->m_browseGen) return;
    self->m_browseHotTags = hotTags;
    emit self->browseMetaChanged();
    tickDone();
  });

  m_sdk->getLeaderboards(src, [self, gen, src, tickDone](const QVariantList& boards, const QString&) {
    if (!self || gen != self->m_browseGen) return;
    self->m_browseLeaderboards = normalizeLeaderboards(boards, src);
    emit self->browseLeaderboardsChanged();
    tickDone();
  });

  fetchBrowseSongLists();
}

void BrowseController::selectBrowseFilter(const QString& sortId, const QString& tagId) {
  const QString nextSort = sortId.isEmpty() ? m_selectedSortId : sortId;
  if (nextSort == m_selectedSortId && tagId == m_selectedTagId) return;
  m_selectedSortId = nextSort;
  m_selectedTagId = tagId;
  emit browseFilterChanged();
  fetchBrowseSongLists();
}

void BrowseController::fetchBrowseSongLists() {
  const quint64 gen = ++m_browseListGen;
  m_browseLoading = true;
  emit browseLoadingChanged();

  QPointer<BrowseController> self(this);
  m_catalog.getSongList(m_browseSource, m_selectedSortId, m_selectedTagId, 1,
                        [self, gen](const QVector<SongListCard>& items, int, const QString& err) {
                          if (!self || gen != self->m_browseListGen) return;
                          if (!err.isEmpty() && self->m_app) self->m_app->notifyBanner(err, true);
                          if (err.isEmpty()) {
                            self->m_browseRefreshedAt = QDateTime::currentMSecsSinceEpoch();
                            self->m_browseSongLists = songListsToVariantList(items);
                            emit self->browseSongListsChanged();
                          }
                          if (self->m_browsePendingOps == 0) {
                            self->m_browseLoading = false;
                            emit self->browseLoadingChanged();
                          }
                        });
}

void BrowseController::requestSearchTips(const QString& keyword) {
  if (m_searchInLibrary) return;
  m_pendingTipsQuery = keyword.trimmed();
  if (m_pendingTipsQuery.isEmpty()) {
    clearSearchTips();
    return;
  }
  m_tipsTimer->start();
}

void BrowseController::clearSearchTips() {
  m_tipsTimer->stop();
  ++m_tipsGen;
  if (!m_searchTips.isEmpty()) {
    m_searchTips.clear();
    emit searchTipsChanged();
  }
}

void BrowseController::submitSearch(const QString& keyword, const QString& source, const QString& tab) {
  const QString kw = keyword.trimmed();
  clearSearchTips();
  if (kw.isEmpty()) return;

  if (!m_searchInLibrary && !source.isEmpty() && source != m_searchSource &&
      (source == QLatin1String("all") || isSingleSource(source))) {
    m_searchSource = source;
    emit searchSourceChanged();
  }
  if (!tab.isEmpty()) {
    const QString nextTab = normalizedSearchTab(tab);
    if (nextTab != m_searchTab) {
      m_searchTab = nextTab;
      emit searchTabChanged();
    }
  }
  if (kw != m_searchQuery) {
    m_searchQuery = kw;
    emit searchQueryChanged();
  }
  addSearchHistory(kw);
  resetSearchResults();
  if (m_searchInLibrary) {
    refreshLibrarySearch();
    return;
  }

  const quint64 gen = m_searchGen;
  m_searchLoading = true;
  m_searchStreaming = (m_searchTab != QLatin1String("playlists") && m_searchSource == QLatin1String("all"));
  emit searchLoadingChanged();
  emit searchStreamingChanged();

  QPointer<BrowseController> self(this);
  if (m_searchTab == QLatin1String("playlists")) {
    m_catalog.searchSongList(m_searchSource, kw, 1, 24, [self, gen](const QVector<SongListCard>& items, int, const QString& err) {
      if (!self || gen != self->m_searchGen) return;
      self->m_searchLoading = false;
      self->m_searchStreaming = false;
      emit self->searchLoadingChanged();
      emit self->searchStreamingChanged();
      if (!err.isEmpty() && self->m_app) self->m_app->notifyBanner(err, true);
      self->m_searchPlaylists = songListsToVariantList(items);
      emit self->searchPlaylistsChanged();
    });
    return;
  }

  m_catalog.searchMusicStreaming(m_searchSource, kw, 1, 20,
                                 [self, gen](const QVector<MusicTrack>& tracks, bool finished, const QString& err) {
                                   if (!self || gen != self->m_searchGen) return;
                                   self->m_searchTrackModels = tracks;
                                   self->m_searchTrackVariants = toVariantList(tracks);
                                   emit self->searchTracksChanged();
                                   self->rebuildSearchGroups();
                                   if (!tracks.isEmpty()) {
                                     self->m_searchLoading = false;
                                     emit self->searchLoadingChanged();
                                     if (self->m_app) self->m_app->resolveCoversForTracks(tracks, 12);
                                   }
                                   if (finished) {
                                     self->m_searchLoading = false;
                                     self->m_searchStreaming = false;
                                     emit self->searchLoadingChanged();
                                     emit self->searchStreamingChanged();
                                     if (!err.isEmpty() && tracks.isEmpty() && self->m_app) {
                                       self->m_app->notifyBanner(err, true);
                                     }
                                   }
                                 });
}

void BrowseController::refreshLibrarySearch() {
  if (!m_searchInLibrary) return;

  QVariantList tracks;
  QVariantList playlists;
  const QString keyword = m_searchQuery.trimmed();
  if (m_library && !keyword.isEmpty()) {
    const auto matches = [&keyword](const QVariantMap& item, const QString& key) {
      return item.value(key).toString().contains(keyword, Qt::CaseInsensitive);
    };
    if (m_searchTab == QLatin1String("playlists")) {
      for (const QVariant& entry : m_library->playlists()) {
        QVariantMap playlist = entry.toMap();
        if (!matches(playlist, QStringLiteral("name"))) continue;
        playlist.insert(QStringLiteral("kind"), QStringLiteral("localPlaylist"));
        playlists.append(playlist);
      }
    } else if (m_searchTab == QLatin1String("tracks")) {
      for (const QVariant& entry : m_library->allSongs()) {
        const QVariantMap track = entry.toMap();
        if (matches(track, QStringLiteral("name")) || matches(track, QStringLiteral("singer")) ||
            matches(track, QStringLiteral("albumName"))) {
          tracks.append(entry);
        }
      }
    }
  }
  if (m_searchTrackVariants != tracks) {
    m_searchTrackVariants.swap(tracks);
    emit searchTracksChanged();
  }
  if (m_searchPlaylists != playlists) {
    m_searchPlaylists.swap(playlists);
    emit searchPlaylistsChanged();
  }
  rebuildSearchGroups();
}

void BrowseController::resetSearchResults() {
  ++m_searchGen;
  m_searchTrackModels.clear();
  m_searchTrackVariants.clear();
  m_searchPlaylists.clear();
  m_searchGroups.clear();
  emit searchTracksChanged();
  emit searchPlaylistsChanged();
  emit searchGroupsChanged();
  if (m_searchLoading) {
    m_searchLoading = false;
    emit searchLoadingChanged();
  }
  if (m_searchStreaming) {
    m_searchStreaming = false;
    emit searchStreamingChanged();
  }
}

void BrowseController::rebuildSearchGroups() {
  const bool album = m_searchTab == QLatin1String("albums");
  if (!album && m_searchTab != QLatin1String("artists")) return;
  const auto pool = m_searchInLibrary && m_library ? m_library->allSongs() : m_searchTrackVariants;
  auto groups = catalogGroups(pool, album, m_searchInLibrary, m_searchQuery.trimmed());
  if (groups == m_searchGroups) return;
  m_searchGroups = std::move(groups);
  emit searchGroupsChanged();
}

void BrowseController::clearSearchHistory() {
  if (m_searchHistory.isEmpty()) return;
  m_searchHistory.clear();
  saveSearchHistory();
  emit searchHistoryChanged();
}

void BrowseController::removeSearchHistoryItem(const QString& keyword) {
  if (m_searchHistory.removeAll(keyword) > 0) {
    saveSearchHistory();
    emit searchHistoryChanged();
  }
}

void BrowseController::rebuildHomeTopPicks() {
  QVariantList picks;
  const int availablePlaylists = static_cast<int>(m_homePlaylists.size());
  const int plCount = qMin(4, availablePlaylists);
  const int start = availablePlaylists > plCount
                        ? static_cast<int>(QDate::currentDate().toJulianDay() % availablePlaylists)
                        : 0;
  const int lbCount = qMin(2, static_cast<int>(m_homeLeaderboards.size()));
  int tintIdx = 0;
  for (int i = 0; i < plCount; ++i) {
    const QVariantMap pl = m_homePlaylists.at((start + i) % availablePlaylists).toMap();
    const QString plSub = firstNonEmpty(pl, {QStringLiteral("subtitle"), QStringLiteral("author"), QStringLiteral("desc")});
    picks.append(makeEditorialItem(pl, QStringLiteral("songlist"), tintIdx++,
                                   sourceDisplayName(pl.value(QStringLiteral("source")).toString()), plSub));
    if (i < lbCount) {
      const QVariantMap lb = m_homeLeaderboards.at(i).toMap();
      const QString lbSub = firstNonEmpty(lb, {QStringLiteral("subtitle"), QStringLiteral("desc")});
      picks.append(makeEditorialItem(lb, QStringLiteral("leaderboard"), tintIdx++,
                                     sourceDisplayName(lb.value(QStringLiteral("source")).toString()), lbSub));
    }
  }
  m_homeTopPicks = picks;
}

void BrowseController::loadHotKeywords() {
  if (!m_sdk) return;
  QPointer<BrowseController> self(this);
  m_sdk->hotSearch(QStringLiteral("all"), [self](const QStringList& keywords, const QString&) {
    if (!self || keywords.isEmpty()) return;
    self->m_hotKeywords = keywords;
    emit self->hotKeywordsChanged();
  });
}

void BrowseController::addSearchHistory(const QString& keyword) {
  const QString k = keyword.trimmed();
  if (k.isEmpty()) return;
  m_searchHistory.removeAll(k);
  m_searchHistory.prepend(k);
  while (m_searchHistory.size() > kMaxSearchHistory) m_searchHistory.removeLast();
  saveSearchHistory();
  emit searchHistoryChanged();
}

QString BrowseController::searchHistoryPath() const {
  const QString dir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
  QDir().mkpath(dir);
  return dir + QStringLiteral("/search_history.json");
}

void BrowseController::loadSearchHistory() {
  QFile f(searchHistoryPath());
  if (!f.open(QIODevice::ReadOnly)) return;
  const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
  if (!doc.isArray()) return;
  m_searchHistory.clear();
  for (const QJsonValue& v : doc.array()) {
    const QString s = v.toString().trimmed();
    if (!s.isEmpty() && !m_searchHistory.contains(s)) m_searchHistory.append(s);
  }
}

void BrowseController::saveSearchHistory() const {
  QJsonArray arr;
  for (const QString& s : m_searchHistory) arr.append(s);
  QSaveFile out(searchHistoryPath());
  if (out.open(QIODevice::WriteOnly)) {
    out.write(QJsonDocument(arr).toJson(QJsonDocument::Compact));
    out.commit();
  }
}

QVariantList BrowseController::toVariantList(const QVector<MusicTrack>& tracks) {
  QVariantList out;
  out.reserve(tracks.size());
  for (const auto& t : tracks) out.append(t.toVariantMap());
  return out;
}

QVariantList BrowseController::songListsToVariantList(const QVector<SongListCard>& cards) {
  QVariantList out;
  out.reserve(cards.size());
  for (const auto& c : cards) {
    QVariantMap m = c.toVariantMap();
    m[QStringLiteral("kind")] = QStringLiteral("songlist");
    m[QStringLiteral("title")] = c.name;
    m[QStringLiteral("subtitle")] = c.author.isEmpty() ? sourceDisplayName(c.source) : c.author;
    out.append(m);
  }
  return out;
}

QVariantList BrowseController::normalizeLeaderboards(const QVariantList& boards, const QString& fallbackSource) {
  QVariantList out;
  out.reserve(boards.size());
  for (const QVariant& v : boards) {
    QVariantMap m = v.toMap();
    const QString src = m.value(QStringLiteral("source")).toString().isEmpty()
                            ? fallbackSource
                            : m.value(QStringLiteral("source")).toString();
    const QString bid = firstNonEmpty(m, {QStringLiteral("bangid"), QStringLiteral("id")});
    m[QStringLiteral("kind")] = QStringLiteral("leaderboard");
    m[QStringLiteral("source")] = src;
    m[QStringLiteral("bangid")] = bid;
    m[QStringLiteral("id")] = bid;
    m[QStringLiteral("title")] = firstNonEmpty(m, {QStringLiteral("name"), QStringLiteral("title")});
    m[QStringLiteral("subtitle")] = QStringLiteral("%1 官方榜").arg(sourceDisplayName(src));
    if (m.value(QStringLiteral("coverImageUrl")).toString().isEmpty()) {
      m[QStringLiteral("coverImageUrl")] = resolvePreviewCover(m, src);
    }
    out.append(m);
  }
  return out;
}

bool BrowseController::isSingleSource(const QString& source) {
  return source == QLatin1String("wy") || source == QLatin1String("tx") ||
         source == QLatin1String("kg") || source == QLatin1String("kw") ||
         source == QLatin1String("mg");
}

QString BrowseController::sourceDisplayName(const QString& source) {
  if (source == QLatin1String("wy")) return QStringLiteral("网易云");
  if (source == QLatin1String("tx")) return QStringLiteral("QQ 音乐");
  if (source == QLatin1String("kg")) return QStringLiteral("酷狗");
  if (source == QLatin1String("kw")) return QStringLiteral("酷我");
  if (source == QLatin1String("mg")) return QStringLiteral("咪咕");
  return QStringLiteral("精选");
}

QString BrowseController::firstNonEmpty(const QVariantMap& map, const QStringList& keys) {
  for (const QString& k : keys) {
    const QString v = map.value(k).toString().trimmed();
    if (!v.isEmpty()) return v;
  }
  return {};
}

QString BrowseController::resolvePreviewCover(const QVariantMap& preview, const QString& source) {
  const QString direct = preview.value(QStringLiteral("coverImageUrl")).toString().trimmed();
  if (!direct.isEmpty()) return direct;
  const QString raw = firstNonEmpty(preview, {QStringLiteral("coverImg"), QStringLiteral("coverImgUrl"), QStringLiteral("picUrl"), QStringLiteral("img")});
  return raw.isEmpty() ? QString() : CoverImageProvider::makeImageUrl(source, raw);
}

} // namespace irisonic
