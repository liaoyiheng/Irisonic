#pragma once

#include "MusicModels.h"
#include "QjsWorker.h"

#include <QHash>
#include <QObject>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>
#include <QVector>

#include <atomic>
#include <functional>
#include <memory>

class QTimer;

namespace irisonic {

class MusicSdkService : public QObject {
  Q_OBJECT
public:
  using InitCallback = std::function<void(bool ok, const QString& error)>;
  using TracksCallback = std::function<void(const QVector<MusicTrack>& tracks, const QString& error)>;
  using HotSearchCallback = std::function<void(const QStringList& keywords, const QString& error)>;
  using LeaderboardsCallback = std::function<void(const QVariantList& boards, const QString& error)>;
  using LyricCallback = std::function<void(const QVariantMap& lyricData, const QString& error)>;
  using PicCallback = std::function<void(const QString& picUrl, const QString& error)>;
  using MapCallback = std::function<void(const QVariantMap& data, const QString& error)>;
  using JsonCallback = std::function<void(bool ok, const QVariant& decoded, const QString& error)>;

  explicit MusicSdkService(QObject* parent = nullptr);
  ~MusicSdkService() override;

  void initialize(InitCallback cb = nullptr);
  bool isReady() const { return m_ready.load(); }

  void dispatchJson(const QString& action, const QVariantMap& params, int timeoutMs, JsonCallback cb);

  void searchMusic(const QString& source, const QString& keyword, int page, int limit,
                   TracksCallback cb);
  void hotSearch(const QString& source, HotSearchCallback cb);
  void getLeaderboards(const QString& source, LeaderboardsCallback cb);
  void getLeaderboardDetail(const QString& source, const QString& bangId, int page,
                            TracksCallback cb);
  void getLyric(const MusicTrack& track, LyricCallback cb);
  void getPic(const MusicTrack& track, PicCallback cb);
  void resolveCover(const MusicTrack& track, std::function<void(const QString& picUrl)> cb);
  void toOldMusicInfo(const MusicTrack& track, MapCallback cb);

  static QVariantMap trackToSdkMusicInfo(const MusicTrack& track);
  static QVariantMap toLegacyMusicInfo(const MusicTrack& track);
  static QVariantMap coerceLegacyNumericIds(QVariantMap oldInfo, const QString& source);
  static QStringList onlineSources();

signals:
  void readyChanged(bool ready);

private:
  using RawCallback = std::function<void(bool ok, const QString& payloadOrError)>;

  struct PendingTask {
    RawCallback callback;
    QTimer* timer = nullptr;
  };

  void finishInit(bool ok, const QString& error);
  void dispatchRaw(const QString& action, const QVariantMap& params, int timeoutMs, RawCallback cb);
  QString handleHostOp(const QString& op, const QString& payload, QString* errorOut);
  QString handleSetTimeout(const QString& payload);
  QString handleHttpStart(const QString& payload);
  void deliverHttpSuccess(quint64 expectedGen, const QString& reqId, bool binary,
                          const QjsHttpReply& reply);
  void deliverHttpFailure(quint64 expectedGen, const QString& reqId, const QString& message);
  void completeTaskOnWorker(const QString& taskId, bool ok, const QString& data);
  void searchMusicAggregated(const QString& keyword, int page, int limit, TracksCallback cb);
  void hotSearchAggregated(HotSearchCallback cb);
  void getLeaderboardsAggregated(LeaderboardsCallback cb);

  static int deadlineForAction(const QString& action);
  static QString sdkShimJs();

  std::unique_ptr<QjsWorker> m_worker;
  std::atomic<bool> m_ready{false};
  bool m_initializing = false;
  QVector<InitCallback> m_initWaiters;

  // Worker-thread-only state:
  quint64 m_taskSeq = 0;
  QHash<QString, PendingTask> m_pendingTasks;
};

} // namespace irisonic
