#include "MusicSdkService.h"

#include "HostCrypto.h"

#include <QCoreApplication>
#include <QDebug>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QMetaObject>
#include <QSet>
#include <QTimer>

#include <algorithm>

namespace irisonic {
namespace {

bool isAllDigits(const QString& s) {
  return !s.isEmpty() && std::all_of(s.cbegin(), s.cend(), [](QChar c) { return c.isDigit(); });
}

QString normalizeCoverUrl(const QString& rawUrl, const QString& source = {}) {
  QString url = rawUrl.trimmed();
  if (url.startsWith(QStringLiteral("//"))) url.prepend(QStringLiteral("https:"));
  else if (url.startsWith(QStringLiteral("http://"), Qt::CaseInsensitive) &&
           source != QStringLiteral("kg") && source != QStringLiteral("kw")) {
    url.replace(0, 7, QStringLiteral("https://"));
  }
  return url;
}

QVariantList extractList(const QVariant& decoded) {
  if (decoded.typeId() == QMetaType::QVariantMap) return decoded.toMap().value(QStringLiteral("list")).toList();
  return decoded.typeId() == QMetaType::QVariantList ? decoded.toList() : QVariantList{};
}

QVector<MusicTrack> parseTrackList(const QVariant& decoded, const QString& fallbackSource) {
  const QVariantList items = extractList(decoded);
  QVector<MusicTrack> tracks;
  tracks.reserve(items.size());
  for (const QVariant& item : items) {
    if (item.typeId() == QMetaType::QVariantMap) tracks.append(MusicTrack::fromSdkJson(item.toMap(), fallbackSource));
  }
  return tracks;
}

QVariantList parseBoards(const QVariant& decoded, const QString& fallbackSource) {
  const QVariantList items = extractList(decoded);
  QVariantList boards;
  boards.reserve(items.size());
  for (const QVariant& item : items) {
    if (item.typeId() != QMetaType::QVariantMap) continue;
    const QVariantMap src = item.toMap();
    const QString rawId = src.value(QStringLiteral("id")).toString();
    const QString rawBang = src.value(QStringLiteral("bangid")).toString();
    const QString bangid = rawBang.isEmpty() ? rawId : rawBang;
    const QString id = rawId.isEmpty() ? bangid : rawId;
    const QString source = src.value(QStringLiteral("source")).toString();
    boards.append(QVariantMap{{QStringLiteral("id"), id}, {QStringLiteral("bangid"), bangid},
                              {QStringLiteral("name"), src.value(QStringLiteral("name")).toString()},
                              {QStringLiteral("source"), source.isEmpty() ? fallbackSource : source}});
  }
  return boards;
}

template <typename T, typename KeyFn>
QVector<T> interleaveDedupe(const QVector<QVector<T>>& buckets, KeyFn&& keyFn, int maxTotal = -1) {
  int maxLen = 0;
  for (const auto& b : buckets) maxLen = std::max<int>(maxLen, b.size());
  QSet<QString> seen;
  QVector<T> out;
  for (int i = 0; i < maxLen; ++i) {
    for (const auto& b : buckets) {
      if (i >= b.size()) continue;
      const QString key = keyFn(b.at(i));
      if (key.isEmpty() || seen.contains(key)) continue;
      seen.insert(key);
      out.append(b.at(i));
      if (maxTotal > 0 && out.size() >= maxTotal) return out;
    }
  }
  return out;
}

} // namespace

MusicSdkService::MusicSdkService(QObject* parent)
    : QObject(parent), m_worker(std::make_unique<QjsWorker>(QStringLiteral("SdkQjsWorker"), 3000)) {}

MusicSdkService::~MusicSdkService() {
  if (!m_worker) return;
  m_worker->post([this]() {
    for (auto& task : m_pendingTasks) { if (task.timer) { task.timer->stop(); delete task.timer; } }
    m_pendingTasks.clear();
  });
  m_worker->shutdown();
}

QStringList MusicSdkService::onlineSources() {
  return {QStringLiteral("kw"), QStringLiteral("kg"), QStringLiteral("tx"),
          QStringLiteral("wy"), QStringLiteral("mg")};
}

void MusicSdkService::initialize(InitCallback cb) {
  if (m_ready.load()) {
    if (cb) QMetaObject::invokeMethod(this, [cb = std::move(cb)]() { cb(true, {}); }, Qt::QueuedConnection);
    return;
  }
  if (cb) m_initWaiters.append(std::move(cb));
  if (m_initializing) return;
  m_initializing = true;

  const QString bundlePath = QCoreApplication::applicationDirPath() + QStringLiteral("/assets/sdk/music-sdk-bundle.js");
  QFile file(bundlePath);
  if (!file.open(QIODevice::ReadOnly)) { finishInit(false, QStringLiteral("无法读取内置音乐 SDK: ") + bundlePath); return; }
  const QString bundleSource = QString::fromUtf8(file.readAll());
  file.close();
  m_worker->post([this, bundleSource]() {
    auto failInit = [this](const QString& e) {
      QMetaObject::invokeMethod(this, [this, e]() { finishInit(false, e); }, Qt::QueuedConnection);
    };
    QString err;
    if (!m_worker->resetVm(&err)) { failInit(err); return; }
    m_worker->setLogHandler([](const QString& l, const QString& m) {
      if (l == QStringLiteral("error") || l == QStringLiteral("warn")) qWarning().noquote() << "[MusicSDK:" << l << "]" << m;
    });
    m_worker->setHostOpHandler([this](const QString& op, const QString& p, QString* e) { return handleHostOp(op, p, e); });
    auto r = m_worker->evalScript(QjsWorker::consoleShimJs(), QStringLiteral("<console-shim>"));
    if (r.ok) r = m_worker->evalScript(sdkShimJs(), QStringLiteral("<sdk-shim>"));
    if (r.ok) r = m_worker->evalScript(bundleSource, QStringLiteral("music-sdk-bundle.js"));
    if (r.ok) r = m_worker->pumpJobs();
    if (!r.ok) { failInit(r.error); return; }
    dispatchRaw(QStringLiteral("init"), {}, deadlineForAction(QStringLiteral("init")),
                [this](bool ok, const QString& resOrErr) { finishInit(ok, ok ? QString() : resOrErr); });
  });
}

void MusicSdkService::finishInit(bool ok, const QString& error) {
  m_initializing = false;
  m_ready.store(ok);
  emit readyChanged(ok);
  auto waiters = std::move(m_initWaiters);
  m_initWaiters.clear();
  for (auto& cb : waiters) { if (cb) cb(ok, error); }
}

void MusicSdkService::dispatchJson(const QString& action, const QVariantMap& params, int timeoutMs, JsonCallback cb) {
  const int effectiveTimeout = timeoutMs > 0 ? timeoutMs : deadlineForAction(action);
  dispatchRaw(action, params, effectiveTimeout, [cb = std::move(cb)](bool ok, const QString& raw) {
    if (!cb) return;
    if (!ok) { cb(false, {}, raw); return; }
    cb(true, QjsWorker::decodeJsonOrString(raw), {});
  });
}

void MusicSdkService::dispatchRaw(const QString& action, const QVariantMap& params, int timeoutMs, RawCallback cb) {
  m_worker->post([this, action, params, timeoutMs, cb = std::move(cb)]() mutable {
    const QString taskId = QStringLiteral("sdk_%1").arg(++m_taskSeq);
    auto* timer = new QTimer();
    timer->setSingleShot(true);
    m_pendingTasks.insert(taskId, PendingTask{std::move(cb), timer});
    QObject::connect(timer, &QTimer::timeout, m_worker.get(), [this, taskId, action, timeoutMs]() {
      completeTaskOnWorker(taskId, false, QStringLiteral("SDK %1 timed out after %2s").arg(action).arg(timeoutMs / 1000));
    });
    timer->start(timeoutMs);
    const QString args = QjsWorker::encodeJsonArray({taskId, action, QjsWorker::encodeJsonMap(params)});
    auto r = m_worker->callGlobal(QStringLiteral("__sdk_dispatch"), args);
    if (r.ok) r = m_worker->pumpJobs();
    if (!r.ok) completeTaskOnWorker(taskId, false, r.error);
  });
}

void MusicSdkService::completeTaskOnWorker(const QString& taskId, bool ok, const QString& data) {
  if (!m_pendingTasks.contains(taskId)) return;
  PendingTask task = m_pendingTasks.take(taskId);
  if (task.timer) { task.timer->stop(); task.timer->deleteLater(); }
  if (task.callback) {
    QMetaObject::invokeMethod(this, [cb = std::move(task.callback), ok, data]() { cb(ok, data); }, Qt::QueuedConnection);
  }
}

QString MusicSdkService::handleHostOp(const QString& op, const QString& payload, QString* errorOut) {
  if (op == QStringLiteral("md5")) return HostCrypto::md5Hex(payload);
  if (op == QStringLiteral("sha1")) return HostCrypto::sha1Hex(payload);
  if (op == QStringLiteral("btoa")) return HostCrypto::btoa(payload);
  if (op == QStringLiteral("atob")) return HostCrypto::atob(payload);
  if (op == QStringLiteral("aes_encrypt")) { const auto a = QjsWorker::decodeStringArgs(payload, 4); return HostCrypto::aesEncryptBase64(a[0], a[1], a[2], a[3]); }
  if (op == QStringLiteral("aes_decrypt")) { const auto a = QjsWorker::decodeStringArgs(payload, 4); return HostCrypto::aesDecryptUtf8(a[0], a[1], a[2], a[3]); }
  if (op == QStringLiteral("rsa_encrypt")) { const auto a = QjsWorker::decodeStringArgs(payload, 3); return HostCrypto::rsaEncryptBase64(a[0], a[1], a[2]); }
  if (op == QStringLiteral("rsa_decrypt")) { const auto a = QjsWorker::decodeStringArgs(payload, 3); return HostCrypto::rsaDecryptBase64(a[0], a[1], a[2]); }
  if (op == QStringLiteral("set_timeout")) return handleSetTimeout(payload);
  if (op == QStringLiteral("clear_timeout")) { m_worker->cancelTimer(payload); return {}; }
  if (op == QStringLiteral("http")) return handleHttpStart(payload);
  if (op == QStringLiteral("http_cancel")) { m_worker->cancelHttp(payload); return {}; }
  if (op == QStringLiteral("task_resolve") || op == QStringLiteral("task_reject")) {
    const auto a = QjsWorker::decodeStringArgs(payload, 2);
    const bool isOk = (op == QStringLiteral("task_resolve"));
    completeTaskOnWorker(a[0], isOk, isOk ? a[1] : (a[1].isEmpty() ? QStringLiteral("SDK error") : a[1]));
    return {};
  }
  if (errorOut) *errorOut = QStringLiteral("Unsupported SDK host op: ") + op;
  return {};
}

QString MusicSdkService::handleSetTimeout(const QString& payload) {
  const QJsonArray arr = QJsonDocument::fromJson(payload.toUtf8()).array();
  const QString id = arr.size() > 0 ? arr.at(0).toVariant().toString() : QString();
  const quint64 gen = m_worker->generation();
  m_worker->scheduleTimer(id, arr.size() > 1 ? arr.at(1).toInt(0) : 0, [this, gen, id]() {
    if (m_worker->generation() != gen) return;
    m_worker->callGlobal(QStringLiteral("__sdk_timer_fire"), QjsWorker::encodeJsonArray({id}));
    m_worker->pumpJobs();
  });
  return {};
}

QString MusicSdkService::handleHttpStart(const QString& payload) {
  const auto a = QjsWorker::decodeStringArgs(payload, 2);
  const QVariantMap opt = QjsWorker::decodeJsonOrString(a[1]).toMap();
  QjsHttpRequest req;
  req.reqId = a[0];
  req.url = opt.value(QStringLiteral("url")).toString();
  req.method = opt.value(QStringLiteral("method"), QStringLiteral("GET")).toString().toUpper();
  req.headers = opt.value(QStringLiteral("headers")).toMap();
  req.body = opt.value(QStringLiteral("body"));
  req.form = opt.value(QStringLiteral("form")).toMap();
  req.formData = opt.value(QStringLiteral("formData"));
  req.binary = opt.value(QStringLiteral("binary")).toBool();
  const int t = opt.value(QStringLiteral("timeout")).toInt();
  req.timeoutMs = (t > 0 && t != 15000) ? std::min(t, 20000) : 20000;

  const quint64 gen = m_worker->generation();
  m_worker->startHttp(
      req,
      [this, gen, id = req.reqId, bin = req.binary](const QjsHttpReply& r) { deliverHttpSuccess(gen, id, bin, r); },
      [this, gen, id = req.reqId](const QString& err) { deliverHttpFailure(gen, id, err); });
  return {};
}

void MusicSdkService::deliverHttpSuccess(quint64 expectedGen, const QString& reqId, bool binary, const QjsHttpReply& reply) {
  if (m_worker->generation() != expectedGen) return;
  const QString body = binary ? QString::fromLatin1(reply.bodyBytes.toBase64()) : QjsWorker::sanitizeForJs(reply.bodyText);
  const QVariantMap obj = {{QStringLiteral("statusCode"), reply.statusCode}, {QStringLiteral("statusMessage"), reply.statusMessage},
                           {QStringLiteral("url"), reply.url}, {QStringLiteral("ok"), reply.ok},
                           {QStringLiteral("headers"), reply.headers}, {QStringLiteral("body"), body}};
  m_worker->callGlobal(QStringLiteral("__sdk_http_resolve"), QjsWorker::encodeJsonArray({reqId, QjsWorker::encodeJsonMap(obj)}));
  m_worker->pumpJobs();
}

void MusicSdkService::deliverHttpFailure(quint64 expectedGen, const QString& reqId, const QString& message) {
  if (m_worker->generation() != expectedGen) return;
  m_worker->callGlobal(QStringLiteral("__sdk_http_reject"), QjsWorker::encodeJsonArray({reqId, QjsWorker::sanitizeForJs(message)}));
  m_worker->pumpJobs();
}

void MusicSdkService::searchMusic(const QString& source, const QString& keyword, int page, int limit, TracksCallback cb) {
  if (source == QStringLiteral("all")) { searchMusicAggregated(keyword, page, limit, std::move(cb)); return; }
  const QVariantMap params = {{QStringLiteral("source"), source}, {QStringLiteral("keyword"), keyword},
                              {QStringLiteral("page"), page}, {QStringLiteral("limit"), limit}};
  dispatchRaw(QStringLiteral("searchMusic"), params, deadlineForAction(QStringLiteral("searchMusic")),
              [source, cb = std::move(cb)](bool ok, const QString& raw) {
                if (!cb) return;
                if (!ok) { cb({}, raw); return; }
                cb(parseTrackList(QjsWorker::decodeJsonOrString(raw), source), {});
              });
}

void MusicSdkService::searchMusicAggregated(const QString& keyword, int page, int limit, TracksCallback cb) {
  struct State { QHash<QString, QVector<MusicTrack>> map; int rem = 0; int cap = 20; TracksCallback cb; };
  const QStringList sources = onlineSources();
  auto st = std::make_shared<State>();
  st->rem = sources.size(); st->cap = std::clamp(limit, 1, 20); st->cb = std::move(cb);
  for (const QString& src : sources) {
    dispatchRaw(QStringLiteral("searchMusic"),
                {{QStringLiteral("source"), src}, {QStringLiteral("keyword"), keyword},
                 {QStringLiteral("page"), page}, {QStringLiteral("limit"), st->cap}},
                deadlineForAction(QStringLiteral("searchMusic")),
                [st, src, sources](bool ok, const QString& raw) {
                  if (ok) {
                    auto list = parseTrackList(QjsWorker::decodeJsonOrString(raw), src);
                    if (list.size() > st->cap) list.resize(st->cap);
                    st->map.insert(src, std::move(list));
                  }
                  if (--st->rem > 0 || !st->cb) return;
                  QVector<QVector<MusicTrack>> buckets;
                  for (const QString& s : sources) buckets.append(st->map.value(s));
                  st->cb(interleaveDedupe(buckets, [](const MusicTrack& t) { return t.id; }), {});
                });
  }
}

void MusicSdkService::hotSearch(const QString& source, HotSearchCallback cb) {
  if (source.isEmpty() || source == QStringLiteral("all")) { hotSearchAggregated(std::move(cb)); return; }
  dispatchRaw(QStringLiteral("hotSearch"), {{QStringLiteral("source"), source}}, deadlineForAction(QStringLiteral("hotSearch")),
              [cb = std::move(cb)](bool ok, const QString& raw) {
                if (!cb) return;
                if (!ok) { cb({}, raw); return; }
                QStringList out;
                for (const QVariant& v : extractList(QjsWorker::decodeJsonOrString(raw))) {
                  if (!v.toString().trimmed().isEmpty()) out.append(v.toString().trimmed());
                }
                cb(out, {});
              });
}

void MusicSdkService::hotSearchAggregated(HotSearchCallback cb) {
  struct State { QHash<QString, QVector<QString>> map; int rem = 0; HotSearchCallback cb; };
  const QStringList sources = onlineSources();
  auto st = std::make_shared<State>();
  st->rem = sources.size(); st->cb = std::move(cb);
  for (const QString& src : sources) {
    dispatchRaw(QStringLiteral("hotSearch"), {{QStringLiteral("source"), src}}, deadlineForAction(QStringLiteral("hotSearch")),
                [st, src, sources](bool ok, const QString& raw) {
                  if (ok) {
                    QVector<QString> words;
                    for (const QVariant& v : extractList(QjsWorker::decodeJsonOrString(raw))) {
                      if (!v.toString().trimmed().isEmpty()) words.append(v.toString().trimmed());
                    }
                    st->map.insert(src, std::move(words));
                  }
                  if (--st->rem > 0 || !st->cb) return;
                  QVector<QVector<QString>> buckets;
                  for (const QString& s : sources) buckets.append(st->map.value(s));
                  const auto merged = interleaveDedupe(buckets, [](const QString& w) { return w; }, 30);
                  st->cb(QStringList(merged.cbegin(), merged.cend()), {});
                });
  }
}

void MusicSdkService::getLeaderboards(const QString& source, LeaderboardsCallback cb) {
  if (source == QStringLiteral("all")) { getLeaderboardsAggregated(std::move(cb)); return; }
  dispatchRaw(QStringLiteral("getLeaderboards"), {{QStringLiteral("source"), source}}, deadlineForAction(QStringLiteral("getLeaderboards")),
              [source, cb = std::move(cb)](bool ok, const QString& raw) {
                if (!cb) return;
                if (!ok) { cb({}, raw); return; }
                cb(parseBoards(QjsWorker::decodeJsonOrString(raw), source), {});
              });
}

void MusicSdkService::getLeaderboardsAggregated(LeaderboardsCallback cb) {
  struct State { QHash<QString, QVector<QVariantMap>> map; int rem = 0; LeaderboardsCallback cb; };
  const QStringList sources = onlineSources();
  auto st = std::make_shared<State>();
  st->rem = sources.size(); st->cb = std::move(cb);
  for (const QString& src : sources) {
    dispatchRaw(QStringLiteral("getLeaderboards"), {{QStringLiteral("source"), src}}, deadlineForAction(QStringLiteral("getLeaderboards")),
                [st, src, sources](bool ok, const QString& raw) {
                  if (ok) {
                    QVector<QVariantMap> list;
                    for (const QVariant& v : parseBoards(QjsWorker::decodeJsonOrString(raw), src)) list.append(v.toMap());
                    st->map.insert(src, std::move(list));
                  }
                  if (--st->rem > 0 || !st->cb) return;
                  QVector<QVector<QVariantMap>> buckets;
                  for (const QString& s : sources) buckets.append(st->map.value(s));
                  const auto merged = interleaveDedupe(buckets, [](const QVariantMap& m) {
                    return m.value(QStringLiteral("source")).toString() + QLatin1Char(':') +
                           m.value(QStringLiteral("bangid")).toString() + QLatin1Char(':') + m.value(QStringLiteral("id")).toString();
                  });
                  QVariantList out;
                  out.reserve(merged.size());
                  for (const QVariantMap& m : merged) out.append(m);
                  st->cb(out, {});
                });
  }
}

void MusicSdkService::getLeaderboardDetail(const QString& source, const QString& bangId, int page, TracksCallback cb) {
  dispatchJson(QStringLiteral("getLeaderboardDetail"),
               {{QStringLiteral("source"), source}, {QStringLiteral("bangid"), bangId}, {QStringLiteral("page"), page}}, 0,
               [source, cb = std::move(cb)](bool ok, const QVariant& dec, const QString& err) {
                 if (cb) cb(ok ? parseTrackList(dec, source) : QVector<MusicTrack>{}, ok ? QString() : err);
               });
}

void MusicSdkService::getLyric(const MusicTrack& track, LyricCallback cb) {
  auto send = [this, source = track.source, cb = std::move(cb)](const QVariantMap& info) mutable {
    dispatchJson(QStringLiteral("getLyric"), {{QStringLiteral("source"), source}, {QStringLiteral("musicInfo"), info}}, 0,
                 [cb = std::move(cb)](bool ok, const QVariant& dec, const QString& err) {
                   if (cb) cb(ok ? dec.toMap() : QVariantMap{}, ok ? QString() : err);
                 });
  };
  if (track.source == QStringLiteral("tx")) {
    toOldMusicInfo(track, [track, send = std::move(send)](const QVariantMap& old, const QString&) mutable {
      send(old.isEmpty() ? toLegacyMusicInfo(track) : old);
    });
    return;
  }
  send(trackToSdkMusicInfo(track));
}

void MusicSdkService::getPic(const MusicTrack& track, PicCallback cb) {
  dispatchJson(QStringLiteral("getPic"),
               {{QStringLiteral("source"), track.source}, {QStringLiteral("musicInfo"), trackToSdkMusicInfo(track)}}, 0,
               [source = track.source, cb = std::move(cb)](bool ok, const QVariant& dec, const QString& err) {
                 if (!cb) return;
                 if (!ok) { cb({}, err); return; }
                 const QString url = dec.typeId() == QMetaType::QVariantMap
                                         ? dec.toMap().value(QStringLiteral("url")).toString()
                                         : dec.toString();
                 cb(normalizeCoverUrl(url, source), {});
               });
}

void MusicSdkService::resolveCover(const MusicTrack& track, std::function<void(const QString&)> cb) {
  if (!cb) return;
  if (!track.picUrl.isEmpty()) { cb(track.picUrl); return; }
  getPic(track, [cb = std::move(cb)](const QString& url, const QString&) { cb(url); });
}

void MusicSdkService::toOldMusicInfo(const MusicTrack& track, MapCallback cb) {
  dispatchJson(QStringLiteral("toOldMusicInfo"), {{QStringLiteral("musicInfo"), trackToSdkMusicInfo(track)}}, 0,
               [source = track.source, cb = std::move(cb)](bool ok, const QVariant& dec, const QString& err) {
                 if (cb) cb(ok ? coerceLegacyNumericIds(dec.toMap(), source) : QVariantMap{}, ok ? QString() : err);
               });
}

QVariantMap MusicSdkService::trackToSdkMusicInfo(const MusicTrack& track) {
  if (!track.rawJson.isEmpty() && track.rawJson.contains(QStringLiteral("meta"))) return track.rawJson;
  QVariantMap meta = {{QStringLiteral("songId"), track.songId}, {QStringLiteral("albumName"), track.albumName},
                      {QStringLiteral("qualitys"), track.qualitys}, {QStringLiteral("_qualitys"), track.qualityMap}};
  auto putIf = [&](const char* k, const QString& v) { if (!v.isEmpty()) meta.insert(QString::fromLatin1(k), v); };
  putIf("picUrl", track.picUrl); putIf("albumId", track.albumId); putIf("hash", track.hash);
  putIf("strMediaMid", track.strMediaMid); putIf("albumMid", track.albumMid); putIf("copyrightId", track.copyrightId);
  putIf("lrcUrl", track.lrcUrl); putIf("mrcUrl", track.mrcUrl); putIf("trcUrl", track.trcUrl);
  return {{QStringLiteral("id"), track.id}, {QStringLiteral("name"), track.name}, {QStringLiteral("singer"), track.singer},
          {QStringLiteral("source"), track.source}, {QStringLiteral("interval"), track.interval}, {QStringLiteral("meta"), meta}};
}

QVariantMap MusicSdkService::toLegacyMusicInfo(const MusicTrack& track) {
  QVariantMap out = {{QStringLiteral("name"), track.name}, {QStringLiteral("singer"), track.singer},
                     {QStringLiteral("source"), track.source}, {QStringLiteral("songmid"), track.songId},
                     {QStringLiteral("interval"), track.interval}, {QStringLiteral("albumName"), track.albumName},
                     {QStringLiteral("img"), track.picUrl}, {QStringLiteral("typeUrl"), QVariantMap{}},
                     {QStringLiteral("albumId"), track.albumId}, {QStringLiteral("types"), track.qualitys},
                     {QStringLiteral("_types"), track.qualityMap}};
  if (track.source == QStringLiteral("kg")) {
    out.insert(QStringLiteral("hash"), track.hash);
  } else if (track.source == QStringLiteral("tx")) {
    out.insert(QStringLiteral("strMediaMid"), track.strMediaMid);
    out.insert(QStringLiteral("albumMid"), track.albumMid);
    const QVariant metaId = track.rawJson.value(QStringLiteral("meta")).toMap().value(QStringLiteral("id"));
    out.insert(QStringLiteral("songId"), metaId.isValid() && !metaId.isNull() ? metaId : QVariant(track.songId));
  } else if (track.source == QStringLiteral("mg")) {
    out.insert(QStringLiteral("copyrightId"), track.copyrightId);
    out.insert(QStringLiteral("lrcUrl"), track.lrcUrl);
    out.insert(QStringLiteral("mrcUrl"), track.mrcUrl);
    out.insert(QStringLiteral("trcUrl"), track.trcUrl);
  }
  return coerceLegacyNumericIds(out, track.source);
}

QVariantMap MusicSdkService::coerceLegacyNumericIds(QVariantMap oldInfo, const QString& source) {
  if (source != QStringLiteral("tx") && source != QStringLiteral("wy")) return oldInfo;
  const QStringList fields = (source == QStringLiteral("tx"))
                                 ? QStringList{QStringLiteral("songId"), QStringLiteral("albumId")}
                                 : QStringList{QStringLiteral("albumId")};
  for (const QString& field : fields) {
    const QVariant val = oldInfo.value(field);
    if (val.typeId() != QMetaType::QString || !isAllDigits(val.toString())) continue;
    bool ok = false;
    const qint64 num = val.toString().toLongLong(&ok);
    if (ok) oldInfo.insert(field, num);
  }
  return oldInfo;
}

int MusicSdkService::deadlineForAction(const QString& action) {
  if (action == QStringLiteral("getLeaderboardDetail") || action == QStringLiteral("getSongListDetail")) return 35000;
  if (action == QStringLiteral("getLyric")) return 15000;
  if (action == QStringLiteral("hotSearch")) return 12000;
  if (action == QStringLiteral("getPic")) return 10000;
  if (action == QStringLiteral("searchTips") || action == QStringLiteral("getSongListSorts")) return 8000;
  if (action == QStringLiteral("toOldMusicInfo")) return 5000;
  return 22000;
}

QString MusicSdkService::sdkShimJs() {
  return QStringLiteral(R"JS((function(){
  const hc=globalThis.__ir_host_call; delete globalThis.__ir_host_call;
  globalThis.__sdk_md5=(s)=>hc('md5',String(s??''));
  globalThis.__sdk_sha1=(s)=>hc('sha1',String(s??''));
  globalThis.__sdk_btoa=(s)=>hc('btoa',String(s??''));
  globalThis.__sdk_atob=(s)=>hc('atob',String(s??''));
  globalThis.__sdk_aes_encrypt=(d,k,iv,m)=>hc('aes_encrypt',JSON.stringify([String(d??''),String(k??''),String(iv??''),String(m??'')]));
  globalThis.__sdk_aes_decrypt=(d,k,iv,m)=>hc('aes_decrypt',JSON.stringify([String(d??''),String(k??''),String(iv??''),String(m??'')]));
  globalThis.__sdk_rsa_encrypt=(d,k,p)=>hc('rsa_encrypt',JSON.stringify([String(d??''),String(k??''),String(p??'')]));
  globalThis.__sdk_rsa_decrypt=(d,k,p)=>hc('rsa_decrypt',JSON.stringify([String(d??''),String(k??''),String(p??'')]));
  globalThis.__sdk_set_timeout=(id,ms)=>hc('set_timeout',JSON.stringify([String(id??''),Number(ms)||0]));
  globalThis.__sdk_clear_timeout=(id)=>hc('clear_timeout',String(id??''));
  globalThis.__sdk_http=(id,opt)=>hc('http',JSON.stringify([String(id??''),String(opt??'{}')]));
  globalThis.__sdk_http_cancel=(id)=>hc('http_cancel',String(id??''));
  globalThis.__sdk_task_resolve=(id,res)=>hc('task_resolve',JSON.stringify([String(id??''),res==null?'null':String(res)]));
  globalThis.__sdk_task_reject=(id,err)=>hc('task_reject',JSON.stringify([String(id??''),String(err??'SDK error')]));
})();)JS");
}

} // namespace irisonic
