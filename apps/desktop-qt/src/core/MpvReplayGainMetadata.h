#pragma once

#include <QLatin1StringView>
#include <QString>

#include <cmath>
#include <optional>

namespace irisonic::detail {

struct MpvReplayGainMetadata {
  std::optional<double> trackDb;
  std::optional<double> albumDb;
  std::optional<double> trackPeak;
  std::optional<double> albumPeak;

  bool operator==(const MpvReplayGainMetadata&) const = default;

  void readTag(QLatin1StringView key, const char* value) {
    if (key.compare(QLatin1StringView("REPLAYGAIN_TRACK_GAIN"), Qt::CaseInsensitive) == 0) {
      trackDb = parse(value, true);
    } else if (key.compare(QLatin1StringView("REPLAYGAIN_ALBUM_GAIN"), Qt::CaseInsensitive) == 0) {
      albumDb = parse(value, true);
    } else if (key.compare(QLatin1StringView("REPLAYGAIN_TRACK_PEAK"), Qt::CaseInsensitive) == 0) {
      trackPeak = parse(value, false);
    } else if (key.compare(QLatin1StringView("REPLAYGAIN_ALBUM_PEAK"), Qt::CaseInsensitive) == 0) {
      albumPeak = parse(value, false);
    }
  }

private:
  static std::optional<double> parse(const char* tag, bool gain) {
    QString value = QString::fromUtf8(tag).trimmed();
    if (gain) {
      // ReplayGain gain tags are expressed in dB; peak tags are unitless.
      if (!value.endsWith(QLatin1StringView(" dB"), Qt::CaseInsensitive)) return {};
      value.chop(3);
    }
    bool ok = false;
    const double number = value.toDouble(&ok);
    if (!ok || !std::isfinite(number) || (!gain && number < 0.0)) return {};
    return number;
  }
};

} // namespace irisonic::detail
