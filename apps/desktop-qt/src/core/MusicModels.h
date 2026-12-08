#pragma once

#include <QString>
#include <QVariantList>
#include <QVariantMap>
#include <QVector>

namespace irisonic {

struct MusicTrack {
  QString id;           // e.g. "wy_12345"
  QString source;       // "wy" | "tx" | "kw" | "kg" | "mg"
  QString songId;       // raw source songmid / id
  QString name;
  QString singer;
  QString albumName;
  QString albumId;
  QString interval;     // "03:45"
  int durationMs = 0;
  QString picUrl;
  QString hash;         // kg
  QString strMediaMid;  // tx
  QString albumMid;     // tx
  QString copyrightId;  // mg
  QString lrcUrl;       // mg
  QString mrcUrl;       // mg
  QString trcUrl;       // mg
  QVariantList qualitys;
  QVariantMap qualityMap;
  QVariantMap rawJson;  // original SDK item map for toOldMusicInfo parity

  QVariantMap toVariantMap() const;
  static MusicTrack fromSdkJson(const QVariantMap& obj, const QString& fallbackSource);
  static MusicTrack fromVariantMap(const QVariantMap& map);
};

struct SongListCard {
  QString id;
  QString source;
  QString name;
  QString author;
  QString picUrl;      // raw http(s) URL (normalized)
  QString desc;
  QString playCount;
  int total = 0;
  QString time;

  QVariantMap toVariantMap() const;
  static SongListCard fromSdkJson(const QVariantMap& obj, const QString& fallbackSource);
};

struct LyricWord {
  int startMs = 0;
  int durationMs = 0;
  QString text;

  QVariantMap toVariantMap() const;
};

struct LyricLine {
  int timeMs = 0;
  int durationMs = 0;
  QString text;
  QString translation;
  QString romaji;
  bool isCredit = false;
  QVector<LyricWord> words;

  QVariantMap toVariantMap() const;
};

struct UserScriptMeta {
  QString id;
  QString name;
  QString description;
  QString version;
  QString author;
  QString homepage;
  QString sourceUrl; // non-empty if imported from online URL
  QString scriptContent;
  qint64 createdAtMs = 0;

  QVariantMap toVariantMap() const;
  static UserScriptMeta parseHeader(const QString& rawScript, const QString& sourceUrl = {});
};

} // namespace irisonic
