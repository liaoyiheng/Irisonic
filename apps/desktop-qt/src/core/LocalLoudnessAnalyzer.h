#pragma once

#include <QString>

#include <chrono>
#include <functional>
#include <optional>

namespace irisonic {

struct LocalLoudnessMeasurement {
  // Empty when no usable gated loudness was measured (e.g. silence).
  std::optional<double> integratedLufs;
  double samplePeakDbfs; // Not a true peak. Negative infinity for digital silence.
};

class LocalLoudnessAnalyzer {
public:
  // Windows, synchronous: call on a worker. Accepts absolute paths to regular files
  // on local drives (no reparse points). The cancellation predicate must be cheap.
  // Returns no measurement on failure, cancellation, or deadline expiry. The deadline
  // bounds event waiting; synchronous filesystem and libmpv cleanup may overrun it.
  // Clean decoder EOF is necessary, but does not prove container integrity: some
  // formats can report clean EOF for truncated files without warning.
  static std::optional<LocalLoudnessMeasurement> analyze(
      const QString& localPath, const std::function<bool()>& isCancelled = {},
      std::chrono::milliseconds timeout = std::chrono::seconds(30));
};

} // namespace irisonic
