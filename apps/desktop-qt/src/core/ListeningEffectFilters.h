#pragma once

#include "core/ListeningEffects.h"

#include <QStringList>

namespace irisonic::audioFxDetail {

struct ListeningFilterStages {
  QString deEsser;
  QString compressor;
  QString space;
  double spaceBoostDb = 0.0;
};

struct ReflectionTap {
  int delayMs;
  double gain;
};

inline constexpr auto kSwapStereo = "pan=stereo|c0=c1|c1=c0";

template<std::size_t N>
void planReflections(ListeningFilterStages& plan, const std::array<ReflectionTap, N>& taps) {
  QString graph = QStringLiteral("asplit=%1[dry]").arg(N + 1);
  QString mixInputs = QStringLiteral("[dry]");
  QString mixWeights = QStringLiteral("1");
  double maximumGain = 1.0;
  for (std::size_t i = 0; i < N; ++i) {
    graph += QStringLiteral("[tap%1]").arg(i);
    mixInputs += QStringLiteral("[echo%1]").arg(i);
    mixWeights += QStringLiteral(" %1").arg(taps[i].gain, 0, 'f', 2);
    maximumGain += taps[i].gain;
  }
  for (std::size_t i = 0; i < N; ++i) {
    // Mirror the alternating opposite/own-channel taps used by Android.
    graph += QStringLiteral(";[tap%1]adelay=delays=%2:all=1").arg(i).arg(taps[i].delayMs);
    if (i % 2 == 0) {
      graph += QLatin1Char(',');
      graph += QLatin1String(kSwapStereo);
    }
    graph += QStringLiteral("[echo%1]").arg(i);
  }
  plan.space = graph + QStringLiteral(";%1amix=inputs=%2:duration=longest:normalize=0:weights=%3")
                           .arg(mixInputs).arg(N + 1).arg(mixWeights);
  plan.spaceBoostDb = 20.0 * std::log10(maximumGain);
}

inline ListeningFilterStages planListeningFilters(const ListeningEffect* effect, int sampleRate,
                                                 int channelCount, bool manualNight) {
  ListeningFilterStages plan;
  const auto dynamics = effect ? effect->dynamics : ListeningDynamics::None;
  const bool speech = dynamics == ListeningDynamics::Speech;
  if (sampleRate >= 16000 && (speech || dynamics == ListeningDynamics::Voice)) {
    plan.deEsser = QStringLiteral("deesser=i=0.35:m=0.35:f=0.5:s=o");
  }
  // A mode compressor replaces the manual night compressor for this chain only.
  if (speech || dynamics == ListeningDynamics::Night || manualNight) {
    const QString threshold = QString::number(std::pow(10.0, (speech ? -27.0 : -24.0) / 20.0), 'f', 9);
    const auto timing = speech ? QStringLiteral("ratio=2.5:attack=15:release=180")
                               : QStringLiteral("ratio=3:attack=20:release=250");
    plan.compressor = QStringLiteral("acompressor=threshold=%1:%2:makeup=1:knee=1:link=maximum:detection=peak")
                          .arg(threshold, timing);
  }
  if (!effect || channelCount != 2) return plan;
  switch (effect->space) {
    case ListeningSpace::None:
      break;
    case ListeningSpace::Crossfeed: {
      if (sampleRate <= 1400) break;
      const double crossGain = std::pow(10.0, -12.0 / 20.0);
      const double dry = 1.0 / (1.0 + crossGain);
      // Unit DC gain for a centered input; the low-passed opposite ear is -12 dB relative to dry.
      plan.space = QStringLiteral("asplit[dry][wet];[wet]%1,lowpass=f=700:p=1[other];"
                                  "[dry][other]amix=inputs=2:duration=first:normalize=0:weights=%2 %3")
                       .arg(QLatin1String(kSwapStereo)).arg(dry, 0, 'f', 9).arg(1.0 - dry, 0, 'f', 9);
      break;
    }
    case ListeningSpace::Room:
      planReflections(plan, std::array{ReflectionTap{13, 0.10}, ReflectionTap{29, 0.05}});
      break;
    case ListeningSpace::Hall:
      planReflections(plan, std::array{ReflectionTap{23, 0.10}, ReflectionTap{47, 0.07}, ReflectionTap{79, 0.04}});
      break;
  }
  return plan;
}

} // namespace irisonic::audioFxDetail
