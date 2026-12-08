#pragma once

#include "MusicModels.h"
#include "QjsWorker.h"

#include <QHash>
#include <QObject>
#include <QSet>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>
#include <QVector>

#include <functional>
#include <memory>

class QNetworkAccessManager;
class QNetworkReply;
class QTimer;

namespace irisonic {

class MusicSdkService;

class UserApiService : public QObject {
  Q_OBJECT
public:
  using ImportCallback = std::function<void(bool ok, const QString& message)>;
  using UrlCallback = std::function<void(const QString& url, const QString& error)>;

  static constexpr qint64 kMaxScriptBytes = 4LL * 1024LL * 1024LL;
  static constexpr int kMaxUrlLength = 2048;

  explicit UserApiService(MusicSdkService* sdkService, QObject* parent = nullptr);
  ~UserApiService() override;

  void loadPersistedScripts();

  void importLocalScript(const QString& filePathOrFileUrl, ImportCallback cb = nullptr);
  void importOnlineScript(const QString& url, ImportCallback cb = nullptr);
  QString importOrUpdateCloudScript(const QString& cloudId, const QString& name,
                                    const QString& version, const QString& scriptContent);
  void activateScript(const QString& scriptId);
  void deleteScript(const QString& scriptId);
  void unloadScript();

  void getMusicUrl(const MusicTrack& track, const QString& preferredQuality, UrlCallback cb);

  bool supportsAction(const QString& source, const QString& action) const;
  QStringList supportedQualities(const QString& source) const { return m_supportedQualities.value(source); }
  QVariantList scriptVariantList() const;
  QString activeScriptId() const { return m_activeScriptId; }
  QString activeScriptName() const { return m_activeScriptName; }
  bool isInitialized() const { return m_initialized; }
  QString statusText() const { return m_statusText; }
  bool isImporting() const { return m_importing; }

  static bool isValidHttpUrl(const QString& url);
  static bool isAllowedSourceAction(const QString& source, const QString& action);

signals:
  void scriptsChanged();
  void stateChanged();
  void importingChanged(bool importing);
  void updateAlert(const QString& scriptName, const QString& log, const QString& updateUrl);

private:
  struct PendingRequest {
    UrlCallback callback;
    QTimer* timer = nullptr;
  };

  QString storageFilePath() const;
  void savePersistedScripts() const;
  QString upsertScript(UserScriptMeta meta);
  void commitImportedScript(const QString& rawScript, const QString& sourceUrl,
                            const QString& prefix, ImportCallback cb);
  void finishImport(bool ok, const QString& msg, ImportCallback cb);
  void setImporting(bool importing);
  QString pickQualityForSource(const QString& source, const QString& preferred) const;

  void onWorkerInitResult(quint64 gen, const QString& scriptId, const QString& scriptName, bool ok,
                          const QString& errorMsg,
                          const QHash<QString, QSet<QString>>& actions,
                          const QHash<QString, QStringList>& qualities);
  void dispatchMusicUrlRequest(quint64 expectedGen, const QString& source, const QString& quality,
                               const QVariantMap& oldInfo, UrlCallback cb);

  // Worker-thread methods:
  QString handleHostOp(quint64 gen, const QString& scriptId, const QString& scriptName,
                       const QString& op, const QString& payload, QString* errorOut);
  void handleLxNativeCall(quint64 gen, const QString& scriptId, const QString& scriptName,
                          const QString& payload);
  void handleInitAction(quint64 gen, const QString& scriptId, const QString& scriptName,
                        const QString& dataJson);
  void handleHttpAction(quint64 gen, const QString& dataJson);
  void handleResponseAction(const QString& dataJson);
  void handleUpdateAlertAction(quint64 gen, const QString& scriptName, const QString& dataJson);
  void callNativeOnWorker(quint64 gen, const QString& action, const QString& bodyJson);
  void completePendingOnWorker(const QString& reqKey, const QString& url, const QString& error);
  void failAllPendingOnWorker(const QString& reason);

  static QString userApiShimJs();

  MusicSdkService* m_sdkService = nullptr;
  std::unique_ptr<QjsWorker> m_worker;
  QNetworkAccessManager* m_downloadNam = nullptr;
  QNetworkReply* m_activeImportReply = nullptr;
  QTimer* m_initTimer = nullptr;

  QVector<UserScriptMeta> m_scripts;
  QString m_activeScriptId;
  QString m_activeScriptName;
  bool m_initialized = false;
  bool m_importing = false;
  QString m_statusText = QStringLiteral("未启用自定义音源");
  QHash<QString, QSet<QString>> m_supportedActions;
  QHash<QString, QStringList> m_supportedQualities;
  quint64 m_generation = 0;

  // Worker-thread-only state:
  QString m_workerSessionKey;
  quint64 m_workerGen = 0;
  quint64 m_reqSeq = 0;
  QHash<QString, PendingRequest> m_pendingRequests;
};

} // namespace irisonic
