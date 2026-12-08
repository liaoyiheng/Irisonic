#pragma once

#include <QObject>
#include <QPointer>
#include <QStringList>
#include <QTimer>
#include <QUrl>
#include <QVariantList>

#include <array>

#include "core/PlaybackLoudness.h"

namespace irisonic {

class MpvAudioEngine;
namespace audioFxDetail { struct ListeningFilterStages; }

class AudioFxController : public QObject {
  Q_OBJECT
  Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY changed)
  Q_PROPERTY(QString presetId READ presetId NOTIFY changed)
  Q_PROPERTY(QVariantList presets READ presets CONSTANT)
  Q_PROPERTY(QVariantList listeningEffects READ listeningEffects CONSTANT)
  Q_PROPERTY(QString listeningEffectId READ listeningEffectId WRITE setListeningEffectId NOTIFY changed)
  Q_PROPERTY(bool auditioningOriginal READ auditioningOriginal WRITE setAuditioningOriginal NOTIFY changed)
  Q_PROPERTY(QStringList bandLabels READ bandLabels CONSTANT)
  Q_PROPERTY(QVariantList bandGains READ bandGains NOTIFY changed)
  Q_PROPERTY(bool parametricEnabled READ parametricEnabled WRITE setParametricEnabled NOTIFY changed)
  Q_PROPERTY(QVariantList parametricBands READ parametricBands WRITE setParametricBands NOTIFY changed)
  Q_PROPERTY(bool headphoneCompensationEnabled READ headphoneCompensationEnabled WRITE setHeadphoneCompensationEnabled NOTIFY changed)
  Q_PROPERTY(int headphoneFilterCount READ headphoneFilterCount NOTIFY changed)
  Q_PROPERTY(double preampDb READ preampDb WRITE setPreampDb NOTIFY changed)
  Q_PROPERTY(double bassBoost READ bassBoost WRITE setBassBoost NOTIFY changed)
  Q_PROPERTY(bool nightCompressionEnabled READ nightCompressionEnabled WRITE setNightCompressionEnabled NOTIFY changed)
  Q_PROPERTY(int loudnessMode READ loudnessMode WRITE setLoudnessMode NOTIFY changed)
  Q_PROPERTY(double stereoWidth READ stereoWidth WRITE setStereoWidth NOTIFY changed)
  Q_PROPERTY(double playbackSpeed READ playbackSpeed WRITE setPlaybackSpeed NOTIFY changed)
  Q_PROPERTY(QString activeFilterSummary READ activeFilterSummary NOTIFY changed)

public:
  explicit AudioFxController(MpvAudioEngine* audioEngine, QObject* parent = nullptr);
  ~AudioFxController() override;

  bool enabled() const { return m_enabled; }
  QString presetId() const { return m_presetId; }
  QVariantList presets() const;
  QVariantList listeningEffects() const;
  QString listeningEffectId() const { return m_listeningEffectId; }
  bool auditioningOriginal() const { return m_auditioningOriginal; }
  void setAuditioningOriginal(bool auditioning);
  QStringList bandLabels() const;
  QVariantList bandGains() const;
  bool parametricEnabled() const { return m_parametricEnabled; }
  QVariantList parametricBands() const { return m_parametricBands; }
  bool headphoneCompensationEnabled() const { return m_headphoneCompensationEnabled; }
  int headphoneFilterCount() const { return int(m_headphoneBands.size()); }
  double preampDb() const { return m_preampDb; }
  double bassBoost() const { return m_bassBoost; }
  bool nightCompressionEnabled() const { return m_nightCompressionEnabled; }
  int loudnessMode() const { return static_cast<int>(m_loudnessMode); }
  double stereoWidth() const { return m_stereoWidth; }
  double playbackSpeed() const { return m_playbackSpeed; }
  QString activeFilterSummary() const;

  void setEnabled(bool enabled);
  void setListeningEffectId(const QString& id);
  void setParametricEnabled(bool enabled);
  void setParametricBands(const QVariantList& bands);
  void setHeadphoneCompensationEnabled(bool enabled);
  void setPreampDb(double gainDb);
  void setBassBoost(double gainDb);
  void setNightCompressionEnabled(bool enabled);
  void setLoudnessMode(int mode);
  void setStereoWidth(double width);
  void setPlaybackSpeed(double speed);
  void applyNow();

  Q_INVOKABLE void setBandGain(int index, double gainDb);
  Q_INVOKABLE void applyPreset(const QString& presetId);
  Q_INVOKABLE void resetAll();
  Q_INVOKABLE QString importAutoEqProfile(const QUrl& url);
  Q_INVOKABLE QString importPortableEqPreset(const QUrl& url);
  Q_INVOKABLE QString exportPortableEqPreset(const QUrl& url, const QString& name) const;

signals:
  void changed();

private:
  std::optional<ReplayGainSelection> updatePlaybackLoudness();
  QString buildMpvAfChain(int sampleRate, int channelCount, int& skippedBands,
                          const std::optional<ReplayGainSelection>& taggedGain,
                          const audioFxDetail::ListeningFilterStages& listeningStages) const;
  void applyFilters();
  void applySpeed();
  void scheduleFilterUpdate();
  void loadSettings();
  void saveSettings() const;
  struct EqSettings {
    const QString& presetId;
    const std::array<double, 10>& bandGains;
    double preampDb;
    const QVariantList& parametricBands;
    bool parametricEnabled;
  };
  EqSettings eqSettings() const;
  QString writeSettings(const QVariantList& headphoneBands, double headphonePreampDb,
                        const EqSettings& eq) const;

  QPointer<MpvAudioEngine> m_audioEngine;
  PlaybackLoudness m_playbackLoudness;
  QTimer m_applyTimer;
  QTimer m_saveTimer;
  bool m_enabled = false;
  bool m_parametricEnabled = false;
  bool m_headphoneCompensationEnabled = false;
  QVariantList m_parametricBands;
  QVariantList m_headphoneBands;
  double m_headphonePreampDb = 0.0;
  bool m_filterChainRejected = false;
  QStringList m_bypassedStages;
  int m_skippedBands = 0;
  QString m_presetId = QStringLiteral("flat");
  QString m_listeningEffectId = QStringLiteral("original");
  bool m_auditioningOriginal = false;
  std::array<double, 10> m_bandGains{};
  double m_preampDb = 0.0;
  double m_bassBoost = 0.0;
  bool m_nightCompressionEnabled = false;
  ReplayGainMode m_loudnessMode = ReplayGainMode::Off;
  double m_stereoWidth = 1.0;
  double m_playbackSpeed = 1.0;
};

} // namespace irisonic
