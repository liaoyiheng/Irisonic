#include "PortableEqPreset.h"

#include <cstdio>
#include <cstdlib>
#include <limits>

using irisonic::decodePortableEqPreset;
using irisonic::encodePortableEqPreset;
using irisonic::PortableEqBand;
using irisonic::PortableEqPreset;

namespace {

constexpr auto kPresetJson = R"({
  "schema_version": 1, "name": "\u5747\u8861\u5668 \ud83c\udfb5", "preamp_db": -12,
  "graphic_gains_db": [-12, -1.25, 0, 1.75, 0, 0, 0, 0, 0, 12],
  "parametric_bands": [
    {"type":"peak", "enabled":true, "frequency_hz":1000, "gain_db":2, "q":0.7},
    {"type":"low_shelf", "enabled":false, "frequency_hz":10, "gain_db":-12, "q":0.1},
    {"type":"high_shelf", "enabled":true, "frequency_hz":24000, "gain_db":12, "q":20}
  ]
})";

void check(bool condition, const char* name) {
  if (condition) return;
  std::fprintf(stderr, "FAIL: %s\n", name);
  std::exit(1);
}

void rejects(QByteArrayView bytes, const char* name) {
  const auto result = decodePortableEqPreset(bytes);
  check(!result.preset && !result.errorMessage.isEmpty(), name);
}

void rejectsChange(const char* original, const char* replacement) {
  QByteArray bytes(kPresetJson);
  check(bytes.contains(original), original);
  rejects(bytes.replace(original, replacement), replacement);
}

void testDecode() {
  rejects("[]", "non-object root");
  rejects("{", "malformed JSON");
  rejectsChange("\"schema_version\": 1,", "");
  rejectsChange("\"schema_version\": 1", "\"schema_version\": 2");
  rejectsChange("\"schema_version\": 1", "\"schema_version\": 1.5");
  rejectsChange("\"schema_version\": 1", "\"schema_version\": \"1\"");
  rejectsChange("\"name\": \"\\u5747\\u8861\\u5668 \\ud83c\\udfb5\",", "");
  rejectsChange("\\u5747", "\xC0\xAF");
  rejectsChange("\\udfb5", "");
  rejectsChange("\"preamp_db\": -12,", "");
  rejectsChange("\"preamp_db\": -12", "\"preamp_db\": 12.01");
  rejectsChange("\"preamp_db\": -12", "\"preamp_db\": true");
  rejectsChange("\"preamp_db\": -12", "\"preamp_db\": 1e999");
  rejectsChange("0, 12]", "0]");
  rejectsChange("0, 12]", "0, 12, 0]");
  rejectsChange("0, 12]", "0, -12.01]");
  rejectsChange("0, 12]", "0, \"12\"]");
  rejectsChange("\"parametric_bands\"", "\"other\"");
  rejectsChange("\"type\":\"high_shelf\",", "");
  rejectsChange("high_shelf", "notch");
  rejectsChange("\"enabled\":false,", "");
  rejectsChange("\"enabled\":false", "\"enabled\":0");
  rejectsChange("\"frequency_hz\":10,", "");
  rejectsChange("\"frequency_hz\":10,", "\"frequency_hz\":9.99,");
  rejectsChange("\"frequency_hz\":24000,", "\"frequency_hz\":24001,");
  rejectsChange("\"gain_db\":-12,", "");
  rejectsChange("\"gain_db\":-12,", "\"gain_db\":12.01,");
  rejectsChange(", \"q\":0.1", "");
  rejectsChange("\"q\":0.1", "\"q\":0.09");
  rejectsChange("\"q\":20", "\"q\":20.01");

  QByteArray big(kPresetJson);
  big.resize(64 * 1024, ' ');
  check(decodePortableEqPreset(big).preset.has_value(), "64 KiB accepted");
  big += ' ';
  rejects(big, "64 KiB + 1 rejected");
}

void testEncode() {
  PortableEqPreset preset;
  check(encodePortableEqPreset(preset).has_value(), "empty band list allowed");
  preset.preampDb = std::numeric_limits<double>::quiet_NaN();
  check(!encodePortableEqPreset(preset), "NaN preamp rejected");
  preset.preampDb = 12;
  preset.graphicGainsDb[5] = 12.01;
  check(!encodePortableEqPreset(preset), "invalid graphic gain rejected");
  preset.graphicGainsDb[5] = -12;
  preset.parametricBands.fill(PortableEqBand{}, 20);
  const auto bytes = encodePortableEqPreset(preset);
  check(bytes && decodePortableEqPreset(*bytes).preset == preset, "20 bands round-trip");
  QJsonObject object = QJsonDocument::fromJson(*bytes).object();
  auto bands = object.value(QStringLiteral("parametric_bands")).toArray();
  bands.append(bands.at(0));
  object.insert(QStringLiteral("parametric_bands"), bands);
  rejects(QJsonDocument(object).toJson(QJsonDocument::Compact), "21 bands rejected on decode");
  preset.parametricBands.append(PortableEqBand{});
  check(!encodePortableEqPreset(preset), "21 bands rejected on encode");
  preset.parametricBands.removeLast();
  preset.parametricBands.last().q = std::numeric_limits<double>::infinity();
  check(!encodePortableEqPreset(preset), "non-finite band rejected on encode");
  preset.parametricBands.last().q = 1;
  preset.name = QString(24000, QChar(0x5747));
  check(!encodePortableEqPreset(preset), "UTF-8 encoded size limit");
}

} // namespace

int main() {
  const PortableEqPreset expected{
      QString::fromUtf8("\xE5\x9D\x87\xE8\xA1\xA1\xE5\x99\xA8 \xF0\x9F\x8E\xB5"),
      -12,
      {-12, -1.25, 0, 1.75, 0, 0, 0, 0, 0, 12},
      {{PortableEqBand::Type::Peaking, true, 1000, 2, 0.7},
       {PortableEqBand::Type::LowShelf, false, 10, -12, 0.1},
       {PortableEqBand::Type::HighShelf, true, 24000, 12, 20}}};
  const auto decoded = decodePortableEqPreset(kPresetJson);
  check(decoded.preset == expected && decoded.errorMessage.isEmpty(), "decode v1 file");
  const auto bytes = encodePortableEqPreset(expected);
  check(bytes && decodePortableEqPreset(*bytes).preset == expected, "v1 round-trip");
  testDecode();
  testEncode();
  std::puts("Portable EQ preset codec checks passed");
}
