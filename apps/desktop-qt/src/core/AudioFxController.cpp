#include "core/AudioFxController.h"
#include "core/AudioFxBands.h"
#include "core/ListeningEffectFilters.h"
#include "core/MpvAudioEngine.h"
#include "core/PortableEqPreset.h"

#include <QDebug>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QStandardPaths>
#include <QVariantMap>

#include <algorithm>
#include <cmath>
#include <iterator>

namespace irisonic {
namespace {

constexpr int kFilterDelayMs = 35;
constexpr int kSaveDelayMs = 300;
constexpr double kMinGainDb = -12.0;
constexpr double kMaxGainDb = 12.0;
using audioFxDetail::kMinRatio;
using audioFxDetail::kMaxRatio;
constexpr double kGainThreshold = 0.1;
constexpr double kManualWidthThreshold = 0.02;

struct Band {
  int frequencyHz;
  const char* label;
};

constexpr Band kBands[] = {{31, "31"}, {62, "62"}, {125, "125"}, {250, "250"}, {500, "500"},
                           {1000, "1k"}, {2000, "2k"}, {4000, "4k"}, {8000, "8k"}, {16000, "16k"}};
using BandGains = std::array<double, std::size(kBands)>;

double appendGraphicStages(QStringList& stages, const BandGains& gains, int sampleRate, int& skippedBands) {
  // Sum individual positive peak gains, even if their peaks don't overlap.
  double boostDb = 0.0;
  for (std::size_t i = 0; i < gains.size(); ++i) {
    const double gain = gains[i];
    if (std::abs(gain) < kGainThreshold ||
        !audioFxDetail::canApplyFrequency(kBands[i].frequencyHz, sampleRate, skippedBands)) continue;
    const QString gainText = QString::number(gain, 'f', 1);
    boostDb += std::max(0.0, gainText.toDouble());
    stages.append(QStringLiteral("equalizer=f=%1:t=q:w=1.41421356:g=%2").arg(kBands[i].frequencyHz).arg(gainText));
  }
  return boostDb;
}

struct Preset {
  const char* id;
  const char* name;
  BandGains gains;
};

// Base EQ curves from the Flutter desktop presets, mapped to the Qt preset IDs.
constexpr Preset kPresets[] = {
    {"flat", "默认平衡", {}},
    {"vocal", "人声增强", {-2.5, -2, -1.25, -1.25, -0.5, 0.75, 1.5, 1.75, 0.75, -0.5}},
    {"pop", "流行", {0.75, 1.25, 0.75, -0.75, -0.75, 0, 0.75, 1.5, 1, 0.25}},
    {"rock", "摇滚", {0.5, 1.75, 1.5, -1, -1.5, -0.75, 0.75, 2.25, 1.5, 0.5}},
    {"jazz", "爵士", {-0.5, 0.75, 1.5, -0.5, -0.5, 0, 0.5, 1, 1.5, 0.5}},
    {"classical", "古典", {0, 0, -0.5, -0.5, 0, 0, 0.25, 0.75, 1.5, 1}},
    {"bass", "重低音", {1.75, 2.25, 1.75, -0.75, -0.75, -0.25, 0, 0, 0, 0}},
    {"electronic", "电子", {2.75, 2.75, 1.25, -1.25, -1.5, -0.75, 0, 0.75, 1.75, 1.75}},
    {"acoustic", "原声", {-2.25, -1.25, -0.25, -0.5, 0.5, 0.5, 1.25, 1.75, 1, -0.25}},
    {"night", "深夜护耳", {-4, -3.5, -2, -0.75, 0.5, 1.5, 0.75, -0.75, -2.25, -3.25}},
};

struct SharedPreset {
  QString id;
  QString name;
  BandGains gains;
};

const QList<SharedPreset>& sharedPresets() {
  static const auto presets = [] {
    QList<SharedPreset> entries;
    QFile file(QStringLiteral(":/irisonic/audio/presets.json"));
    if (!file.open(QIODevice::ReadOnly)) {
      qWarning("Could not open bundled audio presets");
      return entries;
    }
    const auto root = QJsonDocument::fromJson(file.readAll()).object();
    if (root.value(QStringLiteral("schema_version")).toInt() != 1) {
      qWarning("Unsupported bundled audio presets schema");
      return entries;
    }
    for (const auto& item : root.value(QStringLiteral("presets")).toArray()) {
      const auto data = item.toObject();
      auto gains = data.value(QStringLiteral("graphic_gains_db")).toArray();
      SharedPreset preset{data.value(QStringLiteral("id")).toString(), data.value(QStringLiteral("name")).toString(), {}};
      if (preset.id.isEmpty() || preset.name.isEmpty() || gains.size() != std::ssize(preset.gains)) continue;
      std::transform(gains.begin(), gains.end(), preset.gains.begin(), [](const auto& gain) { return gain.toDouble(); });
      entries.append(std::move(preset));
    }
    return entries;
  }();
  return presets;
}

const SharedPreset* findSharedPreset(const QString& id) {
  const auto& entries = sharedPresets();
  const auto item = std::find_if(entries.cbegin(), entries.cend(), [&id](const auto& preset) { return preset.id == id; });
  return item == entries.cend() ? nullptr : &*item;
}

const Preset* findPreset(const QString& id) {
  for (const auto& preset : kPresets) {
    if (id == QLatin1String(preset.id)) return &preset;
  }
  return nullptr;
}

QVariantList toVariantList(const BandGains& gains) {
  QVariantList values;
  for (double gain : gains) values.append(gain);
  return values;
}

bool updateClamped(double& current, double value, double minimum, double maximum) {
  if (std::isnan(value)) return false;
  const double clamped = std::clamp(value, minimum, maximum);
  if (current == clamped) return false;
  current = clamped;
  return true;
}

QString settingsPath() {
  return QDir(QStandardPaths::writableLocation(QStandardPaths::AppDataLocation))
      .filePath(QStringLiteral("audio_fx.json"));
}

QString selectedLocalPath(const QUrl& url) {
  if (!url.isLocalFile() || !url.host().isEmpty()) return {};
  const auto path = QDir::fromNativeSeparators(url.toLocalFile());
  if (path.startsWith(QLatin1String("//")) || !QFileInfo(path).isAbsolute()) return {};
  return path;
}

QString writeAtomically(const QString& path, const QByteArray& data) {
  QSaveFile file(path);
  if (!file.open(QIODevice::WriteOnly) || file.write(data) != data.size() || !file.commit()) {
    return file.errorString();
  }
  return {};
}

} // namespace

AudioFxController::AudioFxController(MpvAudioEngine* audioEngine, QObject* parent)
    : QObject(parent), m_audioEngine(audioEngine), m_playbackLoudness([this] { applyFilters(); }) {
  m_applyTimer.setSingleShot(true);
  m_applyTimer.setInterval(kFilterDelayMs);
  connect(&m_applyTimer, &QTimer::timeout, this, &AudioFxController::applyFilters);
  if (m_audioEngine) {
    const auto reapply = [this] {
      m_applyTimer.stop();
      applyFilters();
      emit changed();
    };
    connect(audioEngine, &MpvAudioEngine::inputSampleRateChanged, this, reapply);
    connect(audioEngine, &MpvAudioEngine::inputChannelCountChanged, this, reapply);
    connect(audioEngine, &MpvAudioEngine::replayGainChanged, this, reapply);
    connect(audioEngine, &MpvAudioEngine::loadedLocalAudioPathChanged, this, reapply);
    connect(audioEngine, &QObject::destroyed, this, [this] { m_playbackLoudness.update({}); });
  }
  m_saveTimer.setSingleShot(true);
  m_saveTimer.setInterval(kSaveDelayMs);
  connect(&m_saveTimer, &QTimer::timeout, this, &AudioFxController::saveSettings);
  loadSettings();
}

AudioFxController::~AudioFxController() {
  if (m_saveTimer.isActive()) saveSettings();
}

QVariantList AudioFxController::presets() const {
  QVariantList entries;
  for (const auto& preset : sharedPresets()) {
    entries.append(QVariantMap{{QStringLiteral("id"), preset.id},
                               {QStringLiteral("name"), preset.name},
                               {QStringLiteral("gains"), toVariantList(preset.gains)}});
  }
  for (const auto& preset : kPresets) {
    entries.append(QVariantMap{{QStringLiteral("id"), QString::fromLatin1(preset.id)},
                               {QStringLiteral("name"), QString::fromUtf8(preset.name)},
                               {QStringLiteral("gains"), toVariantList(preset.gains)}});
  }
  return entries;
}

QVariantList AudioFxController::listeningEffects() const {
  QVariantList entries;
  for (const auto& effect : audioFxDetail::listeningEffectCatalog()) {
    entries.append(QVariantMap{{QStringLiteral("id"), effect.id},
                               {QStringLiteral("category"), effect.category},
                               {QStringLiteral("name"), effect.name},
                               {QStringLiteral("description"), effect.description}});
  }
  return entries;
}

QStringList AudioFxController::bandLabels() const {
  QStringList labels;
  for (const auto& band : kBands) labels.append(QString::fromLatin1(band.label));
  return labels;
}

QVariantList AudioFxController::bandGains() const { return toVariantList(m_bandGains); }

QString AudioFxController::activeFilterSummary() const {
  QString label = QStringLiteral("未开启");
  if (m_enabled) {
    const auto* preset = findPreset(m_presetId);
    const auto* shared = findSharedPreset(m_presetId);
    label = shared ? shared->name : preset ? QString::fromUtf8(preset->name) : QStringLiteral("自定义");
  }
  QStringList labels;
  if (m_enabled) labels.append(label);
  const auto* effect = m_auditioningOriginal ? nullptr : audioFxDetail::findListeningEffect(m_listeningEffectId);
  const bool effectSelected = effect && effect->id != QLatin1String("original");
  if (effectSelected) labels.append(effect->name);
  using audioFxDetail::ListeningDynamics;
  if ((m_nightCompressionEnabled && (!effectSelected || effect->dynamics != ListeningDynamics::Speech)) ||
      (effectSelected && effect->dynamics == ListeningDynamics::Night)) {
    labels.append(QStringLiteral("夜间压缩"));
  }
  const int sampleRate = m_audioEngine ? m_audioEngine->inputSampleRate() : 0;
  if (effectSelected && (effect->space != audioFxDetail::ListeningSpace::None || effect->width != 1.0)) {
    if (!m_audioEngine || m_audioEngine->inputChannelCount() != 2) {
      labels.append(QStringLiteral("声场处理仅用于已确认的立体声输入"));
    } else if (effect->space == audioFxDetail::ListeningSpace::Crossfeed && sampleRate > 0 && sampleRate <= 1400) {
      labels.append(QStringLiteral("输入采样率过低，已跳过互馈处理"));
    }
  }
  if (effectSelected && sampleRate > 0 && sampleRate < 16000 &&
      (effect->dynamics == ListeningDynamics::Voice || effect->dynamics == ListeningDynamics::Speech)) {
    labels.append(QStringLiteral("输入采样率过低，已跳过动态齿音处理"));
  }
  if (!m_bypassedStages.isEmpty()) {
    labels.append(QStringLiteral("已跳过 %1").arg(m_bypassedStages.join(QStringLiteral("、"))));
  }
  if (m_loudnessMode != ReplayGainMode::Off) labels.append(QStringLiteral("响度均衡请求"));
  if (std::abs(m_stereoWidth - 1.0) >= kManualWidthThreshold) labels.append(QStringLiteral("立体声宽度请求"));
  const bool parametricRequested = m_enabled && m_parametricEnabled && !m_parametricBands.isEmpty();
  const bool headphoneBandsRequested = m_headphoneCompensationEnabled && headphoneFilterCount() > 0;
  if (parametricRequested) labels.append(QStringLiteral("参数均衡请求"));
  if (headphoneBandsRequested || (m_headphoneCompensationEnabled && m_headphonePreampDb != 0.0)) {
    labels.append(QStringLiteral("耳机补偿请求"));
  }
  if (m_filterChainRejected) labels.append(QStringLiteral("滤镜链设置失败"));
  const bool effectHasBands = effectSelected && std::any_of(effect->gains.cbegin(), effect->gains.cend(),
                                                             [](double gain) { return std::abs(gain) >= kGainThreshold; });
  if (sampleRate <= 0 && (m_enabled || effectHasBands || headphoneBandsRequested)) {
    labels.append(QStringLiteral("输入采样率未知，频率滤镜未应用"));
  } else if (sampleRate > 0 && m_skippedBands > 0) {
    labels.append(QStringLiteral("已跳过 %1 个达到或超过奈奎斯特频率的频段").arg(m_skippedBands));
  }
  label = labels.isEmpty() ? label : labels.join(QStringLiteral(" · "));
  if (qRound(m_playbackSpeed * 100) == 100) return label;
  QString speed = QString::number(m_playbackSpeed, 'f', 2);
  if (speed.endsWith(QLatin1Char('0'))) speed.chop(1);
  return QStringLiteral("%1 · %2x").arg(label, speed);
}

void AudioFxController::setEnabled(bool enabled) {
  if (m_enabled == enabled) return;
  m_enabled = enabled;
  m_applyTimer.stop();
  applyFilters();
  m_saveTimer.start();
  emit changed();
}

void AudioFxController::setListeningEffectId(const QString& id) {
  if (!audioFxDetail::findListeningEffect(id)) return;
  if (m_listeningEffectId == id) {
    setAuditioningOriginal(false);
    return;
  }
  m_auditioningOriginal = false;
  m_listeningEffectId = id;
  scheduleFilterUpdate();
}

void AudioFxController::setAuditioningOriginal(bool auditioning) {
  auditioning = auditioning && m_listeningEffectId != QLatin1String("original");
  if (m_auditioningOriginal == auditioning) return;
  m_auditioningOriginal = auditioning;
  m_applyTimer.start();
  emit changed();
}

void AudioFxController::setParametricEnabled(bool enabled) {
  if (m_parametricEnabled == enabled) return;
  m_parametricEnabled = enabled;
  scheduleFilterUpdate();
}

void AudioFxController::setParametricBands(const QVariantList& bands) {
  if (!audioFxDetail::validBands(bands) || bands == m_parametricBands) return;
  m_parametricBands = bands;
  scheduleFilterUpdate();
}

void AudioFxController::setHeadphoneCompensationEnabled(bool enabled) {
  if (m_headphoneCompensationEnabled == enabled) return;
  m_headphoneCompensationEnabled = enabled;
  scheduleFilterUpdate();
}

QString AudioFxController::importAutoEqProfile(const QUrl& url) {
  const QString path = url.toLocalFile();
  const QFileInfo info(path);
  if (path.isEmpty() || !url.host().isEmpty() || QDir::fromNativeSeparators(path).startsWith(QLatin1String("//"))
      || !info.isAbsolute() || !info.isFile()) {
    return QStringLiteral("请选择本地普通文件");
  }
  QFile file(path);
  if (!file.open(QIODevice::ReadOnly)) return file.errorString();
  const auto data = file.read(audioFxDetail::kMaxProfileBytes + 1);
  if (file.error() != QFile::NoError) return file.errorString();
  const auto result = parseAutoEqProfile(data);
  if (!result.profile) return QStringLiteral("第 %1 行：%2").arg(result.errorLine).arg(result.errorMessage);
  if (result.profile->filters.isEmpty() && !result.profile->preampDb) return QStringLiteral("配置为空");

  const auto bands = audioFxDetail::toBands(*result.profile);
  const double preampDb = result.profile->preampDb.value_or(0.0);
  const QString error = writeSettings(bands, preampDb, eqSettings());
  if (!error.isEmpty()) return error;
  m_headphoneBands = bands;
  m_headphonePreampDb = preampDb;
  m_saveTimer.stop();
  m_applyTimer.start();
  emit changed();
  return {};
}

QString AudioFxController::importPortableEqPreset(const QUrl& url) {
  const auto path = selectedLocalPath(url);
  if (path.isEmpty() || !QFileInfo(path).isFile()) return QStringLiteral("请选择本地普通文件");

  QFile file(path);
  if (!file.open(QIODevice::ReadOnly)) return file.errorString();
  const auto data = file.read(portableEqDetail::kMaxBytes + 1);
  if (file.error() != QFile::NoError) return file.errorString();
  const auto result = decodePortableEqPreset(data);
  if (!result.preset) return result.errorMessage;

  const auto& preset = *result.preset;
  QVariantList bands;
  bands.reserve(preset.parametricBands.size());
  bool parametricEnabled = false;
  for (const auto& band : preset.parametricBands) {
    bands.append(QVariantMap{{QStringLiteral("type"), portableEqDetail::typeName(band.type)},
                             {QStringLiteral("enabled"), band.enabled},
                             {QStringLiteral("frequency_hz"), band.frequencyHz},
                             {QStringLiteral("gain_db"), band.gainDb},
                             {QStringLiteral("q"), band.q}});
    parametricEnabled |= band.enabled;
  }

  const auto custom = QStringLiteral("custom");
  const EqSettings eq{custom, preset.graphicGainsDb, preset.preampDb, bands, parametricEnabled};
  const auto error = writeSettings(m_headphoneBands, m_headphonePreampDb, eq);
  if (!error.isEmpty()) return error;
  m_presetId = eq.presetId;
  m_bandGains = eq.bandGains;
  m_preampDb = eq.preampDb;
  m_parametricBands = std::move(bands);
  m_parametricEnabled = eq.parametricEnabled;
  m_saveTimer.stop();
  m_applyTimer.start();
  emit changed();
  return {};
}

QString AudioFxController::exportPortableEqPreset(const QUrl& url, const QString& name) const {
  const auto path = selectedLocalPath(url);
  const QFileInfo info(path);
  if (path.isEmpty() || (info.exists() && !info.isFile())) return QStringLiteral("请选择本地普通文件");

  PortableEqPreset preset{name, m_preampDb, m_bandGains, {}};
  preset.parametricBands.reserve(m_parametricBands.size());
  for (const auto& item : m_parametricBands) {
    auto band = portableEqDetail::decodeBand(QJsonObject::fromVariantMap(item.toMap()));
    if (!band) return QStringLiteral("当前参数均衡无法导出");
    // The portable format has no separate parametric bypass switch.
    band->enabled = m_parametricEnabled && band->enabled;
    preset.parametricBands.append(*band);
  }
  const auto data = encodePortableEqPreset(preset);
  if (!data) return QStringLiteral("当前均衡或预设名称无法导出");
  return writeAtomically(path, *data);
}

void AudioFxController::setPreampDb(double gainDb) {
  if (updateClamped(m_preampDb, gainDb, kMinGainDb, kMaxGainDb)) scheduleFilterUpdate();
}

void AudioFxController::setBassBoost(double gainDb) {
  if (updateClamped(m_bassBoost, gainDb, 0.0, kMaxGainDb)) scheduleFilterUpdate();
}

void AudioFxController::setLoudnessMode(int mode) {
  if (mode < static_cast<int>(ReplayGainMode::Off) || mode > static_cast<int>(ReplayGainMode::Album) || mode == loudnessMode()) return;
  m_loudnessMode = static_cast<ReplayGainMode>(mode);
  updatePlaybackLoudness();
  scheduleFilterUpdate();
}

void AudioFxController::setNightCompressionEnabled(bool enabled) {
  if (m_nightCompressionEnabled == enabled) return;
  m_nightCompressionEnabled = enabled;
  scheduleFilterUpdate();
}

void AudioFxController::setStereoWidth(double width) {
  if (updateClamped(m_stereoWidth, width, kMinRatio, kMaxRatio)) scheduleFilterUpdate();
}

void AudioFxController::setPlaybackSpeed(double speed) {
  if (!updateClamped(m_playbackSpeed, speed, kMinRatio, kMaxRatio)) return;
  applySpeed();
  m_saveTimer.start();
  emit changed();
}

void AudioFxController::setBandGain(int index, double gainDb) {
  if (index < 0 || index >= static_cast<int>(m_bandGains.size()) || std::isnan(gainDb)) return;
  const double gain = std::clamp(gainDb, kMinGainDb, kMaxGainDb);
  if (m_bandGains[index] == gain && m_presetId == QLatin1String("custom")) return;
  m_bandGains[index] = gain;
  m_presetId = QStringLiteral("custom");
  scheduleFilterUpdate();
}

void AudioFxController::applyPreset(const QString& presetId) {
  const auto* preset = findPreset(presetId);
  const auto* shared = findSharedPreset(presetId);
  if (!preset && !shared) return;
  m_presetId = presetId;
  m_bandGains = shared ? shared->gains : preset->gains;
  scheduleFilterUpdate();
}

void AudioFxController::resetAll() {
  m_enabled = false;
  m_listeningEffectId = QStringLiteral("original");
  m_auditioningOriginal = false;
  m_parametricEnabled = false;
  m_parametricBands.clear();
  m_headphoneCompensationEnabled = false;
  m_headphoneBands.clear();
  m_headphonePreampDb = 0.0;
  m_presetId = QStringLiteral("flat");
  m_bandGains.fill(0.0);
  m_preampDb = 0.0;
  m_bassBoost = 0.0;
  m_nightCompressionEnabled = false;
  m_loudnessMode = ReplayGainMode::Off;
  m_stereoWidth = 1.0;
  m_playbackSpeed = 1.0;
  applyNow();
  m_saveTimer.start();
  emit changed();
}

void AudioFxController::applyNow() {
  m_applyTimer.stop();
  applyFilters();
  applySpeed();
}

std::optional<ReplayGainSelection> AudioFxController::updatePlaybackLoudness() {
  if (!m_audioEngine || m_loudnessMode == ReplayGainMode::Off) {
    m_playbackLoudness.update({});
    return {};
  }
  const auto taggedGain = selectReplayGain(
      m_loudnessMode, m_audioEngine->replayGainTrackDb(), m_audioEngine->replayGainTrackPeak(),
      m_audioEngine->replayGainAlbumDb(), m_audioEngine->replayGainAlbumPeak());
  m_playbackLoudness.update(taggedGain ? QString{} : m_audioEngine->loadedLocalAudioPath());
  return taggedGain;
}

void AudioFxController::applyFilters() {
  const auto taggedGain = updatePlaybackLoudness();
  const int sampleRate = m_audioEngine ? m_audioEngine->inputSampleRate() : 0;
  int skippedBands = 0;
  const int channelCount = m_audioEngine ? m_audioEngine->inputChannelCount() : 0;
  const auto* effect = m_auditioningOriginal ? nullptr : audioFxDetail::findListeningEffect(m_listeningEffectId);
  const auto requested = audioFxDetail::planListeningFilters(effect, sampleRate, channelCount, m_nightCompressionEnabled);
  const auto apply = [&](const audioFxDetail::ListeningFilterStages& stages) {
    skippedBands = 0;
    const auto chain = buildMpvAfChain(sampleRate, channelCount, skippedBands, taggedGain, stages);
    return !m_audioEngine || m_audioEngine->setAudioFilters(chain);
  };
  QStringList bypassedStages;
  bool rejected = false;
  if (!apply(requested)) {
    qWarning("libmpv rejected the audio filter chain");
    audioFxDetail::ListeningFilterStages accepted;
    rejected = !apply(accepted);
    if (rejected) {
      m_audioEngine->setAudioFilters(QString{});
    } else {
      const auto tryStage = [&](QString audioFxDetail::ListeningFilterStages::* stage, const QString& name) {
        if ((requested.*stage).isEmpty()) return;
        auto candidate = accepted;
        candidate.*stage = requested.*stage;
        if (stage == &audioFxDetail::ListeningFilterStages::space) candidate.spaceBoostDb = requested.spaceBoostDb;
        if (apply(candidate)) {
          accepted = std::move(candidate);
        } else {
          bypassedStages.append(name);
        }
      };
      tryStage(&audioFxDetail::ListeningFilterStages::compressor, QStringLiteral("动态压缩"));
      tryStage(&audioFxDetail::ListeningFilterStages::deEsser, QStringLiteral("动态齿音处理"));
      tryStage(&audioFxDetail::ListeningFilterStages::space, QStringLiteral("声场处理"));
      // The engine remembers the last request even if mpv rejected it.
      rejected = !apply(accepted);
      if (rejected) m_audioEngine->setAudioFilters(QString{});
    }
  }
  if (m_filterChainRejected == rejected && m_skippedBands == skippedBands && m_bypassedStages == bypassedStages) return;
  m_filterChainRejected = rejected;
  m_skippedBands = skippedBands;
  m_bypassedStages = std::move(bypassedStages);
  emit changed();
}

void AudioFxController::applySpeed() {
  if (m_audioEngine && !m_audioEngine->setPlaybackSpeed(m_playbackSpeed)) {
    qWarning("libmpv rejected the playback speed");
  }
}

void AudioFxController::scheduleFilterUpdate() {
  m_applyTimer.start();
  m_saveTimer.start();
  emit changed();
}

QString AudioFxController::buildMpvAfChain(int sampleRate, int channelCount, int& skippedBands,
                                            const std::optional<ReplayGainSelection>& taggedGain,
                                            const audioFxDetail::ListeningFilterStages& listeningStages) const {
  QStringList stages;
  const double userPreampDb = m_enabled && std::abs(m_preampDb) >= kGainThreshold
                                  ? QString::number(m_preampDb, 'f', 1).toDouble() : 0.0;
  const double preampDb = userPreampDb + (m_headphoneCompensationEnabled ? m_headphonePreampDb : 0.0);
  const auto* effect = m_auditioningOriginal ? nullptr : audioFxDetail::findListeningEffect(m_listeningEffectId);
  double boostDb = effect ? appendGraphicStages(stages, effect->gains, sampleRate, skippedBands) : 0.0;
  if (m_enabled) boostDb += appendGraphicStages(stages, m_bandGains, sampleRate, skippedBands);
  if (m_enabled && m_bassBoost >= kGainThreshold && audioFxDetail::canApplyFrequency(90, sampleRate, skippedBands)) {
    const QString gainText = QString::number(m_bassBoost, 'f', 1);
    boostDb += gainText.toDouble();
    stages.append(QStringLiteral("bass=g=%1:f=90:w=0.6").arg(gainText));
  }
  if (m_enabled && m_parametricEnabled) {
    boostDb += audioFxDetail::appendBandStages(stages, m_parametricBands, sampleRate, skippedBands);
  }
  if (m_headphoneCompensationEnabled) {
    boostDb += audioFxDetail::appendBandStages(stages, m_headphoneBands, sampleRate, skippedBands);
  }
  if (!listeningStages.deEsser.isEmpty()) stages.append(listeningStages.deEsser);
  if (!listeningStages.compressor.isEmpty()) stages.append(listeningStages.compressor);
  if (channelCount == 2) {
    const double manualWidth = std::abs(m_stereoWidth - 1.0) >= kManualWidthThreshold ? m_stereoWidth : 1.0;
    const double width = std::clamp(manualWidth * (effect ? effect->width : 1.0), kMinRatio, kMaxRatio);
    const QString widthText = QString::number(width, 'f', 4);
    const double appliedWidth = widthText.toDouble();
    if (appliedWidth != 1.0) {
      // extrastereo with clipping disabled is L'=M+width*S, R'=M-width*S.
      boostDb += 20.0 * std::log10(std::max(1.0, appliedWidth));
      stages.append(QStringLiteral("extrastereo=m=%1:c=0").arg(widthText));
    }
  }
  if (!listeningStages.space.isEmpty()) {
    stages.append(listeningStages.space);
    boostDb += listeningStages.spaceBoostDb;
  }
  // A file measurement is always track-level, even in Album mode.
  const auto& measuredGain = m_playbackLoudness.selection();
  const auto& replayGain = taggedGain ? taggedGain : measuredGain;
  if (stages.isEmpty() && preampDb == 0.0 && (!replayGain || replayGain->gainDb == 0.0)) return {};

  constexpr double kLimiterCeilingDb = -1.0;
  const double inputGainDb = replayGainInputGainDb(preampDb, boostDb, replayGain);
  const QString inputGainText = QString::number(inputGainDb, 'f', 3);
  if (stages.isEmpty() && inputGainText.toDouble() == 0.0) return {};
  const QString limit = QString::number(std::pow(10.0, kLimiterCeilingDb / 20.0), 'f', 9);
  stages.prepend(QStringLiteral("volume=%1dB:precision=double").arg(inputGainText));
  // alimiter uses one gain for all channels; turn off its automatic makeup gain.
  // latency=1 requires a libmpv build whose FFmpeg alimiter exposes that option.
  stages.append(QStringLiteral("alimiter=limit=%1:level=0:latency=1").arg(limit));
  return QStringLiteral("lavfi=[%1]").arg(stages.join(QLatin1Char(',')));
}

void AudioFxController::loadSettings() {
  QFile file(settingsPath());
  if (!file.exists()) return;
  if (!file.open(QIODevice::ReadOnly)) {
    qWarning() << "Could not read audio FX settings:" << file.errorString();
    return;
  }
  const auto bytes = file.read(audioFxDetail::kMaxProfileBytes + 1);
  if (file.error() != QFile::NoError || bytes.size() > audioFxDetail::kMaxProfileBytes) {
    qWarning("Could not read bounded audio FX settings");
    return;
  }
  const auto document = QJsonDocument::fromJson(bytes);
  if (!document.isObject()) {
    qWarning("Invalid audio FX settings JSON");
    return;
  }

  const auto settings = document.object();
  m_enabled = settings.value(QStringLiteral("enabled")).toBool();
  const auto effectId = settings.value(QStringLiteral("listeningEffectId"));
  if (audioFxDetail::findListeningEffect(effectId.toString())) m_listeningEffectId = effectId.toString();
  // Older files stored these tools behind the old master switch. Only carry
  // their active state forward; AutoEq and playback speed were already independent.
  if (effectId.isString() || m_enabled) {
    m_nightCompressionEnabled = settings.value(QStringLiteral("nightCompressionEnabled")).toBool();
    const int loudnessMode = settings.value(QStringLiteral("loudnessMode")).toInt();
    if (loudnessMode >= static_cast<int>(ReplayGainMode::Off) && loudnessMode <= static_cast<int>(ReplayGainMode::Album)) {
      m_loudnessMode = static_cast<ReplayGainMode>(loudnessMode);
    }
    updateClamped(m_stereoWidth, settings.value(QStringLiteral("stereoWidth")).toDouble(1.0), kMinRatio, kMaxRatio);
  }
  const QString id = settings.value(QStringLiteral("presetId")).toString();
  if (const auto* shared = findSharedPreset(id)) {
    m_presetId = id;
    m_bandGains = shared->gains;
  } else if (const auto* preset = findPreset(id)) {
    m_presetId = id;
    m_bandGains = preset->gains;
  } else if (id == QLatin1String("custom")) {
    m_presetId = id;
  }
  const auto gains = settings.value(QStringLiteral("bandGains")).toArray();
  for (qsizetype i = 0; i < std::min(gains.size(), static_cast<qsizetype>(m_bandGains.size())); ++i) {
    updateClamped(m_bandGains[i], gains.at(i).toDouble(m_bandGains[i]), kMinGainDb, kMaxGainDb);
  }
  updateClamped(m_preampDb, settings.value(QStringLiteral("preampDb")).toDouble(), kMinGainDb, kMaxGainDb);
  updateClamped(m_bassBoost, settings.value(QStringLiteral("bassBoost")).toDouble(), 0.0, kMaxGainDb);
  updateClamped(m_playbackSpeed, settings.value(QStringLiteral("playbackSpeed")).toDouble(1.0), kMinRatio, kMaxRatio);

  const auto parametric = settings.value(QStringLiteral("parametricBands")).toArray().toVariantList();
  if (audioFxDetail::validBands(parametric)) {
    m_parametricBands = parametric;
    m_parametricEnabled = settings.value(QStringLiteral("parametricEnabled")).toBool();
  }
  const auto headphone = settings.value(QStringLiteral("headphoneBands")).toArray().toVariantList();
  const double preampDb = settings.value(QStringLiteral("headphonePreampDb")).toDouble();
  if (audioFxDetail::validBands(headphone) && preampDb >= kMinGainDb && preampDb <= kMaxGainDb) {
    m_headphoneBands = headphone;
    m_headphonePreampDb = preampDb;
    m_headphoneCompensationEnabled = settings.value(QStringLiteral("headphoneCompensationEnabled")).toBool();
  }
}

void AudioFxController::saveSettings() const {
  const QString error = writeSettings(m_headphoneBands, m_headphonePreampDb, eqSettings());
  if (!error.isEmpty()) qWarning() << "Could not save audio FX settings:" << error;
}

AudioFxController::EqSettings AudioFxController::eqSettings() const {
  return {m_presetId, m_bandGains, m_preampDb, m_parametricBands, m_parametricEnabled};
}

QString AudioFxController::writeSettings(const QVariantList& headphoneBands, double headphonePreampDb,
                                         const EqSettings& eq) const {
  const QString path = settingsPath();
  if (!QDir().mkpath(QFileInfo(path).absolutePath())) return QStringLiteral("无法创建音效设置目录");
  const QJsonObject settings{{QStringLiteral("enabled"), m_enabled},
                             {QStringLiteral("listeningEffectId"), m_listeningEffectId},
                             {QStringLiteral("parametricEnabled"), eq.parametricEnabled},
                             {QStringLiteral("parametricBands"), QJsonArray::fromVariantList(eq.parametricBands)},
                             {QStringLiteral("headphoneCompensationEnabled"), m_headphoneCompensationEnabled},
                             {QStringLiteral("headphoneBands"), QJsonArray::fromVariantList(headphoneBands)},
                             {QStringLiteral("headphonePreampDb"), headphonePreampDb},
                             {QStringLiteral("presetId"), eq.presetId},
                             {QStringLiteral("bandGains"), QJsonArray::fromVariantList(toVariantList(eq.bandGains))},
                             {QStringLiteral("preampDb"), eq.preampDb},
                             {QStringLiteral("bassBoost"), m_bassBoost},
                             {QStringLiteral("nightCompressionEnabled"), m_nightCompressionEnabled},
                             {QStringLiteral("loudnessMode"), loudnessMode()},
                             {QStringLiteral("stereoWidth"), m_stereoWidth},
                             {QStringLiteral("playbackSpeed"), m_playbackSpeed}};
  return writeAtomically(path, QJsonDocument(settings).toJson(QJsonDocument::Compact));
}

} // namespace irisonic
