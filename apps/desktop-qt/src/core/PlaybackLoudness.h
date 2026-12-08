#pragma once

#include "core/LocalLoudnessCache.h"
#include "core/ReplayGainPlan.h"

#include <QTimer>

#include <functional>

namespace irisonic {

class PlaybackLoudness final {
public:
  explicit PlaybackLoudness(std::function<void()> onMeasurementChanged);
  ~PlaybackLoudness();

  // An empty path cancels consumption and clears the current playback's measurement.
  void update(const QString& eligiblePath);
  const std::optional<ReplayGainSelection>& selection() const { return m_selection; }

private:
  LocalLoudnessCache m_cache;
  QTimer m_requestTimer;
  QString m_path;
  std::optional<ReplayGainSelection> m_selection;
};

} // namespace irisonic
