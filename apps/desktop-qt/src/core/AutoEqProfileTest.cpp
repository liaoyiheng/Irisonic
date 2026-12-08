#include "AutoEqProfile.h"

#include <QByteArray>

#include <cstdio>
#include <cstdlib>

using irisonic::AutoEqFilter;
using irisonic::parseAutoEqProfile;

namespace {

void check(bool condition, const char* name) {
  if (condition) return;
  std::fprintf(stderr, "FAIL: %s\n", name);
  std::exit(1);
}

void rejects(QByteArrayView text, qsizetype line, const char* name) {
  auto result = parseAutoEqProfile(text);
  check(!result.profile && result.errorLine == line && !result.errorMessage.isEmpty(), name);
}

} // namespace

int main() {
  const auto mixed = parseAutoEqProfile(
      "\xEF\xBB\xBF# \xE5\x9D\x87\xE8\xA1\xA1\xE5\x99\xA8\r\n\r\n"
      "Preamp: -4.5 dB\r\n"
      "Filter 1: ON PK Fc 1000 Hz Gain +2 dB Q 0.7\r\n"
      "Filter 2: OFF LS Fc 10 Hz Gain -12 dB Q 0.1 # disabled\r\n"
      "Filter 3: ON HS Fc 24000 Hz Gain 12 dB Q 20");
  check(mixed.profile.has_value() && mixed.errorLine == 0, "valid mixed profile");
  const auto& profile = *mixed.profile;
  check(profile.preampDb == -4.5 && profile.filters.size() == 3, "preamp and filter count");
  check(profile.filters[0].type == AutoEqFilter::Type::Peaking && profile.filters[0].enabled
        && profile.filters[0].frequencyHz == 1000 && profile.filters[0].gainDb == 2
        && profile.filters[0].q == 0.7, "peaking parameters");
  check(profile.filters[1].index == 2 && !profile.filters[1].enabled
        && profile.filters[1].type == AutoEqFilter::Type::LowShelf, "retained OFF filter");
  check(profile.filters[2].type == AutoEqFilter::Type::HighShelf, "high shelf");
  const auto noPreamp = parseAutoEqProfile("# comment only\n");
  check(noPreamp.profile && !noPreamp.profile->preampDb, "optional preamp");

  rejects("Filter 1: OFF PK Fc 9 Hz Gain 0 dB Q 1", 1, "OFF frequency below range");
  rejects("Filter 1: ON PK Fc 24001 Hz Gain 0 dB Q 1", 1, "frequency above range");
  rejects("Filter 1: ON LS Fc 50 Hz Gain -12.01 dB Q 1", 1, "filter gain below range");
  rejects("Filter 1: ON HS Fc 1000 Hz Gain 0 dB Q 20.01", 1, "Q above range");
  rejects("Filter 1: ON HS Fc 1000 Hz Gain 0 dB Q 0.09", 1, "Q below range");
  rejects("Preamp: 12.01 dB", 1, "preamp above range");
  rejects("Preamp: NaN dB", 1, "NaN preamp");
  rejects("Filter 1: ON PK Fc 1000 Hz Gain inf dB Q 1", 1, "infinite filter gain");
  rejects("# Heading\n\nInclude: other.txt", 3, "unknown directive line");
  rejects("Preamp: 0 dB\nPreamp: -2 dB", 2, "duplicate zero-valued preamp");
  rejects("# Valid\n# \xFF", 2, "invalid UTF-8 even in a comment");

  QByteArray manyFilters;
  for (int i = 1; i <= 20; ++i) {
    manyFilters += "Filter " + QByteArray::number(i) + ": OFF PK Fc 100 Hz Gain 0 dB Q 1\n";
  }
  const auto atLimit = parseAutoEqProfile(manyFilters);
  check(atLimit.profile && atLimit.profile->filters.size() == 20, "20 filters accepted");
  manyFilters += "Filter 21: OFF PK Fc 100 Hz Gain 0 dB Q 1\n";
  rejects(manyFilters, 21, "21 filters rejected");

  QByteArray big(64 * 1024, ' ');
  big[0] = '\n';
  big[1] = '#';
  check(parseAutoEqProfile(big).profile.has_value(), "64 KiB accepted");
  big += ' ';
  rejects(big, 2, "64 KiB + 1 rejected");
  std::puts("AutoEq profile parser checks passed");
}
