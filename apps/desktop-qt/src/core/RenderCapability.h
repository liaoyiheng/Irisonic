#pragma once

#include <QElapsedTimer>
#include <QObject>
#include <QString>

#include <deque>

namespace irisonic {

class RenderCapability : public QObject {
  Q_OBJECT
  Q_PROPERTY(QString detectedAdapter READ detectedAdapter CONSTANT)
  Q_PROPERTY(bool hardwareGpuAvailable READ hardwareGpuAvailable CONSTANT)
  Q_PROPERTY(QString renderMode READ renderMode WRITE setRenderMode NOTIFY renderModeChanged)
  Q_PROPERTY(bool glassEffectsEnabled READ glassEffectsEnabled NOTIFY renderModeChanged)
  Q_PROPERTY(QString activeTierLabel READ activeTierLabel NOTIFY renderModeChanged)
  Q_PROPERTY(int currentFps READ currentFps NOTIFY currentFpsChanged)

public:
  explicit RenderCapability(QObject* parent = nullptr);

  QString detectedAdapter() const;
  bool hardwareGpuAvailable() const;
  QString renderMode() const;
  void setRenderMode(const QString& mode);
  bool glassEffectsEnabled() const;
  QString activeTierLabel() const;
  int currentFps() const;

  Q_INVOKABLE void recordFrameTick();
  Q_INVOKABLE void cycleRenderMode();

signals:
  void renderModeChanged();
  void currentFpsChanged();

private:
  void detectGraphicsAdapter();

  QString detectedAdapter_;
  bool hardwareGpuAvailable_ = false;
  QString renderMode_ = QStringLiteral("auto");
  int currentFps_ = 0;

  QElapsedTimer fpsTimer_;
  qint64 lastFpsUpdateMs_ = 0;
  std::deque<qint64> frameTimestampsMs_;
};

} // namespace irisonic
