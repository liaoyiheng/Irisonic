#pragma once

#include "TrackPlaybackResolver.h"

#include <QFileInfo>
#include <QNetworkAccessManager>
#include <QVariantList>

#include <memory>

namespace irisonic {

class MediaCacheDownloadService : public QObject {
  Q_OBJECT
  Q_PROPERTY(QString downloadDir READ downloadDir WRITE setDownloadDir NOTIFY settingsChanged)
  Q_PROPERTY(QString preferredDownloadQuality READ preferredDownloadQuality WRITE setPreferredDownloadQuality NOTIFY settingsChanged)
  Q_PROPERTY(bool audioCacheEnabled READ audioCacheEnabled WRITE setAudioCacheEnabled NOTIFY settingsChanged)
  Q_PROPERTY(int cacheMaxMb READ cacheMaxMb WRITE setCacheMaxMb NOTIFY settingsChanged)
  Q_PROPERTY(qint64 cacheSizeBytes READ cacheSizeBytes NOTIFY cacheStatsChanged)
  Q_PROPERTY(int cachedTrackCount READ cachedTrackCount NOTIFY cacheStatsChanged)
  Q_PROPERTY(QVariantList downloadTasks READ downloadTasks NOTIFY downloadsChanged)
  Q_PROPERTY(int activeDownloadCount READ activeDownloadCount NOTIFY downloadsChanged)
  Q_PROPERTY(int completedDownloadCount READ completedDownloadCount NOTIFY downloadsChanged)

public:
  explicit MediaCacheDownloadService(MusicSdkService* sdk, UserApiService* userApi, QObject* parent = nullptr);
  ~MediaCacheDownloadService() override;

  QString downloadDir() const { return m_downloadDir; }
  void setDownloadDir(const QString& directory);
  QString preferredDownloadQuality() const { return m_preferredQuality; }
  void setPreferredDownloadQuality(const QString& quality);
  bool audioCacheEnabled() const { return m_cacheEnabled; }
  void setAudioCacheEnabled(bool enabled);
  int cacheMaxMb() const { return m_cacheMaxMb; }
  void setCacheMaxMb(int mb);
  qint64 cacheSizeBytes() const { return m_cacheBytes; }
  int cachedTrackCount() const { return m_cacheCount; }
  QVariantList downloadTasks() const;
  int activeDownloadCount() const;
  int completedDownloadCount() const;

  Q_INVOKABLE void enqueueDownload(const QVariantMap& trackMap, const QString& qualityOverride = QString());
  Q_INVOKABLE void cancelDownload(const QString& taskId);
  Q_INVOKABLE void retryDownload(const QString& taskId);
  Q_INVOKABLE void removeDownloadRecord(const QString& taskId);
  Q_INVOKABLE void clearCompletedDownloads();
  Q_INVOKABLE void clearAudioCache();
  Q_INVOKABLE void openDownloadFolder();
  Q_INVOKABLE void openFileLocation(const QString& filePath);
  Q_INVOKABLE QString trackDownloadState(const QString& source, const QString& trackId) const;
  Q_INVOKABLE bool isTrackCached(const QString& source, const QString& trackId) const;
  Q_INVOKABLE QString formatBytes(qint64 bytes) const;

  QString cachedAudioPath(const QString& source, const QString& trackId) const;
  void cacheTrackUrlInBackground(const MusicTrack& track, const QString& url, const QString& quality);

signals:
  void settingsChanged();
  void cacheStatsChanged();
  void downloadsChanged();
  void statusNotice(const QString& message, bool isError);

private:
  enum class State { Queued, Resolving, Downloading, Completed, Failed, Canceled };
  struct Task {
    QString id;
    MusicTrack track;
    QString requestedQuality;
    QString quality;
    State state = State::Queued;
    qint64 received = 0;
    qint64 total = 0;
    QString path;
    QString error;
  };
  enum class Channel { Download, Cache };
  struct Transfer;
  struct CacheRequest { QString stem; QString url; QString quality; };

  static QString stateName(State state);
  static bool isActive(const Task& task);
  qsizetype taskIndex(const QString& id) const;
  void startNextDownload();
  void finishDownload(const QString& id, State state, const QString& path = {}, const QString& error = {});
  void changeDownloads();
  void load();
  void changeSettings();
  QFileInfo findCached(const QString& id, int minQuality = 0) const;
  void updateCacheStats(bool evict);
  void startNextCache();
  std::unique_ptr<Transfer>& transfer(Channel channel);
  void startTransfer(Channel channel, const QString& url, const QString& stem, const QString& quality);
  void readTransfer(Channel channel, bool reportProgress);
  void finishTransfer(Channel channel);
  void stopTransfer(Channel channel);

  QNetworkAccessManager m_network;
  TrackPlaybackResolver m_resolver;
  QList<Task> m_tasks;
  QString m_activeId;
  std::unique_ptr<Transfer> m_download;
  std::unique_ptr<Transfer> m_cache;
  QList<CacheRequest> m_pendingCache;
  QString m_downloadDir;
  QString m_preferredQuality = QStringLiteral("320k");
  bool m_cacheEnabled = true;
  int m_cacheMaxMb = 512;
  qint64 m_cacheBytes = 0;
  int m_cacheCount = 0;
};

} // namespace irisonic
