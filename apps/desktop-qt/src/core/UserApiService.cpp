#include "UserApiService.h"

#include "HostCrypto.h"
#include "MusicSdkService.h"

#include <QCoreApplication>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMetaObject>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QSaveFile>
#include <QStandardPaths>
#include <QTimer>
#include <QUrl>

#include <algorithm>

namespace irisonic {
namespace {

QString stripUtf8Bom(QString text) {
  if (!text.isEmpty() && text.at(0) == QChar(0xFEFF)) text.remove(0, 1);
  return text;
}
QString resolveLocalFilePath(const QString& rawInput) {
  QString s = rawInput.trimmed();
  if (s.size() >= 2 && s.startsWith(QLatin1Char('"')) && s.endsWith(QLatin1Char('"'))) s = s.mid(1, s.size() - 2);
  return s.startsWith(QStringLiteral("file:"), Qt::CaseInsensitive) ? QUrl(s).toLocalFile() : QDir::fromNativeSeparators(s);
}
QString formatReadyStatusText(const QHash<QString, QSet<QString>>& actions) {
  static const QStringList kOrder = {QStringLiteral("wy"), QStringLiteral("tx"), QStringLiteral("kg"), QStringLiteral("kw"), QStringLiteral("mg")};
  QStringList enabled;
  for (const QString& s : kOrder) if (!actions.value(s).isEmpty()) enabled.append(s);
  return enabled.isEmpty() ? QStringLiteral("已就绪") : QStringLiteral("已就绪 (") + enabled.join(QLatin1Char('/')) + QLatin1Char(')');
}
} // namespace

UserApiService::UserApiService(MusicSdkService* sdkService, QObject* parent)
    : QObject(parent), m_sdkService(sdkService),
      m_worker(std::make_unique<QjsWorker>(QStringLiteral("UserApiQjsWorker"), 5000)),
      m_downloadNam(new QNetworkAccessManager(this)), m_initTimer(new QTimer(this)) {
  m_initTimer->setSingleShot(true);
}
UserApiService::~UserApiService() {
  if (m_activeImportReply) { m_activeImportReply->abort(); m_activeImportReply->deleteLater(); m_activeImportReply = nullptr; }
  if (m_worker) {
    m_worker->post([this]() { failAllPendingOnWorker(QStringLiteral("UserApiService disposed")); });
    m_worker->shutdown();
  }
}
bool UserApiService::isValidHttpUrl(const QString& url) {
  if (url.isEmpty() || url.size() > kMaxUrlLength) return false;
  const QUrl parsed(url);
  if (!parsed.isValid()) return false;
  const QString scheme = parsed.scheme().toLower();
  return (scheme == QStringLiteral("http") || scheme == QStringLiteral("https")) && !parsed.host().isEmpty();
}
bool UserApiService::isAllowedSourceAction(const QString& source, const QString& action) {
  if (source == QStringLiteral("local")) return action == QStringLiteral("musicUrl") || action == QStringLiteral("lyric") || action == QStringLiteral("pic");
  return (source == QStringLiteral("kw") || source == QStringLiteral("kg") || source == QStringLiteral("tx") ||
          source == QStringLiteral("wy") || source == QStringLiteral("mg")) && action == QStringLiteral("musicUrl");
}
QString UserApiService::storageFilePath() const {
  return QDir(QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)).filePath(QStringLiteral("user_scripts.json"));
}

void UserApiService::loadPersistedScripts() {
  QFile file(storageFilePath());
  if (!file.exists() || !file.open(QIODevice::ReadOnly)) return;
  const QJsonDocument doc = QJsonDocument::fromJson(file.readAll());
  if (!doc.isObject()) return;
  const QJsonObject root = doc.object();
  const QString savedActiveId = root.value(QStringLiteral("activeScriptId")).toString();
  m_scripts.clear();
  for (const QJsonValue& val : root.value(QStringLiteral("scripts")).toArray()) {
    const QJsonObject o = val.toObject();
    UserScriptMeta meta{o.value(QStringLiteral("id")).toString(), o.value(QStringLiteral("name")).toString(),
                        o.value(QStringLiteral("description")).toString(), o.value(QStringLiteral("version")).toString(),
                        o.value(QStringLiteral("author")).toString(), o.value(QStringLiteral("homepage")).toString(),
                        o.value(QStringLiteral("sourceUrl")).toString(), o.value(QStringLiteral("scriptContent")).toString(),
                        o.value(QStringLiteral("createdAtMs")).toVariant().toLongLong()};
    if (!meta.id.isEmpty() && !meta.scriptContent.isEmpty()) m_scripts.append(std::move(meta));
  }
  emit scriptsChanged();
  if (!savedActiveId.isEmpty() && std::any_of(m_scripts.cbegin(), m_scripts.cend(), [&](const UserScriptMeta& s) { return s.id == savedActiveId; })) {
    activateScript(savedActiveId);
  }
}

void UserApiService::savePersistedScripts() const {
  const QString path = storageFilePath();
  QDir().mkpath(QFileInfo(path).absolutePath());
  QJsonArray arr;
  for (const UserScriptMeta& s : m_scripts) {
    arr.append(QJsonObject{{QStringLiteral("id"), s.id}, {QStringLiteral("name"), s.name},
                           {QStringLiteral("description"), s.description}, {QStringLiteral("version"), s.version},
                           {QStringLiteral("author"), s.author}, {QStringLiteral("homepage"), s.homepage},
                           {QStringLiteral("sourceUrl"), s.sourceUrl}, {QStringLiteral("scriptContent"), s.scriptContent},
                           {QStringLiteral("createdAtMs"), static_cast<qint64>(s.createdAtMs)}});
  }
  QSaveFile out(path);
  if (out.open(QIODevice::WriteOnly)) {
    out.write(QJsonDocument(QJsonObject{{QStringLiteral("activeScriptId"), m_activeScriptId}, {QStringLiteral("scripts"), arr}}).toJson(QJsonDocument::Indented));
    out.commit();
  }
}

QString UserApiService::upsertScript(UserScriptMeta meta) {
  for (UserScriptMeta& existing : m_scripts) { if (existing.id == meta.id) { existing = std::move(meta); return existing.id; } }
  m_scripts.append(std::move(meta));
  return m_scripts.last().id;
}
void UserApiService::setImporting(bool importing) { if (m_importing != importing) { m_importing = importing; emit importingChanged(importing); } }
void UserApiService::finishImport(bool ok, const QString& msg, ImportCallback cb) { setImporting(false); if (cb) cb(ok, msg); }
void UserApiService::commitImportedScript(const QString& rawScript, const QString& sourceUrl,
                                          const QString& prefix, ImportCallback cb) {
  UserScriptMeta meta = UserScriptMeta::parseHeader(rawScript, sourceUrl);
  const QString name = meta.name;
  const QString id = upsertScript(std::move(meta));
  savePersistedScripts(); emit scriptsChanged(); activateScript(id);
  finishImport(true, prefix + name, std::move(cb));
}
QString UserApiService::importOrUpdateCloudScript(const QString& cloudId, const QString& name,
                                                  const QString& version, const QString& scriptContent) {
  const QString cleanId = cloudId.trimmed();
  const QString raw = stripUtf8Bom(scriptContent);
  if (cleanId.isEmpty() || raw.trimmed().isEmpty() || raw.toUtf8().size() > kMaxScriptBytes) return {};
  UserScriptMeta meta = UserScriptMeta::parseHeader(raw, QStringLiteral("cloud://") + cleanId);
  meta.id = QStringLiteral("cloud_") + cleanId;
  if (!name.trimmed().isEmpty()) meta.name = name.trimmed();
  if (!version.trimmed().isEmpty()) meta.version = version.trimmed();
  const QString id = upsertScript(std::move(meta));
  savePersistedScripts(); emit scriptsChanged(); activateScript(id);
  return id;
}

void UserApiService::importLocalScript(const QString& filePathOrFileUrl, ImportCallback cb) {
  const QString path = resolveLocalFilePath(filePathOrFileUrl);
  const QFileInfo info(path);
  if (path.isEmpty() || !info.exists() || !info.isFile()) { finishImport(false, QStringLiteral("找不到指定的本地脚本文件"), std::move(cb)); return; }
  if (info.size() <= 0 || info.size() > kMaxScriptBytes) { finishImport(false, QStringLiteral("脚本文件为空或超过 4 MiB 限制"), std::move(cb)); return; }
  QFile file(path);
  if (!file.open(QIODevice::ReadOnly)) { finishImport(false, QStringLiteral("无法读取脚本文件: ") + file.errorString(), std::move(cb)); return; }
  const QString raw = stripUtf8Bom(QString::fromUtf8(file.readAll()));
  file.close();
  if (raw.trimmed().isEmpty()) { finishImport(false, QStringLiteral("脚本内容为空"), std::move(cb)); return; }
  commitImportedScript(raw, {}, QStringLiteral("已导入并启用音源: "), std::move(cb));
}

void UserApiService::importOnlineScript(const QString& urlText, ImportCallback cb) {
  const QString trimmedUrl = urlText.trimmed();
  if (!isValidHttpUrl(trimmedUrl)) { finishImport(false, QStringLiteral("请输入有效的 http:// 或 https:// 脚本地址"), std::move(cb)); return; }
  if (m_activeImportReply) { m_activeImportReply->abort(); m_activeImportReply->deleteLater(); m_activeImportReply = nullptr; }
  setImporting(true);
  QNetworkRequest req{QUrl(trimmedUrl)};
  req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
  req.setMaximumRedirectsAllowed(10);
  req.setTransferTimeout(15000);
  req.setRawHeader("User-Agent", QjsWorker::defaultUserAgent().toUtf8());
  req.setRawHeader("Accept", "text/javascript, application/javascript, text/plain, */*");
  QNetworkReply* reply = m_downloadNam->get(req);
  m_activeImportReply = reply;
  auto sizeExceeded = std::make_shared<bool>(false);
  connect(reply, &QNetworkReply::downloadProgress, this, [reply, sizeExceeded](qint64 rec, qint64 tot) {
    if (rec > kMaxScriptBytes || tot > kMaxScriptBytes) { *sizeExceeded = true; reply->abort(); }
  });
  connect(reply, &QNetworkReply::finished, this, [this, reply, trimmedUrl, sizeExceeded, cb = std::move(cb)]() mutable {
    if (m_activeImportReply == reply) m_activeImportReply = nullptr;
    const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    const QByteArray bytes = reply->readAll();
    const QString errStr = reply->errorString();
    reply->deleteLater();
    if (*sizeExceeded || bytes.size() > kMaxScriptBytes) { finishImport(false, QStringLiteral("在线脚本超过 4 MiB 大小限制"), std::move(cb)); return; }
    if (status < 200 || status >= 300) {
      finishImport(false, QStringLiteral("在线脚本下载失败 (HTTP %1): %2").arg(status).arg(errStr), std::move(cb));
      return;
    }
    const QString raw = stripUtf8Bom(QString::fromUtf8(bytes));
    const QString trimmed = raw.trimmed();
    if (trimmed.isEmpty() || trimmed.startsWith(QStringLiteral("<!doctype html"), Qt::CaseInsensitive) ||
        trimmed.startsWith(QStringLiteral("<html"), Qt::CaseInsensitive)) {
      finishImport(false, QStringLiteral("下载的内容不是有效的 JS 音源脚本"), std::move(cb));
      return;
    }
    commitImportedScript(raw, trimmedUrl, QStringLiteral("已在线导入并启用音源: "), std::move(cb));
  });
}

void UserApiService::activateScript(const QString& scriptId) {
  auto it = std::find_if(m_scripts.cbegin(), m_scripts.cend(), [&](const UserScriptMeta& s) { return s.id == scriptId; });
  if (it == m_scripts.cend()) return;
  const UserScriptMeta script = *it;
  const quint64 gen = ++m_generation;
  m_initTimer->stop();
  m_activeScriptId = script.id; m_activeScriptName = script.name; m_initialized = false;
  m_supportedActions.clear(); m_supportedQualities.clear();
  m_statusText = QStringLiteral("正在初始化音源: ") + script.name;
  savePersistedScripts(); emit scriptsChanged(); emit stateChanged();

  QFile preloadFile(QCoreApplication::applicationDirPath() + QStringLiteral("/assets/sdk/user-api-preload.js"));
  if (!preloadFile.open(QIODevice::ReadOnly)) {
    onWorkerInitResult(gen, script.id, script.name, false, QStringLiteral("缺少 user-api-preload.js"), {}, {});
    return;
  }
  const QString preloadSource = QString::fromUtf8(preloadFile.readAll());
  preloadFile.close();

  m_initTimer->disconnect(this);
  connect(m_initTimer, &QTimer::timeout, this, [this, gen, id = script.id, name = script.name]() {
    if (m_generation == gen && !m_initialized) onWorkerInitResult(gen, id, name, false, QStringLiteral("音源初始化超时 (8s)"), {}, {});
  });
  m_initTimer->start(8000);

  m_worker->post([this, gen, script, preloadSource]() {
    failAllPendingOnWorker(QStringLiteral("正在切换自定义音源"));
    auto failInit = [this, gen, id = script.id, name = script.name](const QString& e) {
      QMetaObject::invokeMethod(this, [this, gen, id, name, e]() { onWorkerInitResult(gen, id, name, false, e, {}, {}); }, Qt::QueuedConnection);
    };
    QString err;
    if (!m_worker->resetVm(&err)) { failInit(err); return; }
    m_workerGen = gen;
    m_workerSessionKey = QStringLiteral("uapi_%1_%2").arg(gen).arg(++m_reqSeq);
    m_worker->setLogHandler([](const QString& l, const QString& m) {
      if (l == QStringLiteral("error") || l == QStringLiteral("warn")) qWarning().noquote() << "[UserApi:" << l << "]" << m;
    });
    m_worker->setHostOpHandler([this, gen, id = script.id, name = script.name](const QString& op, const QString& p, QString* e) {
      return handleHostOp(gen, id, name, op, p, e);
    });
    auto r = m_worker->evalScript(QjsWorker::consoleShimJs(), QStringLiteral("<console-shim>"));
    if (r.ok) r = m_worker->evalScript(userApiShimJs(), QStringLiteral("<user-api-shim>"));
    if (r.ok) r = m_worker->evalScript(preloadSource, QStringLiteral("user-api-preload.js"));
    if (r.ok) {
      r = m_worker->callGlobal(QStringLiteral("lx_setup"),
                               QjsWorker::encodeJsonArray({m_workerSessionKey, script.id, script.name, script.description,
                                                           script.version, script.author, script.homepage, script.scriptContent}));
    }
    if (r.ok) r = m_worker->evalScript(script.scriptContent, script.id + QStringLiteral(".js"));
    if (r.ok) r = m_worker->pumpJobs();
    if (!r.ok) failInit(r.error);
  });
}

void UserApiService::onWorkerInitResult(quint64 gen, const QString& scriptId, const QString& scriptName,
                                        bool ok, const QString& errorMsg,
                                        const QHash<QString, QSet<QString>>& actions,
                                        const QHash<QString, QStringList>& qualities) {
  if (m_generation != gen) return;
  m_initTimer->stop();
  m_activeScriptId = scriptId; m_activeScriptName = scriptName; m_initialized = ok;
  m_supportedActions = ok ? actions : QHash<QString, QSet<QString>>{};
  m_supportedQualities = ok ? qualities : QHash<QString, QStringList>{};
  m_statusText = ok ? formatReadyStatusText(m_supportedActions)
                    : (QStringLiteral("初始化失败: ") + (errorMsg.isEmpty() ? QStringLiteral("未知错误") : errorMsg));
  emit stateChanged();
}

void UserApiService::deleteScript(const QString& scriptId) {
  const bool wasActive = (m_activeScriptId == scriptId);
  m_scripts.erase(std::remove_if(m_scripts.begin(), m_scripts.end(),
                                 [&](const UserScriptMeta& s) { return s.id == scriptId; }), m_scripts.end());
  if (wasActive) { unloadScript(); return; }
  savePersistedScripts(); emit scriptsChanged();
}

void UserApiService::unloadScript() {
  ++m_generation; m_initTimer->stop();
  m_activeScriptId.clear(); m_activeScriptName.clear(); m_initialized = false;
  m_supportedActions.clear(); m_supportedQualities.clear();
  m_statusText = QStringLiteral("未启用自定义音源");
  savePersistedScripts();
  m_worker->post([this]() {
    m_workerGen = 0; m_workerSessionKey.clear();
    failAllPendingOnWorker(QStringLiteral("自定义音源已卸载"));
    m_worker->resetVm();
  });
  emit scriptsChanged(); emit stateChanged();
}

bool UserApiService::supportsAction(const QString& source, const QString& action) const {
  return m_initialized && m_supportedActions.value(source).contains(action);
}

QVariantList UserApiService::scriptVariantList() const {
  QVariantList out; out.reserve(m_scripts.size());
  for (const UserScriptMeta& meta : m_scripts) {
    QVariantMap m = meta.toVariantMap();
    m.insert(QStringLiteral("active"), meta.id == m_activeScriptId);
    out.append(m);
  }
  return out;
}

QString UserApiService::pickQualityForSource(const QString& source, const QString& preferred) const {
  const QStringList avail = m_supportedQualities.value(source);
  if (avail.isEmpty()) return preferred.isEmpty() ? QStringLiteral("320k") : preferred;
  if (!preferred.isEmpty() && avail.contains(preferred)) return preferred;
  for (const QString& q : {QStringLiteral("320k"), QStringLiteral("128k"), QStringLiteral("flac"), QStringLiteral("flac24bit")}) {
    if (avail.contains(q)) return q;
  }
  return avail.first();
}

void UserApiService::getMusicUrl(const MusicTrack& track, const QString& preferredQuality, UrlCallback cb) {
  if (!cb) return;
  if (!m_initialized) { cb({}, QStringLiteral("尚未启用自定义音源，请前往「音源与设置」导入并启用 .js 脚本")); return; }
  if (!supportsAction(track.source, QStringLiteral("musicUrl"))) { cb({}, QStringLiteral("当前自定义音源不支持平台: ") + track.source); return; }
  const quint64 expectedGen = m_generation;
  const QString quality = pickQualityForSource(track.source, preferredQuality);
  if (m_sdkService && m_sdkService->isReady()) {
    m_sdkService->toOldMusicInfo(track, [this, expectedGen, track, quality, cb = std::move(cb)](const QVariantMap& old, const QString&) mutable {
      if (m_generation != expectedGen) { cb({}, QStringLiteral("自定义音源已切换")); return; }
      dispatchMusicUrlRequest(expectedGen, track.source, quality, old.isEmpty() ? MusicSdkService::toLegacyMusicInfo(track) : old, std::move(cb));
    });
    return;
  }
  dispatchMusicUrlRequest(expectedGen, track.source, quality, MusicSdkService::toLegacyMusicInfo(track), std::move(cb));
}

void UserApiService::dispatchMusicUrlRequest(quint64 expectedGen, const QString& source, const QString& quality,
                                             const QVariantMap& oldInfo, UrlCallback cb) {
  m_worker->post([this, expectedGen, source, quality, oldInfo, cb = std::move(cb)]() mutable {
    if (m_workerGen != expectedGen || m_workerSessionKey.isEmpty()) {
      QMetaObject::invokeMethod(this, [cb = std::move(cb)]() { cb({}, QStringLiteral("自定义音源未就绪")); }, Qt::QueuedConnection);
      return;
    }
    const QString reqKey = QStringLiteral("uapi_%1_%2").arg(expectedGen).arg(++m_reqSeq);
    auto* timer = new QTimer(); timer->setSingleShot(true);
    m_pendingRequests.insert(reqKey, PendingRequest{std::move(cb), timer});
    connect(timer, &QTimer::timeout, m_worker.get(), [this, reqKey]() { completePendingOnWorker(reqKey, {}, QStringLiteral("获取播放链接超时 (20s)")); });
    timer->start(20000);
    const QVariantMap payload = {
        {QStringLiteral("requestKey"), reqKey},
        {QStringLiteral("data"), QVariantMap{{QStringLiteral("source"), source}, {QStringLiteral("action"), QStringLiteral("musicUrl")},
                                             {QStringLiteral("info"), QVariantMap{{QStringLiteral("type"), quality}, {QStringLiteral("musicInfo"), oldInfo}}}}}};
    callNativeOnWorker(expectedGen, QStringLiteral("request"), QjsWorker::encodeJsonMap(payload));
  });
}

QString UserApiService::handleHostOp(quint64 gen, const QString& scriptId, const QString& scriptName,
                                     const QString& op, const QString& payload, QString* errorOut) {
  if (op == QStringLiteral("lx_call")) { handleLxNativeCall(gen, scriptId, scriptName, payload); return {}; }
  if (op == QStringLiteral("set_timeout")) {
    const QJsonArray arr = QJsonDocument::fromJson(payload.toUtf8()).array();
    const QJsonValue idVal = arr.size() > 0 ? arr.at(0) : QJsonValue();
    const QString idJson = QjsWorker::encodeJsonValue(idVal);
    m_worker->scheduleTimer(idVal.toVariant().toString(), arr.size() > 1 ? arr.at(1).toInt(0) : 0,
                            [this, gen, idJson]() { callNativeOnWorker(gen, QStringLiteral("__set_timeout__"), idJson); });
    return {};
  }
  if (op == QStringLiteral("utils_str2b64")) return HostCrypto::utf8ToBase64(payload);
  if (op == QStringLiteral("utils_b642buf")) {
    QJsonArray out;
    for (unsigned char b : HostCrypto::base64ToBytes(payload)) out.append(static_cast<int>(b));
    return QString::fromUtf8(QJsonDocument(out).toJson(QJsonDocument::Compact));
  }
  if (op == QStringLiteral("utils_str2md5")) return HostCrypto::md5Hex(QUrl::fromPercentEncoding(payload.toUtf8()));
  if (op == QStringLiteral("utils_aes_encrypt")) { const auto a = QjsWorker::decodeStringArgs(payload, 4); return HostCrypto::aesEncryptBase64(a[0], a[1], a[2], a[3]); }
  if (op == QStringLiteral("utils_rsa_encrypt")) { const auto a = QjsWorker::decodeStringArgs(payload, 3); return HostCrypto::rsaEncryptBase64(a[0], a[1], a[2]); }
  if (errorOut) *errorOut = QStringLiteral("Unsupported UserApi host op: ") + op;
  return {};
}

void UserApiService::handleLxNativeCall(quint64 gen, const QString& scriptId, const QString& scriptName, const QString& payload) {
  const auto a = QjsWorker::decodeStringArgs(payload, 3);
  if (a[0] != m_workerSessionKey || m_workerGen != gen) return;
  if (a[1] == QStringLiteral("init")) handleInitAction(gen, scriptId, scriptName, a[2]);
  else if (a[1] == QStringLiteral("request")) handleHttpAction(gen, a[2]);
  else if (a[1] == QStringLiteral("cancelRequest")) {
    const QVariant v = QjsWorker::decodeJsonOrString(a[2]);
    if (v.typeId() == QMetaType::QString) m_worker->cancelHttp(QStringLiteral("g%1_%2").arg(gen).arg(v.toString()));
  } else if (a[1] == QStringLiteral("response")) handleResponseAction(a[2]);
  else if (a[1] == QStringLiteral("showUpdateAlert")) handleUpdateAlertAction(gen, scriptName, a[2]);
}

void UserApiService::handleInitAction(quint64 gen, const QString& scriptId, const QString& scriptName, const QString& dataJson) {
  const QVariantMap obj = QjsWorker::decodeJsonOrString(dataJson).toMap();
  const bool ok = obj.value(QStringLiteral("status")).toBool();
  const QString errMsg = obj.value(QStringLiteral("errorMessage")).toString();
  const QVariantMap rawSources = obj.value(QStringLiteral("info")).toMap().value(QStringLiteral("sources")).toMap();
  QHash<QString, QSet<QString>> actions;
  QHash<QString, QStringList> qualities;
  for (auto it = rawSources.constBegin(); it != rawSources.constEnd(); ++it) {
    const QVariantMap val = it.value().toMap();
    QSet<QString> allowed;
    for (const QVariant& act : val.value(QStringLiteral("actions")).toList()) {
      if (isAllowedSourceAction(it.key(), act.toString())) allowed.insert(act.toString());
    }
    if (allowed.isEmpty()) continue;
    actions.insert(it.key(), allowed);
    QStringList qs;
    for (const QVariant& q : val.value(QStringLiteral("qualitys")).toList()) { if (!q.toString().isEmpty()) qs.append(q.toString()); }
    qualities.insert(it.key(), qs);
  }
  QMetaObject::invokeMethod(this, [this, gen, scriptId, scriptName, ok, errMsg, actions, qualities]() {
    onWorkerInitResult(gen, scriptId, scriptName, ok, errMsg, actions, qualities);
  }, Qt::QueuedConnection);
}

void UserApiService::handleHttpAction(quint64 gen, const QString& dataJson) {
  const QVariantMap obj = QjsWorker::decodeJsonOrString(dataJson).toMap();
  const QString reqKey = obj.value(QStringLiteral("requestKey")).toString();
  const QVariantMap opt = obj.value(QStringLiteral("options")).toMap();
  const int t = opt.value(QStringLiteral("timeout")).toInt();
  QjsHttpRequest req{
      QStringLiteral("g%1_%2").arg(gen).arg(reqKey), obj.value(QStringLiteral("url")).toString(),
      opt.value(QStringLiteral("method"), QStringLiteral("GET")).toString().toUpper(),
      opt.value(QStringLiteral("headers")).toMap(), opt.value(QStringLiteral("body")),
      opt.value(QStringLiteral("form")).toMap(), opt.value(QStringLiteral("formData")),
      opt.value(QStringLiteral("binary")).toBool(), std::min(t > 0 ? t : 13000, 20000), true, kMaxScriptBytes};
  m_worker->startHttp(
      req,
      [this, gen, reqKey, bin = req.binary](const QjsHttpReply& reply) {
        QVariant parsedBody, rawField;
        if (bin) {
          QVariantList buf; buf.reserve(reply.bodyBytes.size());
          for (unsigned char b : reply.bodyBytes) buf.append(static_cast<int>(b));
          parsedBody = QVariantMap{{QStringLiteral("type"), QStringLiteral("Buffer")}, {QStringLiteral("data"), buf}};
        } else {
          const QString s = QjsWorker::sanitizeForJs(reply.bodyText);
          rawField = s; parsedBody = QjsWorker::decodeJsonOrString(s);
        }
        const QVariantMap resp = {{QStringLiteral("statusCode"), reply.statusCode}, {QStringLiteral("statusMessage"), reply.statusMessage},
                                  {QStringLiteral("headers"), reply.headers}, {QStringLiteral("body"), parsedBody}, {QStringLiteral("raw"), rawField}};
        callNativeOnWorker(gen, QStringLiteral("response"),
                           QjsWorker::encodeJsonMap({{QStringLiteral("error"), QVariant()}, {QStringLiteral("requestKey"), reqKey}, {QStringLiteral("response"), resp}}));
      },
      [this, gen, reqKey](const QString& err) {
        callNativeOnWorker(gen, QStringLiteral("response"),
                           QjsWorker::encodeJsonMap({{QStringLiteral("error"), err}, {QStringLiteral("requestKey"), reqKey}, {QStringLiteral("response"), QVariant()}}));
      });
}

void UserApiService::handleResponseAction(const QString& dataJson) {
  const QVariantMap obj = QjsWorker::decodeJsonOrString(dataJson).toMap();
  const QString reqKey = obj.value(QStringLiteral("requestKey")).toString();
  if (!obj.value(QStringLiteral("status")).toBool()) {
    const QString err = obj.value(QStringLiteral("errorMessage")).toString();
    completePendingOnWorker(reqKey, {}, err.isEmpty() ? QStringLiteral("自定义源返回失败") : err);
    return;
  }
  const QVariant data = obj.value(QStringLiteral("result")).toMap().value(QStringLiteral("data"));
  const QString url = (data.typeId() == QMetaType::QString) ? data.toString() : data.toMap().value(QStringLiteral("url")).toString();
  completePendingOnWorker(reqKey, isValidHttpUrl(url) ? url : QString(), isValidHttpUrl(url) ? QString() : QStringLiteral("音源未返回有效播放链接"));
}

void UserApiService::handleUpdateAlertAction(quint64 gen, const QString& scriptName, const QString& dataJson) {
  const QVariantMap obj = QjsWorker::decodeJsonOrString(dataJson).toMap();
  const QString log = obj.value(QStringLiteral("log")).toString();
  if (log.isEmpty()) return;
  const QString url = obj.value(QStringLiteral("updateUrl")).toString();
  QMetaObject::invokeMethod(this, [this, gen, scriptName, log, safeUrl = isValidHttpUrl(url) ? url : QString()]() {
    if (m_generation == gen) emit updateAlert(scriptName, log, safeUrl);
  }, Qt::QueuedConnection);
}

void UserApiService::callNativeOnWorker(quint64 gen, const QString& action, const QString& bodyJson) {
  if (m_workerGen != gen || m_workerSessionKey.isEmpty()) return;
  m_worker->callGlobal(QStringLiteral("__lx_native__"), QjsWorker::encodeJsonArray({m_workerSessionKey, action, bodyJson}));
  m_worker->pumpJobs();
}

void UserApiService::completePendingOnWorker(const QString& reqKey, const QString& url, const QString& error) {
  if (!m_pendingRequests.contains(reqKey)) return;
  PendingRequest req = m_pendingRequests.take(reqKey);
  if (req.timer) { req.timer->stop(); req.timer->deleteLater(); }
  if (req.callback) QMetaObject::invokeMethod(this, [cb = std::move(req.callback), url, error]() { cb(url, error); }, Qt::QueuedConnection);
}

void UserApiService::failAllPendingOnWorker(const QString& reason) {
  for (const QString& k : m_pendingRequests.keys()) completePendingOnWorker(k, {}, reason);
}

QString UserApiService::userApiShimJs() {
  return QStringLiteral(R"JS((function(){
  const hc=globalThis.__ir_host_call; delete globalThis.__ir_host_call;
  globalThis.__lx_native_call__=(k,a,d)=>hc('lx_call',JSON.stringify([k??'',a??'',d??'']));
  globalThis.__lx_native_call__set_timeout=(id,ms)=>hc('set_timeout',JSON.stringify([id,Number(ms)||0]));
  globalThis.__lx_native_call__utils_str2b64=(s)=>hc('utils_str2b64',String(s??''));
  globalThis.__lx_native_call__utils_b642buf=(b)=>hc('utils_b642buf',String(b??''));
  globalThis.__lx_native_call__utils_str2md5=(s)=>hc('utils_str2md5',String(s??''));
  globalThis.__lx_native_call__utils_aes_encrypt=(d,k,iv,m)=>hc('utils_aes_encrypt',JSON.stringify([String(d??''),String(k??''),String(iv??''),String(m??'')]));
  globalThis.__lx_native_call__utils_rsa_encrypt=(d,k,p)=>hc('utils_rsa_encrypt',JSON.stringify([String(d??''),String(k??''),String(p??'')]));
})();)JS");
}

} // namespace irisonic
