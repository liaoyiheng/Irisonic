#include "MediaCacheDownloadService.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QDebug>
#include <QDesktopServices>
#include <QDir>
#include <QElapsedTimer>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QProcess>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QTemporaryFile>

#include <algorithm>

namespace irisonic {
namespace {
constexpr qint64 kMinCacheBytes = 8192;
constexpr qint64 kMb = 1024 * 1024;
constexpr int kTimeoutMs = 30000;
QDir dataDir() { return QDir(QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)); }
QDir cacheDir() { return QDir(dataDir().filePath(QStringLiteral("audio-cache"))); }
QString defaultDownloadDir() {
  const QString music = QStandardPaths::writableLocation(QStandardPaths::MusicLocation);
  return music.isEmpty() ? dataDir().filePath(QStringLiteral("downloads")) : QDir(music).filePath(QStringLiteral("Irisonic"));
}
QString trackKey(const QString& source, const QString& id) { return source + QLatin1Char(':') + id; }
QString cacheKey(const QString& id) {
  return QString::fromLatin1(QCryptographicHash::hash(id.toUtf8(), QCryptographicHash::Sha256).toHex());
}
int qualityRank(const QString& quality) {
  if (quality == QLatin1String("flac24bit")) return 4;
  if (quality == QLatin1String("flac")) return 3;
  if (quality == QLatin1String("320k")) return 2;
  return quality == QLatin1String("128k") ? 1 : 0;
}
bool isPreference(const QString& quality) { const int rank = qualityRank(quality); return rank >= 1 && rank <= 3; }
QString safeFilePart(QString text, const QString& fallback) {
  static const QRegularExpression unsafe(QStringLiteral(R"([\\/:*?"<>|\x00-\x1f])"));
  static const QRegularExpression trailing(QStringLiteral(R"([. ]+$)"));
  static const QRegularExpression device(QStringLiteral(R"(^(?:CON|PRN|AUX|NUL|COM[1-9¹²³]|LPT[1-9¹²³]) *(?:\.|$))"),
                                         QRegularExpression::CaseInsensitiveOption);
  text = text.replace(unsafe, QStringLiteral("_")).simplified().left(72).remove(trailing);
  if (device.match(text).hasMatch()) text.prepend(QLatin1Char('_'));
  return text.isEmpty() ? fallback : text;
}
QString downloadStem(const QString& directory, const MusicTrack& track) {
  return QDir(directory).filePath(safeFilePart(track.singer, QStringLiteral("未知歌手")) + QStringLiteral(" - ") +
                                 safeFilePart(track.name, QStringLiteral("未知歌曲")));
}
QString availablePath(const QString& stem, const QString& extension) {
  const QString suffix = QLatin1Char('.') + extension;
  QString path = stem + suffix;
  for (int n = 2; QFileInfo::exists(path); ++n) path = stem + QStringLiteral(" (%1)").arg(n) + suffix;
  return path;
}
QString audioExtension(const QNetworkReply& reply, const QString& quality) {
  const QString mime = reply.header(QNetworkRequest::ContentTypeHeader).toString().section(QLatin1Char(';'), 0, 0).toLower();
  if (mime == QLatin1String("audio/mpeg")) return QStringLiteral("mp3");
  if (mime == QLatin1String("audio/mp4")) return QStringLiteral("m4a");
  const QString suffix = QFileInfo(reply.url().path()).suffix().toLower();
  const QStringList supported{QStringLiteral("flac"), QStringLiteral("mp3"), QStringLiteral("m4a"),
                              QStringLiteral("aac"), QStringLiteral("ogg"), QStringLiteral("opus"),
                              QStringLiteral("wav"), QStringLiteral("ape")};
  for (const QString& extension : supported) {
    if (mime == QStringLiteral("audio/") + extension || mime == QStringLiteral("audio/x-") + extension) return extension;
  }
  if (supported.contains(suffix)) return suffix;
  return qualityRank(quality) >= 3 ? QStringLiteral("flac") : QStringLiteral("mp3");
}
bool isCacheFile(const QFileInfo& file) {
  static const QRegularExpression name(QStringLiteral(R"(^[0-9a-f]{64}-(?:flac24bit|flac|320k|128k|unknown)\.[a-z0-9]+$)"));
  return name.match(file.fileName()).hasMatch();
}
QJsonDocument readJson(const QString& name) {
  QFile file(dataDir().filePath(name));
  return file.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(file.readAll()) : QJsonDocument();
}
void writeJson(const QString& name, const QJsonDocument& document) {
  QSaveFile file(dataDir().filePath(name));
  const QByteArray json = document.toJson();
  if (!dataDir().mkpath(QStringLiteral(".")) || !file.open(QIODevice::WriteOnly) ||
      file.write(json) != json.size() || !file.commit()) qWarning() << "Cannot save media data" << name << file.errorString();
}
} // namespace

struct MediaCacheDownloadService::Transfer {
  Transfer(const QString& fileStem, const QString& resolvedQuality)
      : file(fileStem + QStringLiteral(".XXXXXX.part")), stem(fileStem), quality(resolvedQuality) {}
  QTemporaryFile file;
  QString stem;
  QString quality;
  QNetworkReply* reply = nullptr;
  QElapsedTimer progressTimer;
  double lastProgress = 0.0;
  QString writeError;
};

MediaCacheDownloadService::MediaCacheDownloadService(MusicSdkService* sdk, UserApiService* userApi, QObject* parent)
    : QObject(parent), m_resolver(sdk, userApi), m_downloadDir(defaultDownloadDir()) {
  load();
  updateCacheStats(true);
}
MediaCacheDownloadService::~MediaCacheDownloadService() {
  stopTransfer(Channel::Download);
  stopTransfer(Channel::Cache);
}
void MediaCacheDownloadService::load() {
  const auto settings = readJson(QStringLiteral("media_cache_settings.json")).object();
  m_downloadDir = settings.value(QStringLiteral("downloadDir")).toString(m_downloadDir);
  if (m_downloadDir.trimmed().isEmpty() || !QDir::isAbsolutePath(m_downloadDir)) m_downloadDir = defaultDownloadDir();
  const QString quality = settings.value(QStringLiteral("preferredDownloadQuality")).toString();
  if (isPreference(quality)) m_preferredQuality = quality;
  m_cacheEnabled = settings.value(QStringLiteral("audioCacheEnabled")).toBool(true);
  m_cacheMaxMb = std::clamp(settings.value(QStringLiteral("cacheMaxMb")).toInt(m_cacheMaxMb), 128, 4096);
  const auto records = readJson(QStringLiteral("downloads.json")).array();
  for (const auto& value : records) {
    const auto record = value.toObject();
    Task task;
    task.track = MusicTrack::fromVariantMap(record.value(QStringLiteral("track")).toObject().toVariantMap());
    if (task.track.id.isEmpty() || task.track.source.isEmpty()) continue;
    task.id = trackKey(task.track.source, task.track.id);
    if (taskIndex(task.id) >= 0) continue;
    task.requestedQuality = record.value(QStringLiteral("requestedQuality")).toString();
    task.quality = record.value(QStringLiteral("quality")).toString();
    const QString status = record.value(QStringLiteral("status")).toString();
    task.path = record.value(QStringLiteral("filePath")).toString();
    task.error = record.value(QStringLiteral("error")).toString();
    if (status == QLatin1String("completed")) {
      const QFileInfo file(task.path);
      if (!file.isAbsolute() || !file.isFile()) continue;
      task.state = State::Completed;
      task.received = task.total = file.size();
    } else {
      task.state = status == QLatin1String("canceled") ? State::Canceled : State::Failed;
    }
    m_tasks.append(std::move(task));
  }
}
void MediaCacheDownloadService::changeSettings() {
  writeJson(QStringLiteral("media_cache_settings.json"), QJsonDocument(QJsonObject{
      {QStringLiteral("downloadDir"), m_downloadDir}, {QStringLiteral("preferredDownloadQuality"), m_preferredQuality},
      {QStringLiteral("audioCacheEnabled"), m_cacheEnabled}, {QStringLiteral("cacheMaxMb"), m_cacheMaxMb}}));
  emit settingsChanged();
}
void MediaCacheDownloadService::setDownloadDir(const QString& directory) {
  const QString trimmed = directory.trimmed();
  const QString path = trimmed.isEmpty() ? defaultDownloadDir() : QFileInfo(QDir::fromNativeSeparators(trimmed)).absoluteFilePath();
  if (path == m_downloadDir) return;
  m_downloadDir = path;
  changeSettings();
}
void MediaCacheDownloadService::setPreferredDownloadQuality(const QString& quality) {
  if (!isPreference(quality) || quality == m_preferredQuality) return;
  m_preferredQuality = quality;
  changeSettings();
}
void MediaCacheDownloadService::setAudioCacheEnabled(bool enabled) {
  if (m_cacheEnabled == enabled) return;
  m_cacheEnabled = enabled;
  if (!enabled) { m_pendingCache.clear(); stopTransfer(Channel::Cache); }
  changeSettings();
}
void MediaCacheDownloadService::setCacheMaxMb(int mb) {
  mb = std::clamp(mb, 128, 4096);
  if (m_cacheMaxMb == mb) return;
  m_cacheMaxMb = mb;
  updateCacheStats(true);
  changeSettings();
}
QString MediaCacheDownloadService::stateName(State state) {
  switch (state) {
    case State::Queued: return QStringLiteral("queued");
    case State::Resolving: return QStringLiteral("resolving");
    case State::Downloading: return QStringLiteral("downloading");
    case State::Completed: return QStringLiteral("completed");
    case State::Failed: return QStringLiteral("failed");
    case State::Canceled: return QStringLiteral("canceled");
  }
  return {};
}
bool MediaCacheDownloadService::isActive(const Task& task) {
  return task.state == State::Queued || task.state == State::Resolving || task.state == State::Downloading;
}
qsizetype MediaCacheDownloadService::taskIndex(const QString& id) const {
  const auto found = std::find_if(m_tasks.cbegin(), m_tasks.cend(), [&id](const Task& task) { return task.id == id; });
  return found == m_tasks.cend() ? -1 : found - m_tasks.cbegin();
}
QVariantList MediaCacheDownloadService::downloadTasks() const {
  QVariantList out;
  out.reserve(m_tasks.size());
  for (const Task& task : m_tasks) {
    const auto track = task.track.toVariantMap();
    const double progress = task.state == State::Completed ? 1.0 : task.total > 0
        ? std::clamp(static_cast<double>(task.received) / static_cast<double>(task.total), 0.0, 1.0) : 0.0;
    out.append(QVariantMap{{QStringLiteral("id"), task.id}, {QStringLiteral("name"), task.track.name},
        {QStringLiteral("singer"), task.track.singer}, {QStringLiteral("albumName"), task.track.albumName},
        {QStringLiteral("coverImageUrl"), track.value(QStringLiteral("coverImageUrl"))}, {QStringLiteral("source"), task.track.source},
        {QStringLiteral("quality"), task.quality}, {QStringLiteral("status"), stateName(task.state)}, {QStringLiteral("progress"), progress},
        {QStringLiteral("receivedBytes"), task.received}, {QStringLiteral("totalBytes"), task.total},
        {QStringLiteral("filePath"), task.path}, {QStringLiteral("error"), task.error}});
  }
  return out;
}
int MediaCacheDownloadService::activeDownloadCount() const {
  return static_cast<int>(std::count_if(m_tasks.cbegin(), m_tasks.cend(), isActive));
}
int MediaCacheDownloadService::completedDownloadCount() const {
  return static_cast<int>(std::count_if(m_tasks.cbegin(), m_tasks.cend(), [](const auto& t) { return t.state == State::Completed; }));
}
void MediaCacheDownloadService::changeDownloads() {
  QJsonArray records;
  for (const Task& task : m_tasks) {
    if (isActive(task)) continue;
    auto track = task.track.toVariantMap();
    track.remove(QStringLiteral("coverImageUrl"));
    records.append(QJsonObject{{QStringLiteral("track"), QJsonObject::fromVariantMap(track)},
        {QStringLiteral("requestedQuality"), task.requestedQuality}, {QStringLiteral("quality"), task.quality},
        {QStringLiteral("status"), stateName(task.state)}, {QStringLiteral("filePath"), task.path}, {QStringLiteral("error"), task.error}});
  }
  writeJson(QStringLiteral("downloads.json"), QJsonDocument(records));
  emit downloadsChanged();
}
void MediaCacheDownloadService::enqueueDownload(const QVariantMap& trackMap, const QString& qualityOverride) {
  MusicTrack track = MusicTrack::fromVariantMap(trackMap);
  if (track.id.isEmpty() || track.source.isEmpty()) { emit statusNotice(QStringLiteral("无法识别要下载的歌曲"), true); return; }
  const QString id = trackKey(track.source, track.id);
  const QString quality = isPreference(qualityOverride) ? qualityOverride : m_preferredQuality;
  const qsizetype index = taskIndex(id);
  if (index >= 0) {
    const Task& existing = m_tasks.at(index);
    if (isActive(existing) || (existing.state == State::Completed && QFileInfo(existing.path).isFile() &&
                               qualityRank(existing.quality) >= qualityRank(quality))) return;
    m_tasks.removeAt(index);
  }
  m_tasks.append(Task{id, std::move(track), quality, quality, State::Queued, 0, 0, {}, {}});
  QMetaObject::invokeMethod(this, &MediaCacheDownloadService::startNextDownload, Qt::QueuedConnection);
  changeDownloads();
}
void MediaCacheDownloadService::cancelDownload(const QString& taskId) {
  const qsizetype index = taskIndex(taskId);
  if (index < 0 || !isActive(m_tasks.at(index))) return;
  if (taskId == m_activeId) {
    m_resolver.cancelPending();
    stopTransfer(Channel::Download);
  }
  finishDownload(taskId, State::Canceled);
}
void MediaCacheDownloadService::retryDownload(const QString& taskId) {
  const qsizetype index = taskIndex(taskId);
  if (index < 0) return;
  const Task task = m_tasks.at(index);
  if (task.state == State::Failed || task.state == State::Canceled) enqueueDownload(task.track.toVariantMap(), task.requestedQuality);
}
void MediaCacheDownloadService::removeDownloadRecord(const QString& taskId) {
  const qsizetype index = taskIndex(taskId);
  if (index < 0 || isActive(m_tasks.at(index))) return;
  m_tasks.removeAt(index);
  changeDownloads();
}
void MediaCacheDownloadService::clearCompletedDownloads() {
  if (m_tasks.removeIf([](const Task& task) { return task.state == State::Completed; }) > 0) changeDownloads();
}
QString MediaCacheDownloadService::trackDownloadState(const QString& source, const QString& trackId) const {
  const qsizetype index = taskIndex(trackKey(source, trackId));
  if (index < 0 || m_tasks.at(index).state == State::Canceled) return {};
  const Task& task = m_tasks.at(index);
  return task.state == State::Completed && !QFileInfo(task.path).isFile() ? QString() : stateName(task.state);
}
void MediaCacheDownloadService::startNextDownload() {
  if (!m_activeId.isEmpty()) return;
  const auto queued = std::find_if(m_tasks.begin(), m_tasks.end(), [](const Task& task) { return task.state == State::Queued; });
  if (queued == m_tasks.end()) return;
  queued->state = State::Resolving;
  const Task task = *queued;
  m_activeId = task.id;
  const QFileInfo cached = findCached(task.id, qualityRank(task.requestedQuality));
  if (cached.isFile() && QDir().mkpath(m_downloadDir)) {
    const QString destination = availablePath(downloadStem(m_downloadDir, task.track), cached.suffix());
    if (QFile::copy(cached.absoluteFilePath(), destination)) {
      queued->quality = cached.completeBaseName().section(QLatin1Char('-'), -1);
      finishDownload(task.id, State::Completed, destination);
      return;
    }
  }
  emit downloadsChanged();
  if (m_activeId != task.id) return;
  m_resolver.resolve(task.track, task.requestedQuality, {}, [this, task](const PlaybackResolveResult& result) {
    if (result.url.isEmpty() || !result.error.isEmpty()) {
      finishDownload(task.id, State::Failed, {}, result.error.isEmpty() ? QStringLiteral("无法获取下载链接") : result.error);
      return;
    }
    m_tasks[taskIndex(task.id)].quality = result.resolvedQuality;
    startTransfer(Channel::Download, result.url, downloadStem(m_downloadDir, task.track), result.resolvedQuality);
  });
}
void MediaCacheDownloadService::finishDownload(const QString& id, State state, const QString& path, const QString& error) {
  Task& task = m_tasks[taskIndex(id)];
  task.state = state;
  task.path = path;
  task.error = error;
  if (state == State::Completed) task.received = task.total = QFileInfo(path).size();
  if (id == m_activeId) m_activeId.clear();
  QMetaObject::invokeMethod(this, &MediaCacheDownloadService::startNextDownload, Qt::QueuedConnection);
  changeDownloads();
  if (state == State::Failed) emit statusNotice(QStringLiteral("下载失败：") + error, true);
}
QFileInfo MediaCacheDownloadService::findCached(const QString& id, int minQuality) const {
  if (!m_cacheEnabled) return {};
  const auto files = cacheDir().entryInfoList({cacheKey(id) + QStringLiteral("-*")}, QDir::Files | QDir::NoSymLinks, QDir::Time);
  for (const QFileInfo& file : files) {
    if (isCacheFile(file) && file.size() > kMinCacheBytes && qualityRank(file.completeBaseName().section(QLatin1Char('-'), -1)) >= minQuality) return file;
  }
  return {};
}
QString MediaCacheDownloadService::cachedAudioPath(const QString& source, const QString& trackId) const {
  const auto cached = findCached(trackKey(source, trackId));
  if (!cached.isFile()) return {};
  QFile file(cached.absoluteFilePath());
  if (file.open(QIODevice::ReadWrite)) file.setFileTime(QDateTime::currentDateTime(), QFileDevice::FileModificationTime);
  return cached.absoluteFilePath();
}
bool MediaCacheDownloadService::isTrackCached(const QString& source, const QString& trackId) const {
  return findCached(trackKey(source, trackId)).isFile();
}
void MediaCacheDownloadService::cacheTrackUrlInBackground(const MusicTrack& track, const QString& url, const QString& quality) {
  if (!m_cacheEnabled || track.id.isEmpty() || track.source.isEmpty() || isTrackCached(track.source, track.id)) return;
  const QString id = trackKey(track.source, track.id);
  const QString safeQuality = qualityRank(quality) > 0 ? quality : QStringLiteral("unknown");
  const QString prefix = cacheDir().filePath(cacheKey(id) + QLatin1Char('-'));
  if (m_cache && m_cache->stem.startsWith(prefix)) return;
  if (std::any_of(m_pendingCache.cbegin(), m_pendingCache.cend(), [&prefix](const auto& item) { return item.stem.startsWith(prefix); })) return;
  m_pendingCache.append({prefix + safeQuality, url, quality});
  startNextCache();
}
void MediaCacheDownloadService::startNextCache() {
  while (!m_cache && !m_pendingCache.isEmpty()) {
    const CacheRequest next = m_pendingCache.takeFirst();
    startTransfer(Channel::Cache, next.url, next.stem, next.quality);
  }
}
void MediaCacheDownloadService::updateCacheStats(bool evict) {
  const auto files = cacheDir().entryInfoList(QDir::Files | QDir::NoSymLinks, QDir::Time);
  qint64 size = 0;
  int count = 0;
  for (const QFileInfo& file : files) {
    if (!isCacheFile(file)) continue;
    size += file.size();
    ++count;
  }
  for (auto it = files.crbegin(); evict && size > m_cacheMaxMb * kMb && it != files.crend(); ++it) {
    if (isCacheFile(*it) && QFile::remove(it->absoluteFilePath())) { size -= it->size(); --count; }
  }
  if (size == m_cacheBytes && count == m_cacheCount) return;
  m_cacheBytes = size;
  m_cacheCount = count;
  emit cacheStatsChanged();
}
void MediaCacheDownloadService::clearAudioCache() {
  m_pendingCache.clear();
  stopTransfer(Channel::Cache);
  for (const auto& file : cacheDir().entryInfoList(QDir::Files | QDir::NoSymLinks)) {
    if (!isCacheFile(file) && file.suffix() != QLatin1String("part")) continue;
    if (!QFile::remove(file.absoluteFilePath())) qWarning() << "Cannot remove cached audio" << file.fileName();
  }
  updateCacheStats(false);
}
void MediaCacheDownloadService::openDownloadFolder() {
  if (!QDir().mkpath(m_downloadDir) || !QDesktopServices::openUrl(QUrl::fromLocalFile(m_downloadDir)))
    emit statusNotice(QStringLiteral("无法打开下载目录"), true);
}
void MediaCacheDownloadService::openFileLocation(const QString& filePath) {
  const QFileInfo file(filePath);
  if (filePath.trimmed().isEmpty() || !file.isAbsolute() || !QDir(file.absolutePath()).exists()) {
    emit statusNotice(QStringLiteral("找不到文件所在目录"), true);
    return;
  }
#ifdef Q_OS_WIN
  if (file.isFile()) {
    QProcess explorer;
    explorer.setProgram(QStringLiteral("explorer.exe"));
    explorer.setNativeArguments(QStringLiteral("/select,\"%1\"").arg(QDir::toNativeSeparators(file.absoluteFilePath())));
    if (explorer.startDetached()) return;
  }
#endif
  if (!QDesktopServices::openUrl(QUrl::fromLocalFile(file.absolutePath()))) emit statusNotice(QStringLiteral("无法打开文件所在目录"), true);
}
QString MediaCacheDownloadService::formatBytes(qint64 bytes) const {
  return QLocale().formattedDataSize(std::max<qint64>(0, bytes), 1, QLocale::DataSizeTraditionalFormat);
}
std::unique_ptr<MediaCacheDownloadService::Transfer>& MediaCacheDownloadService::transfer(Channel channel) {
  return channel == Channel::Download ? m_download : m_cache;
}
void MediaCacheDownloadService::startTransfer(Channel channel, const QString& url, const QString& stem, const QString& quality) {
  const QUrl target(url);
  const bool isDownload = channel == Channel::Download;
  if (!target.isValid() || target.host().isEmpty() || (target.scheme() != QLatin1String("https") && target.scheme() != QLatin1String("http"))) {
    if (isDownload) finishDownload(m_activeId, State::Failed, {}, QStringLiteral("下载链接无效"));
    return;
  }
  auto next = std::make_unique<Transfer>(stem, quality);
  if (!QDir().mkpath(QFileInfo(stem).absolutePath()) || !next->file.open()) {
    if (isDownload) finishDownload(m_activeId, State::Failed, {}, QStringLiteral("无法写入下载目录"));
    return;
  }
  QNetworkRequest request(target);
  request.setTransferTimeout(kTimeoutMs);
  next->reply = m_network.get(request);
  next->reply->setReadBufferSize(256 * 1024);
  next->progressTimer.start();
  connect(next->reply, &QNetworkReply::readyRead, this, [this, channel] { readTransfer(channel, true); });
  connect(next->reply, &QNetworkReply::finished, this, [this, channel] { finishTransfer(channel); });
  transfer(channel) = std::move(next);
  if (isDownload) { m_tasks[taskIndex(m_activeId)].state = State::Downloading; emit downloadsChanged(); }
}
void MediaCacheDownloadService::readTransfer(Channel channel, bool reportProgress) {
  Transfer& job = *transfer(channel);
  const QByteArray data = job.reply->readAll();
  if (data.isEmpty() || !job.writeError.isEmpty()) return;
  const int status = job.reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
  if (status < 200 || status >= 300) return;
  const bool oversized = channel == Channel::Cache && job.file.pos() + data.size() > m_cacheMaxMb * kMb;
  if (oversized || job.file.write(data) != data.size()) {
    job.writeError = oversized ? QStringLiteral("音频文件超过缓存上限") : job.file.errorString();
    if (reportProgress) job.reply->abort();
    return;
  }
  if (channel != Channel::Download || !reportProgress) return;
  Task& task = m_tasks[taskIndex(m_activeId)];
  task.received = job.file.pos();
  task.total = std::max<qint64>(0, job.reply->header(QNetworkRequest::ContentLengthHeader).toLongLong());
  const double progress = task.total > 0 ? static_cast<double>(task.received) / static_cast<double>(task.total) : 0.0;
  if (job.progressTimer.elapsed() < 150 && progress - job.lastProgress < 0.02) return;
  job.progressTimer.restart();
  job.lastProgress = progress;
  emit downloadsChanged();
}
void MediaCacheDownloadService::finishTransfer(Channel channel) {
  readTransfer(channel, false);
  auto job = std::move(transfer(channel));
  const auto& reply = *job->reply;
  QString error = job->writeError;
  if (error.isEmpty() && reply.error() != QNetworkReply::NoError) error = reply.errorString();
  if (error.isEmpty() && reply.attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt() == 206)
    error = QStringLiteral("服务器仅返回了部分音频数据");
  const bool isDownload = channel == Channel::Download;
  QString path;
  if (error.isEmpty() && job->file.size() > (isDownload ? 0 : kMinCacheBytes)) {
    path = availablePath(job->stem, audioExtension(reply, job->quality));
    if (job->file.flush() && job->file.rename(path)) job->file.setAutoRemove(false);
    else { path.clear(); error = QStringLiteral("无法保存音频文件：") + job->file.errorString(); }
  }
  job->reply->deleteLater();
  job.reset();
  if (isDownload) {
    if (path.isEmpty() && error.isEmpty()) error = QStringLiteral("音频响应为空");
    finishDownload(m_activeId, path.isEmpty() ? State::Failed : State::Completed, path, error);
  } else {
    if (!path.isEmpty()) updateCacheStats(true);
    startNextCache();
  }
}
void MediaCacheDownloadService::stopTransfer(Channel channel) {
  auto job = std::move(transfer(channel));
  if (!job) return;
  disconnect(job->reply, nullptr, this, nullptr);
  job->reply->abort();
  job->reply->deleteLater();
}
} // namespace irisonic
