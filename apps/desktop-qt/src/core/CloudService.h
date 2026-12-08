#pragma once

#include "CloudApiClient.h"

#include <QElapsedTimer>
#include <QHash>
#include <QJsonArray>
#include <QJsonObject>
#include <QObject>
#include <QSet>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>

class QTimer;

namespace irisonic {

class AppController;
class LibraryStore;
class UserApiService;

class CloudService : public QObject {
  Q_OBJECT
  Q_PROPERTY(QString serverUrl READ serverUrl WRITE setServerUrl NOTIFY serverUrlChanged)
  Q_PROPERTY(bool loggedIn READ loggedIn NOTIFY authStateChanged)
  Q_PROPERTY(bool authBusy READ authBusy NOTIFY authStateChanged)
  Q_PROPERTY(QString authError READ authError NOTIFY authStateChanged)
  Q_PROPERTY(QVariantMap currentUser READ currentUser NOTIFY authStateChanged)
  Q_PROPERTY(QVariantList userGroups READ userGroups NOTIFY groupsChanged)
  Q_PROPERTY(QVariantList sessions READ sessions NOTIFY sessionsChanged)
  Q_PROPERTY(bool wsConnected READ wsConnected NOTIFY connectionChanged)
  Q_PROPERTY(QString syncStatus READ syncStatus NOTIFY syncStateChanged)
  Q_PROPERTY(qint64 lastSyncedAt READ lastSyncedAt NOTIFY syncStateChanged)
  Q_PROPERTY(bool mergePromptOpen READ mergePromptOpen NOTIFY mergePromptChanged)
  Q_PROPERTY(int localItemCountForMerge READ localItemCountForMerge NOTIFY mergePromptChanged)
  Q_PROPERTY(QVariantList cloudSources READ cloudSources NOTIFY cloudSourcesChanged)
  Q_PROPERTY(bool cloudSourcesLoading READ cloudSourcesLoading NOTIFY cloudSourcesChanged)
  Q_PROPERTY(QVariantList shareConversations READ shareConversations NOTIFY shareConversationsChanged)
  Q_PROPERTY(QString shareConversationKey READ shareConversationKey NOTIFY shareTimelineStateChanged)
  Q_PROPERTY(bool legacyShareTimeline READ legacyShareTimeline NOTIFY shareConversationsChanged)
  Q_PROPERTY(QVariantList shareTimeline READ shareTimeline NOTIFY shareTimelineChanged)
  Q_PROPERTY(bool shareTimelineBusy READ shareTimelineBusy NOTIFY shareTimelineStateChanged)
  Q_PROPERTY(bool shareTimelineHasOlder READ shareTimelineHasOlder NOTIFY shareTimelineStateChanged)
  Q_PROPERTY(bool shareTimelineHasNewer READ shareTimelineHasNewer NOTIFY shareTimelineStateChanged)
  Q_PROPERTY(int unreadShareCount READ unreadShareCount NOTIFY sharesChanged)
  Q_PROPERTY(bool shareSending READ shareSending NOTIFY shareSendStateChanged)
  Q_PROPERTY(bool hasHandoff READ hasHandoff NOTIFY handoffChanged)
  Q_PROPERTY(QVariantMap handoffState READ handoffState NOTIFY handoffChanged)

public:
  explicit CloudService(LibraryStore* libraryStore,
                        AppController* appController,
                        UserApiService* userApiService,
                        QObject* parent = nullptr);
  ~CloudService() override = default;

  QString serverUrl() const { return m_serverUrl; }
  void setServerUrl(const QString& url);
  bool loggedIn() const { return m_loggedIn; }
  bool authBusy() const { return m_authBusy; }
  QString authError() const { return m_authError; }
  QVariantMap currentUser() const { return m_currentUser; }
  QVariantList userGroups() const { return m_userGroups; }
  QVariantList sessions() const { return m_sessions; }
  bool wsConnected() const { return m_api.wsConnected(); }
  QString syncStatus() const { return m_syncStatus; }
  qint64 lastSyncedAt() const { return m_lastSyncedAt; }
  bool mergePromptOpen() const { return m_mergePromptOpen; }
  int localItemCountForMerge() const { return m_localItemCountForMerge; }
  QVariantList cloudSources() const { return m_cloudSources; }
  bool cloudSourcesLoading() const { return m_cloudSourcesLoading; }
  QVariantList shareConversations() const { return m_shareConversations; }
  QString shareConversationKey() const { return m_shareConversationKey; }
  bool legacyShareTimeline() const { return m_shareApi == ShareApi::Legacy; }
  QVariantList shareTimeline() const { return m_shareTimeline; }
  bool shareTimelineBusy() const {
    return m_shareTimelineBusy || (m_shareDirectoryBusy && (m_shareApi == ShareApi::Unknown || !m_pendingShareAnchor.isEmpty()));
  }
  bool shareTimelineHasOlder() const { return !m_shareTimelineCursor.isEmpty(); }
  bool shareTimelineHasNewer() const { return m_shareTimelineDetached; }
  int unreadShareCount() const { return m_unreadShareCount; }
  bool shareSending() const { return m_shareSending; }
  bool hasHandoff() const { return m_hasHandoff; }
  QVariantMap handoffState() const { return m_handoffState; }

  Q_INVOKABLE void login(const QString& serverUrl, const QString& username, const QString& password);
  Q_INVOKABLE void logout();
  Q_INVOKABLE void refreshProfile();
  Q_INVOKABLE void updateNickname(const QString& nickname);
  Q_INVOKABLE void changePassword(const QString& oldPassword, const QString& newPassword, bool revokeOthers);
  Q_INVOKABLE void uploadAvatarFile(const QString& filePathOrUrl);
  Q_INVOKABLE void refreshSessions();
  Q_INVOKABLE void revokeSession(const QString& sessionId);
  Q_INVOKABLE void resolveFirstLoginMerge(const QString& strategy);
  Q_INVOKABLE void syncNow();
  Q_INVOKABLE void refreshCloudSources();
  Q_INVOKABLE void activateCloudSource(const QString& sourceId);
  Q_INVOKABLE void refreshGroups();
  Q_INVOKABLE void refreshShares();
  Q_INVOKABLE void selectShareConversation(const QString& key);
  Q_INVOKABLE qint64 shareServerNow() const;
  Q_INVOKABLE void showLatestShares();
  Q_INVOKABLE void loadOlderShares();
  Q_INVOKABLE void openShareTimelineAround(const QString& shareId);
  Q_INVOKABLE void sendShare(const QString& shareType, const QString& title, const QString& message,
                             const QVariantMap& payload, const QString& playlistMode,
                             const QStringList& groupIds, const QStringList& userIds);
  Q_INVOKABLE void markShareRead(const QString& deliveryId);
  Q_INVOKABLE void toggleShareReact(const QString& deliveryId, bool reacted);
  Q_INVOKABLE void dismissInboxShare(const QString& deliveryId);
  Q_INVOKABLE void revokeSentShare(const QString& shareId);
  Q_INVOKABLE void saveSharedPlaylistToLibrary(const QVariantMap& shareItem);
  Q_INVOKABLE void resumeHandoff();
  Q_INVOKABLE void dismissHandoff();

signals:
  void serverUrlChanged();
  void authStateChanged();
  void groupsChanged();
  void sessionsChanged();
  void connectionChanged();
  void syncStateChanged();
  void mergePromptChanged();
  void cloudSourcesChanged();
  void sharesChanged();
  void shareConversationsChanged();
  void shareNotificationRequested(const QString& shareId, const QString& title);
  void shareTimelineAboutToChange(bool preserveAnchor);
  void shareTimelineChanged();
  void shareTimelineStateChanged();
  void shareTimelinePositionRequested(const QString& shareId);
  void shareSendStateChanged();
  void handoffChanged();
  void loginSucceeded();
  void loginFailed(const QString& error);
  void passwordChanged(bool ok, const QString& message);
  void shareSent(bool ok, const QString& message);
  void incomingShareArrived(const QVariantMap& item);
  void statusNotice(const QString& message, bool isError);

private:
  QString sessionFilePath() const;
  void loadSession();
  void saveSession() const;
  void cacheProtectedTokens();
  void updateCurrentUser(const QJsonObject& user);
  void onSessionEstablished(bool justLoggedIn);
  void forceLocalLogout(const QString& notice, bool isError);
  void handleWsEvent(const QString& event, const QJsonObject& data);

  void refreshCloudSourcesInternal(bool checkHotUpdate);
  void downloadAndActivateCloudSource(const QString& sourceId, bool silent);
  void rebuildCloudSourcesModel();

  void onLocalSyncMutation(const QString& entityType, const QString& entityId,
                           const QVariantMap& payload, bool deleted);
  void pushPendingMutations();
  void pullIncrementalSync();
  void finishSync(bool ok);

  enum class ShareApi { Unknown, Conversations, Legacy };
  enum class SharePage { Refresh, Latest, Older, Around };
  void refreshShareConversations();
  void refreshActiveSharePage();
  bool hasShareConversation(const QString& key) const;
  void resolveShareAnchor(const QString& anchor);
  void requestSharePage(SharePage page, const QString& anchor = {}, const QString& targetKey = {});
  void finishSharePage();
  void applySharePage(SharePage page, const QVariantList& items, const QString& cursor, bool hasNewer);
  void setShareTimeline(QVariantList items, bool preserveAnchor = false);
  void updateUnreadShares(int count);
  void refreshTimelineItem(const QString& shareId, bool notifyArrival = false);
  QString shareIdForDelivery(const QString& deliveryId) const;
  void refreshHandoff();
  void updateHandoffReportTimer();
  void scheduleHandoffReport();
  void reportHandoffNow();

  LibraryStore* m_libraryStore = nullptr;
  AppController* m_appController = nullptr;
  UserApiService* m_userApiService = nullptr;
  CloudApiClient m_api;

  QTimer* m_syncPushTimer = nullptr;
  QTimer* m_handoffReportTimer = nullptr;
  QTimer* m_handoffThrottleTimer = nullptr;

  QString m_serverUrl;
  QString m_deviceId;
  QString m_deviceName;

  bool m_loggedIn = false;
  bool m_authBusy = false;
  QString m_authError;
  QVariantMap m_currentUser;
  QByteArray m_protectedTokens;

  QVariantList m_userGroups;
  QVariantList m_sessions;

  QString m_syncStatus = QStringLiteral("idle");
  qint64 m_lastSyncedAt = 0;
  qint64 m_syncCursor = 0;
  bool m_initialSyncDone = false;
  QString m_lastUserId;
  bool m_syncing = false;
  bool m_syncRequested = false;
  bool m_mergePromptOpen = false;
  int m_localItemCountForMerge = 0;
  QVariantList m_pendingMutations;

  QJsonArray m_rawCloudSources;
  QVariantList m_cloudSources;
  QSet<QString> m_downloadingSourceIds;
  QHash<QString, QString> m_cloudSourceHashes;
  quint64 m_sourcesGeneration = 0;
  bool m_cloudSourcesLoading = false;

  ShareApi m_shareApi = ShareApi::Unknown;
  QVariantList m_shareConversations;
  QString m_shareConversationKey;
  QString m_pendingShareAnchor;
  bool m_shareDirectoryBusy = false;
  bool m_shareDirectoryPending = false;
  qint64 m_shareClockBase = 0;
  QElapsedTimer m_shareClock;
  QSet<QString> m_expiredShareRevokes;
  QVariantList m_shareTimeline;
  QString m_shareTimelineCursor;
  bool m_shareTimelineBusy = false;
  bool m_shareTimelineDetached = false;
  bool m_shareRefreshPending = false;
  int m_unreadShareCount = 0;
  bool m_shareSending = false;
  QSet<QString> m_arrivingShareIds;
  quint64 m_sharePageGeneration = 0;
  quint64 m_shareViewGeneration = 0;
  quint64 m_shareSessionGeneration = 0;
  quint64 m_shareItemGeneration = 0;
  QHash<QString, quint64> m_shareItemRequests;

  bool m_hasHandoff = false;
  QVariantMap m_handoffState;
  bool m_handoffShownThisProcess = false;
  qint64 m_lastHandoffReportMs = 0;
  bool m_handoffReporting = false;
};

} // namespace irisonic
