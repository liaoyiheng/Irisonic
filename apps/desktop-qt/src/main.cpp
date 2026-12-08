#include "app/AppController.h"
#include "app/BrowseController.h"
#include "core/AudioFxController.h"
#include "core/CloudService.h"
#include "core/CoverImageProvider.h"
#include "core/LibraryStore.h"
#include "core/MediaCacheDownloadService.h"
#include "core/RenderCapability.h"
#include "core/UpdateService.h"
#include "platform/WinFramelessHelper.h"
#include "platform/WinSingleInstance.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QFont>
#include <QFontDatabase>
#include <QApplication>
#include <QMenu>
#include <QSystemTrayIcon>
#include <QIcon>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QTextStream>
#include <QUrl>

namespace {

QFile* gLogFile = nullptr;

void fileMessageHandler(QtMsgType type, const QMessageLogContext&, const QString& msg) {
  const char* level = "INFO";
  switch (type) {
    case QtDebugMsg: level = "DEBUG"; break;
    case QtInfoMsg: level = "INFO"; break;
    case QtWarningMsg: level = "WARN"; break;
    case QtCriticalMsg: level = "ERROR"; break;
    case QtFatalMsg: level = "FATAL"; break;
  }
  const QString line = QStringLiteral("[%1] [%2] %3\n")
                           .arg(QDateTime::currentDateTime().toString(Qt::ISODateWithMs),
                                QString::fromLatin1(level), msg);
  if (gLogFile && gLogFile->isOpen()) {
    QTextStream ts(gLogFile);
    ts << line;
    ts.flush();
  }
  fprintf(stderr, "%s", line.toUtf8().constData());
  fflush(stderr);
  if (type == QtFatalMsg) abort();
}

void setupOptionalFileLogging() {
  const QString logPath = qEnvironmentVariable("IRISONIC_LOG_FILE").trimmed();
  if (logPath.isEmpty()) return;
  auto* file = new QFile(logPath);
  if (file->open(QIODevice::WriteOnly | QIODevice::Append | QIODevice::Text)) {
    gLogFile = file;
    qInstallMessageHandler(fileMessageHandler);
  } else {
    delete file;
  }
}

QString configureTypography(QGuiApplication& app) {
  const QStringList installed = QFontDatabase::families();
  const QStringList preferredCjk = {
      QStringLiteral("PingFang SC"),
      QStringLiteral("HarmonyOS Sans SC"),
      QStringLiteral("MiSans"),
      QStringLiteral("Microsoft YaHei UI"),
      QStringLiteral("Microsoft YaHei"),
  };
  QString chosen = QStringLiteral("Microsoft YaHei UI");
  for (const QString& family : preferredCjk) {
    if (installed.contains(family, Qt::CaseInsensitive)) {
      chosen = family;
      break;
    }
  }
  const QStringList fallbackChain = {chosen, QStringLiteral("Microsoft YaHei UI"), QStringLiteral("Segoe UI Emoji")};
  QFont::insertSubstitutions(QStringLiteral("Segoe UI Variable Display"), fallbackChain);
  QFont::insertSubstitutions(QStringLiteral("Segoe UI"), fallbackChain);
  QFont::insertSubstitutions(
      chosen, {QStringLiteral("Segoe UI Variable Text"), QStringLiteral("Segoe UI"),
               QStringLiteral("Microsoft YaHei UI"), QStringLiteral("Segoe UI Emoji")});

  QFont baseFont(chosen);
  baseFont.setFamilies({chosen, QStringLiteral("Segoe UI Variable Text"), QStringLiteral("Segoe UI"),
                        QStringLiteral("Microsoft YaHei UI"), QStringLiteral("Segoe UI Emoji")});
  baseFont.setWeight(QFont::Normal);
  baseFont.setHintingPreference(QFont::PreferFullHinting);
  baseFont.setStyleStrategy(QFont::PreferAntialias);
  app.setFont(baseFont);
  return chosen;
}

void applyWindowIcon(QGuiApplication& app) {
  const QString assetsDir = QCoreApplication::applicationDirPath() + QStringLiteral("/assets");
  const QString icoPath = assetsDir + QStringLiteral("/irisonic.ico");
  if (QFile::exists(icoPath)) {
    app.setWindowIcon(QIcon(icoPath));
    return;
  }
  const QString pngPath = assetsDir + QStringLiteral("/brand_icon_dark_256.png");
  if (QFile::exists(pngPath)) {
    app.setWindowIcon(QIcon(pngPath));
  }
}

} // namespace

int main(int argc, char* argv[]) {
  QApplication app(argc, argv);
  app.setApplicationName(QStringLiteral("Irisonic"));
  app.setOrganizationName(QStringLiteral("Irisonic"));
  app.setApplicationDisplayName(QStringLiteral("Irisonic"));
#ifdef IRISONIC_APP_VERSION
  app.setApplicationVersion(QStringLiteral(IRISONIC_APP_VERSION));
#endif

  irisonic::WinSingleInstance singleInstance;
  if (!singleInstance.tryLock()) {
    irisonic::WinSingleInstance::focusExistingWindow(QStringLiteral("Irisonic"));
    return 0;
  }

  setupOptionalFileLogging();
  const QString uiFontFamily = configureTypography(app);
  applyWindowIcon(app);
  QQuickStyle::setStyle(QStringLiteral("Basic"));
  QQuickWindow::setTextRenderType(QQuickWindow::NativeTextRendering);

  const QString assetsDir = QCoreApplication::applicationDirPath() + QStringLiteral("/assets");
  const QString brandDarkUrl = QFile::exists(assetsDir + QStringLiteral("/brand_icon_dark_256.png"))
                                   ? QUrl::fromLocalFile(assetsDir + QStringLiteral("/brand_icon_dark_256.png")).toString()
                                   : QString();
  const QString brandLightUrl = QFile::exists(assetsDir + QStringLiteral("/brand_icon_light_256.png"))
                                    ? QUrl::fromLocalFile(assetsDir + QStringLiteral("/brand_icon_light_256.png")).toString()
                                    : brandDarkUrl;

  irisonic::RenderCapability renderCapability;
  irisonic::LibraryStore libraryStore;
  irisonic::AppController appController(&renderCapability, &libraryStore);
  irisonic::MediaCacheDownloadService mediaCacheService(appController.sdkService(), appController.userApiService());
  appController.setMediaCacheService(&mediaCacheService);
  QObject::connect(&mediaCacheService, &irisonic::MediaCacheDownloadService::statusNotice,
                   &appController, &irisonic::AppController::notifyBanner);
  QObject::connect(&app, &QCoreApplication::aboutToQuit, &appController,
                   &irisonic::AppController::flushPlaybackSession);
  irisonic::AudioFxController audioFxController(appController.audioEngine());
  audioFxController.applyNow();
  irisonic::BrowseController browseController(&appController, &libraryStore);
  irisonic::CloudService cloudService(&libraryStore, &appController, appController.userApiService());
  QObject::connect(&cloudService, &irisonic::CloudService::statusNotice,
                   &appController, &irisonic::AppController::notifyBanner);

  irisonic::UpdateService updateService;
  QObject::connect(&updateService, &irisonic::UpdateService::startupUpdateAvailable,
                   &appController, [&appController, &updateService] {
                     appController.notifyBanner(updateService.message() + QObject::tr("，可在关于页面查看"));
                   });

  QQmlApplicationEngine engine;
  QMenu trayMenu;
  QSystemTrayIcon shareTray(app.windowIcon());
  const bool trayAvailable = QSystemTrayIcon::isSystemTrayAvailable() && !shareTray.icon().isNull();
  engine.rootContext()->setContextProperty(QStringLiteral("systemTrayAvailable"), trayAvailable);
  engine.rootContext()->setContextProperty(QStringLiteral("updateService"), &updateService);
  engine.addImageProvider(QStringLiteral("cover"), new irisonic::CoverImageProvider());
  engine.rootContext()->setContextProperty(QStringLiteral("appVersion"), app.applicationVersion());
  engine.rootContext()->setContextProperty(QStringLiteral("appFontFamily"), uiFontFamily);
  engine.rootContext()->setContextProperty(QStringLiteral("brandIconDarkUrl"), brandDarkUrl);
  engine.rootContext()->setContextProperty(QStringLiteral("brandIconLightUrl"), brandLightUrl);
  engine.rootContext()->setContextProperty(QStringLiteral("renderCapability"), &renderCapability);
  engine.rootContext()->setContextProperty(QStringLiteral("libraryStore"), &libraryStore);
  engine.rootContext()->setContextProperty(QStringLiteral("appController"), &appController);
  engine.rootContext()->setContextProperty(QStringLiteral("mediaCacheService"), &mediaCacheService);
  engine.rootContext()->setContextProperty(QStringLiteral("audioFxController"), &audioFxController);
  engine.rootContext()->setContextProperty(QStringLiteral("browseController"), &browseController);
  engine.rootContext()->setContextProperty(QStringLiteral("cloudService"), &cloudService);

  QObject::connect(
      &engine, &QQmlApplicationEngine::objectCreationFailed, &app,
      [](const QUrl& url) {
        qCritical().noquote() << "Failed to load QML module root:" << url.toString();
        QCoreApplication::exit(-1);
      },
      Qt::QueuedConnection);

  engine.loadFromModule(QStringLiteral("Irisonic"), QStringLiteral("Main"));
  if (engine.rootObjects().isEmpty()) {
    qCritical() << "QQmlApplicationEngine produced no root objects for Irisonic/Main";
    return -1;
  }

  QString notifiedShareId;
  auto* root = engine.rootObjects().constFirst();
  if (trayAvailable) {
    const auto restore = [root] { QMetaObject::invokeMethod(root, "restoreFromTray"); };
    trayMenu.addAction(QObject::tr("打开 Irisonic"), root, restore);
    trayMenu.addSeparator();
    trayMenu.addAction(QObject::tr("退出 Irisonic"), &app, [] { QCoreApplication::exit(0); });
    shareTray.setContextMenu(&trayMenu);
    shareTray.setToolTip(QStringLiteral("Irisonic"));
    QObject::connect(&shareTray, &QSystemTrayIcon::activated, root,
                     [restore](QSystemTrayIcon::ActivationReason reason) {
                       if (reason == QSystemTrayIcon::Trigger) restore();
                     });
    shareTray.show();
  }
  QObject::connect(&cloudService, &irisonic::CloudService::shareNotificationRequested, &shareTray,
                   [&shareTray, &notifiedShareId](const QString& shareId, const QString& title) {
                     if (shareId.isEmpty() || shareId == notifiedShareId) return;
                     notifiedShareId = shareId;
                     shareTray.showMessage(QObject::tr("收到音乐分享"), title);
                   });
  QObject::connect(&shareTray, &QSystemTrayIcon::messageClicked, root, [root, &notifiedShareId] {
    QMetaObject::invokeMethod(root, "openShareNotification", Q_ARG(QVariant, QVariant(notifiedShareId)));
  });

  irisonic::WinFramelessHelper framelessHelper;
  if (auto* mainWindow = qobject_cast<QQuickWindow*>(engine.rootObjects().constFirst())) {
    framelessHelper.attach(mainWindow);
    framelessHelper.setDarkMode(appController.darkMode());
    QObject::connect(&appController, &irisonic::AppController::darkModeChanged, &framelessHelper,
                     [&framelessHelper, &appController]() {
                       framelessHelper.setDarkMode(appController.darkMode());
                     });
  }

  updateService.scheduleStartupCheck();
  const int rc = app.exec();
  if (gLogFile) {
    qInstallMessageHandler(nullptr);
    gLogFile->close();
    delete gLogFile;
    gLogFile = nullptr;
  }
  return rc;
}
