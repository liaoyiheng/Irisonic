#include "core/LocalLoudnessAnalyzer.h"

#include <QCoreApplication>
#include <QDataStream>
#include <QFile>
#include <QTemporaryDir>

#include <chrono>
#include <cmath>
#include <cstdio>
#include <thread>

namespace {

bool writeFixture(const QString& path, bool tone, bool tail = false) {
  QFile file(path);
  if (!file.open(QIODevice::WriteOnly)) return false;
  constexpr int rate = 48000;
  const quint32 samples = rate * 6 + (tail ? 1 : 0);
  QDataStream wav(&file);
  wav.setByteOrder(QDataStream::LittleEndian);
  wav.writeRawData("RIFF", 4);
  wav << quint32(36 + samples * 2);
  wav.writeRawData("WAVEfmt ", 8);
  wav << quint32(16) << quint16(1) << quint16(1) << quint32(rate) << quint32(rate * 2)
      << quint16(2) << quint16(16);
  wav.writeRawData("data", 4);
  wav << quint32(samples * 2);
  for (quint32 i = 0; i < samples; ++i) {
    const double phase = 6.283185307179586 * (i % 48) / 48;
    const auto sample = tone ? std::lround(8192 * std::sin(phase)) : 0;
    wav << qint16(tail && i + 1 == samples ? 32767 : sample);
  }
  return wav.status() == QDataStream::Ok && file.flush();
}

} // namespace

// Standalone QtCore test; run alongside the shipped libmpv-2.dll.
int main(int argc, char** argv) {
  QCoreApplication app(argc, argv);
  QTemporaryDir dir;
  if (!dir.isValid()) return 1;
  const QString tone = dir.filePath(QStringLiteral("tone.wav"));
  const QString quiet = dir.filePath(QStringLiteral("silence.wav"));
  const QString tail = dir.filePath(QStringLiteral("tail.wav"));
  if (!writeFixture(tone, true) || !writeFixture(quiet, false) || !writeFixture(tail, true, true)) return 2;

  using irisonic::LocalLoudnessAnalyzer;
  const auto timeout = std::chrono::seconds(2);
  const auto measured = LocalLoudnessAnalyzer::analyze(tone, {}, timeout);
  if (!measured || !measured->integratedLufs) return 3;
  // A mono 1 kHz sine at amplitude 0.25: -12.04 dBFS peak and about -15 LUFS.
  std::printf("tone: %.1f LUFS, %.1f dBFS sample peak\n", *measured->integratedLufs, measured->samplePeakDbfs);
  if (std::abs(*measured->integratedLufs + 15.0) > 0.2 ||
      std::abs(measured->samplePeakDbfs + 12.04) > 0.1) return 4;

  const auto silence = LocalLoudnessAnalyzer::analyze(quiet, {}, timeout);
  if (!silence || silence->integratedLufs || !std::isinf(silence->samplePeakDbfs) ||
      silence->samplePeakDbfs >= 0) return 5;
  std::printf("silence: no gated LUFS, %g dBFS sample peak\n", silence->samplePeakDbfs);

  const auto lastSample = LocalLoudnessAnalyzer::analyze(tail, {}, timeout);
  if (!lastSample) { std::puts("tail: no measurement"); return 6; }
  std::printf("full-scale final sample: %.1f dBFS sample peak\n", lastSample->samplePeakDbfs);
  if (std::abs(lastSample->samplePeakDbfs) > 0.1) return 6;

  int checks = 0;
  if (LocalLoudnessAnalyzer::analyze(tone, [&checks] { return ++checks == 3; }, timeout) || checks != 3) return 7;
  if (LocalLoudnessAnalyzer::analyze(tone, {}, std::chrono::milliseconds(0))) return 8;
  checks = 0;
  const auto delayedCheck = [&checks] {
    if (++checks == 3) std::this_thread::sleep_for(std::chrono::milliseconds(60));
    return false;
  };
  if (LocalLoudnessAnalyzer::analyze(tone, delayedCheck, std::chrono::milliseconds(50))) return 9;
  if (LocalLoudnessAnalyzer::analyze(dir.path(), {}, timeout) ||
      LocalLoudnessAnalyzer::analyze(QStringLiteral("https://example.invalid/tone.wav"), {}, timeout)) return 10;
  std::puts("cancellation, deadlines, and non-file paths: rejected");
  return 0;
}
