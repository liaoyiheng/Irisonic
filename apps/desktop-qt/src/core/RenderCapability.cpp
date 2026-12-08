#include "core/RenderCapability.h"

#include <QStringList>

#ifdef _WIN32
#include <windows.h>
#include <dxgi.h>
#endif

namespace irisonic {

namespace {

bool isSoftwareAdapterName(const QString& name) {
  if (name.trimmed().isEmpty()) {
    return true;
  }
  static const QStringList kSoftwareTokens = {
      QStringLiteral("microsoft basic render"),
      QStringLiteral("microsoft basic display"),
      QStringLiteral("hyper-v"),
      QStringLiteral("remote display"),
      QStringLiteral("warp"),
      QStringLiteral("llvmpipe"),
      QStringLiteral("virtualbox"),
      QStringLiteral("vmware"),
  };
  const QString lower = name.toLower();
  for (const QString& token : kSoftwareTokens) {
    if (lower.contains(token)) {
      return true;
    }
  }
  return false;
}

#ifdef _WIN32
struct DxgiProbeResult {
  QString adapterName;
  bool isSoftware = false;
  bool found = false;
};

DxgiProbeResult probeDxgiPrimaryAdapter() {
  DxgiProbeResult result;
  IDXGIFactory1* factory = nullptr;
  if (FAILED(CreateDXGIFactory1(__uuidof(IDXGIFactory1), reinterpret_cast<void**>(&factory))) ||
      factory == nullptr) {
    return result;
  }

  IDXGIAdapter1* adapter = nullptr;
  if (SUCCEEDED(factory->EnumAdapters1(0, &adapter)) && adapter != nullptr) {
    DXGI_ADAPTER_DESC1 desc{};
    if (SUCCEEDED(adapter->GetDesc1(&desc))) {
      result.found = true;
      result.adapterName = QString::fromWCharArray(desc.Description).trimmed();
      const bool hasSoftwareFlag = (desc.Flags & DXGI_ADAPTER_FLAG_SOFTWARE) != 0;
      result.isSoftware = hasSoftwareFlag || isSoftwareAdapterName(result.adapterName);
    }
    adapter->Release();
  }

  factory->Release();
  return result;
}

struct DisplayDeviceProbeResult {
  QString adapterName;
  bool isSoftware = false;
  bool found = false;
};

DisplayDeviceProbeResult probePrimaryDisplayDevice() {
  DisplayDeviceProbeResult result;
  DISPLAY_DEVICEW dd{};
  dd.cb = sizeof(dd);
  QString fallbackName;

  for (DWORD idx = 0; EnumDisplayDevicesW(nullptr, idx, &dd, 0); ++idx) {
    const bool isMirroring = (dd.StateFlags & DISPLAY_DEVICE_MIRRORING_DRIVER) != 0;
    const QString name = QString::fromWCharArray(dd.DeviceString).trimmed();
    if (isMirroring || name.isEmpty()) {
      dd = {};
      dd.cb = sizeof(dd);
      continue;
    }

    if (fallbackName.isEmpty()) {
      fallbackName = name;
    }

    const bool isPrimary = (dd.StateFlags & DISPLAY_DEVICE_PRIMARY_DEVICE) != 0;
    const bool isActive = (dd.StateFlags & DISPLAY_DEVICE_ACTIVE) != 0;
    if (isPrimary || isActive) {
      result.found = true;
      result.adapterName = name;
      result.isSoftware = isSoftwareAdapterName(name);
      if (isPrimary) {
        return result;
      }
    }

    dd = {};
    dd.cb = sizeof(dd);
  }

  if (!result.found && !fallbackName.isEmpty()) {
    result.found = true;
    result.adapterName = fallbackName;
    result.isSoftware = isSoftwareAdapterName(fallbackName);
  }
  return result;
}
#endif

} // namespace

RenderCapability::RenderCapability(QObject* parent) : QObject(parent) {
  detectGraphicsAdapter();
  fpsTimer_.start();
}

void RenderCapability::detectGraphicsAdapter() {
#ifdef _WIN32
  const DxgiProbeResult dxgi = probeDxgiPrimaryAdapter();
  const DisplayDeviceProbeResult display = probePrimaryDisplayDevice();

  if (dxgi.found && dxgi.isSoftware) {
    detectedAdapter_ = dxgi.adapterName;
    hardwareGpuAvailable_ = false;
    return;
  }

  if (display.found && display.isSoftware) {
    detectedAdapter_ = display.adapterName;
    hardwareGpuAvailable_ = false;
    return;
  }

  if (dxgi.found && !dxgi.adapterName.isEmpty()) {
    detectedAdapter_ = dxgi.adapterName;
    hardwareGpuAvailable_ = true;
    return;
  }

  if (display.found && !display.adapterName.isEmpty()) {
    detectedAdapter_ = display.adapterName;
    hardwareGpuAvailable_ = true;
    return;
  }

  detectedAdapter_ = QStringLiteral("Unknown Display Adapter");
  hardwareGpuAvailable_ = false;
#else
  detectedAdapter_ = QStringLiteral("Default GPU");
  hardwareGpuAvailable_ = true;
#endif
}

QString RenderCapability::detectedAdapter() const {
  return detectedAdapter_;
}

bool RenderCapability::hardwareGpuAvailable() const {
  return hardwareGpuAvailable_;
}

QString RenderCapability::renderMode() const {
  return renderMode_;
}

void RenderCapability::setRenderMode(const QString& mode) {
  const QString normalized = mode.trimmed().toLower();
  if (normalized != QLatin1String("auto") &&
      normalized != QLatin1String("glass") &&
      normalized != QLatin1String("smooth")) {
    return;
  }
  if (renderMode_ == normalized) {
    return;
  }
  renderMode_ = normalized;
  emit renderModeChanged();
}

bool RenderCapability::glassEffectsEnabled() const {
  if (renderMode_ == QLatin1String("glass")) {
    return true;
  }
  if (renderMode_ == QLatin1String("smooth")) {
    return false;
  }
  return hardwareGpuAvailable_;
}

QString RenderCapability::activeTierLabel() const {
  return glassEffectsEnabled() ? QStringLiteral("GPU 液态玻璃") : QStringLiteral("流畅降级");
}

int RenderCapability::currentFps() const {
  return currentFps_;
}

void RenderCapability::recordFrameTick() {
  if (!fpsTimer_.isValid()) {
    fpsTimer_.start();
  }
  const qint64 nowMs = fpsTimer_.elapsed();
  frameTimestampsMs_.push_back(nowMs);

  const qint64 windowStart = nowMs - 1000;
  while (!frameTimestampsMs_.empty() && frameTimestampsMs_.front() < windowStart) {
    frameTimestampsMs_.pop_front();
  }

  if (nowMs - lastFpsUpdateMs_ < 1000) {
    return;
  }

  lastFpsUpdateMs_ = nowMs;
  const int measuredFps = static_cast<int>(frameTimestampsMs_.size());
  if (measuredFps != currentFps_) {
    currentFps_ = measuredFps;
    emit currentFpsChanged();
  }
}

void RenderCapability::cycleRenderMode() {
  if (renderMode_ == QLatin1String("auto")) {
    setRenderMode(QStringLiteral("glass"));
  } else if (renderMode_ == QLatin1String("glass")) {
    setRenderMode(QStringLiteral("smooth"));
  } else {
    setRenderMode(QStringLiteral("auto"));
  }
}

} // namespace irisonic
