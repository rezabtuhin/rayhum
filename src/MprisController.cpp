#include "MprisController.h"

#include "MediaLibrary.h"
#include "MpvController.h"
#include "ThumbnailProvider.h"
#include "WindowHelper.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QFileInfo>
#include <QMetaObject>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QUrl>
#include <QtConcurrent>
#include <cmath>

namespace {
const QString kObjectPath = QStringLiteral("/org/mpris/MediaPlayer2");
const QString kRootIface = QStringLiteral("org.mpris.MediaPlayer2");
const QString kPlayerIface = QStringLiteral("org.mpris.MediaPlayer2.Player");
const QString kPropsIface = QStringLiteral("org.freedesktop.DBus.Properties");
const QString kBaseService = QStringLiteral("org.mpris.MediaPlayer2.mpv_desktop");
} // namespace

// ============================================================================
// org.mpris.MediaPlayer2 ADAPTOR
// ============================================================================

MprisRootAdaptor::MprisRootAdaptor(MprisController *parent)
    : QDBusAbstractAdaptor(parent)
    , m_ctrl(parent)
{
}

bool MprisRootAdaptor::canSetFullscreen() const
{
    return m_ctrl && m_ctrl->window() && m_ctrl->windowHelper();
}

bool MprisRootAdaptor::fullscreen() const
{
    if (!m_ctrl || !m_ctrl->window() || !m_ctrl->windowHelper()) return false;
    return m_ctrl->windowHelper()->isFullscreen(m_ctrl->window());
}

void MprisRootAdaptor::setFullscreen(bool fs)
{
    if (!m_ctrl || !m_ctrl->window() || !m_ctrl->windowHelper()) return;
    const bool currently = m_ctrl->windowHelper()->isFullscreen(m_ctrl->window());
    if (currently != fs) {
        if (fs) m_ctrl->windowHelper()->toggleFullscreen(m_ctrl->window());
        else m_ctrl->windowHelper()->exitFullscreen(m_ctrl->window());
    }
}

QStringList MprisRootAdaptor::supportedUriSchemes() const
{
    return {
        QStringLiteral("file"),
        QStringLiteral("http"),
        QStringLiteral("https"),
    };
}

QStringList MprisRootAdaptor::supportedMimeTypes() const
{
    return {
        QStringLiteral("video/mp4"),
        QStringLiteral("video/x-matroska"),
        QStringLiteral("video/webm"),
        QStringLiteral("video/x-msvideo"),
        QStringLiteral("video/quicktime"),
        QStringLiteral("audio/mpeg"),
        QStringLiteral("audio/flac"),
        QStringLiteral("audio/ogg"),
        QStringLiteral("audio/opus"),
        QStringLiteral("audio/mp4"),
        QStringLiteral("audio/aac"),
        QStringLiteral("audio/wav"),
    };
}

void MprisRootAdaptor::Raise()
{
    if (m_ctrl) m_ctrl->raiseWindow();
}

void MprisRootAdaptor::Quit()
{
    if (m_ctrl) m_ctrl->quitApp();
}

// ============================================================================
// org.mpris.MediaPlayer2.Player ADAPTOR
// ============================================================================

MprisPlayerAdaptor::MprisPlayerAdaptor(MprisController *parent)
    : QDBusAbstractAdaptor(parent)
    , m_ctrl(parent)
{
}

QString MprisPlayerAdaptor::playbackStatus() const { return m_ctrl ? m_ctrl->playbackStatus() : QStringLiteral("Stopped"); }
QString MprisPlayerAdaptor::loopStatus() const { return m_ctrl ? m_ctrl->loopStatus() : QStringLiteral("None"); }
void MprisPlayerAdaptor::setLoopStatus(const QString &status) { if (m_ctrl) m_ctrl->setLoopStatus(status); }
double MprisPlayerAdaptor::rate() const { return m_ctrl ? m_ctrl->rate() : 1.0; }
void MprisPlayerAdaptor::setRate(double r) { if (m_ctrl) m_ctrl->setRate(r); }
bool MprisPlayerAdaptor::shuffle() const { return m_ctrl ? m_ctrl->shuffle() : false; }
void MprisPlayerAdaptor::setShuffle(bool s) { if (m_ctrl) m_ctrl->setShuffle(s); }
QVariantMap MprisPlayerAdaptor::metadata() const { return m_ctrl ? m_ctrl->metadata() : QVariantMap{}; }
double MprisPlayerAdaptor::volume() const { return m_ctrl ? m_ctrl->volume() : 1.0; }
void MprisPlayerAdaptor::setVolume(double v) { if (m_ctrl) m_ctrl->setVolume(v); }
qlonglong MprisPlayerAdaptor::position() const { return m_ctrl ? m_ctrl->positionUs() : 0; }
bool MprisPlayerAdaptor::canGoNext() const { return m_ctrl && m_ctrl->canGoNext(); }
bool MprisPlayerAdaptor::canGoPrevious() const { return m_ctrl && m_ctrl->canGoPrevious(); }
bool MprisPlayerAdaptor::canPlay() const { return m_ctrl && m_ctrl->canPlay(); }
bool MprisPlayerAdaptor::canPause() const { return m_ctrl && m_ctrl->canPause(); }
bool MprisPlayerAdaptor::canSeek() const { return m_ctrl && m_ctrl->canSeek(); }

void MprisPlayerAdaptor::Next() { if (m_ctrl) m_ctrl->nextTrack(); }
void MprisPlayerAdaptor::Previous() { if (m_ctrl) m_ctrl->previousTrack(); }
void MprisPlayerAdaptor::Pause() { if (m_ctrl) m_ctrl->pauseTrack(); }
void MprisPlayerAdaptor::PlayPause() { if (m_ctrl) m_ctrl->togglePlayPause(); }
void MprisPlayerAdaptor::Stop() { if (m_ctrl) m_ctrl->stopTrack(); }
void MprisPlayerAdaptor::Play() { if (m_ctrl) m_ctrl->playTrack(); }
void MprisPlayerAdaptor::Seek(qlonglong Offset) { if (m_ctrl) m_ctrl->seekByUs(Offset); }
void MprisPlayerAdaptor::SetPosition(const QDBusObjectPath &TrackId, qlonglong Position) { if (m_ctrl) m_ctrl->setPositionUs(TrackId, Position); }
void MprisPlayerAdaptor::OpenUri(const QString &Uri) { if (m_ctrl) m_ctrl->openUri(Uri); }

// ============================================================================
// MPRIS2 CONTROLLER
// ============================================================================

MprisController::MprisController(MpvController *mpv, MediaLibrary *library, QObject *parent)
    : QObject(parent)
    , m_mpv(mpv)
    , m_library(library)
    , m_rootAdaptor(new MprisRootAdaptor(this))
    , m_playerAdaptor(new MprisPlayerAdaptor(this))
    , m_currentTrackId(QStringLiteral("/org/mpris/MediaPlayer2/TrackList/NoTrack"))
{
    m_posClock.start();
    if (!m_mpv) return;

    connect(m_mpv, &MpvController::pausedChanged, this, &MprisController::refreshPlaybackState, Qt::QueuedConnection);
    connect(m_mpv, &MpvController::hasMediaChanged, this, [this]() {
        refreshPlaybackState();
        refreshCapabilities();
        refreshMetadata();
    });
    connect(m_mpv, &MpvController::hasVideoChanged, this, &MprisController::refreshMetadata);
    connect(m_mpv, &MpvController::currentPathChanged, this, [this]() {
        m_artPath.clear();
        m_artForMediaPath.clear();
        refreshCapabilities();
        refreshMetadata();
    });
    connect(m_mpv, &MpvController::mediaTitleChanged, this, &MprisController::refreshMetadata);
    connect(m_mpv, &MpvController::metadataChanged, this, &MprisController::refreshMetadata);
    connect(m_mpv, &MpvController::durationChanged, this, [this]() {
        refreshCapabilities();
        refreshMetadata();
    });
    connect(m_mpv, &MpvController::playlistChanged, this, &MprisController::refreshCapabilities);
    connect(m_mpv, &MpvController::loopModeChanged, this, [this]() {
        refreshLoopAndShuffle();
        refreshCapabilities();
    });
    connect(m_mpv, &MpvController::shuffledChanged, this, &MprisController::refreshLoopAndShuffle);
    connect(m_mpv, &MpvController::volumeChanged, this, &MprisController::refreshVolume);
    connect(m_mpv, &MpvController::mutedChanged, this, &MprisController::refreshVolume);
    connect(m_mpv, &MpvController::speedChanged, this, &MprisController::refreshRate);
    connect(m_mpv, &MpvController::positionChanged, this, &MprisController::handlePositionUpdate);
}

MprisController::~MprisController()
{
    unregisterService();
}

void MprisController::attachWindow(QQuickWindow *window, WindowHelper *helper)
{
    m_window = window;
    m_windowHelper = helper;
    if (m_window) {
        connect(m_window, &QWindow::visibilityChanged, this, [this]() {
            if (!m_registered || !m_window || !m_windowHelper) return;
            emitPropertiesChanged(kRootIface, {
                {QStringLiteral("Fullscreen"), m_windowHelper->isFullscreen(m_window)},
            });
        });
    }
}

void MprisController::setEnabled(bool enabled)
{
    if (m_enabled == enabled) return;
    m_enabled = enabled;
    if (m_enabled) {
        registerService();
        refreshPlaybackState();
        refreshCapabilities();
        refreshLoopAndShuffle();
        refreshVolume();
        refreshRate();
        refreshMetadata();
    } else {
        if (m_registered) {
            emitPropertiesChanged(kPlayerIface, {
                {QStringLiteral("PlaybackStatus"), QStringLiteral("Stopped")},
            });
        }
        unregisterService();
    }
}

void MprisController::registerService()
{
    if (m_registered) return;
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) return;

    if (!bus.registerObject(kObjectPath, this, QDBusConnection::ExportAdaptors)) {
        return;
    }

    QString candidate = kBaseService;
    if (!bus.registerService(candidate)) {
        candidate = QStringLiteral("%1.instance%2").arg(kBaseService).arg(QCoreApplication::applicationPid());
        if (!bus.registerService(candidate)) {
            bus.unregisterObject(kObjectPath);
            return;
        }
    }

    m_serviceName = candidate;
    m_registered = true;
}

void MprisController::unregisterService()
{
    if (!m_registered) return;
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (bus.isConnected()) {
        if (!m_serviceName.isEmpty()) {
            bus.unregisterService(m_serviceName);
        }
        bus.unregisterObject(kObjectPath);
    }
    m_serviceName.clear();
    m_registered = false;
}

void MprisController::emitPropertiesChanged(const QString &interfaceName, const QVariantMap &changedProps)
{
    if (!m_registered || changedProps.isEmpty()) return;
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) return;

    QDBusMessage msg = QDBusMessage::createSignal(kObjectPath, kPropsIface, QStringLiteral("PropertiesChanged"));
    msg << interfaceName << changedProps << QStringList();
    bus.send(msg);
}

QDBusObjectPath MprisController::trackIdForPath(const QString &path)
{
    if (path.isEmpty()) {
        return QDBusObjectPath(QStringLiteral("/org/mpris/MediaPlayer2/TrackList/NoTrack"));
    }
    const QByteArray hex = QCryptographicHash::hash(path.toUtf8(), QCryptographicHash::Sha1).toHex().left(24);
    return QDBusObjectPath(QStringLiteral("/org/mpris/MediaPlayer2/track/") + QString::fromLatin1(hex));
}

QString MprisController::playbackStatus() const
{
    if (!m_mpv || !m_mpv->hasMedia()) return QStringLiteral("Stopped");
    return m_mpv->paused() ? QStringLiteral("Paused") : QStringLiteral("Playing");
}

QString MprisController::loopStatus() const
{
    if (!m_mpv) return QStringLiteral("None");
    const QString m = m_mpv->loopMode();
    if (m == QStringLiteral("one")) return QStringLiteral("Track");
    if (m == QStringLiteral("all")) return QStringLiteral("Playlist");
    return QStringLiteral("None");
}

void MprisController::setLoopStatus(const QString &status)
{
    if (!m_mpv) return;
    if (status == QStringLiteral("Track")) m_mpv->setLoopMode(QStringLiteral("one"));
    else if (status == QStringLiteral("Playlist")) m_mpv->setLoopMode(QStringLiteral("all"));
    else m_mpv->setLoopMode(QStringLiteral("off"));
}

double MprisController::rate() const
{
    return m_mpv ? m_mpv->speed() : 1.0;
}

void MprisController::setRate(double r)
{
    if (!m_mpv) return;
    if (r <= 0.0) {
        m_mpv->setPaused(true);
    } else {
        m_mpv->setSpeed(qBound(0.25, r, 8.0));
    }
}

bool MprisController::shuffle() const
{
    return m_mpv ? m_mpv->shuffled() : false;
}

void MprisController::setShuffle(bool s)
{
    if (m_mpv && m_mpv->shuffled() != s) {
        m_mpv->toggleShuffle();
    }
}

double MprisController::volume() const
{
    if (!m_mpv || m_mpv->muted()) return 0.0;
    return qBound(0.0, m_mpv->volume() / 100.0, 1.5);
}

void MprisController::setVolume(double v)
{
    if (!m_mpv) return;
    const double clamped = qBound(0.0, v, 1.5);
    if (clamped <= 0.001) {
        m_mpv->setMuted(true);
    } else {
        if (m_mpv->muted()) m_mpv->setMuted(false);
        m_mpv->setVolume(clamped * 100.0);
    }
}

qlonglong MprisController::positionUs() const
{
    if (!m_mpv || !m_mpv->hasMedia()) return 0;
    return static_cast<qlonglong>(std::llround(qMax(0.0, m_mpv->position()) * 1000000.0));
}

bool MprisController::canGoNext() const
{
    if (!m_mpv || !m_mpv->hasMedia()) return false;
    return m_mpv->playlistCount() > 1 || m_mpv->loopMode() == QStringLiteral("all");
}

bool MprisController::canGoPrevious() const
{
    return m_mpv && m_mpv->hasMedia();
}

bool MprisController::canPlay() const
{
    return m_mpv && m_mpv->hasMedia();
}

bool MprisController::canPause() const
{
    return m_mpv && m_mpv->hasMedia();
}

bool MprisController::canSeek() const
{
    return m_mpv && m_mpv->hasMedia() && m_mpv->duration() > 0.0;
}

void MprisController::raiseWindow()
{
    if (!m_window) return;
    if (m_window->visibility() == QWindow::Minimized) {
        m_window->showNormal();
    } else if (!m_window->isVisible()) {
        m_window->show();
    }
    m_window->raise();
    m_window->requestActivate();
}

void MprisController::quitApp()
{
    QCoreApplication::quit();
}

void MprisController::nextTrack() { if (m_mpv) m_mpv->next(); }
void MprisController::previousTrack() { if (m_mpv) m_mpv->previous(); }
void MprisController::pauseTrack() { if (m_mpv) m_mpv->setPaused(true); }
void MprisController::togglePlayPause() { if (m_mpv) m_mpv->togglePause(); }
void MprisController::stopTrack() { if (m_mpv) m_mpv->stop(); }
void MprisController::playTrack() { if (m_mpv) m_mpv->setPaused(false); }

void MprisController::seekByUs(qlonglong offsetUs)
{
    if (!m_mpv || !canSeek()) return;
    m_mpv->seekRelative(static_cast<double>(offsetUs) / 1000000.0);
}

void MprisController::setPositionUs(const QDBusObjectPath &trackId, qlonglong posUs)
{
    if (!m_mpv || !canSeek()) return;
    if (trackId != m_currentTrackId) return;
    m_mpv->seekAbsolute(qMax(0.0, static_cast<double>(posUs) / 1000000.0));
}

void MprisController::openUri(const QString &uri)
{
    if (!m_mpv || uri.trimmed().isEmpty()) return;
    m_mpv->openFile(uri, false, 0.0);
}

void MprisController::refreshPlaybackState()
{
    const QString status = playbackStatus();
    if (status == m_lastStatus) return;
    m_lastStatus = status;
    m_lastPosSec = m_mpv ? m_mpv->position() : 0.0;
    m_lastPosPlaying = (status == QStringLiteral("Playing"));
    m_posClock.restart();
    emitPropertiesChanged(kPlayerIface, {
        {QStringLiteral("PlaybackStatus"), status},
    });
}

void MprisController::refreshCapabilities()
{
    const bool cn = canGoNext();
    const bool cp = canGoPrevious();
    const bool cpl = canPlay();
    const bool cpa = canPause();
    const bool cs = canSeek();

    QVariantMap changed;
    if (cn != m_lastCanNext) { m_lastCanNext = cn; changed.insert(QStringLiteral("CanGoNext"), cn); }
    if (cp != m_lastCanPrev) { m_lastCanPrev = cp; changed.insert(QStringLiteral("CanGoPrevious"), cp); }
    if (cpl != m_lastCanPlay) { m_lastCanPlay = cpl; changed.insert(QStringLiteral("CanPlay"), cpl); }
    if (cpa != m_lastCanPause) { m_lastCanPause = cpa; changed.insert(QStringLiteral("CanPause"), cpa); }
    if (cs != m_lastCanSeek) { m_lastCanSeek = cs; changed.insert(QStringLiteral("CanSeek"), cs); }
    emitPropertiesChanged(kPlayerIface, changed);
}

void MprisController::refreshVolume()
{
    const double vol = volume();
    if (std::abs(vol - m_lastVolume) < 0.005) return;
    m_lastVolume = vol;
    emitPropertiesChanged(kPlayerIface, {
        {QStringLiteral("Volume"), vol},
    });
}

void MprisController::refreshRate()
{
    const double r = rate();
    if (std::abs(r - m_lastRate) < 0.001) return;
    m_lastRate = r;
    emitPropertiesChanged(kPlayerIface, {
        {QStringLiteral("Rate"), r},
    });
}

void MprisController::refreshLoopAndShuffle()
{
    const QString ls = loopStatus();
    const bool sh = shuffle();
    QVariantMap changed;
    if (ls != m_lastLoopStatus) { m_lastLoopStatus = ls; changed.insert(QStringLiteral("LoopStatus"), ls); }
    if (sh != m_lastShuffle) { m_lastShuffle = sh; changed.insert(QStringLiteral("Shuffle"), sh); }
    emitPropertiesChanged(kPlayerIface, changed);
}

void MprisController::handlePositionUpdate()
{
    if (!m_mpv || !m_mpv->hasMedia()) return;
    const double curPos = m_mpv->position();
    const bool playing = !m_mpv->paused();
    const double elapsedSec = m_posClock.isValid() ? (m_posClock.elapsed() / 1000.0) : 0.0;
    const double expected = m_lastPosPlaying ? (m_lastPosSec + elapsedSec * m_mpv->speed()) : m_lastPosSec;

    if (std::abs(curPos - expected) > 1.25) {
        if (m_registered && m_playerAdaptor) {
            emit m_playerAdaptor->Seeked(positionUs());
        }
    }
    m_lastPosSec = curPos;
    m_lastPosPlaying = playing;
    m_posClock.restart();
}

void MprisController::requestArtworkAsync(const QString &mediaPath)
{
    if (mediaPath.isEmpty() || mediaPath.contains(QStringLiteral("://"))) return;
    if (m_artForMediaPath == mediaPath) return;

    m_artForMediaPath = mediaPath;
    const uint64_t seq = ++m_artSeq;
    QPointer<MprisController> self(this);

    (void)QtConcurrent::run([self, mediaPath, seq]() {
        const QString artFile = ThumbnailProvider::ensureArtworkFilePath(mediaPath);
        if (!self) return;
        QMetaObject::invokeMethod(self, [self, mediaPath, artFile, seq]() {
            if (!self || seq != self->m_artSeq) return;
            if (!self->m_mpv || self->m_mpv->currentPath() != mediaPath) return;
            if (self->m_artPath != artFile) {
                self->m_artPath = artFile;
                self->refreshMetadata();
            }
        }, Qt::QueuedConnection);
    });
}

void MprisController::refreshMetadata()
{
    if (!m_mpv || !m_mpv->hasMedia() || m_mpv->currentPath().isEmpty()) {
        m_currentTrackId = QDBusObjectPath(QStringLiteral("/org/mpris/MediaPlayer2/TrackList/NoTrack"));
        if (!m_metadata.isEmpty()) {
            m_metadata.clear();
            emitPropertiesChanged(kPlayerIface, {
                {QStringLiteral("Metadata"), m_metadata},
            });
        }
        return;
    }

    const QString path = m_mpv->currentPath();
    m_currentTrackId = trackIdForPath(path);

    const QVariantMap info = m_library ? m_library->mediaInfoFor(path) : QVariantMap{};

    QString title = m_mpv->tagTitle();
    if (title.isEmpty()) title = info.value(QStringLiteral("title")).toString();
    if (title.isEmpty()) title = m_mpv->mediaTitle();
    if (title.isEmpty()) title = QFileInfo(path).completeBaseName();

    QString artistRaw = m_mpv->artist();
    if (artistRaw.isEmpty()) artistRaw = info.value(QStringLiteral("artist")).toString();

    QString album = m_mpv->album();
    if (album.isEmpty()) album = info.value(QStringLiteral("album")).toString();

    double durSec = m_mpv->duration();
    if (durSec <= 0.0) durSec = info.value(QStringLiteral("duration")).toDouble();

    QVariantMap meta;
    meta.insert(QStringLiteral("mpris:trackid"), QVariant::fromValue(m_currentTrackId));
    if (durSec > 0.0) {
        meta.insert(QStringLiteral("mpris:length"),
                    QVariant::fromValue<qlonglong>(static_cast<qlonglong>(std::llround(durSec * 1000000.0))));
    }
    if (!title.isEmpty()) {
        meta.insert(QStringLiteral("xesam:title"), title);
    }
    if (!artistRaw.isEmpty()) {
        static const QRegularExpression splitRe(QStringLiteral("\\s*;\\s*"));
        const QStringList artists = artistRaw.split(splitRe, Qt::SkipEmptyParts);
        if (!artists.isEmpty()) {
            meta.insert(QStringLiteral("xesam:artist"), artists);
        }
    }
    if (!album.isEmpty()) {
        meta.insert(QStringLiteral("xesam:album"), album);
    }
    if (path.contains(QStringLiteral("://"))) {
        meta.insert(QStringLiteral("xesam:url"), path);
    } else if (QFileInfo::exists(path)) {
        meta.insert(QStringLiteral("xesam:url"), QUrl::fromLocalFile(path).toString(QUrl::FullyEncoded));
    }

    // Trigger asynchronous cached artwork lookup (audio album art or video frame poster)
    requestArtworkAsync(path);
    if (!m_artPath.isEmpty() && QFileInfo::exists(m_artPath)) {
        meta.insert(QStringLiteral("mpris:artUrl"), QUrl::fromLocalFile(m_artPath).toString(QUrl::FullyEncoded));
    }

    if (meta != m_metadata) {
        m_metadata = meta;
        emitPropertiesChanged(kPlayerIface, {
            {QStringLiteral("Metadata"), m_metadata},
        });
    }
}
