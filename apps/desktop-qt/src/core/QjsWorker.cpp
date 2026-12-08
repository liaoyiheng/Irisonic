#include "QjsWorker.h"

#include "quickjs.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QMetaObject>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QRandomGenerator>
#include <QTimer>
#include <QUrl>
#include <QUrlQuery>

#include <algorithm>
#include <memory>
#include <vector>

namespace irisonic {
namespace {

struct HeaderEntry { QByteArray name; QByteArray value; };

bool isSafeHeaderToken(const QString& t) {
  return !t.isEmpty() && !t.contains(QLatin1Char('\r')) && !t.contains(QLatin1Char('\n'));
}

QString readJsString(JSContext* ctx, JSValueConst v) {
  size_t len = 0;
  const char* s = JS_ToCStringLen(ctx, &len, v);
  QString out = s ? QString::fromUtf8(s, static_cast<qsizetype>(len)) : QString();
  if (s) JS_FreeCString(ctx, s);
  return out;
}

QString captureJsValue(JSContext* ctx, JSValueConst val) {
  if (JS_IsUndefined(val) || JS_IsNull(val)) return {};
  if (JS_IsString(val)) return readJsString(ctx, val);
  JSValue json = JS_JSONStringify(ctx, val, JS_UNDEFINED, JS_UNDEFINED);
  if (!JS_IsException(json) && JS_IsString(json)) {
    QString out = readJsString(ctx, json);
    JS_FreeValue(ctx, json);
    return out;
  }
  JS_FreeValue(ctx, JS_IsException(json) ? JS_GetException(ctx) : json);
  return readJsString(ctx, val);
}

bool unpackCallArgs(JSContext* ctx, const QString& argsJson, std::vector<JSValue>& outArgs, JSValue& outParsed) {
  outParsed = JS_UNDEFINED;
  if (argsJson.isEmpty()) return true;
  const QByteArray bytes = argsJson.toUtf8();
  JSValue parsed = JS_ParseJSON(ctx, bytes.constData(), static_cast<size_t>(bytes.size()), "<args>");
  if (JS_IsException(parsed)) return false;
  outParsed = parsed;
  if (!JS_IsArray(parsed)) { outArgs.push_back(JS_DupValue(ctx, parsed)); return true; }
  JSValue lenVal = JS_GetPropertyStr(ctx, parsed, "length");
  uint32_t count = 0;
  JS_ToUint32(ctx, &count, lenVal);
  JS_FreeValue(ctx, lenVal);
  outArgs.reserve(count);
  for (uint32_t i = 0; i < count; ++i) outArgs.push_back(JS_GetPropertyUint32(ctx, parsed, i));
  return true;
}

void buildRequestBodyAndHeaders(const QjsHttpRequest& req, QHash<QString, HeaderEntry>& headers, QByteArray& body) {
  auto setDefaultCt = [&](const QByteArray& ct) {
    if (!headers.contains(QStringLiteral("content-type"))) {
      headers.insert(QStringLiteral("content-type"), {"Content-Type", ct});
    }
  };
  if (!req.form.isEmpty()) {
    QByteArray encoded;
    for (auto it = req.form.constBegin(); it != req.form.constEnd(); ++it) {
      if (!encoded.isEmpty()) encoded.append('&');
      encoded.append(QUrl::toPercentEncoding(it.key()));
      encoded.append('=');
      encoded.append(QUrl::toPercentEncoding(it.value().toString()));
    }
    body = std::move(encoded);
    setDefaultCt("application/x-www-form-urlencoded");
    return;
  }
  if (req.formData.isValid() && !req.formData.isNull()) {
    if (req.formData.typeId() == QMetaType::QVariantMap) {
      QString ct;
      body = QjsWorker::encodeMultipartFormData(req.formData.toMap(), &ct);
      setDefaultCt(ct.toUtf8());
      return;
    }
    body = req.formData.toString().toUtf8();
    setDefaultCt("multipart/form-data");
    return;
  }
  if (!req.body.isValid() || req.body.isNull()) return;
  if (req.body.typeId() == QMetaType::QString) { body = req.body.toString().toUtf8(); return; }
  body = QJsonDocument::fromVariant(req.body).toJson(QJsonDocument::Compact);
  setDefaultCt("application/json");
}

QVariantMap collectReplyHeaders(QNetworkReply* reply) {
  QVariantMap out;
  for (const auto& pair : reply->rawHeaderPairs()) {
    const QString key = QString::fromLatin1(pair.first).toLower();
    const QString val = QString::fromLatin1(pair.second);
    if (!out.contains(key)) { out.insert(key, val); continue; }
    const QString sep = (key == QStringLiteral("set-cookie")) ? QStringLiteral("\n") : QStringLiteral(", ");
    out.insert(key, out.value(key).toString() + sep + val);
  }
  return out;
}

} // namespace

QjsWorker::QjsWorker(const QString& workerName, int evalTimeoutMs)
    : QObject(nullptr), m_evalTimeoutMs(evalTimeoutMs) {
  moveToThread(&m_thread);
  m_thread.setObjectName(workerName);
  m_thread.start();
}

QjsWorker::~QjsWorker() { shutdown(); }

void QjsWorker::shutdown() {
  if (!m_thread.isRunning()) return;
  QMetaObject::invokeMethod(this, [this]() { destroyOnWorkerThread(); }, Qt::BlockingQueuedConnection);
  m_thread.quit();
  m_thread.wait();
}

void QjsWorker::post(std::function<void()> task) {
  if (task) QMetaObject::invokeMethod(this, [fn = std::move(task)]() mutable { fn(); }, Qt::QueuedConnection);
}

void QjsWorker::setHostOpHandler(HostOpHandler handler) { m_hostOpHandler = std::move(handler); }
void QjsWorker::setLogHandler(LogHandler handler) { m_logHandler = std::move(handler); }
void QjsWorker::setEvalTimeoutMs(int timeoutMs) { m_evalTimeoutMs = std::max(100, timeoutMs); }

void QjsWorker::destroyOnWorkerThread() {
  ++m_generation;
  cancelAllAsync();
  m_hostOpHandler = nullptr;
  m_logHandler = nullptr;
  if (m_ctx) { JS_FreeContext(m_ctx); m_ctx = nullptr; }
  if (m_rt) { JS_FreeRuntime(m_rt); m_rt = nullptr; }
  delete m_nam;
  m_nam = nullptr;
}

void QjsWorker::cancelAllAsync() {
  const auto timers = m_timers.values();
  m_timers.clear();
  for (QTimer* t : timers) { t->stop(); delete t; }
  const auto replies = m_replies.values();
  m_replies.clear();
  for (QNetworkReply* r : replies) { r->disconnect(this); r->abort(); r->deleteLater(); }
}

bool QjsWorker::resetVm(QString* errorOut) {
  ++m_generation;
  cancelAllAsync();
  if (m_ctx) { JS_FreeContext(m_ctx); m_ctx = nullptr; }
  if (m_rt) { JS_FreeRuntime(m_rt); m_rt = nullptr; }
  if (!m_nam) m_nam = new QNetworkAccessManager();

  m_rt = JS_NewRuntime();
  if (!m_rt) { if (errorOut) *errorOut = QStringLiteral("Failed to create QuickJS runtime"); return false; }
  JS_SetMemoryLimit(m_rt, kMemoryLimitBytes);
  JS_SetMaxStackSize(m_rt, kMaxStackBytes);
  JS_SetInterruptHandler(m_rt, &QjsWorker::interruptHandler, this);

  m_ctx = JS_NewContext(m_rt);
  if (!m_ctx) {
    JS_FreeRuntime(m_rt);
    m_rt = nullptr;
    if (errorOut) *errorOut = QStringLiteral("Failed to create QuickJS context");
    return false;
  }
  JS_SetContextOpaque(m_ctx, this);

  auto hostCall = [](JSContext* ctx, JSValueConst, int argc, JSValueConst* argv) -> JSValue {
    auto* self = static_cast<QjsWorker*>(JS_GetContextOpaque(ctx));
    if (!self) return JS_ThrowInternalError(ctx, "Worker context unavailable");
    if (argc < 1) return JS_ThrowTypeError(ctx, "__ir_host_call requires (op, payload)");
    const QString op = readJsString(ctx, argv[0]);
    const QString payload = (argc >= 2 && !JS_IsUndefined(argv[1]) && !JS_IsNull(argv[1]))
                                ? readJsString(ctx, argv[1]) : QString();
    if (op.startsWith(QStringLiteral("console_"))) {
      if (self->m_logHandler) self->m_logHandler(op.mid(8), payload);
      return JS_NewStringLen(ctx, "", 0);
    }
    if (!self->m_hostOpHandler) return JS_ThrowInternalError(ctx, "No host op handler registered");
    QString err;
    const QString res = self->m_hostOpHandler(op, payload, &err);
    if (!err.isEmpty()) {
      const QByteArray e = err.toUtf8();
      JSValue errObj = JS_NewError(ctx);
      JS_DefinePropertyValueStr(ctx, errObj, "message",
                                JS_NewStringLen(ctx, e.constData(), static_cast<size_t>(e.size())),
                                JS_PROP_WRITABLE | JS_PROP_CONFIGURABLE);
      return JS_Throw(ctx, errObj);
    }
    const QByteArray out = res.toUtf8();
    return JS_NewStringLen(ctx, out.constData(), static_cast<size_t>(out.size()));
  };

  JSValue global = JS_GetGlobalObject(m_ctx);
  JS_SetPropertyStr(m_ctx, global, "__ir_host_call", JS_NewCFunction(m_ctx, hostCall, "__ir_host_call", 2));
  JS_FreeValue(m_ctx, global);
  return true;
}

bool QjsWorker::ensureVm(QString* errorOut) { return (m_rt && m_ctx) ? true : resetVm(errorOut); }

void QjsWorker::beginWatchdog() {
  m_timedOut = false;
  m_watchdogActive = m_evalTimeoutMs > 0;
  if (m_watchdogActive) m_deadline = std::chrono::steady_clock::now() + std::chrono::milliseconds(m_evalTimeoutMs);
}

void QjsWorker::endWatchdog() { m_watchdogActive = false; }

int QjsWorker::interruptHandler(JSRuntime*, void* opaque) {
  auto* self = static_cast<QjsWorker*>(opaque);
  if (!self || !self->m_watchdogActive) return 0;
  if (std::chrono::steady_clock::now() >= self->m_deadline) { self->m_timedOut = true; return 1; }
  return 0;
}

QjsEvalResult QjsWorker::captureException() {
  QjsEvalResult res;
  JSValue exc = JS_GetException(m_ctx);
  if (m_timedOut) { JS_FreeValue(m_ctx, exc); res.timedOut = true; res.error = QStringLiteral("QuickJS execution timed out"); return res; }
  const QString msg = readJsString(m_ctx, exc);
  JSValue stackVal = JS_GetPropertyStr(m_ctx, exc, "stack");
  const QString stack = JS_IsUndefined(stackVal) ? QString() : readJsString(m_ctx, stackVal);
  res.error = msg.isEmpty() ? QStringLiteral("QuickJS exception") : msg;
  if (!stack.isEmpty()) res.error += QLatin1Char('\n') + stack;
  JS_FreeValue(m_ctx, stackVal);
  JS_FreeValue(m_ctx, exc);
  return res;
}

QjsEvalResult QjsWorker::evalScript(const QString& source, const QString& filename) {
  QString initErr;
  if (!ensureVm(&initErr)) return {false, {}, initErr, false};
  const QByteArray src = source.toUtf8();
  const QByteArray name = filename.isEmpty() ? QByteArray("<eval>") : filename.toUtf8();
  JS_UpdateStackTop(m_rt);
  beginWatchdog();
  JSValue val = JS_Eval(m_ctx, src.constData(), static_cast<size_t>(src.size()), name.constData(), JS_EVAL_TYPE_GLOBAL);
  endWatchdog();
  if (JS_IsException(val)) return captureException();
  QjsEvalResult res{true, captureJsValue(m_ctx, val), {}, false};
  JS_FreeValue(m_ctx, val);
  return res;
}

QjsEvalResult QjsWorker::callGlobal(const QString& globalName, const QString& argsJson) {
  QString initErr;
  if (!ensureVm(&initErr)) return {false, {}, initErr, false};
  JS_UpdateStackTop(m_rt);
  JSValue global = JS_GetGlobalObject(m_ctx);
  JSValue fn = JS_GetPropertyStr(m_ctx, global, globalName.toUtf8().constData());
  if (!JS_IsFunction(m_ctx, fn)) {
    JS_FreeValue(m_ctx, fn);
    JS_FreeValue(m_ctx, global);
    return {false, {}, QStringLiteral("Global symbol is not a function: ") + globalName, false};
  }
  std::vector<JSValue> argv;
  JSValue parsed = JS_UNDEFINED;
  if (!unpackCallArgs(m_ctx, argsJson, argv, parsed)) {
    JS_FreeValue(m_ctx, parsed); JS_FreeValue(m_ctx, fn); JS_FreeValue(m_ctx, global);
    return captureException();
  }
  beginWatchdog();
  JSValue ret = JS_Call(m_ctx, fn, global, static_cast<int>(argv.size()), argv.empty() ? nullptr : argv.data());
  endWatchdog();
  for (JSValue v : argv) JS_FreeValue(m_ctx, v);
  JS_FreeValue(m_ctx, parsed); JS_FreeValue(m_ctx, fn); JS_FreeValue(m_ctx, global);
  if (JS_IsException(ret)) return captureException();
  QjsEvalResult res{true, captureJsValue(m_ctx, ret), {}, false};
  JS_FreeValue(m_ctx, ret);
  return res;
}

QjsEvalResult QjsWorker::pumpJobs(int maxJobs) {
  if (!m_rt || !m_ctx) return {true, {}, {}, false};
  const int limit = maxJobs > 0 ? maxJobs : 64;
  JS_UpdateStackTop(m_rt);
  beginWatchdog();
  for (int i = 0; i < limit; ++i) {
    JSContext* jobCtx = nullptr;
    const int rc = JS_ExecutePendingJob(m_rt, &jobCtx);
    if (rc == 0) { endWatchdog(); return {true, {}, {}, false}; }
    if (rc < 0) { endWatchdog(); return captureException(); }
  }
  endWatchdog();
  return {true, {}, {}, false};
}

bool QjsWorker::scheduleTimer(const QString& id, int delayMs, std::function<void()> onFire) {
  if (id.isEmpty() || !onFire) return false;
  cancelTimer(id);
  if (m_timers.size() >= kMaxTimers) return false;
  auto* timer = new QTimer();
  timer->setSingleShot(true);
  const quint64 expectedGen = m_generation;
  m_timers.insert(id, timer);
  QObject::connect(timer, &QTimer::timeout, this,
                   [this, id, timer, expectedGen, fn = std::move(onFire)]() mutable {
                     const bool active = (m_generation == expectedGen && m_timers.value(id) == timer);
                     if (active) m_timers.remove(id);
                     timer->deleteLater();
                     if (active) fn();
                   });
  timer->start(std::max(0, delayMs));
  return true;
}

void QjsWorker::cancelTimer(const QString& id) {
  if (QTimer* t = m_timers.take(id)) { t->stop(); t->deleteLater(); }
}

bool QjsWorker::startHttp(const QjsHttpRequest& req, HttpSuccessCallback onSuccess, HttpErrorCallback onError) {
  const QUrl url(req.url);
  const QString scheme = url.scheme().toLower();
  if (!url.isValid() || (scheme != QStringLiteral("http") && scheme != QStringLiteral("https"))) {
    if (onError) onError(QStringLiteral("Invalid HTTP URL"));
    return false;
  }
  if (!m_nam) m_nam = new QNetworkAccessManager();
  cancelHttp(req.reqId);
  if (m_replies.size() >= kMaxActiveHttp) {
    if (onError) onError(QStringLiteral("Active HTTP request limit exceeded"));
    return false;
  }
  QByteArray bodyBytes;
  QNetworkRequest netReq = buildNetworkRequest(req, &bodyBytes);
  const QByteArray verb = req.method.trimmed().isEmpty() ? QByteArray("GET") : req.method.trimmed().toUpper().toUtf8();
  QNetworkReply* reply = (verb == "GET" && bodyBytes.isEmpty()) ? m_nam->get(netReq)
                                                                : m_nam->sendCustomRequest(netReq, verb, bodyBytes);
  bindHttpReply(reply, req, std::move(onSuccess), std::move(onError));
  return true;
}

QNetworkRequest QjsWorker::buildNetworkRequest(const QjsHttpRequest& req, QByteArray* bodyOut) {
  // Set defaults FIRST, then overwrite with explicit script/SDK headers (case-insensitive).
  QHash<QString, HeaderEntry> merged;
  merged.insert(QStringLiteral("user-agent"), {"User-Agent", defaultUserAgent().toUtf8()});
  if (req.applyScriptDefaults) merged.insert(QStringLiteral("accept"), {"Accept", "application/json"});
  for (auto it = req.headers.constBegin(); it != req.headers.constEnd(); ++it) {
    if (it.value().isNull() || !it.value().isValid()) continue;
    const QString k = it.key().trimmed(), v = it.value().toString();
    if (isSafeHeaderToken(k) && isSafeHeaderToken(v)) merged.insert(k.toLower(), {k.toUtf8(), v.toUtf8()});
  }
  buildRequestBodyAndHeaders(req, merged, *bodyOut);

  QNetworkRequest netReq{QUrl(req.url)};
  netReq.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
  netReq.setMaximumRedirectsAllowed(10);
  netReq.setTransferTimeout(std::clamp(req.timeoutMs > 0 ? req.timeoutMs : 15000, 1000, 30000));
  for (auto it = merged.constBegin(); it != merged.constEnd(); ++it) netReq.setRawHeader(it.value().name, it.value().value);
  return netReq;
}

void QjsWorker::bindHttpReply(QNetworkReply* reply, const QjsHttpRequest& req,
                              HttpSuccessCallback onSuccess, HttpErrorCallback onError) {
  const quint64 expectedGen = m_generation;
  const QString reqId = req.reqId;
  const bool binary = req.binary;
  const qint64 maxBytes = req.maxResponseBytes;
  auto sizeExceeded = std::make_shared<bool>(false);
  m_replies.insert(reqId, reply);

  if (maxBytes > 0) {
    QObject::connect(reply, &QNetworkReply::downloadProgress, this,
                     [reply, maxBytes, sizeExceeded](qint64 rec, qint64 tot) {
                       if (rec > maxBytes || tot > maxBytes) { *sizeExceeded = true; reply->abort(); }
                     });
  }
  QObject::connect(
      reply, &QNetworkReply::finished, this,
      [this, reply, reqId, expectedGen, binary, maxBytes, sizeExceeded,
       onSuccess = std::move(onSuccess), onError = std::move(onError)]() mutable {
        const bool current = (m_generation == expectedGen && m_replies.value(reqId) == reply);
        if (current) m_replies.remove(reqId);
        reply->deleteLater();
        if (!current) return;
        if (*sizeExceeded) { if (onError) onError(QStringLiteral("Response size limit exceeded")); return; }
        const QVariant statusAttr = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute);
        const int statusCode = statusAttr.isValid() ? statusAttr.toInt() : 0;
        if (statusCode <= 0) {
          const QString err = reply->errorString();
          if (onError) onError(err.isEmpty() ? QStringLiteral("Network request failed") : err);
          return;
        }
        const QByteArray bytes = reply->readAll();
        if (maxBytes > 0 && bytes.size() > maxBytes) {
          if (onError) onError(QStringLiteral("Response size limit exceeded"));
          return;
        }
        QjsHttpReply out{statusCode,
                         reply->attribute(QNetworkRequest::HttpReasonPhraseAttribute).toString(),
                         reply->url().toString(),
                         statusCode >= 200 && statusCode < 300,
                         collectReplyHeaders(reply),
                         binary ? QString() : QString::fromUtf8(bytes),
                         bytes};
        if (onSuccess) onSuccess(out);
      });
}

void QjsWorker::cancelHttp(const QString& reqId) {
  if (QNetworkReply* r = m_replies.take(reqId)) { r->disconnect(this); r->abort(); r->deleteLater(); }
}

QByteArray QjsWorker::encodeMultipartFormData(const QVariantMap& fields, QString* contentTypeOut) {
  const QByteArray boundary = QByteArray("----IrisonicForm") + QByteArray::number(QRandomGenerator::global()->generate64(), 16);
  if (contentTypeOut) *contentTypeOut = QStringLiteral("multipart/form-data; boundary=") + QString::fromLatin1(boundary);
  QByteArray body;
  for (auto it = fields.constBegin(); it != fields.constEnd(); ++it) {
    body.append("--").append(boundary).append("\r\nContent-Disposition: form-data; name=\"")
        .append(it.key().toUtf8()).append("\"\r\n\r\n").append(it.value().toString().toUtf8()).append("\r\n");
  }
  return body.append("--").append(boundary).append("--\r\n");
}

QString QjsWorker::consoleShimJs() {
  return QStringLiteral(R"JS((function(){
  const hc=globalThis.__ir_host_call, fmt=(v)=>{try{return String(v);}catch{return '[object]';}};
  const log=(l)=>(...a)=>hc(l,a.map(fmt).join(' '));
  globalThis.console={log:log('console_log'),info:log('console_info'),warn:log('console_warn'),error:log('console_error'),debug:log('console_log')};
})();)JS");
}

QString QjsWorker::sanitizeForJs(const QString& value) {
  if (value.isEmpty()) return value;
  QString out;
  out.reserve(value.size());
  for (qsizetype i = 0; i < value.size(); ++i) {
    const ushort u = value.at(i).unicode();
    if (u == 0 || (u >= 0xDC00 && u <= 0xDFFF)) continue;
    if (u >= 0xD800 && u <= 0xDBFF) {
      if (i + 1 < value.size() && value.at(i + 1).unicode() >= 0xDC00 && value.at(i + 1).unicode() <= 0xDFFF) {
        out.append(value.at(i)); out.append(value.at(++i));
      }
      continue;
    }
    out.append(QChar(u));
  }
  return out;
}

QString QjsWorker::defaultUserAgent() {
  return QStringLiteral("Mozilla/5.0 (Windows NT 10.0; WOW64) AppleWebKit/537.36 "
                        "(KHTML, like Gecko) Chrome/69.0.3497.100 Safari/537.36");
}

QVariant QjsWorker::decodeJsonOrString(const QString& raw) {
  if (raw.isEmpty()) return {};
  QJsonParseError err{};
  const QJsonDocument doc = QJsonDocument::fromJson(QByteArray("[") + raw.toUtf8() + QByteArray("]"), &err);
  return (err.error != QJsonParseError::NoError || !doc.isArray() || doc.array().isEmpty())
             ? QVariant(raw) : doc.array().at(0).toVariant();
}

QStringList QjsWorker::decodeStringArgs(const QString& payload, int count) {
  QStringList out;
  out.reserve(count);
  const QJsonArray arr = QJsonDocument::fromJson(payload.toUtf8()).array();
  for (int i = 0; i < count; ++i) out.append(i < arr.size() ? arr.at(i).toVariant().toString() : QString());
  return out;
}

QString QjsWorker::encodeJsonArray(const QVariantList& list) {
  return QString::fromUtf8(QJsonDocument::fromVariant(list).toJson(QJsonDocument::Compact));
}

QString QjsWorker::encodeJsonMap(const QVariantMap& map) {
  return QString::fromUtf8(QJsonDocument::fromVariant(map).toJson(QJsonDocument::Compact));
}

QString QjsWorker::encodeJsonValue(const QJsonValue& val) {
  const QByteArray wrapped = QJsonDocument(QJsonArray{val}).toJson(QJsonDocument::Compact);
  return wrapped.size() < 2 ? QStringLiteral("null") : QString::fromUtf8(wrapped.mid(1, wrapped.size() - 2));
}

} // namespace irisonic
