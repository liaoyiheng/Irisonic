#pragma once

#include <QJsonObject>
#include <QObject>
#include <QString>
#include <QVector>

#include <functional>

class QNetworkAccessManager;
class QTimer;
class QWebSocket;

namespace irisonic {

class CloudApiClient : public QObject {
  Q_OBJECT

public:
  using JsonCallback = std::function<void(bool ok, int httpStatus, const QJsonObject& json, const QString& error)>;

  explicit CloudApiClient(QObject* parent = nullptr);
  ~CloudApiClient() override;

  void setServerUrl(const QString& serverUrl);
  QString serverUrl() const { return m_serverUrl; }

  void setTokens(const QString& accessToken, const QString& refreshToken);
  void clearAuth();
  QString accessToken() const { return m_accessToken; }
  QString refreshToken() const { return m_refreshToken; }
  quint64 authEpoch() const { return m_authEpoch; }

  bool wsConnected() const { return m_wsConnected; }
  void connectWebSocket();
  void disconnectWebSocket();

  void requestJson(const QString& method, const QString& path, const QJsonObject& body,
                   bool authenticated, JsonCallback cb);

signals:
  void tokensUpdated(const QString& accessToken, const QString& refreshToken,
                     qint64 expiresInSec, const QJsonObject& userObj);
  void authExpired(const QString& reason);
  void wsConnectedChanged(bool connected);
  void wsEventReceived(const QString& event, const QJsonObject& data);

private:
  struct PendingRetry {
    QString method;
    QString path;
    QJsonObject body;
    JsonCallback callback;
    quint64 epoch = 0;
  };

  void sendRequestInternal(const QString& method, const QString& path, const QJsonObject& body,
                           bool authenticated, bool retried, quint64 epoch, JsonCallback cb);
  void startTokenRefresh(quint64 epoch);
  void scheduleWsReconnect();
  void openWsSocket();
  void teardownWsSocket();

  static QString extractErrorMessage(int httpStatus, const QByteArray& rawBody,
                                     const QJsonObject& json, const QString& networkErr);

  QNetworkAccessManager* m_nam = nullptr;
  QWebSocket* m_ws = nullptr;
  QTimer* m_wsPingTimer = nullptr;
  QTimer* m_wsReconnectTimer = nullptr;

  QString m_serverUrl;
  QString m_accessToken;
  QString m_refreshToken;
  quint64 m_authEpoch = 0;

  bool m_refreshingToken = false;
  QVector<PendingRetry> m_pending401Retries;

  bool m_wsShouldConnect = false;
  bool m_wsConnected = false;
  int m_wsReconnectDelayMs = 2000;
};

} // namespace irisonic
