#pragma once

#include <QHash>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>

namespace irisonic::browse_catalog {

inline QString field(const QVariantMap& item, QLatin1String key) {
  return item.value(key).toString().trimmed();
}

inline QStringList artistCredits(const QVariantMap& track) {
  auto credits = field(track, QLatin1String("singer")).split(QChar(u'、'), Qt::SkipEmptyParts);
  for (auto& credit : credits) credit = credit.trimmed();
  credits.removeAll(QString());
  credits.removeDuplicates();
  return credits;
}

inline QString albumId(const QVariantMap& track) {
  const auto mid = field(track, QLatin1String("albumMid"));
  const auto id = mid.isEmpty() ? field(track, QLatin1String("albumId")) : mid;
  return id == QLatin1String("0") || id == QStringLiteral("空") ? QString() : id;
}

inline QVariantMap groupFromTrack(const QVariantMap& track, bool album, bool local, const QString& artist = {}) {
  const auto title = album ? field(track, QLatin1String("albumName"))
                           : artist.isEmpty() ? field(track, QLatin1String("singer")) : artist;
  if (title.isEmpty()) return {};
  return {{QStringLiteral("title"), title},
          {QStringLiteral("kind"), album ? QStringLiteral("album") : QStringLiteral("artist")},
          {QStringLiteral("source"), !album && local ? QString() : field(track, QLatin1String("source"))},
          {QStringLiteral("id"), album ? albumId(track) : QString()},
          {QStringLiteral("artist"), album ? field(track, QLatin1String("singer")) : QString()},
          {QStringLiteral("local"), local},
          {QStringLiteral("coverImageUrl"), field(track, QLatin1String("coverImageUrl"))}};
}

inline QString groupKey(const QVariantMap& group) {
  const auto source = field(group, QLatin1String("source"));
  const auto id = field(group, QLatin1String("id"));
  const auto title = field(group, QLatin1String("title")).toCaseFolded();
  const auto artist = field(group, QLatin1String("artist")).toCaseFolded();
  const auto separator = QChar(0x001f);
  return id.isEmpty() ? source + separator + title + separator + artist : source + separator + id;
}

inline bool trackMatches(const QVariantMap& track, const QVariantMap& group) {
  const auto source = field(group, QLatin1String("source"));
  if (!source.isEmpty() && field(track, QLatin1String("source")) != source) return false;
  const auto title = field(group, QLatin1String("title"));
  if (field(group, QLatin1String("kind")) == QLatin1String("artist")) {
    return artistCredits(track).contains(title, Qt::CaseInsensitive) ||
           field(track, QLatin1String("singer")).compare(title, Qt::CaseInsensitive) == 0;
  }
  const auto id = field(group, QLatin1String("id"));
  const auto trackId = albumId(track);
  if (!id.isEmpty() && !trackId.isEmpty()) return id == trackId;
  return field(track, QLatin1String("albumName")).compare(title, Qt::CaseInsensitive) == 0 &&
         field(track, QLatin1String("singer")).compare(field(group, QLatin1String("artist")), Qt::CaseInsensitive) == 0;
}

inline QVariantList groups(const QVariantList& tracks, bool albums, bool local, const QString& query) {
  QVariantList result;
  QHash<QString, qsizetype> positions;
  const auto coverKey = QStringLiteral("coverImageUrl");
  for (const auto& item : tracks) {
    const auto track = item.toMap();
    const auto names = albums ? QStringList{field(track, QLatin1String("albumName"))} : artistCredits(track);
    for (const auto& name : names) {
      if (name.isEmpty() || !name.contains(query, Qt::CaseInsensitive)) continue;
      auto group = groupFromTrack(track, albums, local, name);
      const auto key = groupKey(group);
      const auto pos = positions.constFind(key);
      if (pos == positions.cend()) {
        positions.insert(key, result.size());
        result.append(group);
      } else if (!field(group, QLatin1String("coverImageUrl")).isEmpty()) {
        auto existing = result.at(*pos).toMap();
        if (existing.value(coverKey).toString().isEmpty()) {
          existing[coverKey] = group.value(coverKey);
          result[*pos] = existing;
        }
      }
    }
  }
  return result;
}

} // namespace irisonic::browse_catalog
