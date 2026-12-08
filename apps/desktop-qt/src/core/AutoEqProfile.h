#pragma once

#include <QByteArrayView>
#include <QString>
#include <QVector>

#include <cmath>
#include <optional>
#include <utility>

namespace irisonic {

struct AutoEqFilter {
  enum class Type { Peaking, LowShelf, HighShelf };

  int index;
  bool enabled;
  Type type;
  double frequencyHz;
  double gainDb;
  double q;
};

struct AutoEqProfile {
  std::optional<double> preampDb;
  QVector<AutoEqFilter> filters;
};

struct AutoEqParseResult {
  std::optional<AutoEqProfile> profile;
  qsizetype errorLine = 0; // One-based on failure; zero on success.
  QString errorMessage;
};

namespace autoEqDetail {

inline std::optional<AutoEqFilter> parseFilter(QByteArrayView indexText,
                                              QByteArrayView parameters) {
  for (char c : indexText) {
    if (c < '0' || c > '9') return std::nullopt;
  }
  bool indexOk = false;
  const int index = indexText.toInt(&indexOk);
  if (!indexOk || index < 1) return std::nullopt;

  QByteArrayView tokens[10];
  for (auto& token : tokens) {
    parameters = parameters.trimmed();
    const auto* end = parameters.begin();
    while (end != parameters.end() && *end != ' ' && *end != '\t') {
      ++end;
    }
    if (end == parameters.begin()) return std::nullopt;
    token = QByteArrayView(parameters.begin(), end);
    parameters = parameters.sliced(token.size());
  }
  if (!parameters.trimmed().empty() || (tokens[0] != "ON" && tokens[0] != "OFF")
      || tokens[2] != "Fc" || tokens[4] != "Hz" || tokens[5] != "Gain"
      || tokens[7] != "dB" || tokens[8] != "Q") {
    return std::nullopt;
  }

  AutoEqFilter::Type type;
  if (tokens[1] == "PK") type = AutoEqFilter::Type::Peaking;
  else if (tokens[1] == "LS") type = AutoEqFilter::Type::LowShelf;
  else if (tokens[1] == "HS") type = AutoEqFilter::Type::HighShelf;
  else return std::nullopt;

  bool frequencyOk = false;
  bool gainOk = false;
  bool qOk = false;
  const double frequencyHz = tokens[3].toDouble(&frequencyOk);
  const double gainDb = tokens[6].toDouble(&gainOk);
  const double q = tokens[9].toDouble(&qOk);
  if (!frequencyOk || !std::isfinite(frequencyHz) || frequencyHz < 10 || frequencyHz > 24000
      || !gainOk || !std::isfinite(gainDb) || gainDb < -12 || gainDb > 12
      || !qOk || !std::isfinite(q) || q < 0.1 || q > 20) {
    return std::nullopt;
  }
  return AutoEqFilter{index, tokens[0] == "ON", type, frequencyHz, gainDb, q};
}

} // namespace autoEqDetail

// Reads raw UTF-8, with an optional BOM. A failed parse never returns a partial profile.
inline AutoEqParseResult parseAutoEqProfile(QByteArrayView text) {
  constexpr qsizetype maxBytes = 64 * 1024;
  constexpr qsizetype maxFilters = 20;
  qsizetype lineNumber = 1;
  const auto fail = [&lineNumber](QString message) {
    return AutoEqParseResult{std::nullopt, lineNumber, std::move(message)};
  };
  if (text.size() > maxBytes) {
    for (char c : text.first(maxBytes)) {
      if (c == '\n') ++lineNumber;
    }
    return fail(QStringLiteral("Profile exceeds 64 KiB"));
  }
  if (text.startsWith("\xEF\xBB\xBF")) text = text.sliced(3);

  AutoEqProfile profile;
  while (!text.empty()) {
    const auto newline = text.indexOf('\n');
    auto line = newline < 0 ? text : text.first(newline);
    text = newline < 0 ? QByteArrayView{} : text.sliced(newline + 1);
    if (!line.isValidUtf8() || line.contains('\0')) {
      return fail(QStringLiteral("Invalid UTF-8 text"));
    }
    const auto comment = line.indexOf('#');
    if (comment >= 0) line = line.first(comment);
    line = line.trimmed();
    if (line.empty()) {
      ++lineNumber;
      continue;
    }

    const auto colon = line.indexOf(':');
    if (colon < 0) return fail(QStringLiteral("Expected a directive followed by ':'"));
    const auto directive = line.first(colon).trimmed();
    const auto parameters = line.sliced(colon + 1).trimmed();
    if (directive == "Preamp") {
      if (profile.preampDb) return fail(QStringLiteral("Duplicate Preamp directive"));
      bool ok = false;
      const auto unit = parameters.size() - 2;
      if (unit <= 0 || !parameters.endsWith("dB")
          || (parameters[unit - 1] != ' ' && parameters[unit - 1] != '\t')) {
        return fail(QStringLiteral("Expected Preamp gain in dB"));
      }
      const double gainDb = parameters.first(unit).trimmed().toDouble(&ok);
      if (!ok || !std::isfinite(gainDb) || gainDb < -12 || gainDb > 12) {
        return fail(QStringLiteral("Preamp gain must be between -12 and 12 dB"));
      }
      profile.preampDb = gainDb;
    } else if (directive.startsWith("Filter ") || directive.startsWith("Filter\t")) {
      if (profile.filters.size() == maxFilters) {
        return fail(QStringLiteral("Profile exceeds 20 filters"));
      }
      const auto filter = autoEqDetail::parseFilter(directive.sliced(7).trimmed(), parameters);
      if (!filter) return fail(QStringLiteral("Invalid filter syntax or out-of-range value"));
      profile.filters.append(*filter);
    } else {
      return fail(QStringLiteral("Unknown directive"));
    }
    ++lineNumber;
  }
  return {std::move(profile), 0, {}};
}

} // namespace irisonic
