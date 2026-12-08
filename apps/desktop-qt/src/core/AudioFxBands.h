#pragma once

#include "core/AutoEqProfile.h"

#include <QStringList>
#include <QVariantMap>

#include <algorithm>
#include <cmath>

namespace irisonic::audioFxDetail {

inline constexpr qsizetype kMaxBands = 20;
inline constexpr qint64 kMaxProfileBytes = 64 * 1024;

inline QVariantList toBands(const AutoEqProfile& profile) {
  QVariantList bands;
  bands.reserve(profile.filters.size());
  for (const auto& filter : profile.filters) {
    using Type = AutoEqFilter::Type;
    const auto type = filter.type == Type::LowShelf ? QStringLiteral("low_shelf")
        : filter.type == Type::HighShelf ? QStringLiteral("high_shelf") : QStringLiteral("peak");
    bands.append(QVariantMap{{QStringLiteral("type"), type},
                             {QStringLiteral("enabled"), filter.enabled},
                             {QStringLiteral("frequency_hz"), filter.frequencyHz},
                             {QStringLiteral("gain_db"), filter.gainDb},
                             {QStringLiteral("q"), filter.q}});
  }
  return bands;
}

inline bool inRange(const QVariant& value, double min, double max) {
  switch (value.typeId()) {
    case QMetaType::Double:
    case QMetaType::Float:
    case QMetaType::Int:
    case QMetaType::UInt:
    case QMetaType::LongLong:
    case QMetaType::ULongLong:
      break;
    default:
      return false;
  }
  const double number = value.toDouble();
  return number >= min && number <= max;
}

inline bool validBands(const QVariantList& bands) {
  if (bands.size() > kMaxBands) return false;
  for (const auto& item : bands) {
    const auto band = item.toMap();
    const auto type = band.value(QStringLiteral("type")).toString();
    if (band.size() != 5
        || (type != QLatin1String("peak") && type != QLatin1String("low_shelf") && type != QLatin1String("high_shelf"))
        || band.value(QStringLiteral("enabled")).typeId() != QMetaType::Bool
        || !inRange(band.value(QStringLiteral("frequency_hz")), 10, 24000)
        || !inRange(band.value(QStringLiteral("gain_db")), -12, 12)
        || !inRange(band.value(QStringLiteral("q")), 0.1, 20)) {
      return false;
    }
  }
  return true;
}

inline double shelfBoostDb(double gainDb, double q) {
  if (q <= std::sqrt(0.5)) return std::max(0.0, gainDb);
  const double a = std::pow(10.0, gainDb / 40.0);
  // With u normalized to the denominator's cutoff, H = 1 +
  // ((a² - 1) + j*(a - 1)*u/Q) / (1 - u² + j*u/Q), or its
  // frequency-reversed equivalent for high shelves. The inverse denominator
  // is bounded by 2 for u² <= 1/2, and by sqrt(2)*Q otherwise.
  return 20.0 * std::log10(1.0 + std::abs(a * a - 1.0) * std::max(2.0, std::sqrt(2.0) * q)
                           + std::abs(a - 1.0));
}

inline bool canApplyFrequency(double frequencyHz, int sampleRate, int& skippedBands) {
  if (sampleRate <= 0) return false;
  if (frequencyHz < sampleRate * 0.5) return true;
  ++skippedBands;
  return false;
}

inline double appendBandStages(QStringList& stages, const QVariantList& bands, int sampleRate, int& skippedBands) {
  double boostDb = 0.0;
  for (const auto& item : bands) {
    const auto band = item.toMap();
    const double gain = band.value(QStringLiteral("gain_db")).toDouble();
    if (!band.value(QStringLiteral("enabled")).toBool() || gain == 0.0) continue;
    const double frequency = band.value(QStringLiteral("frequency_hz")).toDouble();
    if (!canApplyFrequency(frequency, sampleRate, skippedBands)) continue;
    const auto type = band.value(QStringLiteral("type")).toString();
    const bool peak = type == QLatin1String("peak");
    const auto filter = peak ? QStringLiteral("equalizer") : type == QLatin1String("low_shelf")
        ? QStringLiteral("lowshelf") : QStringLiteral("highshelf");
    const double q = band.value(QStringLiteral("q")).toDouble();
    boostDb += peak ? std::max(0.0, gain) : shelfBoostDb(gain, q);
    stages.append(QStringLiteral("%1=f=%2:t=q:w=%3:g=%4").arg(
        filter, QString::number(frequency, 'g', 15), QString::number(q, 'g', 15), QString::number(gain, 'g', 15)));
  }
  return boostDb;
}

} // namespace irisonic::audioFxDetail
