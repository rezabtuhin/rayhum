#include <QCommandLineParser>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QFont>
#include <QGuiApplication>
#include <QIcon>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QSettings>
#include <QStandardPaths>
#include <QTimer>
#include <QUrl>
#include <clocale>

#include "AppSettings.h"
#include "FileBrowser.h"
#include "LyricsManager.h"
#include "MediaLibrary.h"
#include "MediaVisualsManager.h"
#include "MpvController.h"
#ifdef MPV_HAS_MPRIS
#include "MprisController.h"
#endif
#include "ScreenInhibitor.h"
#include "ScreenshotManager.h"
#include "ThumbnailProvider.h"
#include "WindowHelper.h"

namespace {
// One-time non-destructive migration for users upgrading from dev builds ("mpv-desktop")
// to the released "Rayhum" storage namespace so library, history, liked songs & settings persist.
void migrateLegacyStorageIfNeeded()
{
    // 1. Settings (.conf on Linux, INI/Registry fallback)
    const QSettings newSettings(QStringLiteral("Rayhum"), QStringLiteral("Rayhum"));
    const QSettings oldSettings(QStringLiteral("mpv-desktop"), QStringLiteral("mpv-desktop"));
    const QString newConf = newSettings.fileName();
    const QString oldConf = oldSettings.fileName();
    if (!newConf.isEmpty() && !oldConf.isEmpty() && newConf != oldConf
        && !QFileInfo::exists(newConf) && QFileInfo::exists(oldConf)) {
        QDir().mkpath(QFileInfo(newConf).absolutePath());
        QFile::copy(oldConf, newConf);
    }

    // 2. SQLite library & lyrics cache/prefs
    const QString newDataDir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    const QString genericData = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation);
    if (newDataDir.isEmpty() || genericData.isEmpty()) return;

    const QString legacyDataDir = QDir(genericData).filePath(QStringLiteral("mpv-desktop/mpv"));
    if (QDir::cleanPath(newDataDir) == QDir::cleanPath(legacyDataDir)) return;

    const QString newDb = QDir(newDataDir).filePath(QStringLiteral("library.db"));
    const QString oldDb = QDir(legacyDataDir).filePath(QStringLiteral("library.db"));
    if (!QFileInfo::exists(newDb) && QFileInfo::exists(oldDb)) {
        QDir().mkpath(newDataDir);
        for (const QString &name : {QStringLiteral("library.db"),
                                    QStringLiteral("library.db-wal"),
                                    QStringLiteral("library.db-shm"),
                                    QStringLiteral("lyrics_prefs.json")}) {
            const QString src = QDir(legacyDataDir).filePath(name);
            const QString dst = QDir(newDataDir).filePath(name);
            if (QFileInfo::exists(src) && !QFileInfo::exists(dst)) {
                QFile::copy(src, dst);
            }
        }
        const QDir oldCache(QDir(legacyDataDir).filePath(QStringLiteral("lyrics_cache")));
        if (oldCache.exists()) {
            const QString newCachePath = QDir(newDataDir).filePath(QStringLiteral("lyrics_cache"));
            QDir().mkpath(newCachePath);
            for (const QFileInfo &fi : oldCache.entryInfoList(QDir::Files)) {
                const QString dst = QDir(newCachePath).filePath(fi.fileName());
                if (!QFileInfo::exists(dst)) {
                    QFile::copy(fi.absoluteFilePath(), dst);
                }
            }
        }
    }
}
} // namespace

int main(int argc, char *argv[])
{
    // libmpv Render API integrates cleanly with Qt Quick via the OpenGL scene graph backend.
    // Enable an 8-bit alpha buffer so the frameless window supports genuine glassmorphic translucency & KWin blur.
    QQuickWindow::setGraphicsApi(QSGRendererInterface::OpenGL);
    QQuickWindow::setDefaultAlphaBuffer(true);
    QQuickStyle::setStyle(QStringLiteral("Basic"));

    QGuiApplication app(argc, argv);
    app.setOrganizationName(QStringLiteral("Rayhum"));
    app.setApplicationName(QStringLiteral("Rayhum"));
    app.setApplicationDisplayName(QStringLiteral("Rayhum"));
    app.setApplicationVersion(QStringLiteral(RAYHUM_VERSION));
    app.setDesktopFileName(QStringLiteral("rayhum"));
    app.setWindowIcon(QIcon(QStringLiteral(":/qt/qml/Rayhum/assets/app-icon.png")));
    app.setFont(QFont(QStringLiteral("Inter")));

    migrateLegacyStorageIfNeeded();

    // Mandatory for libmpv: Qt sets locale from environment, but libmpv requires C numeric locale.
    std::setlocale(LC_NUMERIC, "C");

    QCommandLineParser parser;
    parser.setApplicationDescription(QStringLiteral("Rayhum - Desktop media player powered by libmpv"));
    parser.addHelpOption();
    parser.addVersionOption();
    parser.addPositionalArgument(QStringLiteral("media"), QStringLiteral("Media file(s) or URL(s) to play"), QStringLiteral("[media...]"));
    parser.process(app);

    AppSettings settings;
    FileBrowser fileBrowser;
    MediaLibrary library;
    library.restoreSortPreferences(settings.videoSort(), settings.videoSortAsc(),
                                   settings.musicSort(), settings.musicSortAsc());
    MediaVisualsManager mediaVisuals;
    MpvController mpv(settings.savedVolume(), settings.savedMuted());
    LyricsManager lyricsMgr;
#ifdef MPV_HAS_MPRIS
    MprisController mpris(&mpv, &library);
    mpris.setEnabled(settings.mediaControls());
#endif
    ScreenInhibitor screenInhibitor(&mpv);
    ScreenshotManager screenshotMgr(&settings);
    WindowHelper windowHelper;

    QObject::connect(&library, &MediaLibrary::sortChanged, &settings, [&]() {
        settings.setVideoSort(library.videoSort());
        settings.setVideoSortAsc(library.videoSortAsc());
        settings.setMusicSort(library.musicSort());
        settings.setMusicSortAsc(library.musicSortAsc());
    });

    mpv.setResumeEnabled(settings.resumePlayback());
    mpv.setStateLookupCallback([&library](const QString &path) {
        return library.playbackStateFor(path);
    });
    mpv.setSessionQueueLookupCallback([&library]() {
        return library.savedSessionQueue();
    });
    mpv.applyEngineSettings(settings.toVariantMap());
    mpv.applySubtitleSettings(settings.subtitleSettingsMap());

    QObject::connect(&settings, &AppSettings::settingsChanged, &mpv, [&]() {
        mpv.applyEngineSettings(settings.toVariantMap());
#ifdef MPV_HAS_MPRIS
        mpris.setEnabled(settings.mediaControls());
#endif
    });
    QObject::connect(&settings, &AppSettings::subtitleSettingsChanged, &mpv, [&]() {
        mpv.applySubtitleSettings(settings.subtitleSettingsMap());
    });

    QObject::connect(&mpv, &MpvController::volumeChanged, &settings, [&]() {
        settings.saveAudioState(mpv.volume(), mpv.muted());
    });
    QObject::connect(&mpv, &MpvController::mutedChanged, &settings, [&]() {
        settings.saveAudioState(mpv.volume(), mpv.muted());
    });
    QObject::connect(&app, &QCoreApplication::aboutToQuit, &settings, [&]() {
        screenInhibitor.releaseNow();
        mpv.flushPlaybackState();
        settings.saveAudioState(mpv.volume(), mpv.muted());
        settings.sync();
    });

    QObject::connect(&mpv, &MpvController::playbackProgress,
                     &library, &MediaLibrary::recordProgress);
    QObject::connect(&mpv, &MpvController::playbackProgressCheckpoint,
                     &library, &MediaLibrary::saveProgressCheckpointAsync);
    QTimer pauseLibraryRefreshTimer;
    pauseLibraryRefreshTimer.setSingleShot(true);
    pauseLibraryRefreshTimer.setInterval(450);
    QObject::connect(&pauseLibraryRefreshTimer, &QTimer::timeout, &library, [&]() {
        if (mpv.paused()) library.refreshLibraryModelsIfDirty();
    });
    QObject::connect(&mpv, &MpvController::pausedChanged, &library, [&]() {
        if (mpv.paused()) {
            pauseLibraryRefreshTimer.start();
        } else {
            pauseLibraryRefreshTimer.stop();
        }
    });
    QObject::connect(&mpv, &MpvController::idleActiveChanged, &library, [&]() {
        if (mpv.idleActive()) library.refreshLibraryModelsIfDirty();
    });
    QObject::connect(&mpv, &MpvController::audioPlayCounted,
                     &library, &MediaLibrary::incrementPlayCount);
    QObject::connect(&mpv, &MpvController::playbackStateUpdated,
                     &library, &MediaLibrary::savePlaybackState);
    QObject::connect(&mpv, &MpvController::sessionQueueUpdated,
                     &library, &MediaLibrary::saveSessionQueue);
    QObject::connect(&mpv, &MpvController::screenshotFrameCaptured,
                     &screenshotMgr, &ScreenshotManager::setCapturedImage);

    QQmlApplicationEngine engine;
    windowHelper.attachEngine(&engine);
    engine.addImageProvider(QStringLiteral("thumb"), new ThumbnailProvider(ThumbnailProvider::CardThumb));
    engine.addImageProvider(QStringLiteral("preview"), new ThumbnailProvider(ThumbnailProvider::SeekPreview));
    engine.addImageProvider(QStringLiteral("screenshot"), new ScreenshotImageProvider(&screenshotMgr));

    engine.rootContext()->setContextProperty(QStringLiteral("mpv"), &mpv);
    engine.rootContext()->setContextProperty(QStringLiteral("lyricsMgr"), &lyricsMgr);
    engine.rootContext()->setContextProperty(QStringLiteral("mediaLib"), &library);
    engine.rootContext()->setContextProperty(QStringLiteral("mediaVisuals"), &mediaVisuals);
    engine.rootContext()->setContextProperty(QStringLiteral("appSettings"), &settings);
    engine.rootContext()->setContextProperty(QStringLiteral("fileBrowser"), &fileBrowser);
    engine.rootContext()->setContextProperty(QStringLiteral("screenshotMgr"), &screenshotMgr);
    engine.rootContext()->setContextProperty(QStringLiteral("windowHelper"), &windowHelper);

    const QStringList cliFiles = parser.positionalArguments();
    QStringList resolvedInputs;
    for (const QString &arg : cliFiles) {
        if (arg.contains(QStringLiteral("://"))) {
            resolvedInputs.append(arg);
        } else {
            resolvedInputs.append(QFileInfo(arg).absoluteFilePath());
        }
    }
    engine.rootContext()->setContextProperty(QStringLiteral("startupFiles"), resolvedInputs);

    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed,
                     &app, []() { QCoreApplication::exit(EXIT_FAILURE); },
                     Qt::QueuedConnection);

    engine.loadFromModule(QStringLiteral("Rayhum"), QStringLiteral("Main"));

    if (!engine.rootObjects().isEmpty()) {
        if (auto *win = qobject_cast<QQuickWindow *>(engine.rootObjects().first())) {
            windowHelper.attachWindow(win, &mpv);
            screenInhibitor.attachWindow(win);
#ifdef MPV_HAS_MPRIS
            mpris.attachWindow(win, &windowHelper);
#endif
        }
    }

    return app.exec();
}
