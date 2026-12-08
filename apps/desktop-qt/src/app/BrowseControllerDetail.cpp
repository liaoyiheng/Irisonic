#include "BrowseController.h"
#include "BrowseCatalogGroups.h"

#include "../core/CoverImageProvider.h"

#include <QPointer>
#include <QRegularExpression>
#include <QSet>
#include <algorithm>

namespace irisonic {

QVariantMap BrowseController::detailHeader() const {
  return m_detailStack.isEmpty() ? QVariantMap{} : m_detailStack.last().header;
}

QVariantList BrowseController::detailTracks() const {
  return m_detailStack.isEmpty() ? QVariantList{} : m_detailStack.last().trackVariants;
}

void BrowseController::setDetailFilter(const QString& filter) {
  if (m_detailFilter == filter) return;
  m_detailFilter = filter;
  emit detailFilterChanged();
  rebuildFilteredDetailTracks();
}

void BrowseController::openSongListDetail(const QString& source, const QString& id, const QVariantMap& preview) {
  const QString src = isSingleSource(source) ? source : QStringLiteral("wy");
  if (id.trimmed().isEmpty()) return;

  DetailFrame frame;
  frame.kind = QStringLiteral("songlist");
  frame.source = src;
  frame.id = id.trimmed();
  frame.header = {
      {QStringLiteral("kind"), frame.kind},
      {QStringLiteral("id"), frame.id},
      {QStringLiteral("source"), src},
      {QStringLiteral("title"), firstNonEmpty(preview, {QStringLiteral("title"), QStringLiteral("name")})},
      {QStringLiteral("subtitle"), firstNonEmpty(preview, {QStringLiteral("author"), QStringLiteral("subtitle")})},
      {QStringLiteral("meta"), sourceDisplayName(src)},
      {QStringLiteral("description"), preview.value(QStringLiteral("desc")).toString()},
      {QStringLiteral("coverImageUrl"), resolvePreviewCover(preview, src)},
      {QStringLiteral("localPlaylistId"), QString()},
  };
  pushDetailFrame(std::move(frame));

  const quint64 gen = ++m_detailGen;
  m_detailLoading = true;
  emit detailLoadingChanged();

  QPointer<BrowseController> self(this);
  m_catalog.getSongListDetail(src, id.trimmed(), 1, [self, gen](const SongListDetail& detail, const QString& err) {
    if (!self) return;
    self->applyDetailResult(gen, detail, err);
  });
}

void BrowseController::openLeaderboardDetail(const QString& source, const QString& bangId, const QVariantMap& preview) {
  const QString src = isSingleSource(source) ? source : QStringLiteral("wy");
  if (bangId.trimmed().isEmpty()) return;

  DetailFrame frame;
  frame.kind = QStringLiteral("leaderboard");
  frame.source = src;
  frame.id = bangId.trimmed();
  frame.header = {
      {QStringLiteral("kind"), frame.kind},
      {QStringLiteral("id"), frame.id},
      {QStringLiteral("source"), src},
      {QStringLiteral("title"), firstNonEmpty(preview, {QStringLiteral("title"), QStringLiteral("name")})},
      {QStringLiteral("subtitle"), QStringLiteral("%1 官方榜单").arg(sourceDisplayName(src))},
      {QStringLiteral("meta"), sourceDisplayName(src)},
      {QStringLiteral("description"), preview.value(QStringLiteral("desc")).toString()},
      {QStringLiteral("coverImageUrl"), resolvePreviewCover(preview, src)},
      {QStringLiteral("localPlaylistId"), QString()},
  };
  pushDetailFrame(std::move(frame));

  const quint64 gen = ++m_detailGen;
  m_detailLoading = true;
  emit detailLoadingChanged();

  QPointer<BrowseController> self(this);
  m_catalog.getLeaderboardDetailFull(src, bangId.trimmed(), 1, [self, gen](const SongListDetail& detail, const QString& err) {
    if (!self) return;
    self->applyDetailResult(gen, detail, err);
  });
}

void BrowseController::openFavoritesDetail() {
  if (!m_library) return;
  const QVariantList tracks = m_library->favoriteTracks();

  DetailFrame frame;
  frame.kind = QStringLiteral("favorites");
  frame.id = QStringLiteral("favorites");
  frame.trackVariants = tracks;
  frame.header = {
      {QStringLiteral("kind"), frame.kind},
      {QStringLiteral("id"), frame.id},
      {QStringLiteral("source"), QString()},
      {QStringLiteral("title"), QStringLiteral("喜爱的歌曲")},
      {QStringLiteral("subtitle"), QStringLiteral("你的资料库收藏")},
      {QStringLiteral("meta"), QStringLiteral("共 %1 首").arg(tracks.size())},
      {QStringLiteral("description"), QStringLiteral("在任意页面点击星标收藏的歌曲都会自动汇总在这里。")},
      {QStringLiteral("coverImageUrl"), QString()},
      {QStringLiteral("localPlaylistId"), QString()},
  };
  ++m_detailGen;
  m_detailLoading = false;
  emit detailLoadingChanged();
  pushDetailFrame(std::move(frame));
}

void BrowseController::openLocalPlaylistDetail(const QString& playlistId) {
  if (!m_library || playlistId.trimmed().isEmpty()) return;
  const QVariantMap detail = m_library->getPlaylistDetail(playlistId.trimmed());
  if (detail.isEmpty()) return;

  const QVariantList tracks = detail.value(QStringLiteral("tracks")).toList();
  DetailFrame frame;
  frame.kind = QStringLiteral("localPlaylist");
  frame.id = playlistId.trimmed();
  frame.localPlaylistId = frame.id;
  frame.trackVariants = tracks;
  frame.header = {
      {QStringLiteral("kind"), frame.kind},
      {QStringLiteral("id"), frame.id},
      {QStringLiteral("source"), QString()},
      {QStringLiteral("title"), detail.value(QStringLiteral("name")).toString()},
      {QStringLiteral("subtitle"), QStringLiteral("自建播放列表")},
      {QStringLiteral("meta"), QStringLiteral("共 %1 首").arg(tracks.size())},
      {QStringLiteral("description"), detail.value(QStringLiteral("description")).toString()},
      {QStringLiteral("coverImageUrl"), detail.value(QStringLiteral("coverImageUrl")).toString()},
      {QStringLiteral("localPlaylistId"), frame.id},
  };
  ++m_detailGen;
  m_detailLoading = false;
  emit detailLoadingChanged();
  pushDetailFrame(std::move(frame));
}

void BrowseController::openArtistDetail(const QString& artistName) {
  if (!m_library || artistName.trimmed().isEmpty()) return;
  const QString name = artistName.trimmed();
  const QVariantList tracks = m_library->getTracksByArtist(name);
  const QString cover = tracks.isEmpty() ? QString() : tracks.first().toMap().value(QStringLiteral("coverImageUrl")).toString();

  DetailFrame frame;
  frame.kind = QStringLiteral("artist");
  frame.id = name;
  frame.trackVariants = tracks;
  frame.header = {
      {QStringLiteral("kind"), frame.kind},
      {QStringLiteral("id"), name},
      {QStringLiteral("source"), QString()},
      {QStringLiteral("title"), name},
      {QStringLiteral("subtitle"), QStringLiteral("资料库艺人")},
      {QStringLiteral("meta"), QStringLiteral("共 %1 首歌曲").arg(tracks.size())},
      {QStringLiteral("description"), QString()},
      {QStringLiteral("coverImageUrl"), cover},
      {QStringLiteral("localPlaylistId"), QString()},
  };
  ++m_detailGen;
  m_detailLoading = false;
  emit detailLoadingChanged();
  pushDetailFrame(std::move(frame));
}

void BrowseController::openAlbumDetail(const QString& albumName) {
  if (!m_library || albumName.trimmed().isEmpty()) return;
  const QString name = albumName.trimmed();
  const QVariantList tracks = m_library->getTracksByAlbum(name);
  const QString cover = tracks.isEmpty() ? QString() : tracks.first().toMap().value(QStringLiteral("coverImageUrl")).toString();
  const QString artist = tracks.isEmpty() ? QString() : tracks.first().toMap().value(QStringLiteral("singer")).toString();

  DetailFrame frame;
  frame.kind = QStringLiteral("album");
  frame.id = name;
  frame.trackVariants = tracks;
  frame.header = {
      {QStringLiteral("kind"), frame.kind},
      {QStringLiteral("id"), name},
      {QStringLiteral("source"), QString()},
      {QStringLiteral("title"), name},
      {QStringLiteral("subtitle"), artist.isEmpty() ? QStringLiteral("资料库专辑") : artist},
      {QStringLiteral("meta"), QStringLiteral("共 %1 首歌曲").arg(tracks.size())},
      {QStringLiteral("description"), QString()},
      {QStringLiteral("coverImageUrl"), cover},
      {QStringLiteral("localPlaylistId"), QString()},
  };
  ++m_detailGen;
  m_detailLoading = false;
  emit detailLoadingChanged();
  pushDetailFrame(std::move(frame));
}

QVariantList BrowseController::catalogGroups(const QVariantList& tracks, bool album, bool local, const QString& query) {
  return browse_catalog::groups(tracks, album, local, query);
}

QVariantList BrowseController::matchingCatalogTracks(const QVariantList& tracks, const QVariantMap& group) {
  QVariantList matching;
  for (const auto& entry : tracks) {
    if (browse_catalog::trackMatches(entry.toMap(), group)) matching.append(entry);
  }
  return matching;
}

QVariantList BrowseController::detailAlbums() const {
  if (m_detailStack.isEmpty() || m_detailStack.last().kind != QLatin1String("artist")) return {};
  const auto& frame = m_detailStack.last();
  const bool local = frame.catalogGroup.isEmpty() || frame.catalogGroup.value(QStringLiteral("local")).toBool();
  return catalogGroups(frame.trackVariants, true, local);
}

void BrowseController::openSearchGroup(const QVariantMap& group) {
  const auto pool = m_searchInLibrary && m_library ? m_library->allSongs() : m_searchTrackVariants;
  openCatalogGroup(group, pool);
}

void BrowseController::openDetailAlbum(const QVariantMap& group) {
  if (m_detailStack.isEmpty()) return;
  const bool local = group.value(QStringLiteral("local")).toBool();
  const auto pool = local && m_library ? m_library->allSongs() : detailTracks();
  openCatalogGroup(group, pool);
}

void BrowseController::openTrackInfo(const QVariantMap& track, bool album, bool inDetail, bool inLibrary,
                                     const QString& artist) {
  using browse_catalog::field;
  auto pool = m_searchTrackVariants;
  bool local = inLibrary;
  if (inDetail && !m_detailStack.isEmpty()) {
    const auto& frame = m_detailStack.last();
    local = frame.kind == QLatin1String("favorites") || frame.kind == QLatin1String("localPlaylist") ||
            (frame.catalogGroup.isEmpty() ? frame.source.isEmpty() : frame.catalogGroup.value(QStringLiteral("local")).toBool());
    pool = frame.trackVariants;
  }
  local = local || !isSingleSource(field(track, QLatin1String("source")));
  if (local && m_library) pool = m_library->allSongs();
  const auto group = browse_catalog::groupFromTrack(track, album, local, artist);
  const auto trackId = field(track, QLatin1String("id"));
  const auto alreadyPresent = std::any_of(pool.cbegin(), pool.cend(), [&trackId](const QVariant& entry) {
    return field(entry.toMap(), QLatin1String("id")) == trackId;
  });
  if (!alreadyPresent) pool.prepend(track);
  openCatalogGroup(group, pool);
}

void BrowseController::openCatalogGroup(const QVariantMap& group, const QVariantList& pool) {
  using browse_catalog::field;
  if (group.isEmpty()) return;
  const auto kind = field(group, QLatin1String("kind"));
  if (!m_detailStack.isEmpty()) {
    const auto& frame = m_detailStack.last();
    if (!frame.catalogGroup.isEmpty() && frame.kind == kind &&
        browse_catalog::groupKey(frame.catalogGroup) == browse_catalog::groupKey(group)) return;
  }
  DetailFrame frame;
  frame.catalogGroup = group;
  frame.kind = kind;
  frame.source = field(group, QLatin1String("source"));
  frame.id = field(group, QLatin1String("id"));
  frame.trackVariants = matchingCatalogTracks(pool, group);
  const bool local = group.value(QStringLiteral("local")).toBool();
  const auto metadata = local ? QStringLiteral("资料库") : QStringLiteral("从歌曲结果整理");
  frame.header = group;
  frame.header[QStringLiteral("subtitle")] = field(group, QLatin1String("artist"));
  frame.header[QStringLiteral("meta")] = QStringLiteral("%1 · %2 首歌曲").arg(metadata).arg(frame.trackVariants.size());
  const quint64 request = ++m_detailGen;
  m_detailLoading = !local && isSingleSource(frame.source);
  frame.catalogRequest = m_detailLoading ? request : 0;
  pushDetailFrame(std::move(frame));
  emit detailLoadingChanged();
  if (m_detailLoading) loadCatalogGroup(request, group);
}

void BrowseController::loadCatalogGroup(quint64 request, const QVariantMap& group) {
  using browse_catalog::field;
  const auto source = field(group, QLatin1String("source"));
  const auto title = field(group, QLatin1String("title"));
  const auto id = field(group, QLatin1String("id"));
  QPointer<BrowseController> self(this);
  auto groupedLookup = [self, group, request, source, title]() {
    if (!self) return;
    self->m_catalog.searchMusicStreaming(source, title, 1, 30,
        [self, group, request](const QVector<MusicTrack>& tracks, bool, const QString&) {
          if (!self) return;
          self->applyCatalogTracks(request, matchingCatalogTracks(toVariantList(tracks), group));
        });
  };
  // The shared Kuwo adapter routes digest 13 to its album endpoint.
  static const QRegularExpression numericId(QStringLiteral("^[0-9]+$"));
  if (source == QLatin1String("kw") && field(group, QLatin1String("kind")) == QLatin1String("album") &&
      numericId.match(id).hasMatch()) {
    m_catalog.getSongListDetail(source, QStringLiteral("digest-13__") + id, 1,
        [self, request, groupedLookup](const SongListDetail& detail, const QString& error) {
          if (!self) return;
          if (!error.isEmpty() || detail.tracks.isEmpty()) {
            groupedLookup();
            return;
          }
          self->applyCatalogTracks(request, toVariantList(detail.tracks), &detail);
        });
  } else {
    groupedLookup();
  }
}

void BrowseController::applyCatalogTracks(quint64 request, const QVariantList& tracks, const SongListDetail* album) {
  using browse_catalog::field;
  for (auto& frame : m_detailStack) {
    if (frame.catalogRequest != request) continue;
    frame.catalogRequest = 0;
    auto merged = album ? tracks : frame.trackVariants;
    if (!album) {
      QSet<QString> seen;
      for (const auto& entry : merged) seen.insert(field(entry.toMap(), QLatin1String("id")));
      for (const auto& entry : tracks) {
        const auto id = field(entry.toMap(), QLatin1String("id"));
        if (seen.contains(id)) continue;
        seen.insert(id);
        merged.append(entry);
      }
    }
    frame.trackVariants = std::move(merged);
    const auto matchLabel = album ? QStringLiteral("%1 专辑").arg(sourceDisplayName(frame.source))
                                  : QStringLiteral("从歌曲结果整理");
    frame.header[QStringLiteral("meta")] = QStringLiteral("%1 · %2 首歌曲").arg(matchLabel).arg(frame.trackVariants.size());
    if (album && !album->desc.isEmpty()) frame.header[QStringLiteral("description")] = album->desc;
    if (album && !album->author.isEmpty()) frame.header[QStringLiteral("subtitle")] = album->author;
    if (album && !album->picUrl.isEmpty()) {
      frame.header[QStringLiteral("coverImageUrl")] = CoverImageProvider::makeImageUrl(frame.source, album->picUrl);
    }
    if (&frame == &m_detailStack.last()) {
      m_detailLoading = false;
      emit detailLoadingChanged();
      emit detailChanged();
      emit detailTracksChanged();
      rebuildFilteredDetailTracks();
    }
    return;
  }
}

void BrowseController::closeDetail() {
  if (m_detailStack.isEmpty()) return;
  ++m_detailGen;
  m_detailStack.removeLast();
  m_detailLoading = !m_detailStack.isEmpty() && m_detailStack.last().catalogRequest != 0;
  m_detailFilter = m_detailStack.isEmpty() ? QString() : m_detailStack.last().savedFilter;
  emit detailLoadingChanged();
  emit detailFilterChanged();
  emit detailChanged();
  emit detailTracksChanged();
  rebuildFilteredDetailTracks();
}

void BrowseController::closeAllDetails() {
  if (m_detailStack.isEmpty()) return;
  ++m_detailGen;
  m_detailStack.clear();
  m_detailLoading = false;
  m_detailFilter.clear();
  emit detailLoadingChanged();
  emit detailFilterChanged();
  emit detailChanged();
  emit detailTracksChanged();
  rebuildFilteredDetailTracks();
}

void BrowseController::playCardItem(const QVariantMap& item) {
  if (!m_app || item.isEmpty()) return;
  const QString kind = item.value(QStringLiteral("kind")).toString();
  const QString id = firstNonEmpty(item, {QStringLiteral("id"), QStringLiteral("bangid"), QStringLiteral("localPlaylistId")});
  const QString src = item.value(QStringLiteral("source")).toString();

  if (kind == QLatin1String("favorites") && m_library) {
    m_app->playTrackFromList(m_library->favoriteTracks(), 0);
    return;
  }
  if (kind == QLatin1String("localPlaylist") && m_library) {
    const QVariantList tracks = m_library->getPlaylistDetail(id).value(QStringLiteral("tracks")).toList();
    if (!tracks.isEmpty()) m_app->playTrackFromList(tracks, 0);
    return;
  }
  if (!item.value(QStringLiteral("songId")).toString().isEmpty() || !item.value(QStringLiteral("singer")).toString().isEmpty()) {
    m_app->playTrackFromList(QVariantList{item}, 0);
    return;
  }
  if (id.isEmpty()) return;

  QPointer<BrowseController> self(this);
  auto onDetail = [self](const SongListDetail& detail, const QString& err) {
    if (!self || !self->m_app) return;
    if (!err.isEmpty() || detail.tracks.isEmpty()) {
      self->m_app->notifyBanner(err.isEmpty() ? QStringLiteral("该列表暂无可播放歌曲") : err, true);
      return;
    }
    self->m_app->playTrackFromList(toVariantList(detail.tracks), 0);
  };
  const QString resolvedSrc = isSingleSource(src) ? src : QStringLiteral("wy");
  if (kind == QLatin1String("leaderboard")) {
    m_catalog.getLeaderboardDetailFull(resolvedSrc, id, 1, onDetail);
  } else {
    m_catalog.getSongListDetail(resolvedSrc, id, 1, onDetail);
  }
}

void BrowseController::pushDetailFrame(DetailFrame frame) {
  if (!m_detailStack.isEmpty()) m_detailStack.last().savedFilter = m_detailFilter;
  m_detailStack.append(std::move(frame));
  m_detailFilter.clear();
  emit detailFilterChanged();
  emit detailChanged();
  emit detailTracksChanged();
  rebuildFilteredDetailTracks();
}

void BrowseController::applyDetailResult(quint64 gen, const SongListDetail& detail, const QString& error) {
  if (gen != m_detailGen || m_detailStack.isEmpty()) return;
  m_detailLoading = false;
  emit detailLoadingChanged();

  if (!error.isEmpty()) {
    if (m_app) m_app->notifyBanner(error, true);
    return;
  }

  DetailFrame& top = m_detailStack.last();
  top.tracks = detail.tracks;
  top.trackVariants = toVariantList(detail.tracks);
  if (!detail.name.isEmpty()) top.header[QStringLiteral("title")] = detail.name;
  if (!detail.author.isEmpty()) top.header[QStringLiteral("subtitle")] = detail.author;
  if (!detail.desc.isEmpty()) top.header[QStringLiteral("description")] = detail.desc;
  if (!detail.picUrl.isEmpty()) {
    top.header[QStringLiteral("coverImageUrl")] = CoverImageProvider::makeImageUrl(top.source, detail.picUrl);
  }
  if (top.kind == QLatin1String("leaderboard")) {
    const auto coverKey = QStringLiteral("coverImageUrl");
    auto cover = top.header.value(coverKey).toString();
    if (cover.isEmpty()) {
      for (const auto& track : detail.tracks) {
        if (track.picUrl.isEmpty()) continue;
        cover = CoverImageProvider::makeImageUrl(track.source, track.picUrl);
        break;
      }
      if (!cover.isEmpty()) top.header[coverKey] = cover;
    }
    auto fillBoard = [&](QVariantList& boards) {
      for (auto& value : boards) {
        auto board = value.toMap();
        if (board.value(QStringLiteral("source")).toString() != top.source ||
            board.value(QStringLiteral("bangid")).toString() != top.id ||
            !board.value(coverKey).toString().isEmpty()) continue;
        board[coverKey] = cover;
        value = board;
        return true;
      }
      return false;
    };
    if (!cover.isEmpty()) {
      if (fillBoard(m_homeLeaderboards)) {
        rebuildHomeTopPicks();
        emit homeDataChanged();
      }
      if (fillBoard(m_browseLeaderboards)) emit browseLeaderboardsChanged();
    }
  }
  QStringList metaParts{sourceDisplayName(top.source)};
  if (!detail.playCount.isEmpty()) metaParts << QStringLiteral("%1 播放").arg(detail.playCount);
  metaParts << QStringLiteral("%1 首歌曲").arg(detail.total > 0 ? detail.total : static_cast<int>(detail.tracks.size()));
  top.header[QStringLiteral("meta")] = metaParts.join(QStringLiteral(" · "));

  emit detailChanged();
  emit detailTracksChanged();
  rebuildFilteredDetailTracks();
  if (m_app && !detail.tracks.isEmpty()) {
    m_app->resolveCoversForTracks(detail.tracks, 16);
  }
}

void BrowseController::refreshLocalDetailIfActive() {
  if (!m_library || m_detailStack.isEmpty()) return;
  DetailFrame& top = m_detailStack.last();
  if (top.kind == QLatin1String("favorites")) {
    top.trackVariants = m_library->favoriteTracks();
    top.header[QStringLiteral("meta")] = QStringLiteral("共 %1 首").arg(top.trackVariants.size());
    top.header[QStringLiteral("coverImageUrl")] = QString();
  } else if (top.kind == QLatin1String("localPlaylist")) {
    const QVariantMap d = m_library->getPlaylistDetail(top.localPlaylistId);
    if (d.isEmpty()) {
      closeDetail();
      return;
    }
    top.trackVariants = d.value(QStringLiteral("tracks")).toList();
    top.header[QStringLiteral("title")] = d.value(QStringLiteral("name"));
    top.header[QStringLiteral("description")] = d.value(QStringLiteral("description"));
    top.header[QStringLiteral("coverImageUrl")] = d.value(QStringLiteral("coverImageUrl"));
    top.header[QStringLiteral("meta")] = QStringLiteral("共 %1 首").arg(top.trackVariants.size());
  } else if (!top.catalogGroup.isEmpty()) {
    if (!top.catalogGroup.value(QStringLiteral("local")).toBool()) return;
    top.trackVariants = matchingCatalogTracks(m_library->allSongs(), top.catalogGroup);
    top.header[QStringLiteral("meta")] = QStringLiteral("资料库 · %1 首歌曲").arg(top.trackVariants.size());
  } else if (top.kind == QLatin1String("artist")) {
    top.trackVariants = m_library->getTracksByArtist(top.id);
    top.header[QStringLiteral("meta")] = QStringLiteral("共 %1 首歌曲").arg(top.trackVariants.size());
  } else if (top.kind == QLatin1String("album")) {
    top.trackVariants = m_library->getTracksByAlbum(top.id);
    top.header[QStringLiteral("meta")] = QStringLiteral("共 %1 首歌曲").arg(top.trackVariants.size());
  } else {
    return;
  }
  emit detailChanged();
  emit detailTracksChanged();
  rebuildFilteredDetailTracks();
}

void BrowseController::rebuildFilteredDetailTracks() {
  if (m_detailStack.isEmpty()) {
    m_filteredDetailTracks.clear();
    emit filteredDetailTracksChanged();
    return;
  }
  const QVariantList& sourceList = m_detailStack.last().trackVariants;
  const QString q = m_detailFilter.trimmed().toLower();
  if (q.isEmpty()) {
    m_filteredDetailTracks = sourceList;
    emit filteredDetailTracksChanged();
    return;
  }
  QVariantList out;
  for (const QVariant& v : sourceList) {
    const QVariantMap m = v.toMap();
    const QString hay = (m.value(QStringLiteral("name")).toString() + QLatin1Char(' ') +
                         m.value(QStringLiteral("singer")).toString() + QLatin1Char(' ') +
                         m.value(QStringLiteral("albumName")).toString()).toLower();
    if (hay.contains(q)) out.append(v);
  }
  m_filteredDetailTracks = out;
  emit filteredDetailTracksChanged();
}

void BrowseController::applyTrackCoverUpdate(const QString& trackId, const QString& picUrl) {
  if (trackId.isEmpty() || picUrl.isEmpty()) return;

  bool searchDirty = false;
  for (int i = 0; i < m_searchTrackModels.size(); ++i) {
    if (m_searchTrackModels[i].id == trackId && m_searchTrackModels[i].picUrl.isEmpty()) {
      m_searchTrackModels[i].picUrl = picUrl;
      m_searchTrackVariants[i] = m_searchTrackModels[i].toVariantMap();
      searchDirty = true;
    }
  }
  if (searchDirty) {
    emit searchTracksChanged();
    rebuildSearchGroups();
  }

  if (!m_detailStack.isEmpty()) {
    DetailFrame& top = m_detailStack.last();
    bool detailDirty = false;
    for (int i = 0; i < top.tracks.size(); ++i) {
      if (top.tracks[i].id == trackId && top.tracks[i].picUrl.isEmpty()) {
        top.tracks[i].picUrl = picUrl;
        top.trackVariants[i] = top.tracks[i].toVariantMap();
        detailDirty = true;
      }
    }
    if (detailDirty) {
      const bool allowHeaderTrackFallback =
          top.kind != QLatin1String("leaderboard") && top.kind != QLatin1String("favorites");
      if (allowHeaderTrackFallback && top.header.value(QStringLiteral("coverImageUrl")).toString().isEmpty()) {
        top.header[QStringLiteral("coverImageUrl")] = CoverImageProvider::makeImageUrl(top.source, picUrl);
        emit detailChanged();
      }
      emit detailTracksChanged();
      rebuildFilteredDetailTracks();
    }
  }
}

} // namespace irisonic
