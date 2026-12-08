#pragma once

#include <QCache>
#include <QImage>
#include <QMutex>
#include <QQuickAsyncImageProvider>
#include <QSize>
#include <QString>
#include <QThread>

#include <memory>

namespace irisonic {

class CoverNetworkWorker;

class CoverImageProvider : public QQuickAsyncImageProvider {
public:
  explicit CoverImageProvider();
  ~CoverImageProvider() override;

  QQuickImageResponse* requestImageResponse(const QString& id,
                                            const QSize& requestedSize) override;

  static QString makeImageUrl(const QString& source, const QString& rawUrl);

private:
  friend class CoverNetworkWorker;

  struct SharedCache {
    QMutex mutex;
    QCache<QString, QImage> images;
    explicit SharedCache(qsizetype maxCostBytes) : images(maxCostBytes) {}
  };

  std::shared_ptr<SharedCache> cache_;
  QThread* networkThread_ = nullptr;
  CoverNetworkWorker* worker_ = nullptr;
};

} // namespace irisonic
