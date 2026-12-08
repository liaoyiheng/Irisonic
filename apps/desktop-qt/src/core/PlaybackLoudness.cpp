#include "core/PlaybackLoudness.h"

#include <utility>

namespace irisonic {

PlaybackLoudness::PlaybackLoudness(std::function<void()> onMeasurementChanged) {
  m_requestTimer.setSingleShot(true);
  // Reconcile synchronous path and metadata notifications before starting analysis.
  QObject::connect(&m_requestTimer, &QTimer::timeout, &m_cache, [this] { m_cache.request(m_path); });
  QObject::connect(&m_cache, &LocalLoudnessCache::measurementReady, &m_cache,
                   [this, callback = std::move(onMeasurementChanged)](const QString& path, double lufs, double peakDbfs) {
    if (m_path.isEmpty() || path != m_path || !std::isfinite(lufs) || !std::isfinite(peakDbfs)) return;
    const double peak = std::pow(10.0, peakDbfs / 20.0);
    if (!std::isfinite(peak) || peak <= 0.0) return;
    m_selection = ReplayGainSelection{std::clamp(-18.0 - lufs, -12.0, 12.0), peak};
    callback();
  });
}

PlaybackLoudness::~PlaybackLoudness() {
  update({});
}

void PlaybackLoudness::update(const QString& eligiblePath) {
  // Keep the attempted path latched after failure; only a new eligibility interval retries.
  if (m_path == eligiblePath) return;
  m_requestTimer.stop();
  m_cache.cancel();
  m_path = eligiblePath;
  m_selection.reset();
  if (!m_path.isEmpty()) m_requestTimer.start(0);
}

} // namespace irisonic
