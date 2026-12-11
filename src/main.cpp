#include "controller.h"
#include "covercache.h"
#include "player.h"

#include <QApplication>
#include <QCommandLineParser>
#include <QDir>
#include <QFileInfo>
#include <QLockFile>
#include <QMessageBox>
#include <QNetworkProxyFactory>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickWindow>
#include <QSGRendererInterface>
#include <QTemporaryDir>

int main(int argc, char *argv[]) {
    QApplication application(argc, argv);
    application.setApplicationName(QStringLiteral("Anime Player"));
    application.setOrganizationName(QStringLiteral("AnimePlayer"));
    application.setApplicationVersion(QStringLiteral(ANIMEPLAYER_VERSION));
    QNetworkProxyFactory::setUseSystemConfiguration(true);
    QQuickWindow::setGraphicsApi(QSGRendererInterface::OpenGL);
    QCommandLineParser arguments;
    arguments.addHelpOption();
    arguments.addVersionOption();
    const QCommandLineOption smokeTest(QStringLiteral("smoke-test"), QStringLiteral("Verify GUI startup and exit."));
    const QCommandLineOption smokeVideo(QStringLiteral("smoke-video"), QStringLiteral("Verify playback of a local video."),
                                        QStringLiteral("path"));
    const QCommandLineOption smokeCatalog(QStringLiteral("smoke-catalog"), QStringLiteral("Verify the live Bangumi calendar."));
    const QCommandLineOption smokeDiscovery(QStringLiteral("smoke-discovery"), QStringLiteral("Verify the live calendar and featured shelf."));
    arguments.addOption(smokeTest);
    arguments.addOption(smokeVideo);
    arguments.addOption(smokeCatalog);
    arguments.addOption(smokeDiscovery);
    arguments.process(application);
    const bool needsFeatured = arguments.isSet(smokeDiscovery);
    const bool checkingCatalog = needsFeatured || arguments.isSet(smokeCatalog);
    const bool testing = arguments.isSet(smokeTest) || arguments.isSet(smokeVideo) || checkingCatalog;
    std::unique_ptr<QTemporaryDir> scratch;
    auto portableRoot = QDir(QCoreApplication::applicationDirPath());
    if (QFileInfo(portableRoot.filePath(QStringLiteral("portable-root"))).isFile()) portableRoot.cdUp();
    auto directory = qEnvironmentVariable("ANIMEPLAYER_DATA_DIR", portableRoot.filePath(QStringLiteral("Local Data")));
    if (testing) {
        scratch = std::make_unique<QTemporaryDir>(portableRoot.filePath(QStringLiteral(".anime-smoke-XXXXXX")));
        if (!scratch->isValid()) return 2;
        directory = scratch->path();
    }
    const auto startupError = [testing](const QString &text) {
        qCritical().noquote() << text;
        if (!testing) QMessageBox::critical(nullptr, QStringLiteral("Anime Player"), text);
        return 2;
    };
    if (directory.isEmpty() || !QDir().mkpath(directory)) return startupError(QStringLiteral("无法创建应用数据目录"));
    directory = QDir(directory).canonicalPath();
    QLockFile lock(QDir(directory).filePath(QStringLiteral("application.lock")));
    if (!lock.tryLock()) return startupError(QStringLiteral("另一个 Anime Player 可能正在运行"));

    const auto cache = QDir(QDir(directory).filePath(QStringLiteral("cache")));
    if (!QDir().mkpath(cache.filePath(QStringLiteral("mpv"))) || !QDir().mkpath(cache.filePath(QStringLiteral("qml"))))
        return startupError(QStringLiteral("无法创建应用缓存目录"));
    qputenv("QML_DISK_CACHE_PATH", cache.filePath(QStringLiteral("qml")).toUtf8());
    qputenv("MPV_HOME", cache.filePath(QStringLiteral("mpv")).toUtf8());
    qputenv("QT_DISABLE_SHADER_DISK_CACHE", "1");
    qputenv("QSG_RHI_DISABLE_DISK_CACHE", "1");

    Player playback;
    Controller controller(directory, &playback, !testing);
    if (!controller.storageError().isEmpty()) return startupError(controller.storageError());
    qmlRegisterType<VideoSurface>("Anime.Player", 1, 0, "VideoSurface");
    qmlRegisterType<DanmakuOverlay>("Anime.Player", 1, 0, "DanmakuOverlay");
    QQmlApplicationEngine engine;
    auto *coverCache = new CoverCache(cache.filePath(QStringLiteral("covers")));
    engine.addImageProvider(QStringLiteral("covers"), coverCache);
    controller.setCoverCache(coverCache);
    engine.rootContext()->setContextProperty(QStringLiteral("app"), &controller);
    engine.rootContext()->setContextProperty(QStringLiteral("playback"), &playback);
    engine.rootContext()->setContextProperty(QStringLiteral("smokeMode"), testing);
    engine.rootContext()->setContextProperty(QStringLiteral("appearanceSettingsUrl"),
        QUrl::fromLocalFile(QDir(directory).filePath(QStringLiteral("appearance.ini"))));
    engine.loadFromModule(QStringLiteral("Anime.Player"), QStringLiteral("Main"));
    if (engine.rootObjects().isEmpty()) return startupError(QStringLiteral("无法加载主界面"));
    auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
    if (!window) return startupError(QStringLiteral("主窗口类型错误"));
    if (!testing) controller.setWindow(window);
    if (testing) {
        const QString video = arguments.value(smokeVideo);
        QTimer::singleShot(20000, &application, [&] {
            if (needsFeatured) qCritical().noquote() << controller.featuredStatus();
            application.exit(3);
        });
        if (checkingCatalog) {
            const auto ready = [&] {
                if (controller.loading()) return;
                if (controller.catalog().isEmpty()) {
                    application.exit(startupError(controller.notice()));
                    return;
                }
                if (needsFeatured) {
                    if (controller.featured().isEmpty()) return;
                    QStringList ids;
                    for (const auto &value : controller.featured())
                        ids.append(value.toMap().value("id").toString());
                    qInfo().noquote() << "Featured IDs:" << ids.join(u',');
                }
                application.exit(0);
            };
            QObject::connect(&controller, &Controller::catalogChanged, &application, ready);
            if (needsFeatured) QObject::connect(&controller, &Controller::featuredChanged, &application, ready);
            QTimer::singleShot(0, &controller, [&controller] { controller.showCalendar(false); });
        } else if (video.isEmpty()) {
            QObject::connect(window, &QQuickWindow::frameSwapped, &application, [&application] { application.exit(0); },
                             Qt::SingleShotConnection);
        } else {
            const QFileInfo sample(video);
            if (!sample.isFile()) return startupError(QStringLiteral("未找到测试视频"));
            window->setProperty("route", QStringLiteral("player"));
            QObject::connect(&playback, &Player::positionChanged, &application, [&] {
                if (playback.ready() && playback.position() >= 0.2) {
                    playback.stop();
                    application.exit(0);
                }
            });
            QObject::connect(&playback, &Player::errorChanged, &application, [&] {
                if (!playback.error().isEmpty()) application.exit(startupError(playback.error()));
            });
            QTimer::singleShot(300, &application, [&playback, sample] { playback.open(QUrl::fromLocalFile(sample.absoluteFilePath())); });
        }
    }
    return application.exec();
}
