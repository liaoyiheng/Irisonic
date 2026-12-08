#include "CloudApiClient.h"

#include "CloudModels.h"

#include <QAbstractSocket>
#include <QJsonDocument>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QTimer>
#include <QUrl>
#include <QWebSocket>

#include <algorithm>

namespace irisonic {
namespace {

constexpr int kRequestTimeoutMs = 15000;
constexpr int kWsPingIntervalMs = 25000;
constexpr int kWsInitialBackoffMs = 2000;
constexpr int kWsMaxBackoffMs = 30000;

} // namespace

CloudApiClient::CloudApiClient(QObject* parent)
    : QObject(parent),
      m_nam(new QNetworkAccessManager(this)),
      m_wsPingTimer(new QTimer(this)),
      m_wsReconnectTimer(new QTimer(this)),
      m_serverUrl(cloud::defaultServerUrl()) {
  m_wsPingTimer->setInterval(kWsPingIntervalMs);
  connect(m_wsPingTimer, &QTimer::timeout, this, [this]() {
    if (m_wsConnected) m_ws->ping();
  });
  m_wsReconnectTimer->setSingleShot(true);
  connect(m_wsReconnectTimer, &QTimer::timeout, this, [this]() {
    if (!m_wsShouldConnect || m_accessToken.isEmpty()) return;
    // An idle client may only discover an expired token when the socket reconnects.
    requestJson(QStringLiteral("GET"), QStringLiteral("/api/v1/me"), {}, true,
                [this](bool ok, int, const QJsonObject&, const QString&) {
                  if (!m_wsShouldConnect || m_wsConnected) return;
                  if (ok) openWsSocket();
                  else scheduleWsReconnect();
                });
  });
}

CloudApiClient::~CloudApiClient() {
  blockSignals(true);
  disconnectWebSocket();
}

void CloudApiClient::setServerUrl(const QString& serverUrl) {
  m_serverUrl = cloud::normalizeServerUrl(serverUrl);
}

void CloudApiClient::setTokens(const QString& accessToken, const QString& refreshToken) {
  m_accessToken = accessToken.trimmed();
  if (!refreshToken.trimmed().isEmpty()) {
    m_refreshToken = refreshToken.trimmed();
  }
}

void CloudApiClient::clearAuth() {
  ++m_authEpoch;
  m_accessToken.clear();
  m_refreshToken.clear();
  m_refreshingToken = false;
  m_pending401Retries.clear();
  disconnectWebSocket();
}

void CloudApiClient::requestJson(const QString& method, const QString& path, const QJsonObject& body,
                                 bool authenticated, JsonCallback cb) {
  sendRequestInternal(method, path, body, authenticated, false, m_authEpoch, std::move(cb));
}

void CloudApiClient::sendRequestInternal(const QString& method, const QString& path, const QJsonObject& body,
                                         bool authenticated, bool retried, quint64 epoch, JsonCallback cb) {
  const QString fullUrl = m_serverUrl + (path.startsWith(QLatin1Char('/')) ? path : (QLatin1Char('/') + path));
  QNetworkRequest req{QUrl(fullUrl)};
  req.setTransferTimeout(kRequestTimeoutMs);
  req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
  req.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json; charset=utf-8"));
  req.setRawHeader("Accept", "application/json");
  req.setRawHeader("User-Agent", "Irisonic-Qt/1.0 (Windows)");
  if (authenticated && !m_accessToken.isEmpty()) {
    req.setRawHeader("Authorization", QByteArray("Bearer ") + m_accessToken.toUtf8());
  }

  const QString verb = method.trimmed().toUpper();
  const QByteArray payload = (verb == QStringLiteral("GET") || verb == QStringLiteral("DELETE"))
                                 ? QByteArray()
                                 : QJsonDocument(body).toJson(QJsonDocument::Compact);

  QNetworkReply* reply = nullptr;
  if (verb == QStringLiteral("GET")) {
    reply = m_nam->get(req);
  } else if (verb == QStringLiteral("POST")) {
    reply = m_nam->post(req, payload);
  } else if (verb == QStringLiteral("PUT")) {
    reply = m_nam->put(req, payload);
  } else if (verb == QStringLiteral("DELETE")) {
    reply = m_nam->deleteResource(req);
  } else {
    reply = m_nam->sendCustomRequest(req, verb.toUtf8(), payload);
  }

  connect(reply, &QNetworkReply::finished, this,
          [this, reply, verb, path, body, authenticated, retried, epoch,
           sentToken = authenticated ? m_accessToken : QString{}, cb = std::move(cb)]() mutable {
            const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
            const QNetworkReply::NetworkError netErr = reply->error();
            const QString netErrStr = reply->errorString();
            const QByteArray raw = reply->readAll();
            reply->deleteLater();

            if (epoch != m_authEpoch) return;

            QJsonParseError parseErr{};
            const QJsonDocument doc = QJsonDocument::fromJson(raw, &parseErr);
            const QJsonObject json = (parseErr.error == QJsonParseError::NoError && doc.isObject()) ? doc.object() : QJsonObject{};

            if (authenticated && !retried && status == 401) {
              if (sentToken != m_accessToken) {
                sendRequestInternal(verb, path, body, true, true, epoch, std::move(cb));
                return;
              }
              m_pending401Retries.append(PendingRetry{verb, path, body, std::move(cb), epoch});
              if (!m_refreshingToken) startTokenRefresh(epoch);
              return;
            }

            const bool ok = (status >= 200 && status < 300) && (netErr == QNetworkReply::NoError);
            const QString errorMsg = ok ? QString() : extractErrorMessage(status, raw, json, netErrStr);
            if (cb) cb(ok, status, json, errorMsg);
          });
}

void CloudApiClient::startTokenRefresh(quint64 epoch) {
  if (m_refreshToken.isEmpty()) {
    const auto queued = std::move(m_pending401Retries);
    m_pending401Retries.clear();
    const QString msg = QStringLiteral("登录会话已过期，请重新登录");
    for (const PendingRetry& item : queued) {
      if (item.callback) item.callback(false, 401, {}, msg);
    }
    if (epoch == m_authEpoch) emit authExpired(msg);
    return;
  }

  m_refreshingToken = true;
  const QJsonObject body{{QStringLiteral("refresh_token"), m_refreshToken}};
  sendRequestInternal(
      QStringLiteral("POST"), QStringLiteral("/api/v1/auth/refresh"), body, false, true, epoch,
      [this, epoch](bool ok, int status, const QJsonObject& json, const QString& err) {
        if (epoch != m_authEpoch) return;
        m_refreshingToken = false;
        auto queued = std::move(m_pending401Retries);
        m_pending401Retries.clear();

        const QString newAccess = json.value(QStringLiteral("access_token")).toString().trimmed();
        const QString newRefresh = json.value(QStringLiteral("refresh_token")).toString().trimmed();
        if (ok && !newAccess.isEmpty()) {
          setTokens(newAccess, newRefresh);
          emit tokensUpdated(m_accessToken, m_refreshToken,
                             json.value(QStringLiteral("expires_in")).toInteger(0),
                             json.value(QStringLiteral("user")).toObject());
          if (epoch != m_authEpoch) return;
          for (PendingRetry& item : queued) {
            sendRequestInternal(item.method, item.path, item.body, true, true, epoch, std::move(item.callback));
          }
          if (m_wsShouldConnect && !m_wsConnected) scheduleWsReconnect();
          return;
        }

        const QString reason = err.isEmpty() ? QStringLiteral("登录会话已过期，请重新登录") : err;
        for (const PendingRetry& item : queued) {
          if (item.callback) item.callback(false, status, json, reason);
        }
        if (status == 401 || status == 403) {
          emit authExpired(reason);
        }
      });
}

void CloudApiClient::connectWebSocket() {
  m_wsShouldConnect = true;
  m_wsReconnectDelayMs = kWsInitialBackoffMs;
  m_wsReconnectTimer->stop();
  if (!m_accessToken.isEmpty()) openWsSocket();
}

void CloudApiClient::disconnectWebSocket() {
  m_wsShouldConnect = false;
  m_wsPingTimer->stop();
  m_wsReconnectTimer->stop();
  teardownWsSocket();
  if (m_wsConnected) {
    m_wsConnected = false;
    emit wsConnectedChanged(false);
  }
}

void CloudApiClient::teardownWsSocket() {
  if (!m_ws) return;
  m_ws->disconnect(this);
  m_ws->abort();
  m_ws->deleteLater();
  m_ws = nullptr;
}

void CloudApiClient::openWsSocket() {
  teardownWsSocket();
  if (!m_wsShouldConnect || m_accessToken.isEmpty()) return;

  m_ws = new QWebSocket(QString(), QWebSocketProtocol::VersionLatest, this);
  connect(m_ws, &QWebSocket::connected, this, [this]() {
    m_wsReconnectDelayMs = kWsInitialBackoffMs;
    m_wsPingTimer->start();
    if (!m_wsConnected) {
      m_wsConnected = true;
      emit wsConnectedChanged(true);
    }
  });
  connect(m_ws, &QWebSocket::disconnected, this, [this]() {
    m_wsPingTimer->stop();
    if (m_wsConnected) {
      m_wsConnected = false;
      emit wsConnectedChanged(false);
    }
    if (m_wsShouldConnect) scheduleWsReconnect();
  });
  connect(m_ws, &QWebSocket::errorOccurred, this, [this](QAbstractSocket::SocketError) {
    m_wsPingTimer->stop();
    if (m_wsConnected) {
      m_wsConnected = false;
      emit wsConnectedChanged(false);
    }
    if (m_wsShouldConnect) scheduleWsReconnect();
  });
  connect(m_ws, &QWebSocket::textMessageReceived, this, [this](const QString& message) {
    const QJsonDocument doc = QJsonDocument::fromJson(message.toUtf8());
    if (!doc.isObject()) return;
    const QJsonObject obj = doc.object();
    if (obj.value(QStringLiteral("type")).toString() == QStringLiteral("pong")) return;
    QString event = obj.value(QStringLiteral("event")).toString();
    if (event.isEmpty()) event = obj.value(QStringLiteral("type")).toString();
    if (!event.isEmpty()) emit wsEventReceived(event, obj.value(QStringLiteral("data")).toObject());
  });

  m_ws->open(cloud::buildWsUrl(m_serverUrl, m_accessToken));
}

void CloudApiClient::scheduleWsReconnect() {
  if (!m_wsShouldConnect || m_wsReconnectTimer->isActive()) return;
  m_wsReconnectTimer->start(m_wsReconnectDelayMs);
  m_wsReconnectDelayMs = std::min(m_wsReconnectDelayMs * 2, kWsMaxBackoffMs);
}

QString CloudApiClient::extractErrorMessage(int httpStatus, const QByteArray& rawBody,
                                            const QJsonObject& json, const QString& networkErr) {
  for (const QLatin1String& key : {QLatin1String("error"), QLatin1String("message"), QLatin1String("detail")}) {
    const QString msg = json.value(key).toString().trimmed();
    if (!msg.isEmpty()) return msg;
  }
  const QString bodyText = QString::fromUtf8(rawBody).trimmed();
  if (!bodyText.isEmpty() && bodyText.size() < 240 && !bodyText.startsWith(QLatin1Char('<'))) {
    return bodyText;
  }
  if (httpStatus > 0) return QStringLiteral("服务器返回错误 (HTTP %1)").arg(httpStatus);
  return networkErr.isEmpty() ? QStringLiteral("网络请求失败") : networkErr;
}

} // namespace irisonic
