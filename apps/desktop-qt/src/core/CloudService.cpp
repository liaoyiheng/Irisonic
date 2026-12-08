#include "CloudService.h"

#include "CloudModels.h"
#include "UserApiService.h"
#include "app/AppController.h"

#include <QBuffer>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDebug>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QJsonDocument>
#include <QSaveFile>
#include <QStandardPaths>
#include <QSysInfo>
#include <QTimer>
#include <QUuid>

#include <windows.h>
#include <dpapi.h>

#include <algorithm>

namespace irisonic {
namespace {
constexpr int kSyncDebounceMs = 800;
constexpr int kHandoffIntervalMs = 10000;
constexpr int kHandoffThrottleMs = 2000;
constexpr int kAvatarSide = 256;

QString deviceName() {
  const QString host = QSysInfo::machineHostName().trimmed();
  return host.isEmpty() ? QStringLiteral("Windows Desktop") : host + QStringLiteral(" (Windows)");
}

QString encodedId(const QString& id) { return QString::fromLatin1(QUrl::toPercentEncoding(id)); }

QByteArray protectTokens(QByteArray bytes, bool encrypt) {
  if (bytes.isEmpty()) return {};
  DATA_BLOB input{static_cast<DWORD>(bytes.size()), reinterpret_cast<BYTE*>(bytes.data())}, output{};
  const BOOL ok = encrypt
      ? CryptProtectData(&input, nullptr, nullptr, nullptr, nullptr, CRYPTPROTECT_UI_FORBIDDEN, &output)
      : CryptUnprotectData(&input, nullptr, nullptr, nullptr, nullptr, CRYPTPROTECT_UI_FORBIDDEN, &output);
  if (!ok) return {};
  const QByteArray result(reinterpret_cast<const char*>(output.pbData), output.cbData);
  LocalFree(output.pbData);
  return result;
}

QJsonObject responseUser(const QJsonObject& response) {
  const auto user = response.value(QStringLiteral("user"));
  return user.isObject() ? user.toObject() : response;
}

QByteArray avatarPng(const QString& path) {
  const QImage image(path);
  if (image.isNull()) return {};
  const int side = std::min(image.width(), image.height());
  const auto square = image.copy((image.width() - side) / 2, (image.height() - side) / 2, side, side)
      .scaled(kAvatarSide, kAvatarSide, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
  QByteArray result;
  QBuffer buffer(&result);
  if (!buffer.open(QIODevice::WriteOnly) || !square.save(&buffer, "PNG")) return {};
  return result;
}
} // namespace

CloudService::CloudService(LibraryStore* libraryStore, AppController* appController,
                           UserApiService* userApiService, QObject* parent)
    : QObject(parent), m_libraryStore(libraryStore), m_appController(appController),
      m_userApiService(userApiService), m_api(this), m_syncPushTimer(new QTimer(this)),
      m_handoffReportTimer(new QTimer(this)), m_handoffThrottleTimer(new QTimer(this)),
      m_serverUrl(cloud::defaultServerUrl()), m_deviceName(deviceName()) {
  m_syncPushTimer->setSingleShot(true);
  m_syncPushTimer->setInterval(kSyncDebounceMs);
  connect(m_syncPushTimer, &QTimer::timeout, this, &CloudService::syncNow);
  m_handoffReportTimer->setInterval(kHandoffIntervalMs);
  connect(m_handoffReportTimer, &QTimer::timeout, this, &CloudService::reportHandoffNow);
  m_handoffThrottleTimer->setSingleShot(true);
  m_handoffThrottleTimer->setInterval(kHandoffThrottleMs);
  connect(m_handoffThrottleTimer, &QTimer::timeout, this, &CloudService::reportHandoffNow);

  connect(&m_api, &CloudApiClient::wsConnectedChanged, this, [this](bool connected) {
    emit connectionChanged();
    if (!connected || !m_loggedIn) return;
    if (m_syncing) m_syncRequested = true;
    else syncNow();
  });
  connect(&m_api, &CloudApiClient::wsEventReceived, this, &CloudService::handleWsEvent);
  connect(&m_api, &CloudApiClient::tokensUpdated, this,
          [this](const QString&, const QString&, qint64, const QJsonObject& user) {
            cacheProtectedTokens();
            if (!user.isEmpty()) updateCurrentUser(user);
            else saveSession();
          });
  connect(&m_api, &CloudApiClient::authExpired, this, [this](const QString& reason) {
    if (m_loggedIn) forceLocalLogout(reason, true);
  });
  if (m_libraryStore) connect(m_libraryStore, &LibraryStore::syncMutation, this, &CloudService::onLocalSyncMutation);
  if (m_userApiService) connect(m_userApiService, &UserApiService::scriptsChanged, this, &CloudService::rebuildCloudSourcesModel);
  if (m_appController) {
    const auto playbackChanged = [this]() { updateHandoffReportTimer(); scheduleHandoffReport(); };
    connect(m_appController, &AppController::currentTrackChanged, this, playbackChanged);
    connect(m_appController, &AppController::isPlayingChanged, this, playbackChanged);
  }
  loadSession();
  if (m_loggedIn) QTimer::singleShot(0, this, [this]() { onSessionEstablished(false); });
}

QString CloudService::sessionFilePath() const {
  return QDir(QStandardPaths::writableLocation(QStandardPaths::AppDataLocation))
      .filePath(QStringLiteral("cloud_session.json"));
}

void CloudService::setServerUrl(const QString& url) {
  const QString normalized = cloud::normalizeServerUrl(url);
  if (normalized.isEmpty() || m_serverUrl == normalized) return;
  if (m_loggedIn || m_authBusy) forceLocalLogout({}, false);
  m_lastUserId.clear();
  m_syncCursor = m_lastSyncedAt = 0;
  m_initialSyncDone = false;
  m_pendingMutations.clear();
  m_cloudSourceHashes.clear();
  m_serverUrl = normalized;
  m_api.setServerUrl(normalized);
  saveSession();
  emit serverUrlChanged();
  emit syncStateChanged();
}

void CloudService::loadSession() {
  QFile file(sessionFilePath());
  const auto root = file.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(file.readAll()).object() : QJsonObject{};
  file.close();
  const auto server = cloud::normalizeServerUrl(root.value(QStringLiteral("serverUrl")).toString());
  if (!server.isEmpty()) m_serverUrl = server;
  m_api.setServerUrl(m_serverUrl);
  m_deviceId = root.value(QStringLiteral("deviceId")).toString();
  m_syncCursor = root.value(QStringLiteral("syncCursor")).toInteger();
  m_lastSyncedAt = root.value(QStringLiteral("lastSyncedAt")).toInteger();
  m_initialSyncDone = root.value(QStringLiteral("initialSyncDone")).toBool();
  m_lastUserId = root.value(QStringLiteral("lastUserId")).toString();
  m_pendingMutations = root.value(QStringLiteral("pendingMutations")).toArray().toVariantList();
  const auto hashes = root.value(QStringLiteral("cloudSourceHashes")).toObject();
  for (auto it = hashes.constBegin(); it != hashes.constEnd(); ++it) m_cloudSourceHashes.insert(it.key(), it.value().toString());
  m_protectedTokens = root.value(QStringLiteral("protectedTokens")).toString().toLatin1();
  const auto tokens = QJsonDocument::fromJson(protectTokens(QByteArray::fromBase64(m_protectedTokens), false)).object();
  const auto access = tokens.value(QStringLiteral("access")).toString();
  const auto refresh = tokens.value(QStringLiteral("refresh")).toString();
  if (!server.isEmpty() && !access.isEmpty() && !refresh.isEmpty()) {
    m_api.setTokens(access, refresh);
    m_currentUser = cloud::mapUser(root.value(QStringLiteral("user")).toObject(), m_serverUrl);
    m_loggedIn = true;
  }
  if (m_deviceId.isEmpty()) {
    m_deviceId = QStringLiteral("win-") + QUuid::createUuid().toString(QUuid::Id128);
    saveSession();
  }
}

void CloudService::saveSession() const {
  const QString path = sessionFilePath();
  QDir().mkpath(QFileInfo(path).absolutePath());
  QJsonObject hashes;
  for (auto it = m_cloudSourceHashes.constBegin(); it != m_cloudSourceHashes.constEnd(); ++it) hashes.insert(it.key(), it.value());
  // Cache the protected value between library updates and only re-encrypt on token rotation.
  const QJsonObject root{{QStringLiteral("serverUrl"), m_serverUrl}, {QStringLiteral("deviceId"), m_deviceId},
      {QStringLiteral("protectedTokens"), QString::fromLatin1(m_protectedTokens)},
      {QStringLiteral("syncCursor"), m_syncCursor}, {QStringLiteral("lastSyncedAt"), m_lastSyncedAt},
      {QStringLiteral("initialSyncDone"), m_initialSyncDone}, {QStringLiteral("lastUserId"), m_lastUserId},
      {QStringLiteral("user"), QJsonObject::fromVariantMap(m_currentUser)}, {QStringLiteral("cloudSourceHashes"), hashes},
      {QStringLiteral("pendingMutations"), QJsonArray::fromVariantList(m_pendingMutations)}};
  QSaveFile file(path);
  const auto bytes = QJsonDocument(root).toJson(QJsonDocument::Compact);
  if (!file.open(QIODevice::WriteOnly) || file.write(bytes) != bytes.size() || !file.commit()) {
    qWarning() << "Unable to save cloud session:" << file.errorString();
  }
}

void CloudService::cacheProtectedTokens() {
  const QJsonObject tokens{{QStringLiteral("access"), m_api.accessToken()}, {QStringLiteral("refresh"), m_api.refreshToken()}};
  m_protectedTokens = protectTokens(QJsonDocument(tokens).toJson(QJsonDocument::Compact), true).toBase64();
  if (m_protectedTokens.isEmpty()) qWarning() << "Unable to protect cloud session credentials";
}

void CloudService::updateCurrentUser(const QJsonObject& user) {
  m_currentUser = cloud::mapUser(user, m_serverUrl);
  saveSession();
  emit authStateChanged();
}

void CloudService::login(const QString& serverUrl, const QString& username, const QString& password) {
  if (m_authBusy || m_loggedIn) return;
  const QString server = cloud::normalizeServerUrl(serverUrl.trimmed().isEmpty() ? m_serverUrl : serverUrl);
  if (server.isEmpty() || username.trimmed().isEmpty() || password.isEmpty()) {
    m_authError = server.isEmpty() ? QStringLiteral("请输入有效的服务器地址") : QStringLiteral("请输入用户名和密码");
    emit authStateChanged();
    emit loginFailed(m_authError);
    return;
  }
  setServerUrl(server);
  m_authBusy = true;
  m_authError.clear();
  emit authStateChanged();
  const QJsonObject body{{QStringLiteral("username"), username.trimmed()}, {QStringLiteral("password"), password},
      {QStringLiteral("device_id"), m_deviceId}, {QStringLiteral("device_name"), m_deviceName},
      {QStringLiteral("platform"), QStringLiteral("windows")}};
  m_api.requestJson(QStringLiteral("POST"), QStringLiteral("/api/v1/auth/login"), body, false,
      [this](bool ok, int, const QJsonObject& json, const QString& error) {
        m_authBusy = false;
        const auto access = json.value(QStringLiteral("access_token")).toString();
        const auto refresh = json.value(QStringLiteral("refresh_token")).toString();
        const auto user = responseUser(json);
        const auto userId = user.value(QStringLiteral("id")).toString();
        if (!ok || access.isEmpty() || refresh.isEmpty() || userId.isEmpty()) {
          m_authError = error.isEmpty() ? QStringLiteral("登录失败，请检查服务器地址和账号密码") : error;
          emit authStateChanged();
          emit loginFailed(m_authError);
          return;
        }
        if (m_lastUserId != userId) {
          m_syncCursor = m_lastSyncedAt = 0;
          m_initialSyncDone = false;
          m_pendingMutations.clear();
          m_lastUserId = userId;
        }
        m_api.setTokens(access, refresh);
        cacheProtectedTokens();
        m_loggedIn = true;
        updateCurrentUser(user);
        emit loginSucceeded();
        emit statusNotice(QStringLiteral("已登录云端账号"), false);
        onSessionEstablished(true);
      });
}

void CloudService::onSessionEstablished(bool justLoggedIn) {
  if (!m_loggedIn) return;
  if (!m_initialSyncDone && m_libraryStore) {
    m_localItemCountForMerge = m_libraryStore->localSyncableItemCount();
    m_mergePromptOpen = m_localItemCountForMerge > 0;
    emit mergePromptChanged();
  }
  m_api.connectWebSocket();
  if (!justLoggedIn) refreshProfile();
  refreshGroups();
  refreshCloudSources();
  refreshShares();
  refreshHandoff();
  updateHandoffReportTimer();
  syncNow();
}

void CloudService::logout() {
  if (!m_loggedIn || m_authBusy) return;
  m_authBusy = true;
  emit authStateChanged();
  m_api.disconnectWebSocket();
  m_api.requestJson(QStringLiteral("POST"), QStringLiteral("/api/v1/auth/logout"), {}, true,
                    [this](bool ok, int, const QJsonObject&, const QString&) {
                      forceLocalLogout(ok ? QStringLiteral("已退出云端账号") : QStringLiteral("已退出本机，服务器会话注销失败"), !ok);
                    });
}

void CloudService::forceLocalLogout(const QString& notice, bool isError) {
  m_loggedIn = m_authBusy = false;
  m_api.clearAuth();
  m_syncPushTimer->stop();
  m_handoffReportTimer->stop();
  m_handoffThrottleTimer->stop();
  m_authError.clear();
  m_currentUser.clear();
  m_protectedTokens.clear();
  m_userGroups.clear();
  m_sessions.clear();
  m_syncStatus = QStringLiteral("idle");
  m_syncing = m_syncRequested = m_mergePromptOpen = false;
  m_localItemCountForMerge = 0;
  m_rawCloudSources = {};
  m_cloudSources.clear();
  m_downloadingSourceIds.clear();
  m_cloudSourcesLoading = false;
  ++m_sharePageGeneration;
  ++m_shareSessionGeneration;
  m_shareApi = ShareApi::Unknown;
  m_shareConversations.clear();
  m_shareConversationKey.clear();
  m_pendingShareAnchor.clear();
  m_shareDirectoryBusy = m_shareDirectoryPending = false;
  m_shareClock.invalidate();
  m_expiredShareRevokes.clear();
  m_shareTimelineCursor.clear();
  m_shareTimelineBusy = m_shareTimelineDetached = m_shareRefreshPending = false;
  setShareTimeline({});
  m_unreadShareCount = 0;
  m_shareSending = false;
  m_arrivingShareIds.clear();
  m_shareItemRequests.clear();
  m_hasHandoff = false;
  m_handoffState.clear();
  m_lastHandoffReportMs = 0;
  m_handoffReporting = false;
  if (m_userApiService && m_userApiService->activeScriptId().startsWith(QStringLiteral("cloud_"))) m_userApiService->unloadScript();
  saveSession();
  emit authStateChanged();
  emit groupsChanged();
  emit sessionsChanged();
  emit syncStateChanged();
  emit mergePromptChanged();
  emit cloudSourcesChanged();
  emit sharesChanged();
  emit shareConversationsChanged();
  emit shareTimelineStateChanged();
  emit shareSendStateChanged();
  emit handoffChanged();
  if (!notice.isEmpty()) emit statusNotice(notice, isError);
}

void CloudService::refreshProfile() {
  if (!m_loggedIn) return;
  m_api.requestJson(QStringLiteral("GET"), QStringLiteral("/api/v1/me"), {}, true,
                    [this](bool ok, int, const QJsonObject& json, const QString&) {
                      if (ok) updateCurrentUser(responseUser(json));
                    });
}

void CloudService::updateNickname(const QString& nickname) {
  if (!m_loggedIn || nickname.trimmed().isEmpty()) return;
  m_api.requestJson(QStringLiteral("PATCH"), QStringLiteral("/api/v1/me"), {{QStringLiteral("nickname"), nickname.trimmed()}}, true,
                    [this](bool ok, int, const QJsonObject& json, const QString& error) {
                      if (ok) updateCurrentUser(responseUser(json));
                      emit statusNotice(ok ? QStringLiteral("昵称已更新") : error, !ok);
                    });
}

void CloudService::changePassword(const QString& oldPassword, const QString& newPassword, bool revokeOthers) {
  if (!m_loggedIn) return;
  if (oldPassword.isEmpty() || newPassword.isEmpty()) {
    emit passwordChanged(false, QStringLiteral("请输入当前密码和新密码"));
    return;
  }
  const QJsonObject body{{QStringLiteral("old_password"), oldPassword}, {QStringLiteral("new_password"), newPassword},
                         {QStringLiteral("revoke_others"), revokeOthers}};
  m_api.requestJson(QStringLiteral("POST"), QStringLiteral("/api/v1/me/password"), body, true,
                    [this, revokeOthers](bool ok, int, const QJsonObject&, const QString& error) {
                      emit passwordChanged(ok, ok ? QStringLiteral("密码已修改") : error);
                      if (ok && revokeOthers) refreshSessions();
                    });
}

void CloudService::uploadAvatarFile(const QString& filePathOrUrl) {
  if (!m_loggedIn) return;
  const QByteArray png = avatarPng(cloud::resolveLocalFilePath(filePathOrUrl));
  if (png.isEmpty()) { emit statusNotice(QStringLiteral("无法读取或编码所选图片"), true); return; }
  const QJsonObject body{{QStringLiteral("data_base64"), QString::fromLatin1(png.toBase64())}};
  m_api.requestJson(QStringLiteral("POST"), QStringLiteral("/api/v1/me/avatar"), body, true,
                    [this](bool ok, int, const QJsonObject& json, const QString& error) {
                      if (ok) updateCurrentUser(responseUser(json));
                      emit statusNotice(ok ? QStringLiteral("头像已更新") : error, !ok);
                    });
}

void CloudService::refreshSessions() {
  if (!m_loggedIn) return;
  m_api.requestJson(QStringLiteral("GET"), QStringLiteral("/api/v1/me/sessions"), {}, true,
                    [this](bool ok, int, const QJsonObject& json, const QString&) {
                      if (!ok) return;
                      m_sessions = cloud::mapSessions(json.value(QStringLiteral("sessions")).toArray());
                      emit sessionsChanged();
                    });
}

void CloudService::revokeSession(const QString& sessionId) {
  if (!m_loggedIn || sessionId.trimmed().isEmpty()) return;
  m_api.requestJson(QStringLiteral("DELETE"), QStringLiteral("/api/v1/me/sessions/") + encodedId(sessionId.trimmed()), {}, true,
                    [this](bool ok, int, const QJsonObject&, const QString& error) {
                      emit statusNotice(ok ? QStringLiteral("已强制下线该设备") : error, !ok);
                      if (ok) refreshSessions();
                    });
}

void CloudService::refreshCloudSources() { refreshCloudSourcesInternal(true); }

void CloudService::refreshCloudSourcesInternal(bool checkHotUpdate) {
  if (!m_loggedIn) return;
  const auto generation = ++m_sourcesGeneration;
  m_cloudSourcesLoading = true;
  emit cloudSourcesChanged();
  m_api.requestJson(QStringLiteral("GET"), QStringLiteral("/api/v1/sources"), {}, true,
      [this, generation, checkHotUpdate](bool ok, int, const QJsonObject& json, const QString&) {
        if (generation != m_sourcesGeneration) return;
        m_cloudSourcesLoading = false;
        if (ok) m_rawCloudSources = json.value(QStringLiteral("sources")).toArray();
        rebuildCloudSourcesModel();
        if (!ok || !checkHotUpdate || !m_userApiService) return;
        const auto activeId = m_userApiService->activeScriptId();
        if (!activeId.startsWith(QStringLiteral("cloud_"))) return;
        const QString cloudId = activeId.mid(6);
        for (const auto& value : m_rawCloudSources) {
          const auto source = value.toObject();
          if (source.value(QStringLiteral("id")).toString() != cloudId) continue;
          const auto hash = source.value(QStringLiteral("script_hash")).toString();
          if (!hash.isEmpty() && hash != m_cloudSourceHashes.value(cloudId)) downloadAndActivateCloudSource(cloudId, true);
          break;
        }
      });
}

void CloudService::activateCloudSource(const QString& sourceId) { downloadAndActivateCloudSource(sourceId.trimmed(), false); }

void CloudService::downloadAndActivateCloudSource(const QString& sourceId, bool silent) {
  if (!m_loggedIn || !m_userApiService || sourceId.isEmpty() || !m_downloadingSourceIds.isEmpty()) return;
  m_downloadingSourceIds.insert(sourceId);
  rebuildCloudSourcesModel();
  const QString activeAtStart = m_userApiService->activeScriptId();
  m_api.requestJson(QStringLiteral("GET"), QStringLiteral("/api/v1/sources/") + encodedId(sourceId) + QStringLiteral("/script"), {}, true,
      [this, sourceId, silent, activeAtStart](bool ok, int, const QJsonObject& json, const QString& error) {
        m_downloadingSourceIds.remove(sourceId);
        rebuildCloudSourcesModel();
        if (silent && m_userApiService->activeScriptId() != activeAtStart) return;
        if (!ok) { if (!silent) emit statusNotice(error, true); return; }
        const auto content = json.value(QStringLiteral("script_content")).toString();
        const auto hash = json.value(QStringLiteral("script_hash")).toString();
        const auto actualHash = QString::fromLatin1(QCryptographicHash::hash(content.toUtf8(), QCryptographicHash::Sha256).toHex());
        if (hash.compare(actualHash, Qt::CaseInsensitive) != 0 || json.value(QStringLiteral("id")).toString() != sourceId) {
          if (!silent) emit statusNotice(QStringLiteral("云端音源校验失败"), true);
          return;
        }
        const auto name = json.value(QStringLiteral("name")).toString();
        const auto version = json.value(QStringLiteral("version")).toString();
        if (m_userApiService->importOrUpdateCloudScript(sourceId, name, version, content).isEmpty()) {
          if (!silent) emit statusNotice(QStringLiteral("云端音源脚本为空或超过大小限制"), true);
          return;
        }
        m_cloudSourceHashes.insert(sourceId, hash);
        saveSession();
        if (!silent) emit statusNotice(QStringLiteral("已启用云端音源: ") + name, false);
      });
}

void CloudService::rebuildCloudSourcesModel() {
  const QString activeId = m_userApiService ? m_userApiService->activeScriptId() : QString();
  m_cloudSources = cloud::mapCloudSources(m_rawCloudSources, activeId, m_downloadingSourceIds);
  emit cloudSourcesChanged();
}

void CloudService::handleWsEvent(const QString& event, const QJsonObject& data) {
  if (!m_loggedIn) return;
  if (event == QStringLiteral("sync_needed")) {
    if (m_syncing) m_syncRequested = true;
    else syncNow();
  } else if (event == QStringLiteral("share_received")) {
    const auto shareId = data.value(QStringLiteral("share_id")).toString();
    refreshTimelineItem(shareId, true);
    emit shareNotificationRequested(shareId, data.value(QStringLiteral("title")).toString());
  } else if (event == QStringLiteral("share_conversations_changed")) {
    refreshShares();
  } else if (event == QStringLiteral("share_revoked") || event == QStringLiteral("share_reacted")) {
    refreshTimelineItem(data.value(QStringLiteral("share_id")).toString());
  } else if (event == QStringLiteral("handoff_updated")) {
    refreshHandoff();
  } else if (event == QStringLiteral("sources_updated")) {
    refreshCloudSources();
  } else if (event == QStringLiteral("session_revoked")) {
    forceLocalLogout(QStringLiteral("账号会话已失效或被管理员停用"), true);
  }
}

} // namespace irisonic
