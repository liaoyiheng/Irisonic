#include "UpdateService.h"

#include <QCoreApplication>
#include <QDesktopServices>
#include <QDir>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QProcess>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QStringList>
#include <QTemporaryDir>
#include <QThread>
#include <QTimer>
#include <QUrl>

#include <cmath>
#include <optional>

#ifdef Q_OS_WIN
#include "platform/WinUpdateTrust.h"
#endif

namespace irisonic {
namespace {

constexpr qint64 kManifestLimit = 256 * 1024;
constexpr qint64 kChunkSize = 64 * 1024;
const auto kUpdateUrl = QStringLiteral("https://irisonic.novelver.xyz/api/v1/updates/windows");

QNetworkRequest requestFor(const QString& url, int timeoutMs) {
  QNetworkRequest request{QUrl(url)};
  request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
  request.setAttribute(QNetworkRequest::AuthenticationReuseAttribute, QNetworkRequest::Manual);
  request.setAttribute(QNetworkRequest::CookieLoadControlAttribute, QNetworkRequest::Manual);
  request.setAttribute(QNetworkRequest::CookieSaveControlAttribute, QNetworkRequest::Manual);
  request.setTransferTimeout(timeoutMs);
  return request;
}

bool numeric(const QString& value) {
  for (const auto ch : value) {
    if (ch < QLatin1Char('0') || ch > QLatin1Char('9')) return false;
  }
  return true;
}

int compareNumbers(const QString& a, const QString& b) {
  if (a.size() != b.size()) return a.size() < b.size() ? -1 : 1;
  return a.compare(b, Qt::CaseSensitive);
}

struct Version {
  QStringList core;
  QStringList prerelease;
};

std::optional<Version> parseVersion(const QString& text) {
  static const QRegularExpression pattern(QStringLiteral(
      R"(\A[vV]?((?:0|[1-9][0-9]*)(?:\.(?:0|[1-9][0-9]*)){2})(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?(?:\+[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?\z)"));
  if (text.size() > 128) return std::nullopt;
  const auto match = pattern.match(text);
  if (!match.hasMatch()) return std::nullopt;
  Version version{match.captured(1).split(QLatin1Char('.')), {}};
  if (!match.hasCaptured(2)) return version;
  version.prerelease = match.captured(2).split(QLatin1Char('.'));
  for (const auto& part : version.prerelease) {
    if (part.size() > 1 && part.startsWith(QLatin1Char('0')) && numeric(part)) return std::nullopt;
  }
  return version;
}

int compareVersions(const Version& a, const Version& b) {
  for (qsizetype i = 0; i < a.core.size(); ++i) {
    if (const int order = compareNumbers(a.core[i], b.core[i]); order != 0) return order;
  }
  if (a.prerelease.isEmpty() != b.prerelease.isEmpty()) return a.prerelease.isEmpty() ? 1 : -1;
  for (qsizetype i = 0; i < qMin(a.prerelease.size(), b.prerelease.size()); ++i) {
    const auto& lhs = a.prerelease[i];
    const auto& rhs = b.prerelease[i];
    const bool leftNumeric = numeric(lhs);
    const bool rightNumeric = numeric(rhs);
    if (leftNumeric != rightNumeric) return leftNumeric ? -1 : 1;
    const int order = leftNumeric ? compareNumbers(lhs, rhs) : lhs.compare(rhs, Qt::CaseSensitive);
    if (order != 0) return order;
  }
  return (a.prerelease.size() > b.prerelease.size()) - (a.prerelease.size() < b.prerelease.size());
}

bool validFilename(const QString& filename) {
  static const QRegularExpression pattern(QStringLiteral(R"(\A[A-Za-z0-9][A-Za-z0-9_.-]{0,250}\.exe\z)"));
  static const QRegularExpression device(QStringLiteral(R"(\A(?:con|prn|aux|nul|com[0-9]|lpt[0-9])\z)"),
                                         QRegularExpression::CaseInsensitiveOption);
  return pattern.match(filename).hasMatch() && !device.match(filename.section(QLatin1Char('.'), 0, 0)).hasMatch();
}

int httpStatus(const QNetworkReply* reply) {
  return reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
}

} // namespace

UpdateService::UpdateService(QObject* parent) : QObject(parent) {}
UpdateService::~UpdateService() = default;

bool UpdateService::supported() const {
#if defined(Q_OS_WIN) && defined(Q_PROCESSOR_X86_64)
  return true;
#else
  return false;
#endif
}

qreal UpdateService::progress() const {
  return m_expectedSize > 0 ? static_cast<qreal>(m_downloaded) / m_expectedSize : 0;
}

void UpdateService::scheduleStartupCheck() {
  if (!supported()) return;
  QTimer::singleShot(15000, this, [this] {
    if (!m_checkStarted) startCheck(true);
  });
}

void UpdateService::check() { startCheck(false); }

void UpdateService::startCheck(bool startup) {
  if (!supported() || checking() || downloading() || verifying() || ready() || manualFallback() ||
      m_state == State::Launching) return;
  m_checkStarted = true;
  m_version.clear();
  m_notes.clear();
  setStatus(State::Checking, tr("正在检查更新…"));
  auto* reply = m_network.get(requestFor(kUpdateUrl, 15000));
  reply->setReadBufferSize(kManifestLimit + 1);
  connect(reply, &QNetworkReply::readyRead, this, [reply] {
    if (reply->bytesAvailable() > kManifestLimit) reply->abort();
  });
  QTimer::singleShot(20000, reply, [reply] {
    if (!reply->isFinished()) reply->abort();
  });
  connect(reply, &QNetworkReply::finished, this, [this, reply, startup] { finishCheck(reply, startup); });
}

void UpdateService::finishCheck(QNetworkReply* reply, bool startup) {
  reply->deleteLater();
  const auto report = [this, startup](const QString& message) {
    setStatus(State::Idle, startup ? QString() : message);
  };
  if (httpStatus(reply) == 404) return report(tr("暂无已发布的更新"));
  if (reply->error() != QNetworkReply::NoError || httpStatus(reply) != 200) {
    return report(tr("检查更新失败，请稍后重试"));
  }
  if (reply->bytesAvailable() > kManifestLimit) return report(tr("更新版本信息过大"));
  const auto manifest = QJsonDocument::fromJson(reply->readAll()).object();
  const QString remoteText = manifest.value(QStringLiteral("version")).toString();
  const auto remote = parseVersion(remoteText);
  const auto local = parseVersion(QCoreApplication::applicationVersion());
  const auto notes = manifest.value(QStringLiteral("notes"));
  const auto packages = manifest.value(QStringLiteral("packages"));
  const double code = manifest.value(QStringLiteral("version_code")).toDouble(-1);
  if (!local || !remote || !notes.isString() || !packages.isArray() || packages.toArray().isEmpty() ||
      code < 0 || std::floor(code) != code) {
    return report(tr("无法读取更新版本信息"));
  }
  // The Windows file version has no defined mapping to the manifest's version_code.
  if (compareVersions(*remote, *local) <= 0) return report(tr("当前已是最新版本"));

  static const QRegularExpression hashPattern(QStringLiteral(R"(\A[0-9a-fA-F]{64}\z)"));
  for (const auto& entry : packages.toArray()) {
    const auto package = entry.toObject();
    if (package.value(QStringLiteral("arch")).toString() != QStringLiteral("x86_64")) continue;
    const QString filename = package.value(QStringLiteral("filename")).toString();
    const qint64 size = package.value(QStringLiteral("size")).toInteger();
    const QString hash = package.value(QStringLiteral("sha256")).toString();
    if (!validFilename(filename) || size <= 0 || !hashPattern.match(hash).hasMatch()) {
      return report(tr("更新安装包信息无效"));
    }
    m_version = remoteText;
    m_notes = notes.toString();
    m_filename = filename;
    m_expectedSize = size;
    m_expectedHash = QByteArray::fromHex(hash.toLatin1());
    setStatus(State::Available, tr("发现新版本 %1").arg(m_version));
    if (startup) emit startupUpdateAvailable();
    return;
  }
  report(tr("暂无 Windows x64 更新安装包"));
}

QString UpdateService::packageUrl() const {
  return kUpdateUrl + QStringLiteral("/packages/") + m_filename;
}

void UpdateService::download() {
  if (!available()) return;
  const QString localData = QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation);
  if (!localData.isEmpty() && QDir().mkpath(localData)) {
    m_downloadDir = std::make_shared<QTemporaryDir>(localData + QStringLiteral("/irisonic-update-XXXXXX"));
  }
  if (!m_downloadDir || !m_downloadDir->isValid()) {
    m_downloadDir.reset();
    return useManualFallback(tr("无法创建更新暂存目录。"));
  }
  m_installer.setFileName(m_downloadDir->filePath(QStringLiteral("irisonic-setup.exe")));
  if (!m_installer.open(QIODevice::WriteOnly | QIODevice::NewOnly)) {
    m_downloadDir.reset();
    return useManualFallback(tr("无法创建临时安装包。"));
  }
  m_hash.reset();
  m_downloaded = 0;
  m_downloadReply = m_network.get(requestFor(packageUrl(), 30000));
  m_downloadReply->setReadBufferSize(kChunkSize);
  connect(m_downloadReply, &QNetworkReply::readyRead, this, [this] {
    if (httpStatus(m_downloadReply) != 200) {
      m_downloadReply->abort();
      return;
    }
    if (consumeDownload()) emit progressChanged();
  });
  connect(m_downloadReply, &QNetworkReply::finished, this, &UpdateService::finishDownload);
  setStatus(State::Downloading, tr("正在下载安装包…"));
  emit progressChanged();
}

bool UpdateService::consumeDownload() {
  while (m_downloadReply->bytesAvailable() > 0) {
    const QByteArray data = m_downloadReply->read(kChunkSize);
    if (data.isEmpty() || data.size() > m_expectedSize - m_downloaded) {
      discardDownload(tr("安装包大小校验失败"));
      return false;
    }
    if (m_installer.write(data) != data.size()) {
      discardDownload(tr("无法写入安装包，请检查磁盘空间"));
      return false;
    }
    m_hash.addData(data);
    m_downloaded += data.size();
  }
  return true;
}

void UpdateService::finishDownload() {
  if (m_downloadReply->error() != QNetworkReply::NoError || httpStatus(m_downloadReply) != 200) {
    return discardDownload(tr("下载安装包失败，请重试"));
  }
  if (!consumeDownload()) return;
  if (m_downloaded != m_expectedSize || m_hash.result() != m_expectedHash) {
    return discardDownload(tr("安装包校验失败，请重新下载"));
  }
  if (!m_installer.flush()) return discardDownload(tr("无法保存安装包"));
  m_installer.close();
  releaseDownloadReply();
  verifyDownload();
  emit progressChanged();
}

void UpdateService::verifyDownload() {
#ifdef Q_OS_WIN
  const QString appExe = QCoreApplication::applicationFilePath();
  const QString installer = m_installer.fileName();
  const auto verified = std::make_shared<bool>(false);
  auto* worker = QThread::create([dir = m_downloadDir, appExe, installer,
                                 hash = m_expectedHash, size = m_expectedSize, verified] {
    // Keep the stage alive while the independent worker reads the installer.
    *verified = winUpdate::canApplyInPlace(appExe) && winUpdate::verifyInstaller(installer, hash, size);
  });
  connect(worker, &QThread::finished, worker, &QObject::deleteLater);
  connect(worker, &QThread::finished, this, [this, verified] {
    if (!*verified) return useManualFallback(tr("当前安装不支持自动更新，或安装包未通过完整性校验。"));
    setStatus(State::Ready, tr("安装包已通过完整性校验。"));
  });
  setStatus(State::Verifying, tr("正在校验安装包完整性并检查当前安装…"));
  worker->start();
#endif
}

void UpdateService::cancelDownload() {
  if (downloading()) discardDownload(tr("已取消下载"));
}

void UpdateService::discardDownload(const QString& message) {
  releaseDownloadReply();
  if (m_installer.isOpen()) m_installer.close();
  m_downloadDir.reset();
  m_downloaded = 0;
  setStatus(State::Available, message);
  emit progressChanged();
}

void UpdateService::releaseDownloadReply() {
  if (!m_downloadReply) return;
  disconnect(m_downloadReply, nullptr, this, nullptr);
  if (!m_downloadReply->isFinished()) m_downloadReply->abort();
  m_downloadReply->deleteLater();
  m_downloadReply = nullptr;
}

void UpdateService::install() {
#ifdef Q_OS_WIN
  if (!ready()) return;
  setStatus(State::Launching, tr("正在交接更新…"));
  const QString appExe = QCoreApplication::applicationFilePath();
  const auto helperName = QStringLiteral("irisonic-update-helper.exe");
  const QFileInfo adjacent(QDir(QCoreApplication::applicationDirPath()).filePath(helperName));
  const QString stagedHelper = m_downloadDir->filePath(helperName);
  // A running executable in the install directory would block its replacement by Inno.
  if (!adjacent.isFile() || adjacent.isSymLink() || !QFile::copy(adjacent.absoluteFilePath(), stagedHelper)) {
    return useManualFallback(tr("无法暂存更新助手。"));
  }
  const QStringList args{QStringLiteral("--apply"), QString::number(QCoreApplication::applicationPid()),
                         QDir::toNativeSeparators(appExe), QDir::toNativeSeparators(m_installer.fileName()),
                         QString::fromLatin1(m_expectedHash.toHex()), QString::number(m_expectedSize)};
  if (!QProcess::startDetached(stagedHelper, args, m_downloadDir->path())) {
    return useManualFallback(tr("无法启动更新助手。"));
  }
  // The helper revalidates the package and waits for this app to finish saving before applying it.
  m_downloadDir->setAutoRemove(false);
  // The confirmed update must exit without invoking the normal window-close choice.
  QCoreApplication::exit(0);
#endif
}

void UpdateService::useManualFallback(const QString& message) {
  setStatus(State::ManualFallback, message + tr(" Irisonic 将继续运行。手动安装前，请确认安装包来源。"));
}

void UpdateService::openManualDownload() {
  if (!manualFallback()) return;
  if (!manualDownloadInFolder()) {
    // Only the fixed HTTPS endpoint and the validated manifest filename contribute to this URL.
    if (!QDesktopServices::openUrl(QUrl(packageUrl()))) {
      useManualFallback(tr("无法在浏览器中打开下载链接。"));
    }
    return;
  }
  const QFileInfo folder(m_downloadDir->path());
  if (!folder.isDir() || folder.isSymLink() || folder.isJunction() ||
      !QDesktopServices::openUrl(QUrl::fromLocalFile(folder.absoluteFilePath() + QLatin1Char('/')))) {
    useManualFallback(tr("无法打开更新下载目录。"));
  }
}

void UpdateService::setStatus(State state, const QString& message) {
  m_state = state;
  m_message = message;
  emit statusChanged();
}

} // namespace irisonic
