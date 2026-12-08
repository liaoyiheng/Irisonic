#pragma once

#include <QByteArray>
#include <QHash>
#include <QJsonValue>
#include <QObject>
#include <QString>
#include <QStringList>
#include <QThread>
#include <QVariant>
#include <QVariantList>
#include <QVariantMap>

#include <chrono>
#include <functional>

struct JSRuntime;
struct JSContext;
class QNetworkAccessManager;
class QNetworkReply;
class QNetworkRequest;
class QTimer;

namespace irisonic {

struct QjsHttpRequest {
  QString reqId;
  QString url;
  QString method = QStringLiteral("GET");
  QVariantMap headers;
  QVariant body;
  QVariantMap form;
  QVariant formData;
  bool binary = false;
  int timeoutMs = 15000;
  bool applyScriptDefaults = false;
  qint64 maxResponseBytes = 0;
};

struct QjsHttpReply {
  int statusCode = 0;
  QString statusMessage;
  QString url;
  bool ok = false;
  QVariantMap headers;
  QString bodyText;
  QByteArray bodyBytes;
};

struct QjsEvalResult {
  bool ok = false;
  QString value;
  QString error;
  bool timedOut = false;
};

class QjsWorker : public QObject {
  Q_OBJECT
public:
  using HostOpHandler =
      std::function<QString(const QString& op, const QString& payload, QString* errorOut)>;
  using LogHandler = std::function<void(const QString& level, const QString& message)>;
  using HttpSuccessCallback = std::function<void(const QjsHttpReply& reply)>;
  using HttpErrorCallback = std::function<void(const QString& error)>;

  static constexpr int kMaxTimers = 128;
  static constexpr int kMaxActiveHttp = 64;
  static constexpr size_t kMemoryLimitBytes = 64ULL * 1024ULL * 1024ULL;
  static constexpr size_t kMaxStackBytes = 1ULL * 1024ULL * 1024ULL;

  explicit QjsWorker(const QString& workerName, int evalTimeoutMs = 3000);
  ~QjsWorker() override;

  void shutdown();
  void post(std::function<void()> task);

  void setHostOpHandler(HostOpHandler handler);
  void setLogHandler(LogHandler handler);
  void setEvalTimeoutMs(int timeoutMs);
  quint64 generation() const { return m_generation; }

  bool resetVm(QString* errorOut = nullptr);
  QjsEvalResult evalScript(const QString& source, const QString& filename = QStringLiteral("<eval>"));
  QjsEvalResult callGlobal(const QString& globalName, const QString& argsJson = {});
  QjsEvalResult pumpJobs(int maxJobs = 128);

  bool scheduleTimer(const QString& id, int delayMs, std::function<void()> onFire);
  void cancelTimer(const QString& id);

  bool startHttp(const QjsHttpRequest& req, HttpSuccessCallback onSuccess, HttpErrorCallback onError);
  void cancelHttp(const QString& reqId);

  static QString consoleShimJs();
  static QString sanitizeForJs(const QString& value);
  static QString defaultUserAgent();
  static QVariant decodeJsonOrString(const QString& raw);
  static QStringList decodeStringArgs(const QString& payload, int count);
  static QString encodeJsonArray(const QVariantList& list);
  static QString encodeJsonMap(const QVariantMap& map);
  static QString encodeJsonValue(const QJsonValue& val);
  static QByteArray encodeMultipartFormData(const QVariantMap& fields, QString* contentTypeOut);

private:
  void destroyOnWorkerThread();
  void cancelAllAsync();
  bool ensureVm(QString* errorOut = nullptr);
  void beginWatchdog();
  void endWatchdog();
  QjsEvalResult captureException();
  QNetworkRequest buildNetworkRequest(const QjsHttpRequest& req, QByteArray* bodyOut);
  void bindHttpReply(QNetworkReply* reply, const QjsHttpRequest& req,
                     HttpSuccessCallback onSuccess, HttpErrorCallback onError);

  static int interruptHandler(JSRuntime* rt, void* opaque);

  QThread m_thread;
  JSRuntime* m_rt = nullptr;
  JSContext* m_ctx = nullptr;
  QNetworkAccessManager* m_nam = nullptr;
  HostOpHandler m_hostOpHandler;
  LogHandler m_logHandler;
  QHash<QString, QTimer*> m_timers;
  QHash<QString, QNetworkReply*> m_replies;
  quint64 m_generation = 0;
  int m_evalTimeoutMs = 3000;
  bool m_watchdogActive = false;
  bool m_timedOut = false;
  std::chrono::steady_clock::time_point m_deadline;
};

} // namespace irisonic
