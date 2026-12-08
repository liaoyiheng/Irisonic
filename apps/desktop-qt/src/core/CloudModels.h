#pragma once

#include "LibraryStore.h"

#include <QDir>
#include <QJsonArray>
#include <QJsonObject>
#include <QSet>
#include <QString>
#include <QUrl>
#include <QUrlQuery>
#include <QVariantList>
#include <QVariantMap>

namespace irisonic::cloud {

inline QString defaultServerUrl() {
  return QStringLiteral("https://irisonic.novelver.xyz");
}

inline QString normalizeServerUrl(const QString& raw) {
  QString text = raw.trimmed();
  if (text.isEmpty()) return defaultServerUrl();
  if (!text.contains(QStringLiteral("://"))) text.prepend(QStringLiteral("https://"));
  const QUrl url(text, QUrl::StrictMode);
  if (!url.isValid() || url.host().isEmpty() || !url.userInfo().isEmpty() || url.hasQuery() || url.hasFragment() ||
      (url.scheme() != QStringLiteral("https") && url.scheme() != QStringLiteral("http"))) return {};
  return url.toString(QUrl::FullyEncoded | QUrl::StripTrailingSlash);
}

inline QString resolveAvatarUrl(const QString& serverUrl, const QString& rawAvatar) {
  const QString trimmed = rawAvatar.trimmed();
  if (trimmed.isEmpty()) return {};
  if (trimmed.startsWith(QStringLiteral("http://"), Qt::CaseInsensitive) ||
      trimmed.startsWith(QStringLiteral("https://"), Qt::CaseInsensitive)) {
    return trimmed;
  }
  const QString base = normalizeServerUrl(serverUrl);
  return trimmed.startsWith(QLatin1Char('/')) ? (base + trimmed) : (base + QLatin1Char('/') + trimmed);
}

inline QUrl buildWsUrl(const QString& serverUrl, const QString& accessToken) {
  QUrl url(normalizeServerUrl(serverUrl));
  url.setScheme(url.scheme().compare(QStringLiteral("http"), Qt::CaseInsensitive) == 0
                    ? QStringLiteral("ws")
                    : QStringLiteral("wss"));
  QString path = url.path();
  while (path.endsWith(QLatin1Char('/'))) path.chop(1);
  url.setPath(path + QStringLiteral("/api/v1/ws"));
  QUrlQuery query;
  query.addQueryItem(QStringLiteral("token"), accessToken);
  url.setQuery(query);
  return url;
}

inline QString resolveLocalFilePath(const QString& rawInput) {
  QString s = rawInput.trimmed();
  if (s.size() >= 2 && s.startsWith(QLatin1Char('"')) && s.endsWith(QLatin1Char('"'))) {
    s = s.mid(1, s.size() - 2);
  }
  return s.startsWith(QStringLiteral("file:"), Qt::CaseInsensitive)
             ? QUrl(s).toLocalFile()
             : QDir::fromNativeSeparators(s);
}

inline QJsonObject canonicalTrackJson(const QVariantMap& trackMap) {
  const MusicTrack track = LibraryStore::trackFromMap(trackMap);
  if (track.id.isEmpty()) return {};
  return QJsonObject::fromVariantMap(LibraryStore::canonicalTrackMap(track));
}

inline QVariantMap hydrateTrackForQml(const QJsonObject& obj) {
  if (obj.isEmpty()) return {};
  const MusicTrack track = LibraryStore::trackFromMap(obj.toVariantMap());
  return track.id.isEmpty() ? obj.toVariantMap() : track.toVariantMap();
}

inline QJsonObject canonicalizeSharePayload(const QVariantMap& payload) {
  QJsonObject obj = QJsonObject::fromVariantMap(payload);
  if (payload.value(QStringLiteral("track")).typeId() == QMetaType::QVariantMap) {
    const QJsonObject t = canonicalTrackJson(payload.value(QStringLiteral("track")).toMap());
    if (!t.isEmpty()) obj.insert(QStringLiteral("track"), t);
  }
  if (payload.value(QStringLiteral("tracks")).typeId() == QMetaType::QVariantList) {
    QJsonArray tracksArr;
    for (const QVariant& item : payload.value(QStringLiteral("tracks")).toList()) {
      const QJsonObject t = canonicalTrackJson(item.toMap());
      if (!t.isEmpty()) tracksArr.append(t);
    }
    obj.insert(QStringLiteral("tracks"), tracksArr);
  }
  return obj;
}

inline QVariantMap hydrateSharePayloadForQml(const QJsonObject& payloadObj) {
  if (payloadObj.value(QStringLiteral("track")).isObject()) {
    return hydrateTrackForQml(payloadObj.value(QStringLiteral("track")).toObject());
  }
  if (payloadObj.contains(QStringLiteral("id")) && payloadObj.contains(QStringLiteral("source"))) {
    return hydrateTrackForQml(payloadObj);
  }
  QVariantMap out = payloadObj.toVariantMap();
  if (payloadObj.value(QStringLiteral("tracks")).isArray()) {
    QVariantList tracks;
    const QJsonArray arr = payloadObj.value(QStringLiteral("tracks")).toArray();
    tracks.reserve(arr.size());
    for (const QJsonValue& v : arr) {
      if (v.isObject()) tracks.append(hydrateTrackForQml(v.toObject()));
    }
    out.insert(QStringLiteral("tracks"), tracks);
  }
  return out;
}

inline QVariantMap mapUser(const QJsonObject& obj, const QString& serverUrl) {
  const QString rawAvatar = obj.contains(QStringLiteral("avatar_url"))
                                ? obj.value(QStringLiteral("avatar_url")).toString()
                                : obj.value(QStringLiteral("avatarUrl")).toString();
  QVariantMap user{
      {QStringLiteral("id"), obj.value(QStringLiteral("id")).toString()},
      {QStringLiteral("username"), obj.value(QStringLiteral("username")).toString()},
      {QStringLiteral("nickname"), obj.value(QStringLiteral("nickname")).toString()},
      {QStringLiteral("avatarUrl"), resolveAvatarUrl(serverUrl, rawAvatar)},
  };
  if (obj.contains(QStringLiteral("role"))) {
    user.insert(QStringLiteral("role"), obj.value(QStringLiteral("role")).toString());
  }
  return user;
}

inline QVariantList mapGroups(const QJsonArray& arr, const QString& serverUrl) {
  QVariantList out;
  out.reserve(arr.size());
  for (const QJsonValue& v : arr) {
    if (!v.isObject()) continue;
    const QJsonObject g = v.toObject();
    QVariantList members;
    const QJsonArray mArr = g.value(QStringLiteral("members")).toArray();
    members.reserve(mArr.size());
    for (const QJsonValue& mv : mArr) {
      if (!mv.isObject()) continue;
      QVariantMap m = mapUser(mv.toObject(), serverUrl);
      m.remove(QStringLiteral("role"));
      members.append(m);
    }
    out.append(QVariantMap{
        {QStringLiteral("id"), g.value(QStringLiteral("id")).toString()},
        {QStringLiteral("name"), g.value(QStringLiteral("name")).toString()},
        {QStringLiteral("description"), g.value(QStringLiteral("description")).toString()},
        {QStringLiteral("members"), members},
    });
  }
  return out;
}

inline QVariantList mapSessions(const QJsonArray& arr) {
  QVariantList out;
  out.reserve(arr.size());
  for (const QJsonValue& v : arr) {
    if (!v.isObject()) continue;
    const QJsonObject s = v.toObject();
    out.append(QVariantMap{
        {QStringLiteral("id"), s.value(QStringLiteral("id")).toString()},
        {QStringLiteral("deviceId"), s.value(QStringLiteral("device_id")).toString()},
        {QStringLiteral("deviceName"), s.value(QStringLiteral("device_name")).toString()},
        {QStringLiteral("platform"), s.value(QStringLiteral("platform")).toString()},
        {QStringLiteral("isCurrent"), s.value(QStringLiteral("is_current")).toBool()},
        {QStringLiteral("lastActiveAt"), s.value(QStringLiteral("last_active_at")).toInteger(0)},
        {QStringLiteral("createdAt"), s.value(QStringLiteral("created_at")).toInteger(0)},
    });
  }
  return out;
}

inline QVariantList mapCloudSources(const QJsonArray& arr,
                                    const QString& activeScriptId,
                                    const QSet<QString>& downloadingIds) {
  QVariantList out;
  out.reserve(arr.size());
  for (const QJsonValue& v : arr) {
    if (!v.isObject()) continue;
    const QJsonObject s = v.toObject();
    const QString id = s.value(QStringLiteral("id")).toString();
    out.append(QVariantMap{
        {QStringLiteral("id"), id},
        {QStringLiteral("name"), s.value(QStringLiteral("name")).toString()},
        {QStringLiteral("version"), s.value(QStringLiteral("version")).toString()},
        {QStringLiteral("description"), s.value(QStringLiteral("description")).toString()},
        {QStringLiteral("author"), s.value(QStringLiteral("author")).toString()},
        {QStringLiteral("scriptHash"), s.value(QStringLiteral("script_hash")).toString()},
        {QStringLiteral("scope"), s.value(QStringLiteral("scope")).toString()},
        {QStringLiteral("updatedAt"), s.value(QStringLiteral("updated_at")).toInteger(0)},
        {QStringLiteral("active"), activeScriptId == (QStringLiteral("cloud_") + id)},
        {QStringLiteral("downloading"), downloadingIds.contains(id)},
    });
  }
  return out;
}

inline QVariantList mapShareConversations(const QJsonArray& arr, const QString& serverUrl) {
  QVariantList entries;
  entries.reserve(arr.size());
  for (const auto& value : arr) {
    const auto obj = value.toObject();
    const auto kind = obj.value(QStringLiteral("kind")).toString();
    const auto id = obj.value(QStringLiteral("id")).toString();
    if (id.isEmpty() || (kind != QStringLiteral("user") && kind != QStringLiteral("group"))) continue;
    const auto latest = obj.value(QStringLiteral("latest")).toObject();
    QVariantMap preview;
    if (!latest.isEmpty()) {
      preview = {
          {QStringLiteral("shareId"), latest.value(QStringLiteral("share_id")).toString()},
          {QStringLiteral("createdAt"), latest.value(QStringLiteral("created_at")).toInteger()},
          {QStringLiteral("direction"), latest.value(QStringLiteral("direction")).toString()},
          {QStringLiteral("title"), latest.value(QStringLiteral("title")).toString()},
          {QStringLiteral("message"), latest.value(QStringLiteral("message")).toString()},
          {QStringLiteral("shareType"), latest.value(QStringLiteral("share_type")).toString()},
      };
    }
    entries.append(QVariantMap{
        {QStringLiteral("key"), kind + QLatin1Char(':') + id},
        {QStringLiteral("group"), kind == QStringLiteral("group")},
        {QStringLiteral("name"), obj.value(QStringLiteral("name")).toString()},
        {QStringLiteral("avatarUrl"), resolveAvatarUrl(serverUrl, obj.value(QStringLiteral("avatar_url")).toString())},
        {QStringLiteral("latest"), preview.isEmpty() ? QVariant{} : QVariant(preview)},
        {QStringLiteral("unreadCount"), obj.value(QStringLiteral("unread_count")).toInt()},
    });
  }
  return entries;
}

inline QVariantMap mapInboxShareItem(const QJsonObject& obj, const QString& serverUrl) {
  QVariantMap sender;
  if (obj.value(QStringLiteral("sender")).isObject()) {
    sender = mapUser(obj.value(QStringLiteral("sender")).toObject(), serverUrl);
    sender.remove(QStringLiteral("role"));
  } else {
    sender = QVariantMap{
        {QStringLiteral("id"), obj.value(QStringLiteral("sender_id")).toString()},
        {QStringLiteral("username"), obj.value(QStringLiteral("sender_username")).toString()},
        {QStringLiteral("nickname"), obj.value(QStringLiteral("sender_nickname")).toString()},
        {QStringLiteral("avatarUrl"), resolveAvatarUrl(serverUrl, obj.value(QStringLiteral("sender_avatar_url")).toString())},
    };
  }
  const QString deliveryId = obj.contains(QStringLiteral("delivery_id"))
                                 ? obj.value(QStringLiteral("delivery_id")).toString()
                                 : obj.value(QStringLiteral("id")).toString();
  return {
      {QStringLiteral("deliveryId"), deliveryId},
      {QStringLiteral("shareId"), obj.value(QStringLiteral("share_id")).toString()},
      {QStringLiteral("shareType"), obj.value(QStringLiteral("share_type")).toString()},
      {QStringLiteral("title"), obj.value(QStringLiteral("title")).toString()},
      {QStringLiteral("message"), obj.value(QStringLiteral("message")).toString()},
      {QStringLiteral("payload"), hydrateSharePayloadForQml(obj.value(QStringLiteral("payload")).toObject())},
      {QStringLiteral("playlistMode"), obj.value(QStringLiteral("playlist_mode")).toString()},
      {QStringLiteral("sender"), sender},
      {QStringLiteral("targetType"), obj.value(QStringLiteral("target_type")).toString()},
      {QStringLiteral("groupId"), obj.value(QStringLiteral("group_id")).toString()},
      {QStringLiteral("groupName"), obj.value(QStringLiteral("group_name")).toString()},
      {QStringLiteral("readAt"), obj.value(QStringLiteral("read_at")).toInteger(0)},
      {QStringLiteral("reactedAt"), obj.value(QStringLiteral("reacted_at")).toInteger(0)},
      {QStringLiteral("createdAt"), obj.value(QStringLiteral("created_at")).toInteger(0)},
  };
}

inline QVariantMap mapSentShareItem(const QJsonObject& obj, const QString& serverUrl) {
  QVariantList recipients;
  const QJsonArray deliveries = obj.value(QStringLiteral("deliveries")).toArray();
  recipients.reserve(deliveries.size());
  for (const QJsonValue& value : deliveries) {
    if (!value.isObject()) continue;
    const QJsonObject delivery = value.toObject();
    QVariantMap user = mapUser(delivery.value(QStringLiteral("recipient")).toObject(), serverUrl);
    user.remove(QStringLiteral("role"));
    recipients.append(QVariantMap{
        {QStringLiteral("deliveryId"), delivery.value(QStringLiteral("delivery_id")).toString()},
        {QStringLiteral("user"), user},
        {QStringLiteral("targetType"), delivery.value(QStringLiteral("target_type")).toString()},
        {QStringLiteral("groupId"), delivery.value(QStringLiteral("group_id")).toString()},
        {QStringLiteral("groupName"), delivery.value(QStringLiteral("group_name")).toString()},
        {QStringLiteral("readAt"), delivery.value(QStringLiteral("read_at")).toInteger(0)},
        {QStringLiteral("reactedAt"), delivery.value(QStringLiteral("reacted_at")).toInteger(0)},
    });
  }
  return {
      {QStringLiteral("shareType"), obj.value(QStringLiteral("share_type")).toString()},
      {QStringLiteral("title"), obj.value(QStringLiteral("title")).toString()},
      {QStringLiteral("message"), obj.value(QStringLiteral("message")).toString()},
      {QStringLiteral("payload"), hydrateSharePayloadForQml(obj.value(QStringLiteral("payload")).toObject())},
      {QStringLiteral("playlistMode"), obj.value(QStringLiteral("playlist_mode")).toString()},
      {QStringLiteral("revokedAt"), obj.value(QStringLiteral("revoked_at")).toInteger(0)},
      {QStringLiteral("revokeDeadline"), obj.value(QStringLiteral("revoke_deadline")).toInteger(0)},
      {QStringLiteral("createdAt"), obj.value(QStringLiteral("created_at")).toInteger(0)},
      {QStringLiteral("recipients"), recipients},
  };
}

inline QVariantList mapShareTimeline(const QJsonArray& arr, const QString& serverUrl) {
  QVariantList items;
  items.reserve(arr.size());
  for (const auto& value : arr) {
    const auto obj = value.toObject();
    const auto id = obj.value(QStringLiteral("share_id")).toString();
    const auto direction = obj.value(QStringLiteral("direction")).toString();
    if (id.isEmpty() || (direction != QStringLiteral("incoming") && direction != QStringLiteral("outgoing"))) continue;
    auto item = direction == QStringLiteral("incoming") ? mapInboxShareItem(obj, serverUrl)
                                                        : mapSentShareItem(obj, serverUrl);
    item.insert(QStringLiteral("shareId"), id);
    item.insert(QStringLiteral("direction"), direction);
    items.append(item);
  }
  return items;
}

inline QVariantMap mapHandoffState(const QJsonObject& obj) {
  if (obj.isEmpty()) return {};
  QVariantList queuePreview;
  const QJsonArray qArr = obj.value(QStringLiteral("queue_preview")).toArray();
  queuePreview.reserve(qArr.size());
  for (const QJsonValue& qv : qArr) {
    if (qv.isObject()) queuePreview.append(hydrateTrackForQml(qv.toObject()));
  }
  return {
      {QStringLiteral("deviceId"), obj.value(QStringLiteral("device_id")).toString()},
      {QStringLiteral("deviceName"), obj.value(QStringLiteral("device_name")).toString()},
      {QStringLiteral("platform"), obj.value(QStringLiteral("platform")).toString()},
      {QStringLiteral("track"), hydrateTrackForQml(obj.value(QStringLiteral("track")).toObject())},
      {QStringLiteral("positionMs"), obj.value(QStringLiteral("position_ms")).toInteger(0)},
      {QStringLiteral("durationMs"), obj.value(QStringLiteral("duration_ms")).toInteger(0)},
      {QStringLiteral("isPlaying"), obj.value(QStringLiteral("is_playing")).toBool()},
      {QStringLiteral("queuePreview"), queuePreview},
      {QStringLiteral("updatedAt"), obj.value(QStringLiteral("updated_at")).toInteger(0)},
  };
}

} // namespace irisonic::cloud
