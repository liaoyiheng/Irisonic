#pragma once

#include <algorithm>
#include <cmath>
#include <optional>

namespace irisonic {

enum class ReplayGainMode { Off, Track, Album };

struct ReplayGainSelection {
  double gainDb;
  std::optional<double> peak; // Linear amplitude ratio from the selected scope.
};

inline std::optional<ReplayGainSelection> selectReplayGain(
    ReplayGainMode mode, std::optional<double> trackGainDb, std::optional<double> trackPeak,
    std::optional<double> albumGainDb, std::optional<double> albumPeak) {
  if (mode == ReplayGainMode::Off) return {};

  const bool useAlbum = mode == ReplayGainMode::Album && albumGainDb && std::isfinite(*albumGainDb);
  const auto gainDb = useAlbum ? albumGainDb : trackGainDb;
  if (!gainDb || !std::isfinite(*gainDb)) return {};

  auto peak = useAlbum ? albumPeak : trackPeak;
  if (peak && (!std::isfinite(*peak) || *peak <= 0.0)) peak.reset();
  return ReplayGainSelection{std::clamp(*gainDb, -12.0, 12.0), peak};
}

// Pass the combined user/headphone preamp, the existing conservative EQ/width boost,
// and the validated result of selectReplayGain.
inline double replayGainInputGainDb(double preampDb, double boostDb,
                                    const std::optional<ReplayGainSelection>& selection) {
  constexpr double ceilingDb = -1.0;
  const double eqLimitDb = ceilingDb - boostDb;
  if (!selection) return std::min(preampDb, eqLimitDb);

  const double gainDb = selection->gainDb;
  if (!selection->peak) return std::min(preampDb + gainDb, eqLimitDb);

  const double peakDb = 20.0 * std::log10(*selection->peak);
  // A quiet peak can credit ReplayGain boost, not relax the existing EQ/preamp limit.
  const double peakCreditDb = std::min(std::max(0.0, gainDb), std::max(0.0, ceilingDb - peakDb));
  const double protectedGainDb = gainDb > 0.0 ? peakCreditDb : gainDb;
  const double inputDb = std::min(preampDb + protectedGainDb, eqLimitDb + peakCreditDb);
  return std::min(inputDb, eqLimitDb - peakDb);
}

} // namespace irisonic
