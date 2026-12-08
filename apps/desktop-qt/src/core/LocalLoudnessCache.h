#pragma once

#include <QObject>
#include <QString>

#include <memory>

namespace irisonic {

class LocalLoudnessCache final : public QObject {
  Q_OBJECT

public:
  explicit LocalLoudnessCache(QObject* parent = nullptr);
  ~LocalLoudnessCache() override;

  // Call on the object's thread. Each request supersedes the previous one.
  // Results are asynchronous and carry the original request path, not the cache key.
  void request(const QString& absoluteLocalPath);
  void cancel();

signals:
  void measurementReady(QString absoluteLocalPath, double integratedLufs, double samplePeakDbfs);
  // Unusable input or measurement, or a source identity change. Cancellation is silent.
  void measurementFailed(QString absoluteLocalPath);

private:
  struct State;
  std::shared_ptr<State> state_;
};

} // namespace irisonic
