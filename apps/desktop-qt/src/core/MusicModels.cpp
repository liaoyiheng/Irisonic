#include "core/MusicModels.h"

#include "core/CoverImageProvider.h"

#include <QDateTime>
#include <QRegularExpression>
#include <QUrl>
#include <QUuid>

#include <initializer_list>

namespace irisonic {

namespace {

QString variantToCleanString(const QVariant& value) {
  if (!value.isValid() || value.isNull()) {
    return {};
  }
  const auto typeId = value.typeId();
  if (typeId == QMetaType::QVariantMap || typeId == QMetaType::QVariantList) {
    return {};
  }
  QString text;
  if (typeId == QMetaType::Double || typeId == QMetaType::Float) {
    const double num = value.toDouble();
    if (num == static_cast<double>(static_cast<qint64>(num))) {
      text = QString::number(static_cast<qint64>(num));
    } else {
      text = QString::number(num, 'g', 15);
    }
  } else {
    text = value.toString();
  }
  text = text.trimmed();
  const QString lower = text.toLower();
  if (text.isEmpty() || lower == QLatin1String("null") || lower == QLatin1String("undefined")) {
    return {};
  }
  return text;
}

QString firstString(const QVariantMap& map, std::initializer_list<const char*> keys) {
  for (const char* key : keys) {
    const QString found = variantToCleanString(map.value(QLatin1String(key)));
    if (!found.isEmpty()) {
      return found;
    }
  }
  return {};
}

QString normalizeCoverUrl(const QString& raw, const QString& source = {}) {
  QString url = raw.trimmed();
  if (url.isEmpty()) {
    return {};
  }
  if (url.startsWith(QLatin1String("//"))) {
    url.prepend(QLatin1String("https:"));
  } else if (url.startsWith(QLatin1String("http://"), Qt::CaseInsensitive) &&
             source != QLatin1String("kg") && source != QLatin1String("kw")) {
    url.replace(0, 7, QStringLiteral("https://"));
  }
  static const QRegularExpression kInvalidQq(
      QStringLiteral(R"(M000(?:null|undefined|0)?\.(?:jpg|jpeg|png)$)"),
      QRegularExpression::CaseInsensitiveOption);
  if (kInvalidQq.match(url).hasMatch()) {
    return {};
  }
  if (!url.startsWith(QLatin1String("http://"), Qt::CaseInsensitive) &&
      !url.startsWith(QLatin1String("https://"), Qt::CaseInsensitive)) {
    return {};
  }
  return url;
}

int parseNonNegativeInt(const QVariantMap& map, std::initializer_list<const char*> keys) {
  for (const char* key : keys) {
    const QVariant val = map.value(QLatin1String(key));
    if (!val.isValid() || val.isNull()) {
      continue;
    }
    bool ok = false;
    const int n = val.toInt(&ok);
    if (ok && n >= 0) {
      return n;
    }
  }
  return 0;
}

int parseIntervalToMs(const QString& interval) {
  const QString trimmed = interval.trimmed();
  if (trimmed.isEmpty()) {
    return 0;
  }
  const QStringList parts = trimmed.split(QLatin1Char(':'));
  if (parts.size() == 2) {
    bool okM = false;
    bool okS = false;
    const int mins = parts[0].toInt(&okM);
    const int secs = parts[1].toInt(&okS);
    if (okM && okS && mins >= 0 && secs >= 0) {
      return (mins * 60 + secs) * 1000;
    }
  } else if (parts.size() == 3) {
    bool okH = false;
    bool okM = false;
    bool okS = false;
    const int hrs = parts[0].toInt(&okH);
    const int mins = parts[1].toInt(&okM);
    const int secs = parts[2].toInt(&okS);
    if (okH && okM && okS && hrs >= 0 && mins >= 0 && secs >= 0) {
      return ((hrs * 3600) + (mins * 60) + secs) * 1000;
    }
  }
  return 0;
}

QString formatDurationMs(int durationMs) {
  if (durationMs <= 0) {
    return {};
  }
  const int totalSeconds = durationMs / 1000;
  const int mins = totalSeconds / 60;
  const int secs = totalSeconds % 60;
  return QStringLiteral("%1:%2")
      .arg(mins, 2, 10, QLatin1Char('0'))
      .arg(secs, 2, 10, QLatin1Char('0'));
}

QString extractSinger(const QVariantMap& obj) {
  const QString direct = firstString(obj, {"singer", "artist", "singerName", "singername"});
  if (!direct.isEmpty()) {
    return direct;
  }
  const QVariantList list = obj.contains(QStringLiteral("ar"))
      ? obj.value(QStringLiteral("ar")).toList()
      : obj.value(QStringLiteral("artists")).toList();
  QStringList names;
  for (const QVariant& item : list) {
    const QString name = firstString(item.toMap(), {"name", "artistName", "singerName"});
    if (!name.isEmpty()) {
      names.append(name);
    }
  }
  return names.join(QStringLiteral("、"));
}

QString fallbackScriptName(const QString& sourceUrl) {
  if (!sourceUrl.trimmed().isEmpty()) {
    const QUrl url(sourceUrl.trimmed());
    const QString fileName = url.fileName().trimmed();
    if (!fileName.isEmpty()) {
      return fileName;
    }
    if (!url.host().isEmpty()) {
      return url.host();
    }
  }
  return QStringLiteral("未命名自定义音源");
}

QString metaOrObjString(const QVariantMap& meta,
                        const QVariantMap& obj,
                        std::initializer_list<const char*> metaKeys,
                        std::initializer_list<const char*> objKeys) {
  const QString fromMeta = firstString(meta, metaKeys);
  return fromMeta.isEmpty() ? firstString(obj, objKeys) : fromMeta;
}

void populateDurationAndQualities(MusicTrack& track,
                                  const QVariantMap& obj,
                                  const QVariantMap& meta) {
  track.interval = firstString(obj, {"interval"});
  if (!track.interval.isEmpty()) {
    track.durationMs = parseIntervalToMs(track.interval);
  }
  if (track.durationMs <= 0) {
    bool ok = false;
    const int explicitMs = obj.value(QStringLiteral("durationMs")).toInt(&ok);
    if (ok && explicitMs > 0) {
      track.durationMs = explicitMs;
    } else {
      const int num = firstString(obj, {"dt", "duration", "DURATION"}).toInt(&ok);
      if (ok && num > 0) {
        track.durationMs = (track.source == QLatin1String("wy") || num > 36000) ? num : num * 1000;
      }
    }
    if (track.interval.isEmpty() && track.durationMs > 0) {
      track.interval = formatDurationMs(track.durationMs);
    }
  }

  if (meta.contains(QStringLiteral("qualitys"))) {
    track.qualitys = meta.value(QStringLiteral("qualitys")).toList();
  } else if (obj.contains(QStringLiteral("qualitys"))) {
    track.qualitys = obj.value(QStringLiteral("qualitys")).toList();
  } else if (obj.contains(QStringLiteral("types"))) {
    track.qualitys = obj.value(QStringLiteral("types")).toList();
  }

  if (meta.contains(QStringLiteral("_qualitys"))) {
    track.qualityMap = meta.value(QStringLiteral("_qualitys")).toMap();
  } else if (obj.contains(QStringLiteral("_qualitys"))) {
    track.qualityMap = obj.value(QStringLiteral("_qualitys")).toMap();
  } else if (obj.contains(QStringLiteral("_types"))) {
    track.qualityMap = obj.value(QStringLiteral("_types")).toMap();
  }
}

} // namespace

QVariantMap MusicTrack::toVariantMap() const {
  const QString coverImageUrl = picUrl.isEmpty()
      ? QString{}
      : CoverImageProvider::makeImageUrl(source, picUrl);
  return {
      {QStringLiteral("id"), id},
      {QStringLiteral("source"), source},
      {QStringLiteral("songId"), songId},
      {QStringLiteral("name"), name},
      {QStringLiteral("singer"), singer},
      {QStringLiteral("albumName"), albumName},
      {QStringLiteral("albumId"), albumId},
      {QStringLiteral("interval"), interval},
      {QStringLiteral("durationMs"), durationMs},
      {QStringLiteral("picUrl"), picUrl},
      {QStringLiteral("coverImageUrl"), coverImageUrl},
      {QStringLiteral("hash"), hash},
      {QStringLiteral("strMediaMid"), strMediaMid},
      {QStringLiteral("albumMid"), albumMid},
      {QStringLiteral("copyrightId"), copyrightId},
      {QStringLiteral("lrcUrl"), lrcUrl},
      {QStringLiteral("mrcUrl"), mrcUrl},
      {QStringLiteral("trcUrl"), trcUrl},
      {QStringLiteral("qualitys"), qualitys},
      {QStringLiteral("qualityMap"), qualityMap},
      {QStringLiteral("rawJson"), rawJson},
  };
}

MusicTrack MusicTrack::fromSdkJson(const QVariantMap& obj, const QString& fallbackSource) {
  MusicTrack track;
  track.rawJson = obj;

  const QVariantMap meta = obj.value(QStringLiteral("meta")).toMap();
  track.source = firstString(obj, {"source"}).toLower();
  if (track.source.isEmpty()) {
    track.source = fallbackSource.trimmed().isEmpty()
        ? QStringLiteral("wy")
        : fallbackSource.trimmed().toLower();
  }

  track.songId = firstString(meta, {"songId", "id"});
  if (track.songId.isEmpty()) {
    track.songId = firstString(obj, {"songmid", "songId", "rid", "copyrightId", "hash", "id"});
    const QString prefix = track.source + QLatin1Char('_');
    if (track.songId.startsWith(prefix)) {
      track.songId = track.songId.mid(prefix.size());
    }
  }
  track.id = firstString(obj, {"id"});
  if (track.id.isEmpty() && !track.songId.isEmpty()) {
    track.id = track.source + QLatin1Char('_') + track.songId;
  }

  track.name = firstString(obj, {"name", "songname", "title"});
  track.singer = extractSinger(obj);
  track.albumName = metaOrObjString(meta, obj, {"albumName"}, {"albumName", "albumname", "album"});
  track.albumId = metaOrObjString(meta, obj, {"albumId"}, {"albumId", "albumid"});
  track.hash = metaOrObjString(meta, obj, {"hash"}, {"hash"});
  track.strMediaMid = metaOrObjString(meta, obj, {"strMediaMid"}, {"strMediaMid", "strMediaId"});
  track.albumMid = metaOrObjString(meta, obj, {"albumMid"}, {"albumMid", "albummid"});
  track.copyrightId = metaOrObjString(meta, obj, {"copyrightId"}, {"copyrightId"});
  track.lrcUrl = metaOrObjString(meta, obj, {"lrcUrl"}, {"lrcUrl"});
  track.mrcUrl = metaOrObjString(meta, obj, {"mrcUrl"}, {"mrcUrl"});
  track.trcUrl = metaOrObjString(meta, obj, {"trcUrl"}, {"trcUrl"});

  const QString rawPic = metaOrObjString(
      meta, obj, {"picUrl", "img", "albumPic", "coverUrl"},
      {"picUrl", "img", "albumPic", "coverUrl", "pic", "imgurl", "imgUrl"});
  track.picUrl = normalizeCoverUrl(rawPic, track.source);
  if (track.picUrl.isEmpty() && track.source == QLatin1String("tx") && !track.albumMid.isEmpty()) {
    static const QRegularExpression kAlphaNum(QStringLiteral(R"(^[A-Za-z0-9]+$)"));
    if (kAlphaNum.match(track.albumMid).hasMatch()) {
      track.picUrl = QStringLiteral("https://y.gtimg.cn/music/photo_new/T002R500x500M000%1.jpg")
                         .arg(track.albumMid);
    }
  }

  populateDurationAndQualities(track, obj, meta);
  return track;
}

MusicTrack MusicTrack::fromVariantMap(const QVariantMap& map) {
  if (map.isEmpty()) {
    return {};
  }
  if (!map.contains(QStringLiteral("songId")) &&
      map.value(QStringLiteral("meta")).typeId() == QMetaType::QVariantMap) {
    return fromSdkJson(map, firstString(map, {"source"}));
  }

  MusicTrack track;
  track.rawJson = map.value(QStringLiteral("rawJson")).toMap();
  const QVariantMap rawMeta = track.rawJson.value(QStringLiteral("meta")).toMap();

  track.source = firstString(map, {"source"}).toLower();
  if (track.source.isEmpty()) {
    track.source = firstString(track.rawJson, {"source"}).toLower();
  }
  if (track.source.isEmpty()) {
    track.source = QStringLiteral("wy");
  }

  track.songId = firstString(map, {"songId", "songmid"});
  if (track.songId.isEmpty()) {
    track.songId = firstString(rawMeta, {"songId", "id"});
  }
  track.id = firstString(map, {"id"});
  if (track.id.isEmpty() && !track.songId.isEmpty()) {
    track.id = track.source + QLatin1Char('_') + track.songId;
  } else if (track.songId.isEmpty() && !track.id.isEmpty()) {
    const QString prefix = track.source + QLatin1Char('_');
    track.songId = track.id.startsWith(prefix) ? track.id.mid(prefix.size()) : track.id;
  }

  track.name = firstString(map, {"name", "songname", "title"});
  track.singer = extractSinger(map);
  track.albumName = firstString(map, {"albumName", "albumname", "album"});
  track.albumId = firstString(map, {"albumId", "albumid"});
  track.hash = firstString(map, {"hash"});
  track.strMediaMid = firstString(map, {"strMediaMid", "strMediaId"});
  track.albumMid = firstString(map, {"albumMid", "albummid"});
  track.copyrightId = firstString(map, {"copyrightId"});
  track.lrcUrl = firstString(map, {"lrcUrl"});
  track.mrcUrl = firstString(map, {"mrcUrl"});
  track.trcUrl = firstString(map, {"trcUrl"});
  track.picUrl = normalizeCoverUrl(
      firstString(map, {"picUrl", "img", "albumPic", "coverUrl"}), track.source);

  track.interval = firstString(map, {"interval"});
  track.durationMs = parseNonNegativeInt(map, {"durationMs"});
  if (track.durationMs <= 0 && !track.interval.isEmpty()) {
    track.durationMs = parseIntervalToMs(track.interval);
  }
  if (track.interval.isEmpty() && track.durationMs > 0) {
    track.interval = formatDurationMs(track.durationMs);
  }

  track.qualitys = map.contains(QStringLiteral("qualitys"))
      ? map.value(QStringLiteral("qualitys")).toList()
      : map.value(QStringLiteral("types")).toList();
  if (map.contains(QStringLiteral("qualityMap"))) {
    track.qualityMap = map.value(QStringLiteral("qualityMap")).toMap();
  } else if (map.contains(QStringLiteral("_qualitys"))) {
    track.qualityMap = map.value(QStringLiteral("_qualitys")).toMap();
  } else {
    track.qualityMap = map.value(QStringLiteral("_types")).toMap();
  }
  return track;
}

QVariantMap SongListCard::toVariantMap() const {
  const QString coverImageUrl = picUrl.isEmpty()
      ? QString{}
      : CoverImageProvider::makeImageUrl(source, picUrl);
  return {
      {QStringLiteral("id"), id},
      {QStringLiteral("source"), source},
      {QStringLiteral("name"), name},
      {QStringLiteral("author"), author},
      {QStringLiteral("picUrl"), picUrl},
      {QStringLiteral("coverImageUrl"), coverImageUrl},
      {QStringLiteral("desc"), desc},
      {QStringLiteral("playCount"), playCount},
      {QStringLiteral("total"), total},
      {QStringLiteral("time"), time},
  };
}

SongListCard SongListCard::fromSdkJson(const QVariantMap& obj, const QString& fallbackSource) {
  SongListCard card;
  card.source = firstString(obj, {"source"}).toLower();
  if (card.source.isEmpty()) {
    card.source = fallbackSource.trimmed().isEmpty()
        ? QStringLiteral("wy")
        : fallbackSource.trimmed().toLower();
  }
  card.id = firstString(obj, {"id", "tid", "dissid", "specialid"});
  card.name = firstString(obj, {"name", "title"});
  card.author = firstString(obj, {"author", "creator", "nickname"});
  if (card.author.isEmpty()) {
    const QVariantMap creator = obj.value(QStringLiteral("creator")).toMap();
    card.author = firstString(creator, {"nickname", "name"});
  }
  const QString rawPic = firstString(obj, {"img", "picUrl", "coverImgUrl", "coverImg", "pic", "coverUrl"});
  card.picUrl = normalizeCoverUrl(rawPic, card.source);
  card.desc = firstString(obj, {"desc", "description"});
  card.playCount = firstString(obj, {"play_count", "playCount", "playcount"});
  card.total = parseNonNegativeInt(obj, {"total", "trackCount", "song_count"});
  card.time = firstString(obj, {"time", "createTime", "updateTime"});
  return card;
}

QVariantMap LyricWord::toVariantMap() const {
  return {
      {QStringLiteral("startMs"), startMs},
      {QStringLiteral("durationMs"), durationMs},
      {QStringLiteral("text"), text},
  };
}

QVariantMap LyricLine::toVariantMap() const {
  QVariantList wordList;
  wordList.reserve(words.size());
  for (const LyricWord& word : words) {
    wordList.append(word.toVariantMap());
  }
  return {
      {QStringLiteral("timeMs"), timeMs},
      {QStringLiteral("durationMs"), durationMs},
      {QStringLiteral("text"), text},
      {QStringLiteral("translation"), translation},
      {QStringLiteral("romaji"), romaji},
      {QStringLiteral("isCredit"), isCredit},
      {QStringLiteral("words"), wordList},
  };
}

QVariantMap UserScriptMeta::toVariantMap() const {
  return {
      {QStringLiteral("id"), id},
      {QStringLiteral("name"), name},
      {QStringLiteral("description"), description},
      {QStringLiteral("version"), version},
      {QStringLiteral("author"), author},
      {QStringLiteral("homepage"), homepage},
      {QStringLiteral("sourceUrl"), sourceUrl},
      {QStringLiteral("createdAtMs"), createdAtMs},
      {QStringLiteral("isOnline"), !sourceUrl.isEmpty()},
  };
}

UserScriptMeta UserScriptMeta::parseHeader(const QString& rawScript, const QString& sourceUrl) {
  UserScriptMeta meta;
  meta.id = QStringLiteral("script_") + QUuid::createUuid().toString(QUuid::Id128).left(12);
  meta.sourceUrl = sourceUrl.trimmed();
  meta.scriptContent = rawScript;
  meta.createdAtMs = QDateTime::currentMSecsSinceEpoch();

  static const QRegularExpression kBlockComment(QStringLiteral(R"(/\*[\s\S]*?\*/)"));
  const QRegularExpressionMatch blockMatch = kBlockComment.match(rawScript);
  const QString headerScope = blockMatch.hasMatch()
      ? blockMatch.captured(0)
      : rawScript.left(4096);

  static const QRegularExpression kTagRe(
      QStringLiteral(R"(^\s*(?:\*|//)?\s*@(name|description|version|author|homepage)\s+(.+?)\s*$)"),
      QRegularExpression::CaseInsensitiveOption | QRegularExpression::MultilineOption);

  auto it = kTagRe.globalMatch(headerScope);
  while (it.hasNext()) {
    const QRegularExpressionMatch m = it.next();
    const QString tag = m.captured(1).toLower();
    const QString val = m.captured(2).trimmed();
    if (val.isEmpty()) {
      continue;
    }
    if (tag == QLatin1String("name") && meta.name.isEmpty()) {
      meta.name = val;
    } else if (tag == QLatin1String("description") && meta.description.isEmpty()) {
      meta.description = val;
    } else if (tag == QLatin1String("version") && meta.version.isEmpty()) {
      meta.version = val;
    } else if (tag == QLatin1String("author") && meta.author.isEmpty()) {
      meta.author = val;
    } else if (tag == QLatin1String("homepage") && meta.homepage.isEmpty()) {
      meta.homepage = val;
    }
  }

  if (meta.name.isEmpty()) {
    meta.name = fallbackScriptName(meta.sourceUrl);
  }
  return meta;
}

} // namespace irisonic
