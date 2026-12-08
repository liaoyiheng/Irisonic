#include "ReplayGainPlan.h"

#include <cstdio>
#include <cstdlib>
#include <limits>

using irisonic::ReplayGainMode;
using irisonic::replayGainInputGainDb;
using irisonic::selectReplayGain;
using std::nullopt;

namespace {

void check(bool condition, const char* name) {
  if (condition) return;
  std::fprintf(stderr, "FAIL: %s\n", name);
  std::exit(1);
}

void near(double actual, double expected, const char* name) {
  check(std::abs(actual - expected) < 1e-9, name);
}

void testSelection() {
  const double nan = std::numeric_limits<double>::quiet_NaN();
  const double inf = std::numeric_limits<double>::infinity();
  check(!selectReplayGain(ReplayGainMode::Album, nullopt, 0.25, nullopt, 0.5), "peaks alone do not select gain");
  check(!selectReplayGain(ReplayGainMode::Track, nullopt, nullopt, -3.0, 0.25), "track never falls back to album");
  check(!selectReplayGain(ReplayGainMode::Track, nan, 0.25, nullopt, nullopt), "nonfinite track gain rejected");

  const auto fallback = selectReplayGain(ReplayGainMode::Album, -20.0, 0.25, inf, 0.5);
  check(fallback && fallback->gainDb == -12.0 && fallback->peak == 0.25, "invalid album gain falls back to track");
  const auto album = selectReplayGain(ReplayGainMode::Album, 2.0, 0.25, 20.0, nullopt);
  check(album && album->gainDb == 12.0 && !album->peak, "album gain clamps and does not borrow track peak");
  const auto track = selectReplayGain(ReplayGainMode::Album, -3.0, nullopt, nullopt, 0.5);
  check(track && track->gainDb == -3.0 && !track->peak, "track fallback does not borrow album peak");
  for (const double badPeak : {0.0, -0.5, inf, nan}) {
    const auto zero = selectReplayGain(ReplayGainMode::Album, 4.0, 0.25, 0.0, badPeak);
    check(zero && zero->gainDb == 0.0 && !zero->peak, "zero album gain valid; invalid album peak ignored");
  }
}

void testHeadroom() {
  const auto off = selectReplayGain(ReplayGainMode::Off, -6.0, 0.25, 6.0, 0.5);
  check(!off, "Off ignores both scopes");
  near(replayGainInputGainDb(3.0, 4.0, off), -5.0, "Off preserves existing EQ headroom");
  near(replayGainInputGainDb(-7.0, 4.0, off), -7.0, "Off preserves additional preamp cut");

  const auto cut = selectReplayGain(ReplayGainMode::Track, -6.0, 1.2, nullopt, nullopt);
  near(replayGainInputGainDb(-2.0, 4.0, cut), -8.0, "peak never alters a sufficient cut");
  near(replayGainInputGainDb(0.0, 6.0, cut), -7.0 - 20.0 * std::log10(1.2), "hot peak limits insufficient cut");

  const auto unknown = selectReplayGain(ReplayGainMode::Track, 6.0, nullopt, nullopt, nullopt);
  near(replayGainInputGainDb(0.0, 4.0, unknown), -5.0, "unknown peak keeps full-scale EQ ceiling");
  const auto quiet = selectReplayGain(ReplayGainMode::Track, 6.0, 0.25, nullopt, nullopt);
  near(replayGainInputGainDb(0.0, 0.0, quiet), 5.0, "trusted quiet peak permits positive input gain");
  near(replayGainInputGainDb(-2.0, 4.0, quiet), 1.0, "quiet peak credits only ReplayGain, not the EQ");
  const auto limited = selectReplayGain(ReplayGainMode::Track, 12.0, 0.5, nullopt, nullopt);
  near(replayGainInputGainDb(2.0, 3.0, limited) + 3.0 + 20.0 * std::log10(0.5), -2.0,
       "peak caps positive ReplayGain without spending the existing EQ reserve");
}

} // namespace

int main() {
  testSelection();
  testHeadroom();
  std::puts("ReplayGainPlan tests passed");
}
