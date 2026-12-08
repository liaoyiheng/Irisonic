#include "CloudService.h"

#include "CloudModels.h"
#include "LibraryStore.h"
#include "../app/AppController.h"

#include <QDateTime>
#include <QJsonArray>
#include <QJsonObject>
#include <QPair>
#include <QTimer>
#include <QUrl>

#include <algorithm>
#include <cmath>
#include <utility>

namespace irisonic {
namespace {

constexpr int kMaxHandoffQueuePreview = 20;
constexpr qint64 kMinHandoffReportGapMs = 1500;
constexpr qint64 kHandoffSameTrackDeltaMs = 3000;

const auto kShareDirectory = QStringLiteral("/api/v1/shares/conversations");
const auto kLegacyShareTimeline = QStringLiteral("/api/v1/shares/timeline");

QString encodedId(const QString& id) { return QString::fromLatin1(QUrl::toPercentEncoding(id)); }

QString scopedShareTimeline(const QString& key) {
  const auto separator = key.indexOf(QLatin1Char(':'));
  return kShareDirectory + QLatin1Char('/') + key.left(separator) + QLatin1Char('/') +
      encodedId(key.mid(separator + 1)) + QStringLiteral("/timeline");
}

QString shareKey(const QVariant& entry) { return entry.toMap().value(QStringLiteral("key")).toString(); }

QStringList shareAnchorKeys(const QVariantMap& item) {
  const auto groupKey = [](const QVariantMap& delivery) {
    const auto id = delivery.value(QStringLiteral("groupId")).toString();
    return id.isEmpty() ? QString{} : QStringLiteral("group:") + id;
  };
  const auto userKey = [](const QVariantMap& person) {
    const auto id = person.value(QStringLiteral("id")).toString();
    return id.isEmpty() ? QString{} : QStringLiteral("user:") + id;
  };
  if (item.value(QStringLiteral("direction")).toString() == QStringLiteral("incoming")) {
    const auto group = groupKey(item);
    return {group.isEmpty() ? userKey(item.value(QStringLiteral("sender")).toMap()) : group};
  }
  QStringList keys;
  for (const auto& value : item.value(QStringLiteral("recipients")).toList()) {
    const auto delivery = value.toMap();
    const auto group = groupKey(delivery);
    keys.append(group.isEmpty() ? userKey(delivery.value(QStringLiteral("user")).toMap()) : group);
  }
  return keys;
}

} // namespace

void CloudService::resolveFirstLoginMerge(const QString& strategy) {
  if (!m_loggedIn || !m_mergePromptOpen || m_syncing) return;
  const QString normalized = strategy.trimmed().toLower();
  if (normalized != QStringLiteral("merge") && normalized != QStringLiteral("cloud_wins") &&
      normalized != QStringLiteral("local_wins")) return;
  const auto localItems = m_libraryStore && normalized != QStringLiteral("cloud_wins")
      ? QJsonArray::fromVariantList(m_libraryStore->exportSyncItems()) : QJsonArray{};

  m_syncing = true;
  m_syncStatus = QStringLiteral("syncing");
  emit syncStateChanged();

  const QJsonObject body{
      {QStringLiteral("strategy"), normalized},
      {QStringLiteral("items"), localItems},
  };
  m_api.requestJson(
      QStringLiteral("POST"), QStringLiteral("/api/v1/sync/merge"), body, true,
      [this](bool ok, int, const QJsonObject& json, const QString& err) {
        m_syncing = false;
        if (!ok || !json.value(QStringLiteral("items")).isArray() || !json.value(QStringLiteral("cursor")).isDouble()) {
          m_syncStatus = QStringLiteral("error");
          emit syncStateChanged();
          emit statusNotice(err.isEmpty() ? QStringLiteral("首次曲库合并响应无效") : err, true);
          return;
        }
        auto items = json.value(QStringLiteral("items")).toArray().toVariantList();
        items.append(m_pendingMutations);
        if (m_libraryStore) m_libraryStore->applySyncItems(items, true);
        m_syncCursor = std::max<qint64>(m_syncCursor, json.value(QStringLiteral("cursor")).toInteger(0));
        m_lastSyncedAt = QDateTime::currentMSecsSinceEpoch();
        m_initialSyncDone = true;
        m_mergePromptOpen = false;
        m_localItemCountForMerge = 0;
        saveSession();
        emit mergePromptChanged();
        finishSync(true);
        emit statusNotice(QStringLiteral("云端曲库同步完成"), false);
      });
}

void CloudService::syncNow() {
  if (!m_loggedIn || m_mergePromptOpen || m_syncing) return;
  m_syncing = true;
  m_syncStatus = QStringLiteral("syncing");
  emit syncStateChanged();
  if (m_pendingMutations.isEmpty()) pullIncrementalSync();
  else pushPendingMutations();
}

void CloudService::onLocalSyncMutation(const QString& entityType, const QString& entityId,
                                       const QVariantMap& payload, bool deleted) {
  if ((!m_loggedIn && !m_initialSyncDone) || (m_mergePromptOpen && !m_syncing)) return;
  const qint64 now = QDateTime::currentMSecsSinceEpoch();
  const QVariantMap entry{
      {QStringLiteral("entity_type"), entityType},
      {QStringLiteral("entity_id"), entityId},
      {QStringLiteral("payload"), payload},
      {QStringLiteral("deleted"), deleted},
      {QStringLiteral("updated_at"), now},
  };

  bool replaced = false;
  for (QVariant& existing : m_pendingMutations) {
    const QVariantMap m = existing.toMap();
    if (m.value(QStringLiteral("entity_type")).toString() == entityType &&
        m.value(QStringLiteral("entity_id")).toString() == entityId) {
      existing = entry;
      replaced = true;
      break;
    }
  }
  if (!replaced) m_pendingMutations.append(entry);
  saveSession();
  m_syncPushTimer->start();
}

void CloudService::pushPendingMutations() {
  const QVariantList batch = m_pendingMutations;
  const QJsonObject body{{QStringLiteral("mutations"), QJsonArray::fromVariantList(batch)}};
  m_api.requestJson(QStringLiteral("POST"), QStringLiteral("/api/v1/sync/push"), body, true,
                    [this, batch](bool ok, int, const QJsonObject&, const QString&) {
                      if (!ok) { finishSync(false); return; }
                      m_pendingMutations.removeIf([&batch](const QVariant& pending) { return batch.contains(pending); });
                      saveSession();
                      // The push cursor may include changes this device has yet to pull.
                      pullIncrementalSync();
                    });
}

void CloudService::pullIncrementalSync() {
  const QString path = QStringLiteral("/api/v1/sync/pull?since=%1").arg(m_syncCursor);
  m_api.requestJson(QStringLiteral("GET"), path, {}, true,
                    [this](bool ok, int, const QJsonObject& json, const QString&) {
                      if (!ok) { finishSync(false); return; }
                      auto items = json.value(QStringLiteral("items")).toArray().toVariantList();
                      QSet<QPair<QString, QString>> pendingKeys;
                      const auto key = [](const QVariant& item) {
                        const auto map = item.toMap();
                        return qMakePair(map.value(QStringLiteral("entity_type")).toString(),
                                         map.value(QStringLiteral("entity_id")).toString());
                      };
                      for (const auto& pending : m_pendingMutations) pendingKeys.insert(key(pending));
                      items.removeIf([&](const QVariant& item) { return pendingKeys.contains(key(item)); });
                      if (m_libraryStore) m_libraryStore->applySyncItems(items);
                      m_syncCursor = std::max(m_syncCursor, json.value(QStringLiteral("cursor")).toInteger());
                      m_lastSyncedAt = QDateTime::currentMSecsSinceEpoch();
                      m_initialSyncDone = true;
                      saveSession();
                      finishSync(true);
                    });
}

void CloudService::finishSync(bool ok) {
  m_syncing = false;
  m_syncStatus = ok ? QStringLiteral("synced") : QStringLiteral("error");
  emit syncStateChanged();
  if (std::exchange(m_syncRequested, false) || (ok && !m_pendingMutations.isEmpty())) m_syncPushTimer->start();
}

void CloudService::refreshGroups() {
  if (!m_loggedIn) return;
  m_api.requestJson(QStringLiteral("GET"), QStringLiteral("/api/v1/groups"), {}, true,
                    [this](bool ok, int, const QJsonObject& json, const QString&) {
                      if (!ok) return;
                      m_userGroups = cloud::mapGroups(json.value(QStringLiteral("groups")).toArray(), m_serverUrl);
                      emit groupsChanged();
                    });
}

void CloudService::refreshShares() {
  if (!m_loggedIn) return;
  if (m_shareApi == ShareApi::Legacy) refreshActiveSharePage();
  else refreshShareConversations();
}

void CloudService::refreshShareConversations() {
  if (m_shareDirectoryBusy) { m_shareDirectoryPending = true; return; }
  m_shareDirectoryBusy = true;
  emit shareTimelineStateChanged();
  const auto session = m_shareSessionGeneration;
  m_api.requestJson(QStringLiteral("GET"), kShareDirectory, {}, true,
      [this, session](bool ok, int status, const QJsonObject& json, const QString& error) {
        if (session != m_shareSessionGeneration) return;
        m_shareDirectoryBusy = false;
        const bool rerun = std::exchange(m_shareDirectoryPending, false);
        if (m_shareApi == ShareApi::Unknown && (status == 404 || status == 405 || status == 501)) {
          m_shareApi = ShareApi::Legacy;
          emit shareConversationsChanged();
        } else if (ok && json.value(QStringLiteral("items")).isArray()) {
          auto entries = cloud::mapShareConversations(json.value(QStringLiteral("items")).toArray(), m_serverUrl);
          const bool changed = m_shareApi != ShareApi::Conversations || entries != m_shareConversations;
          m_shareApi = ShareApi::Conversations;
          m_shareConversations = std::move(entries);
          updateUnreadShares(json.value(QStringLiteral("unread_count")).toInt());
          if (changed) emit shareConversationsChanged();
        } else if (m_shareApi == ShareApi::Unknown) {
          m_pendingShareAnchor.clear();
          emit statusNotice(error.isEmpty() ? QStringLiteral("加载分享会话失败") : error, true);
        }
        const auto anchor = std::exchange(m_pendingShareAnchor, {});
        if (m_shareApi == ShareApi::Conversations && !hasShareConversation(m_shareConversationKey)) {
          ++m_sharePageGeneration;
          ++m_shareViewGeneration;
          m_shareConversationKey = m_shareConversations.isEmpty() ? QString{} : shareKey(m_shareConversations.first());
          m_shareTimelineCursor.clear();
          m_shareTimelineBusy = m_shareRefreshPending = m_shareTimelineDetached = false;
          setShareTimeline({});
        }
        if (!anchor.isEmpty() && m_shareApi == ShareApi::Conversations) resolveShareAnchor(anchor);
        else if (!anchor.isEmpty() && m_shareApi == ShareApi::Legacy) requestSharePage(SharePage::Around, anchor);
        else refreshActiveSharePage();
        emit shareTimelineStateChanged();
        if (rerun && m_shareApi != ShareApi::Legacy) refreshShareConversations();
      });
}

bool CloudService::hasShareConversation(const QString& key) const {
  return std::any_of(m_shareConversations.cbegin(), m_shareConversations.cend(),
                     [&key](const QVariant& entry) { return shareKey(entry) == key; });
}

void CloudService::refreshActiveSharePage() {
  if (m_shareTimelineBusy) { m_shareRefreshPending = true; return; }
  requestSharePage(SharePage::Refresh);
}

void CloudService::selectShareConversation(const QString& key) {
  if (!m_loggedIn || m_shareApi != ShareApi::Conversations || !hasShareConversation(key)) return;
  if (key != m_shareConversationKey) {
    m_shareConversationKey = key;
    m_shareTimelineCursor.clear();
    m_shareTimelineDetached = false;
    setShareTimeline({});
  }
  showLatestShares();
}

void CloudService::showLatestShares() {
  m_pendingShareAnchor.clear();
  requestSharePage(SharePage::Latest);
}

void CloudService::loadOlderShares() {
  if (!shareTimelineBusy() && shareTimelineHasOlder()) requestSharePage(SharePage::Older);
}

void CloudService::openShareTimelineAround(const QString& shareId) {
  const auto anchor = shareId.trimmed();
  if (!m_loggedIn || anchor.isEmpty()) return;
  if (m_shareApi == ShareApi::Legacy) {
    requestSharePage(SharePage::Around, anchor);
    return;
  }
  ++m_sharePageGeneration;
  m_shareTimelineBusy = m_shareRefreshPending = false;
  m_pendingShareAnchor = anchor;
  if (!m_shareDirectoryBusy) refreshShareConversations();
  else emit shareTimelineStateChanged();
}

void CloudService::resolveShareAnchor(const QString& anchor) {
  const auto generation = ++m_sharePageGeneration;
  m_shareTimelineBusy = true;
  emit shareTimelineStateChanged();
  m_api.requestJson(QStringLiteral("GET"), kLegacyShareTimeline + QStringLiteral("?around=") + encodedId(anchor), {}, true,
      [this, anchor, generation](bool ok, int, const QJsonObject& json, const QString& error) {
        if (generation != m_sharePageGeneration) return;
        QStringList keys;
        for (const auto& item : cloud::mapShareTimeline(json.value(QStringLiteral("items")).toArray(), m_serverUrl)) {
          const auto row = item.toMap();
          if (row.value(QStringLiteral("shareId")).toString() == anchor) { keys = shareAnchorKeys(row); break; }
        }
        QString target;
        if (ok) {
          for (const auto& entry : std::as_const(m_shareConversations)) {
            const auto key = shareKey(entry);
            if (!keys.contains(key)) continue;
            if (target.isEmpty() || key == m_shareConversationKey) target = key;
          }
        }
        if (!target.isEmpty()) { requestSharePage(SharePage::Around, anchor, target); return; }
        emit statusNotice(error.isEmpty() ? QStringLiteral("无法定位分享会话") : error, true);
        finishSharePage();
      });
}

qint64 CloudService::shareServerNow() const {
  return m_shareClock.isValid() ? m_shareClockBase + m_shareClock.elapsed() : QDateTime::currentMSecsSinceEpoch();
}

void CloudService::requestSharePage(SharePage page, const QString& anchor, const QString& targetKey) {
  if (!m_loggedIn || m_shareApi == ShareApi::Unknown) return;
  const bool scoped = m_shareApi == ShareApi::Conversations;
  const auto key = targetKey.isEmpty() ? m_shareConversationKey : targetKey;
  if (scoped && key.isEmpty()) return;
  QString path = scoped ? scopedShareTimeline(key) : kLegacyShareTimeline;
  if (page == SharePage::Older) path += QStringLiteral("?before=") + encodedId(m_shareTimelineCursor);
  if (page == SharePage::Around) path += QStringLiteral("?around=") + encodedId(anchor);
  const auto generation = ++m_sharePageGeneration;
  if (page == SharePage::Latest || page == SharePage::Around) ++m_shareViewGeneration;
  m_shareTimelineBusy = true;
  emit shareTimelineStateChanged();
  m_api.requestJson(QStringLiteral("GET"), path, {}, true,
      [this, page, anchor, key, scoped, generation](bool ok, int, const QJsonObject& json, const QString& error) {
        if (generation != m_sharePageGeneration) return;
        if (scoped && !hasShareConversation(key)) { finishSharePage(); return; }
        if (ok && json.value(QStringLiteral("items")).isArray()) {
          const auto now = json.value(QStringLiteral("server_time")).toInteger();
          if (now > 0) { m_shareClockBase = now; m_shareClock.start(); }
          m_shareConversationKey = key;
          const auto items = cloud::mapShareTimeline(json.value(QStringLiteral("items")).toArray(), m_serverUrl);
          const bool hasNewer = scoped ? json.value(QStringLiteral("has_newer")).toBool() : page == SharePage::Around;
          applySharePage(page, items, json.value(QStringLiteral("next_cursor")).toString(), hasNewer);
          if (!scoped) updateUnreadShares(json.value(QStringLiteral("unread_count")).toInt());
          if (page == SharePage::Latest || page == SharePage::Around) emit shareTimelinePositionRequested(anchor);
        } else if (page != SharePage::Refresh || m_shareTimeline.isEmpty()) {
          emit statusNotice(error.isEmpty() ? QStringLiteral("加载分享时间线失败") : error, true);
        }
        finishSharePage();
      });
}

void CloudService::finishSharePage() {
  m_shareTimelineBusy = false;
  emit shareTimelineStateChanged();
  if (std::exchange(m_shareRefreshPending, false)) refreshActiveSharePage();
}

void CloudService::applySharePage(SharePage page, const QVariantList& items, const QString& cursor, bool hasNewer) {
  QVariantList chronological = items;
  std::reverse(chronological.begin(), chronological.end());
  if (page == SharePage::Around || page == SharePage::Latest ||
      (page == SharePage::Refresh && (m_shareTimeline.isEmpty() || chronological.isEmpty()))) {
    m_shareTimelineDetached = hasNewer;
    m_shareTimelineCursor = cursor;
    setShareTimeline(chronological);
    return;
  }
  if (page == SharePage::Older) {
    m_shareTimelineCursor = cursor;
    chronological.append(m_shareTimeline);
    setShareTimeline(chronological, true);
    return;
  }

  const auto key = [](const QVariant& value) {
    const auto item = value.toMap();
    return qMakePair(item.value(QStringLiteral("createdAt")).toLongLong(),
                     item.value(QStringLiteral("shareId")).toString());
  };
  const auto firstNew = key(chronological.first());
  if (!cursor.isEmpty() && key(m_shareTimeline.last()) < firstNew) {
    // The newest page and the reading window may have unloaded records between them.
    m_shareTimelineDetached = true;
    return;
  }
  QVariantList merged;
  if (!cursor.isEmpty()) {
    for (const auto& item : std::as_const(m_shareTimeline)) {
      if (key(item) >= firstNew) break;
      merged.append(item);
    }
  }
  if (merged.isEmpty()) m_shareTimelineCursor = cursor;
  merged.append(chronological);
  setShareTimeline(merged, m_shareTimelineDetached);
  m_shareTimelineDetached = false;
}

void CloudService::setShareTimeline(QVariantList items, bool preserveAnchor) {
  if (!m_expiredShareRevokes.isEmpty()) {
    for (auto& value : items) {
      auto item = value.toMap();
      if (!m_expiredShareRevokes.contains(item.value(QStringLiteral("shareId")).toString())) continue;
      item.insert(QStringLiteral("revokeExpired"), true);
      value = item;
    }
  }
  if (items == m_shareTimeline) return;
  emit shareTimelineAboutToChange(preserveAnchor);
  m_shareTimeline = std::move(items);
  emit shareTimelineChanged();
}

void CloudService::updateUnreadShares(int count) {
  if (m_unreadShareCount == count) return;
  m_unreadShareCount = count;
  emit sharesChanged();
}

QString CloudService::shareIdForDelivery(const QString& deliveryId) const {
  for (const auto& value : m_shareTimeline) {
    const auto item = value.toMap();
    if (item.value(QStringLiteral("deliveryId")).toString() == deliveryId)
      return item.value(QStringLiteral("shareId")).toString();
  }
  return {};
}

void CloudService::refreshTimelineItem(const QString& shareId, bool notifyArrival) {
  if (!m_loggedIn) return;
  if (shareId.isEmpty()) { refreshShares(); return; }
  if (notifyArrival) m_arrivingShareIds.insert(shareId);
  const bool scoped = m_shareApi == ShareApi::Conversations;
  const auto key = m_shareConversationKey;
  const auto isLoaded = [&shareId](const QVariant& item) {
    return item.toMap().value(QStringLiteral("shareId")).toString() == shareId;
  };
  const bool patchScoped = scoped && !notifyArrival && std::any_of(m_shareTimeline.cbegin(), m_shareTimeline.cend(), isLoaded);
  if (scoped && !notifyArrival && !patchScoped) { refreshShares(); return; }
  const auto session = m_shareSessionGeneration;
  const auto request = ++m_shareItemGeneration;
  const auto view = m_shareViewGeneration;
  m_shareItemRequests.insert(shareId, request);
  const auto path = patchScoped ? scopedShareTimeline(key) : kLegacyShareTimeline;
  m_api.requestJson(QStringLiteral("GET"), path + QStringLiteral("?around=") + encodedId(shareId), {}, true,
      [this, shareId, session, request, view, key, patchScoped](bool ok, int status, const QJsonObject& json, const QString&) {
        if (session != m_shareSessionGeneration || m_shareItemRequests.value(shareId) != request) return;
        m_shareItemRequests.remove(shareId);
        const bool arrived = m_arrivingShareIds.remove(shareId);
        if (!ok && status != 404) { refreshShares(); return; }
        QVariantMap updated;
        for (const auto& value : cloud::mapShareTimeline(json.value(QStringLiteral("items")).toArray(), m_serverUrl)) {
          const auto item = value.toMap();
          if (item.value(QStringLiteral("shareId")).toString() == shareId) { updated = item; break; }
        }
        auto items = m_shareTimeline;
        const auto row = std::find_if(items.begin(), items.end(), [&](const QVariant& item) {
          return item.toMap().value(QStringLiteral("shareId")).toString() == shareId;
        });
        if (view == m_shareViewGeneration && row != items.end() &&
            ((patchScoped && key == m_shareConversationKey) || legacyShareTimeline())) {
          if (updated.isEmpty()) items.erase(row);
          else *row = updated;
          setShareTimeline(std::move(items));
        }
        if (arrived && updated.value(QStringLiteral("direction")).toString() == QStringLiteral("incoming"))
          emit incomingShareArrived(updated);
        refreshShares();
      });
}

void CloudService::sendShare(const QString& shareType, const QString& title, const QString& message,
                             const QVariantMap& payload, const QString& playlistMode,
                             const QStringList& groupIds, const QStringList& userIds) {
  if (m_shareSending) return;
  if (!m_loggedIn) {
    emit shareSent(false, QStringLiteral("请先登录云端账号"));
    return;
  }
  if (groupIds.isEmpty() && userIds.isEmpty()) {
    emit shareSent(false, QStringLiteral("请至少选择一个群组或好友"));
    return;
  }

  m_shareSending = true;
  emit shareSendStateChanged();

  QJsonArray gArr;
  for (const QString& id : groupIds) if (!id.trimmed().isEmpty()) gArr.append(id.trimmed());
  QJsonArray uArr;
  for (const QString& id : userIds) if (!id.trimmed().isEmpty()) uArr.append(id.trimmed());

  const QJsonObject body{
      {QStringLiteral("share_type"), shareType.trimmed()},
      {QStringLiteral("title"), title.trimmed()},
      {QStringLiteral("message"), message.trimmed()},
      {QStringLiteral("payload"), shareType.trimmed() == QStringLiteral("track") && !payload.contains(QStringLiteral("track"))
          ? QJsonObject{{QStringLiteral("track"), cloud::canonicalTrackJson(payload)}}
          : cloud::canonicalizeSharePayload(payload)},
      {QStringLiteral("playlist_mode"), playlistMode.trimmed().isEmpty() ? QStringLiteral("snapshot") : playlistMode.trimmed()},
      {QStringLiteral("target_group_ids"), gArr},
      {QStringLiteral("target_user_ids"), uArr},
  };

  const auto session = m_shareSessionGeneration;
  m_api.requestJson(QStringLiteral("POST"), QStringLiteral("/api/v1/shares"), body, true,
                    [this, session](bool ok, int, const QJsonObject&, const QString& err) {
                      if (session != m_shareSessionGeneration) return;
                      m_shareSending = false;
                      emit shareSendStateChanged();
                      if (!ok) {
                        const QString msg = err.isEmpty() ? QStringLiteral("分享发送失败") : err;
                        emit shareSent(false, msg);
                        emit statusNotice(msg, true);
                        return;
                      }
                      const QString msg = QStringLiteral("分享已发送");
                      emit shareSent(true, msg);
                      emit statusNotice(msg, false);
                      refreshShares();
                    });
}

void CloudService::markShareRead(const QString& deliveryId) {
  const QString id = deliveryId.trimmed();
  if (!m_loggedIn || id.isEmpty()) return;
  const auto shareId = shareIdForDelivery(id);
  const auto session = m_shareSessionGeneration;
  m_api.requestJson(QStringLiteral("POST"), QStringLiteral("/api/v1/shares/deliveries/") + encodedId(id) + QStringLiteral("/read"),
                    {}, true, [this, shareId, session](bool ok, int, const QJsonObject&, const QString& error) {
                      if (session != m_shareSessionGeneration) return;
                      if (!ok) { emit statusNotice(error, true); return; }
                      refreshTimelineItem(shareId);
                    });
}

void CloudService::toggleShareReact(const QString& deliveryId, bool reacted) {
  const QString id = deliveryId.trimmed();
  if (!m_loggedIn || id.isEmpty()) return;
  const auto shareId = shareIdForDelivery(id);
  const auto session = m_shareSessionGeneration;
  m_api.requestJson(QStringLiteral("POST"), QStringLiteral("/api/v1/shares/deliveries/") + encodedId(id) + QStringLiteral("/react"),
                    QJsonObject{{QStringLiteral("reacted"), reacted}}, true,
                    [this, shareId, session](bool ok, int, const QJsonObject&, const QString& err) {
                      if (session != m_shareSessionGeneration) return;
                      if (!ok) { emit statusNotice(err.isEmpty() ? QStringLiteral("操作失败") : err, true); return; }
                      refreshTimelineItem(shareId);
                    });
}

void CloudService::dismissInboxShare(const QString& deliveryId) {
  const QString id = deliveryId.trimmed();
  if (!m_loggedIn || id.isEmpty()) return;
  const auto shareId = shareIdForDelivery(id);
  const auto session = m_shareSessionGeneration;
  m_api.requestJson(QStringLiteral("DELETE"), QStringLiteral("/api/v1/shares/deliveries/") + encodedId(id), {}, true,
                    [this, shareId, session](bool ok, int, const QJsonObject&, const QString& err) {
                      if (session != m_shareSessionGeneration) return;
                      if (!ok) {
                        emit statusNotice(err.isEmpty() ? QStringLiteral("移除分享失败") : err, true);
                        return;
                      }
                      refreshTimelineItem(shareId);
                    });
}

void CloudService::revokeSentShare(const QString& shareId) {
  const QString id = shareId.trimmed();
  if (!m_loggedIn || id.isEmpty()) return;
  const auto session = m_shareSessionGeneration;
  m_api.requestJson(QStringLiteral("DELETE"), QStringLiteral("/api/v1/shares/") + encodedId(id), {}, true,
                    [this, id, session](bool ok, int status, const QJsonObject&, const QString& err) {
                      if (session != m_shareSessionGeneration) return;
                      if (!ok) {
                        if (status == 409) {
                          m_expiredShareRevokes.insert(id);
                          setShareTimeline(m_shareTimeline);
                        }
                        emit statusNotice(err.isEmpty() ? QStringLiteral("撤回分享失败") : err, true);
                        return;
                      }
                      emit statusNotice(QStringLiteral("已撤回该分享"), false);
                      refreshTimelineItem(id);
                    });
}

void CloudService::saveSharedPlaylistToLibrary(const QVariantMap& shareItem) {
  if (!m_libraryStore) return;
  const QVariantMap payload = shareItem.value(QStringLiteral("payload")).toMap();
  QString title = shareItem.value(QStringLiteral("title")).toString().trimmed();
  if (title.isEmpty()) title = payload.value(QStringLiteral("name")).toString().trimmed();
  if (title.isEmpty()) title = QStringLiteral("好友分享歌单");

  QString description = shareItem.value(QStringLiteral("message")).toString().trimmed();
  if (description.isEmpty()) description = payload.value(QStringLiteral("description")).toString().trimmed();

  QVariantList tracks = payload.value(QStringLiteral("tracks")).toList();
  if (tracks.isEmpty() && payload.value(QStringLiteral("track")).typeId() == QMetaType::QVariantMap) {
    tracks.append(payload.value(QStringLiteral("track")));
  }
  if (tracks.isEmpty()) {
    emit statusNotice(QStringLiteral("分享内容中没有可保存的曲目"), true);
    return;
  }

  m_libraryStore->importPlaylistWithTracks(title, description, tracks);
  emit statusNotice(QStringLiteral("已保存到本地歌单: ") + title, false);
}

void CloudService::refreshHandoff() {
  if (!m_loggedIn || m_authBusy || m_handoffShownThisProcess) return;
  const auto session = m_shareSessionGeneration;
  const QString path = QStringLiteral("/api/v1/handoff/latest?exclude_device_id=") +
                       QString::fromUtf8(QUrl::toPercentEncoding(m_deviceId));
  m_api.requestJson(QStringLiteral("GET"), path, {}, true,
                    [this, session](bool ok, int, const QJsonObject& json, const QString&) {
                      if (!ok || !m_loggedIn || m_authBusy || m_handoffShownThisProcess ||
                          session != m_shareSessionGeneration) return;
                      const auto state = json.value(QStringLiteral("state")).toObject();
                      if (state.isEmpty()) return;
                      const auto mapped = cloud::mapHandoffState(state);
                      const auto remoteDeviceId = mapped.value(QStringLiteral("deviceId")).toString().trimmed();
                      const auto remoteTrack = mapped.value(QStringLiteral("track")).toMap();
                      const auto remoteTrackId = remoteTrack.value(QStringLiteral("id")).toString();
                      if (remoteDeviceId.isEmpty() || remoteDeviceId == m_deviceId || remoteTrackId.trimmed().isEmpty()) return;

                      const qint64 remotePosMs = mapped.value(QStringLiteral("positionMs")).toLongLong();
                      const bool isSameActive = m_appController && m_appController->hasCurrentTrack() &&
                                                m_appController->currentTrack().value(QStringLiteral("id")).toString() == remoteTrackId &&
                                                std::abs(m_appController->positionMs() - remotePosMs) < kHandoffSameTrackDeltaMs;
                      if (isSameActive) return;

                      m_handoffShownThisProcess = true;
                      m_handoffState = mapped;
                      m_hasHandoff = true;
                      emit handoffChanged();
                    });
}

void CloudService::resumeHandoff() {
  if (!m_hasHandoff || !m_appController) return;
  const QVariantMap track = m_handoffState.value(QStringLiteral("track")).toMap();
  const qint64 posMs = m_handoffState.value(QStringLiteral("positionMs")).toLongLong();
  const QVariantList queuePreview = m_handoffState.value(QStringLiteral("queuePreview")).toList();
  dismissHandoff();
  if (track.isEmpty()) return;
  m_appController->playTrackAtPosition(track, posMs, queuePreview);
  emit statusNotice(QStringLiteral("已接力播放其他设备进度"), false);
}

void CloudService::dismissHandoff() {
  if (!m_hasHandoff) return;
  m_hasHandoff = false;
  m_handoffState.clear();
  emit handoffChanged();
}

void CloudService::updateHandoffReportTimer() {
  const bool shouldRun = m_loggedIn && m_appController && m_appController->hasCurrentTrack() && m_appController->isPlaying();
  if (shouldRun) {
    if (!m_handoffReportTimer->isActive()) m_handoffReportTimer->start();
  } else {
    m_handoffReportTimer->stop();
  }
}

void CloudService::scheduleHandoffReport() {
  if (!m_loggedIn || !m_appController || !m_appController->hasCurrentTrack()) return;
  const qint64 now = QDateTime::currentMSecsSinceEpoch();
  if (now - m_lastHandoffReportMs >= kMinHandoffReportGapMs) {
    m_handoffThrottleTimer->stop();
    reportHandoffNow();
  } else if (!m_handoffThrottleTimer->isActive()) {
    m_handoffThrottleTimer->start();
  }
}

void CloudService::reportHandoffNow() {
  if (!m_loggedIn || !m_appController || !m_appController->hasCurrentTrack() || m_handoffReporting) return;
  const qint64 now = QDateTime::currentMSecsSinceEpoch();
  if (now - m_lastHandoffReportMs < kMinHandoffReportGapMs) return;
  const QJsonObject trackJson = cloud::canonicalTrackJson(m_appController->currentTrack());
  if (trackJson.isEmpty()) return;

  m_lastHandoffReportMs = now;
  m_handoffReporting = true;

  const QVariantList queue = m_appController->queue();
  const int curIdx = std::max(0, m_appController->queueIndex());
  const int start = std::max(0, curIdx - 5);
  const int end = std::min(static_cast<int>(queue.size()), start + kMaxHandoffQueuePreview);
  QJsonArray previewArr;
  for (int i = start; i < end; ++i) {
    const QJsonObject qTrack = cloud::canonicalTrackJson(queue.at(i).toMap());
    if (!qTrack.isEmpty()) previewArr.append(qTrack);
  }

  const QJsonObject body{
      {QStringLiteral("device_id"), m_deviceId},
      {QStringLiteral("device_name"), m_deviceName},
      {QStringLiteral("platform"), QStringLiteral("windows")},
      {QStringLiteral("track"), trackJson},
      {QStringLiteral("position_ms"), m_appController->positionMs()},
      {QStringLiteral("duration_ms"), m_appController->durationMs()},
      {QStringLiteral("is_playing"), m_appController->isPlaying()},
      {QStringLiteral("queue_preview"), previewArr},
  };
  m_api.requestJson(QStringLiteral("PUT"), QStringLiteral("/api/v1/handoff/state"), body, true,
                    [this](bool, int, const QJsonObject&, const QString&) { m_handoffReporting = false; });
}

} // namespace irisonic
