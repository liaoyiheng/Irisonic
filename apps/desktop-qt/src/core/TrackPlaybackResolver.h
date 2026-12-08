#pragma once

#include "MusicModels.h"

#include <QObject>
#include <QString>
#include <QStringList>
#include <QVector>

#include <functional>

namespace irisonic {

class MusicSdkService;
class UserApiService;

struct PlaybackResolveResult {
  QString url;
  QString resolvedSource;
  QString resolvedQuality;
  bool fallbackUsed = false;
  QString error;
};

class TrackPlaybackResolver : public QObject {
public:
  using StatusCallback = std::function<void(const QString& statusText)>;
  using DoneCallback = std::function<void(const PlaybackResolveResult& result)>;

  TrackPlaybackResolver(MusicSdkService* sdk, UserApiService* userApi, QObject* parent = nullptr);

  void resolve(const MusicTrack& track, const QString& preferredQuality,
               StatusCallback onStatus, DoneCallback onDone);
  void cancelPending();

  static QString formatFriendlyError(const QString& rawError, bool afterFallback = false);
  static QString sourceDisplayName(const QString& source);

private:
  void tryQualitiesOnTrack(quint64 gen, const MusicTrack& track, const QStringList& qualities,
                           qsizetype index, bool isFallback, DoneCallback onDone);
  void beginCrossSourceFallback(quint64 gen, const MusicTrack& original,
                                const QString& preferredQuality, const QString& primaryError,
                                StatusCallback onStatus, DoneCallback onDone);
  void tryAlternateCandidates(quint64 gen, const QVector<MusicTrack>& candidates, int idx,
                              const QString& preferredQuality, const QString& primaryError,
                              StatusCallback onStatus, DoneCallback onDone);

  QStringList candidateQualities(const MusicTrack& track, const QString& preferred) const;
  static bool isTerminalSourceError(const QString& err);
  static QVector<MusicTrack> rankAlternates(const MusicTrack& original,
                                            const QVector<MusicTrack>& searchResults,
                                            const UserApiService* userApi);

  MusicSdkService* m_sdk = nullptr;
  UserApiService* m_userApi = nullptr;
  quint64 m_generation = 0;
};

} // namespace irisonic
