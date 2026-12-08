#include "CatalogService.h"

#include <QHash>
#include <QPointer>
#include <QSet>
#include <QTimer>
#include <QVariantMap>

#include <algorithm>
#include <initializer_list>
#include <memory>

namespace irisonic {
namespace {

constexpr int kShortTimeoutMs = 8000;
constexpr int kDefaultTimeoutMs = 22000;
constexpr int kDetailTimeoutMs = 35000;
constexpr int kSongListSearchPerSource = 10;
constexpr int kMusicSearchMaxPerSource = 20;
constexpr int kRateLimitBackoffMs = 450;

QString cleanString(const QVariant& value) {
  if (!value.isValid() || value.isNull()) return {};
  const auto tid = value.typeId();
  if (tid == QMetaType::QVariantMap || tid == QMetaType::QVariantList) return {};
  QString text = (tid == QMetaType::Double || tid == QMetaType::Float)
                     ? (value.toDouble() == static_cast<double>(static_cast<qint64>(value.toDouble()))
                            ? QString::number(static_cast<qint64>(value.toDouble()))
                            : QString::number(value.toDouble(), 'g', 15))
                     : value.toString();
  text = text.trimmed();
  const QString lower = text.toLower();
  return (text.isEmpty() || lower == QLatin1String("null") || lower == QLatin1String("undefined"))
             ? QString{}
             : text;
}

QString firstString(const QVariantMap& map, std::initializer_list<const char*> keys) {
  for (const char* key : keys) {
    if (const QString found = cleanString(map.value(QLatin1String(key))); !found.isEmpty()) {
      return found;
    }
  }
  return {};
}

QVariantList extractList(const QVariant& decoded) {
  if (decoded.typeId() == QMetaType::QVariantMap) {
    return decoded.toMap().value(QStringLiteral("list")).toList();
  }
  return decoded.typeId() == QMetaType::QVariantList ? decoded.toList() : QVariantList{};
}

QVector<MusicTrack> parseTracks(const QVariant& decoded, const QString& fallbackSource) {
  const QVariantList items = extractList(decoded);
  QVector<MusicTrack> tracks;
  tracks.reserve(items.size());
  QSet<QString> seen;
  for (const QVariant& item : items) {
    if (item.typeId() != QMetaType::QVariantMap) continue;
    MusicTrack track = MusicTrack::fromSdkJson(item.toMap(), fallbackSource);
    if (!track.id.isEmpty() && seen.contains(track.id)) continue;
    if (!track.id.isEmpty()) seen.insert(track.id);
    tracks.append(std::move(track));
  }
  return tracks;
}

QVector<SongListCard> parseSongListCards(const QVariant& decoded, const QString& fallbackSource) {
  const QVariantList items = extractList(decoded);
  QVector<SongListCard> cards;
  cards.reserve(items.size());
  QSet<QString> seen;
  for (const QVariant& item : items) {
    if (item.typeId() != QMetaType::QVariantMap) continue;
    SongListCard card = SongListCard::fromSdkJson(item.toMap(), fallbackSource);
    const QString key = card.id.isEmpty() ? QString{} : (card.source + QLatin1Char(':') + card.id);
    if (key.isEmpty() || seen.contains(key)) continue;
    seen.insert(key);
    cards.append(std::move(card));
  }
  return cards;
}

QVariantList parseTagList(const QVariantList& rawList, const QString& fallbackSource) {
  QVariantList out;
  out.reserve(rawList.size());
  for (const QVariant& item : rawList) {
    const QVariantMap raw = item.toMap();
    const QString id = firstString(raw, {"id"}), name = firstString(raw, {"name"});
    if (id.isEmpty() || name.isEmpty()) continue;
    const QString src = firstString(raw, {"source"}).toLower();
    out.append(QVariantMap{
        {QStringLiteral("id"), id}, {QStringLiteral("name"), name},
        {QStringLiteral("parentId"), firstString(raw, {"parent_id", "parentId"})},
        {QStringLiteral("parentName"), firstString(raw, {"parent_name", "parentName"})},
        {QStringLiteral("source"), src.isEmpty() ? fallbackSource : src}});
  }
  return out;
}

SongListDetail parseSongListDetail(const QVariant& decoded, const QString& fallbackSource,
                                   const QString& fallbackId, bool allowTrackCoverFallback) {
  const QVariantMap root = decoded.toMap();
  const QString src = firstString(root, {"source"}).toLower();
  const QString effectiveSrc = src.isEmpty() ? fallbackSource : src;
  const SongListCard fromInfo = SongListCard::fromSdkJson(root.value(QStringLiteral("info")).toMap(), effectiveSrc);
  const SongListCard fromRoot = SongListCard::fromSdkJson(root, effectiveSrc);
  auto pick = [](const QString& a, const QString& b) { return a.isEmpty() ? b : a; };

  SongListDetail detail;
  detail.source = effectiveSrc;
  detail.id = fallbackId;
  detail.name = pick(fromInfo.name, fromRoot.name);
  detail.author = pick(fromInfo.author, fromRoot.author);
  detail.picUrl = pick(fromInfo.picUrl, fromRoot.picUrl);
  detail.desc = pick(fromInfo.desc, fromRoot.desc);
  detail.playCount = pick(fromInfo.playCount, fromRoot.playCount);
  detail.tracks = parseTracks(decoded, effectiveSrc);
  const int rawTotal = root.value(QStringLiteral("total")).toInt();
  detail.total = rawTotal > 0 ? rawTotal : static_cast<int>(detail.tracks.size());
  if (allowTrackCoverFallback && detail.picUrl.isEmpty()) {
    for (const MusicTrack& t : detail.tracks) {
      if (!t.picUrl.isEmpty()) { detail.picUrl = t.picUrl; break; }
    }
  }
  return detail;
}

template <typename T, typename KeyFn>
QVector<T> interleaveDedupe(const QVector<QVector<T>>& buckets, KeyFn&& keyFn) {
  qsizetype maxLen = 0;
  for (const auto& bucket : buckets) maxLen = std::max(maxLen, bucket.size());
  QSet<QString> seen;
  QVector<T> out;
  for (qsizetype i = 0; i < maxLen; ++i) {
    for (const auto& bucket : buckets) {
      if (i >= bucket.size()) continue;
      const QString key = keyFn(bucket.at(i));
      if (key.isEmpty() || seen.contains(key)) continue;
      seen.insert(key);
      out.append(bucket.at(i));
    }
  }
  return out;
}

QString normalizeSingleSource(const QString& source, const QString& fallback) {
  const QString s = source.trimmed().toLower();
  return (s.isEmpty() || s == QLatin1String("all")) ? fallback : s;
}

QString sdkUnavailableError() { return QStringLiteral("MusicSdkService is not available"); }
bool isRateLimited(const QString& err) { return err.contains(QLatin1String("try max num"), Qt::CaseInsensitive); }
QString catalogError(const QString& err) {
  return isRateLimited(err) ? QStringLiteral("平台接口暂时繁忙，请稍后重试或切换其他平台") : err;
}

void dispatchWithRateLimitRetry(MusicSdkService* sdk, const QPointer<CatalogService>& guard,
                                const QString& action, const QVariantMap& params, int timeoutMs,
                                MusicSdkService::JsonCallback cb, bool retry = true) {
  sdk->dispatchJson(action, params, timeoutMs, [=, cb = std::move(cb)](bool ok, const QVariant& data, const QString& err) mutable {
    if (!guard) return;
    if (!ok && retry && isRateLimited(err)) {
      QTimer::singleShot(kRateLimitBackoffMs, guard.data(), [=, cb = std::move(cb)]() mutable {
        dispatchWithRateLimitRetry(sdk, guard, action, params, timeoutMs, std::move(cb), false);
      });
      return;
    }
    cb(ok, data, catalogError(err));
  });
}

void dispatchSingleSongList(MusicSdkService* sdk, const QPointer<CatalogService>& guard,
                            const QString& action, const QString& src,
                            const QVariantMap& params, CatalogService::SongListsCallback cb) {
  dispatchWithRateLimitRetry(sdk, guard, action, params, kDefaultTimeoutMs,
      [src, cb = std::move(cb)](bool ok, const QVariant& decoded, const QString& err) {
        if (!ok) { cb({}, 0, err); return; }
        const QVector<SongListCard> items = parseSongListCards(decoded, src);
        const int rawTotal = decoded.toMap().value(QStringLiteral("total")).toInt();
        cb(items, rawTotal > 0 ? rawTotal : static_cast<int>(items.size()), {});
      });
}

template <typename T>
QVector<QVector<T>> orderedBuckets(const QStringList& sources, const QHash<QString, QVector<T>>& map) {
  QVector<QVector<T>> out;
  out.reserve(sources.size());
  for (const QString& s : sources) out.append(map.value(s));
  return out;
}

} // namespace

CatalogService::CatalogService(MusicSdkService* sdk, QObject* parent)
    : QObject(parent), m_sdk(sdk) {}

QString CatalogService::defaultSortIdForSource(const QString& source) {
  const QString s = source.trimmed().toLower();
  if (s == QLatin1String("wy")) return QStringLiteral("hot");
  if (s == QLatin1String("tx")) return QStringLiteral("5");
  if (s == QLatin1String("kg")) return QStringLiteral("5");
  if (s == QLatin1String("kw")) return QStringLiteral("new");
  if (s == QLatin1String("mg")) return QStringLiteral("15127315");
  return QStringLiteral("hot");
}

void CatalogService::getSongListSorts(const QString& source, SortsCallback cb) {
  if (!cb) return;
  if (!m_sdk) { cb({}, sdkUnavailableError()); return; }

  const QString effective = normalizeSingleSource(source, QStringLiteral("wy"));
  const QPointer<CatalogService> guard(this);
  m_sdk->dispatchJson(
      QStringLiteral("getSongListSorts"), {{QStringLiteral("source"), effective}}, kShortTimeoutMs,
      [guard, cb = std::move(cb)](bool ok, const QVariant& decoded, const QString& err) {
        if (!guard) return;
        if (!ok) { cb({}, catalogError(err)); return; }
        QVariantList sorts;
        for (const QVariant& item : extractList(decoded)) {
          const QVariantMap m = item.toMap();
          const QString id = firstString(m, {"id"});
          const QString name = firstString(m, {"name"});
          if (id.isEmpty() || name.isEmpty()) continue;
          QVariantMap entry{{QStringLiteral("id"), id}, {QStringLiteral("name"), name}};
          if (const QString tid = firstString(m, {"tid"}); !tid.isEmpty()) entry.insert(QStringLiteral("tid"), tid);
          sorts.append(entry);
        }
        cb(sorts, {});
      });
}

void CatalogService::getSongListTags(const QString& source, TagsCallback cb) {
  if (!cb) return;
  if (!m_sdk) { cb({}, {}, sdkUnavailableError()); return; }

  const QString effective = normalizeSingleSource(source, QStringLiteral("wy"));
  const QPointer<CatalogService> guard(this);
  m_sdk->dispatchJson(
      QStringLiteral("getSongListTags"), {{QStringLiteral("source"), effective}}, kDefaultTimeoutMs,
      [guard, effective, cb = std::move(cb)](bool ok, const QVariant& decoded, const QString& err) {
        if (!guard) return;
        if (!ok) { cb({}, {}, catalogError(err)); return; }
        const QVariantMap root = decoded.toMap();
        const QVariantList hotTags = parseTagList(root.value(QStringLiteral("hotTag")).toList(), effective);
        QVariantList groups;
        for (const QVariant& item : root.value(QStringLiteral("tags")).toList()) {
          const QVariantMap g = item.toMap();
          const QString groupName = firstString(g, {"name"});
          const QVariantList list = parseTagList(g.value(QStringLiteral("list")).toList(), effective);
          if (!groupName.isEmpty() || !list.isEmpty()) {
            groups.append(QVariantMap{{QStringLiteral("name"), groupName}, {QStringLiteral("list"), list}});
          }
        }
        cb(hotTags, groups, {});
      });
}

void CatalogService::getSongList(const QString& source, const QString& sortId,
                                 const QString& tagId, int page, SongListsCallback cb) {
  if (!cb) return;
  if (!m_sdk) { cb({}, 0, sdkUnavailableError()); return; }
  const int safePage = std::max(1, page);
  const QString trimmedTag = tagId.trimmed();
  QString src = source.trimmed().toLower();
  if (src.isEmpty()) src = QStringLiteral("wy");
  if (src == QLatin1String("all")) {
    const QStringList order = {QStringLiteral("wy"), QStringLiteral("tx"), QStringLiteral("kg"),
                               QStringLiteral("kw"), QStringLiteral("mg")};
    aggregateSongLists(
        QStringLiteral("getSongList"), order, 0, true,
        [trimmedTag, safePage](const QString& s) {
          return QVariantMap{{QStringLiteral("source"), s}, {QStringLiteral("sortId"), defaultSortIdForSource(s)},
                             {QStringLiteral("tagId"), trimmedTag}, {QStringLiteral("page"), safePage}};
        },
        QStringLiteral("加载歌单失败"), std::move(cb));
    return;
  }
  const QString effectiveSort = sortId.trimmed().isEmpty() ? defaultSortIdForSource(src) : sortId.trimmed();
  dispatchSingleSongList(
      m_sdk, QPointer<CatalogService>(this), QStringLiteral("getSongList"), src,
      {{QStringLiteral("source"), src}, {QStringLiteral("sortId"), effectiveSort},
       {QStringLiteral("tagId"), trimmedTag}, {QStringLiteral("page"), safePage}},
      std::move(cb));
}

void CatalogService::getSongListDetail(const QString& source, const QString& id, int page, DetailCallback cb) {
  fetchDetail(QStringLiteral("getSongListDetail"), QStringLiteral("id"), source, id, page,
              QStringLiteral("歌单 ID 不能为空"), std::move(cb));
}

void CatalogService::getLeaderboardDetailFull(const QString& source, const QString& bangId, int page, DetailCallback cb) {
  fetchDetail(QStringLiteral("getLeaderboardDetail"), QStringLiteral("bangid"), source, bangId, page,
              QStringLiteral("榜单 ID 不能为空"), std::move(cb));
}

void CatalogService::fetchDetail(const QString& action, const QString& idKey, const QString& source,
                                 const QString& id, int page, const QString& emptyErr, DetailCallback cb) {
  if (!cb) return;
  if (!m_sdk) { cb({}, sdkUnavailableError()); return; }
  const QString trimmedId = id.trimmed();
  if (trimmedId.isEmpty()) { cb({}, emptyErr); return; }
  const QString src = normalizeSingleSource(source, QStringLiteral("wy"));
  const QVariantMap params{{QStringLiteral("source"), src}, {idKey, trimmedId}, {QStringLiteral("page"), std::max(1, page)}};
  const bool allowTrackCoverFallback = (action != QLatin1String("getLeaderboardDetail"));
  dispatchWithRateLimitRetry(m_sdk, QPointer<CatalogService>(this), action, params, kDetailTimeoutMs,
      [src, trimmedId, allowTrackCoverFallback, cb = std::move(cb)](bool ok, const QVariant& decoded, const QString& err) {
        if (!ok) { cb({}, err); return; }
        cb(parseSongListDetail(decoded, src, trimmedId, allowTrackCoverFallback), {});
      });
}

void CatalogService::searchSongList(const QString& source, const QString& keyword, int page,
                                    int limit, SongListsCallback cb) {
  if (!cb) return;
  if (!m_sdk) { cb({}, 0, sdkUnavailableError()); return; }
  const QString q = keyword.trimmed();
  if (q.isEmpty()) { cb({}, 0, {}); return; }
  const int safePage = std::max(1, page);
  const int safeLimit = limit > 0 ? limit : 20;
  QString src = source.trimmed().toLower();
  if (src.isEmpty()) src = QStringLiteral("all");
  if (src == QLatin1String("all")) {
    aggregateSongLists(
        QStringLiteral("searchSongList"), MusicSdkService::onlineSources(), kSongListSearchPerSource, false,
        [q, safePage](const QString& s) {
          return QVariantMap{{QStringLiteral("source"), s}, {QStringLiteral("keyword"), q},
                             {QStringLiteral("page"), safePage}, {QStringLiteral("limit"), kSongListSearchPerSource}};
        },
        QStringLiteral("搜索歌单失败"), std::move(cb));
    return;
  }
  dispatchSingleSongList(
      m_sdk, QPointer<CatalogService>(this), QStringLiteral("searchSongList"), src,
      {{QStringLiteral("source"), src}, {QStringLiteral("keyword"), q},
       {QStringLiteral("page"), safePage}, {QStringLiteral("limit"), safeLimit}},
      std::move(cb));
}

void CatalogService::aggregateSongLists(const QString& action, const QStringList& sources,
                                        int perSourceCap, bool sumTotals,
                                        std::function<QVariantMap(const QString&)> buildParams,
                                        const QString& failMsg, SongListsCallback cb) {
  struct State {
    QHash<QString, QVector<SongListCard>> buckets;
    int remaining = 0, succeeded = 0, totalSum = 0;
    QString lastError;
    SongListsCallback cb;
  };
  auto st = std::make_shared<State>();
  st->remaining = static_cast<int>(sources.size());
  st->cb = std::move(cb);

  const QPointer<CatalogService> guard(this);
  for (const QString& src : sources) {
    m_sdk->dispatchJson(
        action, buildParams(src), kDefaultTimeoutMs,
        [guard, st, src, sources, perSourceCap, sumTotals, failMsg](
            bool ok, const QVariant& decoded, const QString& err) {
          if (!guard) return;
          if (ok) {
            auto cards = parseSongListCards(decoded, src);
            if (perSourceCap > 0 && cards.size() > perSourceCap) cards.resize(perSourceCap);
            if (sumTotals) {
              const int rawTotal = decoded.toMap().value(QStringLiteral("total")).toInt();
              st->totalSum += rawTotal > 0 ? rawTotal : static_cast<int>(cards.size());
            }
            st->buckets.insert(src, std::move(cards));
            ++st->succeeded;
          } else if (!err.isEmpty()) {
            st->lastError = catalogError(err);
          }
          if (--st->remaining > 0 || !st->cb) return;
          if (st->succeeded == 0) {
            st->cb({}, 0, st->lastError.isEmpty() ? failMsg : st->lastError);
            return;
          }
          const auto merged = interleaveDedupe(
              orderedBuckets(sources, st->buckets),
              [](const SongListCard& c) { return c.source + QLatin1Char(':') + c.id; });
          const int total = (sumTotals && st->totalSum > 0) ? st->totalSum : static_cast<int>(merged.size());
          st->cb(merged, total, {});
        });
  }
}

void CatalogService::searchTips(const QString& source, const QString& keyword, TipsCallback cb) {
  if (!cb) return;
  if (!m_sdk) { cb({}, sdkUnavailableError()); return; }

  const QString q = keyword.trimmed();
  if (q.isEmpty()) { cb({}, {}); return; }

  const QString src = normalizeSingleSource(source, QStringLiteral("kw"));
  const QVariantMap params = {{QStringLiteral("source"), src}, {QStringLiteral("keyword"), q}};
  const QPointer<CatalogService> guard(this);
  m_sdk->dispatchJson(
      QStringLiteral("searchTips"), params, kShortTimeoutMs,
      [guard, cb = std::move(cb)](bool ok, const QVariant& decoded, const QString& err) {
        if (!guard) return;
        if (!ok) { cb({}, catalogError(err)); return; }
        QStringList tips;
        QSet<QString> seen;
        for (const QVariant& item : extractList(decoded)) {
          const QString text = cleanString(item);
          if (text.isEmpty() || seen.contains(text)) continue;
          seen.insert(text);
          tips.append(text);
        }
        cb(tips, {});
      });
}

void CatalogService::searchMusicStreaming(const QString& source, const QString& keyword, int page,
                                          int limit, StreamTracksCallback cb) {
  if (!cb) return;
  if (!m_sdk) { cb({}, true, sdkUnavailableError()); return; }

  const QString q = keyword.trimmed();
  if (q.isEmpty()) { cb({}, true, {}); return; }

  const int safePage = std::max(1, page);
  const int safeLimit = limit > 0 ? limit : 30;
  QString src = source.trimmed().toLower();
  if (src.isEmpty()) src = QStringLiteral("all");
  if (src == QLatin1String("all")) {
    searchMusicStreamingAll(q, safePage, safeLimit, std::move(cb));
    return;
  }

  const QVariantMap params = {{QStringLiteral("source"), src}, {QStringLiteral("keyword"), q},
                              {QStringLiteral("page"), safePage}, {QStringLiteral("limit"), safeLimit}};
  const QPointer<CatalogService> guard(this);
  m_sdk->dispatchJson(
      QStringLiteral("searchMusic"), params, kDefaultTimeoutMs,
      [guard, src, cb = std::move(cb)](bool ok, const QVariant& decoded, const QString& err) {
        if (!guard) return;
        if (!ok) { cb({}, true, catalogError(err)); return; }
        cb(parseTracks(decoded, src), true, {});
      });
}

void CatalogService::searchMusicStreamingAll(const QString& keyword, int page, int limit,
                                             StreamTracksCallback cb) {
  struct StreamState {
    QHash<QString, QVector<MusicTrack>> buckets;
    int remaining = 0, succeeded = 0, cap = kMusicSearchMaxPerSource;
    QString lastError;
    StreamTracksCallback cb;
  };
  const QStringList sources = MusicSdkService::onlineSources();
  auto st = std::make_shared<StreamState>();
  st->remaining = static_cast<int>(sources.size());
  st->cap = std::clamp(limit, 1, kMusicSearchMaxPerSource);
  st->cb = std::move(cb);

  const QPointer<CatalogService> guard(this);
  for (const QString& src : sources) {
    const QVariantMap params = {{QStringLiteral("source"), src}, {QStringLiteral("keyword"), keyword},
                                {QStringLiteral("page"), page}, {QStringLiteral("limit"), st->cap}};
    m_sdk->dispatchJson(
        QStringLiteral("searchMusic"), params, kDefaultTimeoutMs,
        [guard, st, src, sources](bool ok, const QVariant& decoded, const QString& err) {
          if (!guard || !st->cb) return;
          if (ok) {
            auto tracks = parseTracks(decoded, src);
            if (tracks.size() > st->cap) tracks.resize(st->cap);
            st->buckets.insert(src, std::move(tracks));
            ++st->succeeded;
          } else if (!err.isEmpty()) {
            st->lastError = catalogError(err);
          }
          const bool finished = (--st->remaining <= 0);
          if (finished && st->succeeded == 0) {
            st->cb({}, true, st->lastError.isEmpty() ? QStringLiteral("搜索失败") : st->lastError);
            return;
          }
          const auto merged = interleaveDedupe(
              orderedBuckets(sources, st->buckets), [](const MusicTrack& t) { return t.id; });
          st->cb(merged, finished, {});
        });
  }
}

} // namespace irisonic
