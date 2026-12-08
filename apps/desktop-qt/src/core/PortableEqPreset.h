#pragma once

#include <QByteArray>
#include <QByteArrayView>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QString>
#include <QVector>

#include <array>
#include <cmath>
#include <iterator>
#include <limits>
#include <optional>
#include <utility>

namespace irisonic {

struct PortableEqBand {
  enum class Type { Peaking, LowShelf, HighShelf };

  Type type = Type::Peaking;
  bool enabled = true;
  double frequencyHz = 1000.0;
  double gainDb = 0.0;
  double q = 1.0;

  bool operator==(const PortableEqBand&) const = default;
};

struct PortableEqPreset {
  QString name;
  double preampDb = 0.0;
  std::array<double, 10> graphicGainsDb{};
  QVector<PortableEqBand> parametricBands;

  bool operator==(const PortableEqPreset&) const = default;
};

struct PortableEqDecodeResult {
  std::optional<PortableEqPreset> preset;
  QString errorMessage;
};

namespace portableEqDetail {

inline constexpr int kSchemaVersion = 1;
inline constexpr qsizetype kMaxBytes = 64 * 1024;
inline constexpr qsizetype kMaxBands = 20;

inline bool inRange(double value, double min, double max) {
  return std::isfinite(value) && value >= min && value <= max;
}

inline double number(const QJsonValue& value) {
  return value.toDouble(std::numeric_limits<double>::quiet_NaN()); // Missing and nonnumeric values fail range validation.
}

inline QString typeName(PortableEqBand::Type type) {
  switch (type) {
    case PortableEqBand::Type::Peaking: return QStringLiteral("peak");
    case PortableEqBand::Type::LowShelf: return QStringLiteral("low_shelf");
    case PortableEqBand::Type::HighShelf: return QStringLiteral("high_shelf");
  }
  return {};
}

inline bool validBand(const PortableEqBand& band) {
  return inRange(band.frequencyHz, 10, 24000) && inRange(band.gainDb, -12, 12)
      && inRange(band.q, 0.1, 20);
}

inline std::optional<PortableEqBand> decodeBand(const QJsonObject& object) {
  PortableEqBand band;
  const auto type = object.value(QStringLiteral("type")).toString();
  if (type == QLatin1String("peak")) band.type = PortableEqBand::Type::Peaking;
  else if (type == QLatin1String("low_shelf")) band.type = PortableEqBand::Type::LowShelf;
  else if (type == QLatin1String("high_shelf")) band.type = PortableEqBand::Type::HighShelf;
  else return std::nullopt;

  const auto enabled = object.value(QStringLiteral("enabled"));
  if (!enabled.isBool()) return std::nullopt;
  band.enabled = enabled.toBool();
  band.frequencyHz = number(object.value(QStringLiteral("frequency_hz")));
  band.gainDb = number(object.value(QStringLiteral("gain_db")));
  band.q = number(object.value(QStringLiteral("q")));
  if (!validBand(band)) return std::nullopt;
  return band;
}

} // namespace portableEqDetail

// Unknown members in a v1 document are ignored. No partial preset is exposed.
inline PortableEqDecodeResult decodePortableEqPreset(QByteArrayView bytes) {
  using namespace portableEqDetail;
  const auto fail = [](QString message) -> PortableEqDecodeResult {
    return {std::nullopt, std::move(message)};
  };
  if (bytes.size() > kMaxBytes) return fail(QStringLiteral("Preset exceeds 64 KiB"));
  if (!bytes.isValidUtf8() || bytes.contains('\0')) {
    return fail(QStringLiteral("Preset must be UTF-8 JSON without raw NUL bytes"));
  }

  QJsonParseError parseError;
  const auto document = QJsonDocument::fromJson(bytes.toByteArray(), &parseError);
  if (parseError.error != QJsonParseError::NoError) return fail(parseError.errorString());
  if (!document.isObject()) return fail(QStringLiteral("Preset must be a JSON object"));
  const auto object = document.object();
  if (number(object.value(QStringLiteral("schema_version"))) != kSchemaVersion) {
    return fail(QStringLiteral("Expected schema_version 1"));
  }
  PortableEqPreset preset;
  const auto name = object.value(QStringLiteral("name"));
  if (!name.isString() || !name.toString().isValidUtf16()) {
    return fail(QStringLiteral("name must be a valid Unicode string"));
  }
  preset.name = name.toString();
  preset.preampDb = number(object.value(QStringLiteral("preamp_db")));
  if (!inRange(preset.preampDb, -12, 12)) return fail(QStringLiteral("Invalid preamp_db"));

  const auto graphic = object.value(QStringLiteral("graphic_gains_db")).toArray();
  if (graphic.size() != std::ssize(preset.graphicGainsDb)) {
    return fail(QStringLiteral("Expected 10 graphic_gains_db values"));
  }
  for (qsizetype i = 0; i < graphic.size(); ++i) {
    const double gain = number(graphic.at(i));
    if (!inRange(gain, -12, 12)) return fail(QStringLiteral("Invalid graphic gain at index %1").arg(i));
    preset.graphicGainsDb[i] = gain;
  }

  const auto bands = object.value(QStringLiteral("parametric_bands"));
  if (!bands.isArray()) return fail(QStringLiteral("parametric_bands must be an array"));
  const auto array = bands.toArray();
  if (array.size() > kMaxBands) return fail(QStringLiteral("Preset exceeds 20 parametric bands"));
  for (const auto& value : array) {
    const auto band = decodeBand(value.toObject());
    if (!band) return fail(QStringLiteral("Invalid parametric band at index %1").arg(preset.parametricBands.size()));
    preset.parametricBands.append(*band);
  }
  return {std::move(preset), {}};
}

// Returns no bytes when the model cannot be emitted as a valid bounded v1 document.
inline std::optional<QByteArray> encodePortableEqPreset(const PortableEqPreset& preset) {
  using namespace portableEqDetail;
  if (preset.name.size() > kMaxBytes || !preset.name.isValidUtf16()
      || !inRange(preset.preampDb, -12, 12) || preset.parametricBands.size() > kMaxBands) {
    return std::nullopt;
  }

  QJsonArray graphic;
  for (const auto gain : preset.graphicGainsDb) {
    if (!inRange(gain, -12, 12)) return std::nullopt;
    graphic.append(gain);
  }
  QJsonArray bands;
  for (const auto& band : preset.parametricBands) {
    const auto type = typeName(band.type);
    if (type.isEmpty() || !validBand(band)) return std::nullopt;
    bands.append(QJsonObject{{QStringLiteral("type"), type},
                             {QStringLiteral("enabled"), band.enabled},
                             {QStringLiteral("frequency_hz"), band.frequencyHz},
                             {QStringLiteral("gain_db"), band.gainDb},
                             {QStringLiteral("q"), band.q}});
  }
  auto bytes = QJsonDocument(QJsonObject{{QStringLiteral("schema_version"), kSchemaVersion},
                                        {QStringLiteral("name"), preset.name},
                                        {QStringLiteral("preamp_db"), preset.preampDb},
                                        {QStringLiteral("graphic_gains_db"), graphic},
                                        {QStringLiteral("parametric_bands"), bands}})
                   .toJson(QJsonDocument::Compact);
  if (bytes.size() > kMaxBytes) return std::nullopt;
  return bytes;
}

} // namespace irisonic
