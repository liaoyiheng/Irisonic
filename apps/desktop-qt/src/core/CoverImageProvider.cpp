#include "core/CoverImageProvider.h"

#include <QByteArray>
#include <QMetaObject>
#include <QMutexLocker>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QPointer>
#include <QQuickTextureFactory>
#include <QSet>
#include <QUrl>

#include <algorithm>
#include <memory>

namespace irisonic {

namespace {

constexpr qsizetype kMaxCoverCacheBytes = 64 * 1024 * 1024;
constexpr int kRequestTimeoutMs = 15000;

constexpr const char* kDesktopUserAgent =
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36";

QByteArray refererForSource(const QString& source) {
  const QString s = source.trimmed().toLower();
  if (s == QLatin1String("wy")) {
    return QByteArrayLiteral("https://music.163.com/");
  }
  if (s == QLatin1String("tx")) {
    return QByteArrayLiteral("https://y.qq.com/");
  }
  if (s == QLatin1String("kg")) {
    return QByteArrayLiteral("https://www.kugou.com/");
  }
  if (s == QLatin1String("kw")) {
    return QByteArrayLiteral("https://www.kuwo.cn/");
  }
  if (s == QLatin1String("mg")) {
    return QByteArrayLiteral("https://music.migu.cn/");
  }
  return {};
}

QImage scaleIfRequested(const QImage& image, const QSize& requestedSize) {
  if (image.isNull() || !requestedSize.isValid()) {
    return image;
  }
  const int targetW = requestedSize.width() > 0 ? requestedSize.width() : image.width();
  const int targetH = requestedSize.height() > 0 ? requestedSize.height() : image.height();
  if (targetW >= image.width() && targetH >= image.height()) {
    return image;
  }
  return image.scaled(QSize(targetW, targetH), Qt::KeepAspectRatio, Qt::SmoothTransformation);
}

bool parseCoverId(const QString& id, QString& outSource, QString& outUrl) {
  const qsizetype slash = id.indexOf(QLatin1Char('/'));
  if (slash <= 0 || slash + 1 >= id.size()) {
    return false;
  }
  outSource = id.left(slash).trimmed().toLower();
  const QByteArray encoded = id.mid(slash + 1).toLatin1();
  const QByteArray decoded = QByteArray::fromBase64(encoded, QByteArray::Base64UrlEncoding);
  outUrl = QString::fromUtf8(decoded).trimmed();
  const QUrl parsed(outUrl);
  return parsed.isValid() &&
         (parsed.scheme() == QLatin1String("http") || parsed.scheme() == QLatin1String("https")) &&
         !parsed.host().isEmpty();
}

class CoverImageResponse;

struct ResponseBridge {
  QMutex mutex;
  bool canceled = false;
  CoverImageResponse* response = nullptr;
  QPointer<QNetworkReply> activeReply;
  CoverNetworkWorker* worker = nullptr;
};

} // namespace

class CoverNetworkWorker : public QObject {
public:
  explicit CoverNetworkWorker(QObject* parent = nullptr) : QObject(parent) {}

  void ensureManager() {
    if (nam_ == nullptr) {
      nam_ = new QNetworkAccessManager(this);
    }
  }

  void fetch(const QString& source,
             const QString& rawUrl,
             const QSize& requestedSize,
             const std::shared_ptr<ResponseBridge>& bridge,
             const std::shared_ptr<CoverImageProvider::SharedCache>& cache);

  void abortReply(const std::shared_ptr<ResponseBridge>& bridge) {
    QNetworkReply* reply = nullptr;
    {
      QMutexLocker lock(&bridge->mutex);
      reply = bridge->activeReply.data();
    }
    if (reply != nullptr && activeReplies_.contains(reply)) {
      reply->abort();
    }
  }

  void shutdown() {
    const QList<QNetworkReply*> replies = activeReplies_.values();
    activeReplies_.clear();
    for (QNetworkReply* reply : replies) {
      if (reply != nullptr) {
        reply->abort();
        reply->deleteLater();
      }
    }
    delete nam_;
    nam_ = nullptr;
  }

private:
  QNetworkAccessManager* nam_ = nullptr;
  QSet<QNetworkReply*> activeReplies_;
};

namespace {

class CoverImageResponse : public QQuickImageResponse {
public:
  explicit CoverImageResponse(const std::shared_ptr<ResponseBridge>& bridge) : bridge_(bridge) {
    QMutexLocker lock(&bridge_->mutex);
    bridge_->response = this;
  }

  ~CoverImageResponse() override {
    QMutexLocker lock(&bridge_->mutex);
    bridge_->canceled = true;
    bridge_->response = nullptr;
  }

  QQuickTextureFactory* textureFactory() const override {
    return image_.isNull() ? nullptr : QQuickTextureFactory::textureFactoryForImage(image_);
  }

  QString errorString() const override {
    return error_;
  }

  void cancel() override {
    CoverNetworkWorker* worker = nullptr;
    {
      QMutexLocker lock(&bridge_->mutex);
      if (bridge_->canceled) {
        return;
      }
      bridge_->canceled = true;
      worker = bridge_->worker;
    }
    if (worker != nullptr) {
      auto bridge = bridge_;
      QMetaObject::invokeMethod(
          worker,
          [worker, bridge]() { worker->abortReply(bridge); },
          Qt::QueuedConnection);
    }
    finishNow({}, QStringLiteral("Canceled"));
  }

  void finishNow(const QImage& image, const QString& error) {
    if (finished_) {
      return;
    }
    finished_ = true;
    image_ = image;
    error_ = error;
    emit finished();
  }

  static void postResult(const std::shared_ptr<ResponseBridge>& bridge,
                         const QImage& image,
                         const QString& error) {
    QMutexLocker lock(&bridge->mutex);
    if (bridge->canceled || bridge->response == nullptr) {
      return;
    }
    CoverImageResponse* target = bridge->response;
    QMetaObject::invokeMethod(
        target,
        [bridge, target, image, error]() {
          {
            QMutexLocker innerLock(&bridge->mutex);
            if (bridge->canceled || bridge->response != target) {
              return;
            }
          }
          target->finishNow(image, error);
        },
        Qt::QueuedConnection);
  }

private:
  std::shared_ptr<ResponseBridge> bridge_;
  QImage image_;
  QString error_;
  bool finished_ = false;
};

} // namespace

void CoverNetworkWorker::fetch(const QString& source,
                               const QString& rawUrl,
                               const QSize& requestedSize,
                               const std::shared_ptr<ResponseBridge>& bridge,
                               const std::shared_ptr<CoverImageProvider::SharedCache>& cache) {
  {
    QMutexLocker lock(&bridge->mutex);
    if (bridge->canceled || bridge->response == nullptr) {
      return;
    }
  }

  ensureManager();
  QNetworkRequest request{QUrl(rawUrl)};
  request.setAttribute(QNetworkRequest::RedirectPolicyAttribute,
                       QNetworkRequest::NoLessSafeRedirectPolicy);
  request.setTransferTimeout(kRequestTimeoutMs);
  request.setRawHeader("User-Agent", QByteArray(kDesktopUserAgent));
  request.setRawHeader("Accept", QByteArrayLiteral("image/avif,image/webp,image/apng,image/*,*/*;q=0.8"));
  if (const QByteArray ref = refererForSource(source); !ref.isEmpty()) {
    request.setRawHeader("Referer", ref);
  }

  QNetworkReply* reply = nam_->get(request);
  activeReplies_.insert(reply);
  {
    QMutexLocker lock(&bridge->mutex);
    if (bridge->canceled) {
      lock.unlock();
      reply->abort();
    } else {
      bridge->activeReply = reply;
    }
  }

  QObject::connect(reply, &QNetworkReply::finished, this, [this, reply, rawUrl, requestedSize, bridge, cache]() {
    activeReplies_.remove(reply);
    {
      QMutexLocker lock(&bridge->mutex);
      bridge->activeReply = nullptr;
    }

    const QNetworkReply::NetworkError netErr = reply->error();
    const int httpStatus = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    const QString errMsg = reply->errorString();
    const QByteArray payload = (netErr == QNetworkReply::NoError) ? reply->readAll() : QByteArray{};
    reply->deleteLater();

    if (netErr != QNetworkReply::NoError) {
      const QString msg = httpStatus > 0
          ? QStringLiteral("Cover HTTP %1: %2").arg(httpStatus).arg(errMsg)
          : QStringLiteral("Cover network error: %1").arg(errMsg);
      CoverImageResponse::postResult(bridge, {}, msg);
      return;
    }

    QImage decoded = QImage::fromData(payload);
    if (decoded.isNull()) {
      CoverImageResponse::postResult(bridge, {}, QStringLiteral("Failed to decode cover image"));
      return;
    }

    {
      QMutexLocker cacheLock(&cache->mutex);
      const qsizetype cost = std::max<qsizetype>(1, decoded.sizeInBytes());
      cache->images.insert(rawUrl, new QImage(decoded), cost);
    }

    CoverImageResponse::postResult(bridge, scaleIfRequested(decoded, requestedSize), {});
  });
}

CoverImageProvider::CoverImageProvider()
    : cache_(std::make_shared<SharedCache>(kMaxCoverCacheBytes)),
      networkThread_(new QThread()),
      worker_(new CoverNetworkWorker()) {
  worker_->moveToThread(networkThread_);
  networkThread_->start();
}

CoverImageProvider::~CoverImageProvider() {
  if (networkThread_ != nullptr) {
    if (networkThread_->isRunning() && worker_ != nullptr) {
      QMetaObject::invokeMethod(
          worker_, [w = worker_]() { w->shutdown(); }, Qt::BlockingQueuedConnection);
    }
    networkThread_->quit();
    networkThread_->wait();
    delete worker_;
    delete networkThread_;
    worker_ = nullptr;
    networkThread_ = nullptr;
  }
}

QQuickImageResponse* CoverImageProvider::requestImageResponse(const QString& id,
                                                              const QSize& requestedSize) {
  auto bridge = std::make_shared<ResponseBridge>();
  bridge->worker = worker_;
  auto* response = new CoverImageResponse(bridge);

  QString source;
  QString rawUrl;
  if (!parseCoverId(id, source, rawUrl)) {
    CoverImageResponse::postResult(bridge, {}, QStringLiteral("Invalid cover image id"));
    return response;
  }

  {
    QMutexLocker cacheLock(&cache_->mutex);
    if (const QImage* cached = cache_->images.object(rawUrl); cached != nullptr && !cached->isNull()) {
      const QImage scaled = scaleIfRequested(*cached, requestedSize);
      cacheLock.unlock();
      CoverImageResponse::postResult(bridge, scaled, {});
      return response;
    }
  }

  auto cache = cache_;
  QMetaObject::invokeMethod(
      worker_,
      [w = worker_, source, rawUrl, requestedSize, bridge, cache]() {
        w->fetch(source, rawUrl, requestedSize, bridge, cache);
      },
      Qt::QueuedConnection);

  return response;
}

QString CoverImageProvider::makeImageUrl(const QString& source, const QString& rawUrl) {
  const QString trimmedUrl = rawUrl.trimmed();
  if (trimmedUrl.isEmpty()) {
    return {};
  }
  const QString src = source.trimmed().isEmpty()
      ? QStringLiteral("wy")
      : source.trimmed().toLower();
  const QByteArray encoded =
      trimmedUrl.toUtf8().toBase64(QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals);
  return QStringLiteral("image://cover/%1/%2").arg(src, QString::fromLatin1(encoded));
}

} // namespace irisonic
