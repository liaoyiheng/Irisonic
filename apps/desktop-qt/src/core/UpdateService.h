#pragma once

#include <QCryptographicHash>
#include <QFile>
#include <QNetworkAccessManager>

#include <memory>

class QTemporaryDir;

namespace irisonic {

class UpdateService final : public QObject {
  Q_OBJECT
  Q_PROPERTY(bool supported READ supported CONSTANT)
  Q_PROPERTY(bool checking READ checking NOTIFY statusChanged)
  Q_PROPERTY(bool downloading READ downloading NOTIFY statusChanged)
  Q_PROPERTY(bool available READ available NOTIFY statusChanged)
  Q_PROPERTY(bool ready READ ready NOTIFY statusChanged)
  Q_PROPERTY(bool verifying READ verifying NOTIFY statusChanged)
  Q_PROPERTY(bool manualFallback READ manualFallback NOTIFY statusChanged)
  Q_PROPERTY(bool manualDownloadInFolder READ manualDownloadInFolder NOTIFY statusChanged)
  Q_PROPERTY(QString version READ version NOTIFY statusChanged)
  Q_PROPERTY(QString notes READ notes NOTIFY statusChanged)
  Q_PROPERTY(QString message READ message NOTIFY statusChanged)
  Q_PROPERTY(qreal progress READ progress NOTIFY progressChanged)

public:
  explicit UpdateService(QObject* parent = nullptr);
  ~UpdateService() override;

  bool supported() const;
  bool checking() const { return m_state == State::Checking; }
  bool downloading() const { return m_state == State::Downloading; }
  bool available() const { return m_state == State::Available; }
  bool ready() const { return m_state == State::Ready; }
  bool verifying() const { return m_state == State::Verifying; }
  bool manualFallback() const { return m_state == State::ManualFallback; }
  bool manualDownloadInFolder() const { return manualFallback() && m_downloadDir != nullptr; }
  QString version() const { return m_version; }
  QString notes() const { return m_notes; }
  QString message() const { return m_message; }
  qreal progress() const;

  void scheduleStartupCheck();
  Q_INVOKABLE void check();
  Q_INVOKABLE void download();
  Q_INVOKABLE void cancelDownload();
  Q_INVOKABLE void install();
  Q_INVOKABLE void openManualDownload();

signals:
  void statusChanged();
  void progressChanged();
  void startupUpdateAvailable();

private:
  enum class State { Idle, Checking, Available, Downloading, Verifying, Ready, ManualFallback, Launching };

  void startCheck(bool startup);
  void finishCheck(QNetworkReply* reply, bool startup);
  bool consumeDownload();
  void finishDownload();
  void verifyDownload();
  QString packageUrl() const;
  void useManualFallback(const QString& message);
  void discardDownload(const QString& message);
  void releaseDownloadReply();
  void setStatus(State state, const QString& message = {});

  State m_state = State::Idle;
  bool m_checkStarted = false;
  QString m_version;
  QString m_notes;
  QString m_filename;
  QByteArray m_expectedHash;
  qint64 m_expectedSize = 0;
  qint64 m_downloaded = 0;
  QString m_message;

  std::shared_ptr<QTemporaryDir> m_downloadDir;
  QFile m_installer;
  QCryptographicHash m_hash{QCryptographicHash::Sha256};
  QNetworkAccessManager m_network;
  QNetworkReply* m_downloadReply = nullptr;
};

} // namespace irisonic
