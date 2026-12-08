#pragma once

#include "MusicModels.h"
#include "MusicSdkService.h"

#include <QObject>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVector>

#include <functional>

namespace irisonic {

struct SongListDetail {
  QString source;
  QString id;
  QString name;
  QString author;
  QString picUrl;
  QString desc;
  QString playCount;
  int total = 0;
  QVector<MusicTrack> tracks;
};

class CatalogService : public QObject {
  Q_OBJECT
public:
  using SortsCallback = std::function<void(const QVariantList& sorts, const QString& error)>;
  using TagsCallback = std::function<void(const QVariantList& hotTags, const QVariantList& tagGroups,
                                          const QString& error)>;
  using SongListsCallback = std::function<void(const QVector<SongListCard>& items, int total,
                                               const QString& error)>;
  using DetailCallback = std::function<void(const SongListDetail& detail, const QString& error)>;
  using TipsCallback = std::function<void(const QStringList& tips, const QString& error)>;
  using StreamTracksCallback = std::function<void(const QVector<MusicTrack>& tracks, bool finished,
                                                  const QString& error)>;

  explicit CatalogService(MusicSdkService* sdk, QObject* parent = nullptr);

  void getSongListSorts(const QString& source, SortsCallback cb);
  void getSongListTags(const QString& source, TagsCallback cb);
  void getSongList(const QString& source, const QString& sortId, const QString& tagId, int page,
                   SongListsCallback cb);
  void getSongListDetail(const QString& source, const QString& id, int page, DetailCallback cb);
  void getLeaderboardDetailFull(const QString& source, const QString& bangId, int page,
                                DetailCallback cb);
  void searchSongList(const QString& source, const QString& keyword, int page, int limit,
                      SongListsCallback cb);
  void searchTips(const QString& source, const QString& keyword, TipsCallback cb);
  void searchMusicStreaming(const QString& source, const QString& keyword, int page, int limit,
                            StreamTracksCallback cb);

  static QString defaultSortIdForSource(const QString& source);

private:
  void fetchDetail(const QString& action, const QString& idKey, const QString& source,
                   const QString& id, int page, const QString& emptyErr, DetailCallback cb);
  void aggregateSongLists(const QString& action, const QStringList& sources, int perSourceCap,
                          bool sumTotals, std::function<QVariantMap(const QString&)> buildParams,
                          const QString& failMsg, SongListsCallback cb);
  void searchMusicStreamingAll(const QString& keyword, int page, int limit,
                               StreamTracksCallback cb);

  MusicSdkService* m_sdk = nullptr;
};

} // namespace irisonic
