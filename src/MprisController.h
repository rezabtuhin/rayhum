#pragma once

#include <QDBusAbstractAdaptor>
#include <QDBusObjectPath>
#include <QElapsedTimer>
#include <QObject>
#include <QPointer>
#include <QString>
#include <QStringList>
#include <QVariantMap>
#include <cstdint>

class MediaLibrary;
class MpvController;
class QQuickWindow;
class WindowHelper;
class MprisController;

class MprisRootAdaptor : public QDBusAbstractAdaptor {
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.mpris.MediaPlayer2")

    Q_PROPERTY(bool CanQuit READ canQuit)
    Q_PROPERTY(bool CanRaise READ canRaise)
    Q_PROPERTY(bool CanSetFullscreen READ canSetFullscreen)
    Q_PROPERTY(bool Fullscreen READ fullscreen WRITE setFullscreen)
    Q_PROPERTY(bool HasTrackList READ hasTrackList)
    Q_PROPERTY(QString Identity READ identity)
    Q_PROPERTY(QString DesktopEntry READ desktopEntry)
    Q_PROPERTY(QStringList SupportedUriSchemes READ supportedUriSchemes)
    Q_PROPERTY(QStringList SupportedMimeTypes READ supportedMimeTypes)

public:
    explicit MprisRootAdaptor(MprisController *parent);

    bool canQuit() const { return true; }
    bool canRaise() const { return true; }
    bool canSetFullscreen() const;
    bool fullscreen() const;
    void setFullscreen(bool fs);
    bool hasTrackList() const { return false; }
    QString identity() const { return QStringLiteral("Rayhum"); }
    QString desktopEntry() const { return QStringLiteral("rayhum"); }
    QStringList supportedUriSchemes() const;
    QStringList supportedMimeTypes() const;

public slots:
    void Raise();
    void Quit();

private:
    MprisController *m_ctrl = nullptr;
};

class MprisPlayerAdaptor : public QDBusAbstractAdaptor {
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.mpris.MediaPlayer2.Player")

    Q_PROPERTY(QString PlaybackStatus READ playbackStatus)
    Q_PROPERTY(QString LoopStatus READ loopStatus WRITE setLoopStatus)
    Q_PROPERTY(double Rate READ rate WRITE setRate)
    Q_PROPERTY(bool Shuffle READ shuffle WRITE setShuffle)
    Q_PROPERTY(QVariantMap Metadata READ metadata)
    Q_PROPERTY(double Volume READ volume WRITE setVolume)
    Q_PROPERTY(qlonglong Position READ position)
    Q_PROPERTY(double MinimumRate READ minimumRate)
    Q_PROPERTY(double MaximumRate READ maximumRate)
    Q_PROPERTY(bool CanGoNext READ canGoNext)
    Q_PROPERTY(bool CanGoPrevious READ canGoPrevious)
    Q_PROPERTY(bool CanPlay READ canPlay)
    Q_PROPERTY(bool CanPause READ canPause)
    Q_PROPERTY(bool CanSeek READ canSeek)
    Q_PROPERTY(bool CanControl READ canControl)

public:
    explicit MprisPlayerAdaptor(MprisController *parent);

    QString playbackStatus() const;
    QString loopStatus() const;
    void setLoopStatus(const QString &status);
    double rate() const;
    void setRate(double r);
    bool shuffle() const;
    void setShuffle(bool s);
    QVariantMap metadata() const;
    double volume() const;
    void setVolume(double v);
    qlonglong position() const;
    double minimumRate() const { return 0.25; }
    double maximumRate() const { return 8.0; }
    bool canGoNext() const;
    bool canGoPrevious() const;
    bool canPlay() const;
    bool canPause() const;
    bool canSeek() const;
    bool canControl() const { return true; }

public slots:
    void Next();
    void Previous();
    void Pause();
    void PlayPause();
    void Stop();
    void Play();
    void Seek(qlonglong Offset);
    void SetPosition(const QDBusObjectPath &TrackId, qlonglong Position);
    void OpenUri(const QString &Uri);

signals:
    void Seeked(qlonglong Position);

private:
    MprisController *m_ctrl = nullptr;
};

class MprisController : public QObject {
    Q_OBJECT

public:
    explicit MprisController(MpvController *mpv, MediaLibrary *library, QObject *parent = nullptr);
    ~MprisController() override;

    void attachWindow(QQuickWindow *window, WindowHelper *helper);
    void setEnabled(bool enabled);
    bool isRegistered() const { return m_registered; }
    QString serviceName() const { return m_serviceName; }

    // Accessed by adaptors
    MpvController *mpv() const { return m_mpv; }
    QQuickWindow *window() const { return m_window; }
    WindowHelper *windowHelper() const { return m_windowHelper; }

    QString playbackStatus() const;
    QString loopStatus() const;
    void setLoopStatus(const QString &status);
    double rate() const;
    void setRate(double r);
    bool shuffle() const;
    void setShuffle(bool s);
    QVariantMap metadata() const { return m_metadata; }
    double volume() const;
    void setVolume(double v);
    qlonglong positionUs() const;
    bool canGoNext() const;
    bool canGoPrevious() const;
    bool canPlay() const;
    bool canPause() const;
    bool canSeek() const;

    void raiseWindow();
    void quitApp();
    void nextTrack();
    void previousTrack();
    void pauseTrack();
    void togglePlayPause();
    void stopTrack();
    void playTrack();
    void seekByUs(qlonglong offsetUs);
    void setPositionUs(const QDBusObjectPath &trackId, qlonglong posUs);
    void openUri(const QString &uri);

private:
    void registerService();
    void unregisterService();
    void emitPropertiesChanged(const QString &interfaceName, const QVariantMap &changedProps);

    void refreshPlaybackState();
    void refreshMetadata();
    void refreshCapabilities();
    void refreshVolume();
    void refreshRate();
    void refreshLoopAndShuffle();
    void handlePositionUpdate();
    void requestArtworkAsync(const QString &mediaPath);

    static QDBusObjectPath trackIdForPath(const QString &path);

    MpvController *m_mpv = nullptr;
    MediaLibrary *m_library = nullptr;
    QPointer<QQuickWindow> m_window;
    WindowHelper *m_windowHelper = nullptr;

    MprisRootAdaptor *m_rootAdaptor = nullptr;
    MprisPlayerAdaptor *m_playerAdaptor = nullptr;

    bool m_enabled = false;
    bool m_registered = false;
    QString m_serviceName;

    QString m_lastStatus = QStringLiteral("Stopped");
    QString m_lastLoopStatus = QStringLiteral("None");
    bool m_lastShuffle = false;
    double m_lastRate = 1.0;
    double m_lastVolume = 1.0;
    bool m_lastCanNext = false;
    bool m_lastCanPrev = false;
    bool m_lastCanPlay = false;
    bool m_lastCanPause = false;
    bool m_lastCanSeek = false;

    QString m_artPath;
    QString m_artForMediaPath;
    uint64_t m_artSeq = 0;
    QVariantMap m_metadata;
    QDBusObjectPath m_currentTrackId;

    // Position jump detector for MPRIS Seeked signal
    double m_lastPosSec = 0.0;
    bool m_lastPosPlaying = false;
    QElapsedTimer m_posClock;
};
