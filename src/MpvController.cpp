#include "MpvController.h"
#include "SubtitleStyle.h"

#include <QDir>
#include <QFileInfo>
#include <QHash>
#include <QMetaObject>
#include <QPointer>
#include <QSet>
#include <QStandardPaths>
#include <QTransform>
#include <QUrl>
#include <QtConcurrent>
#include <QtMath>
#include <cstring>

namespace {
enum HookId : uint64_t {
    HOOK_ON_LOAD = 1001,
    HOOK_ON_PRELOADED = 1002
};

constexpr uint64_t kScreenshotReplyBase = 9000000ULL;

enum PropId : uint64_t {
    PROP_PAUSE = 1,
    PROP_IDLE_ACTIVE,
    PROP_TIME_POS,
    PROP_DURATION,
    PROP_VOLUME,
    PROP_MUTE,
    PROP_SPEED,
    PROP_MEDIA_TITLE,
    PROP_FILENAME,
    PROP_PATH,
    PROP_TRACK_LIST,
    PROP_CHAPTER_LIST,
    PROP_CHAPTER,
    PROP_PLAYLIST,
    PROP_PLAYLIST_POS,
    PROP_LOOP_FILE,
    PROP_LOOP_PLAYLIST,
    PROP_AB_LOOP_A,
    PROP_AB_LOOP_B,
    PROP_SUB_DELAY,
    PROP_AUDIO_DELAY,
    PROP_SUB_SCALE,
    PROP_SUB_VISIBILITY,
    PROP_DEBAND,
    PROP_DEINTERLACE,
    PROP_VIDEO_ROTATE,
    PROP_VIDEO_ZOOM,
    PROP_ASPECT_OVERRIDE,
    PROP_HWDEC_CURRENT,
    PROP_VIDEO_CODEC,
    PROP_WIDTH,
    PROP_HEIGHT,
    PROP_CONTAINER_FPS,
    PROP_AUDIO_CODEC,
    PROP_AUDIO_BITRATE,
    PROP_PAUSED_FOR_CACHE,
    PROP_CACHE_BUFFERING,
    PROP_METADATA,
    PROP_VID,
    PROP_AID,
    PROP_SID,
    PROP_SECONDARY_SID,
    PROP_AUDIO_PARAMS,
    PROP_AUDIO_OUT_PARAMS,
    PROP_CURRENT_AO,
    PROP_AUDIO_DEVICE,
    PROP_AUDIO_DEVICE_LIST,
    PROP_REPLAYGAIN,
    PROP_PITCH_CORRECTION,
    PROP_AF,
    PROP_FILE_FORMAT,
    PROP_DEMUXER_VIA_NETWORK,
    PROP_SEEKABLE,
    PROP_PARTIALLY_SEEKABLE,
    PROP_SUB_TEXT,
    PROP_VIDEO_ASPECT,
    PROP_OSD_DIMENSIONS
};

QString normalizeMediaPath(const QString &input) {
    if (input.startsWith(QStringLiteral("file://"))) {
        return QUrl(input).toLocalFile();
    }
    return input;
}

QString normalizeMediaKey(const QString &input) {
    const QString trimmed = input.trimmed();
    if (trimmed.isEmpty()) return {};
    if (trimmed.startsWith(QStringLiteral("file://"))) {
        return QDir::cleanPath(QUrl(trimmed).toLocalFile());
    }
    if (trimmed.contains(QStringLiteral("://"))) {
        return trimmed;
    }
    return QDir::cleanPath(QFileInfo(trimmed).absoluteFilePath());
}

QString normalizeAspectString(const QString &raw) {
    if (raw.isEmpty() || raw == QStringLiteral("-1") || raw == QStringLiteral("no") || raw == QStringLiteral("auto")) {
        return QStringLiteral("auto");
    }
    if (raw == QStringLiteral("16:9") || raw == QStringLiteral("4:3") || raw == QStringLiteral("2.35:1")) {
        return raw;
    }
    bool ok = false;
    const double ratio = raw.toDouble(&ok);
    if (ok) {
        if (ratio <= 0.0) return QStringLiteral("auto");
        if (qAbs(ratio - (16.0 / 9.0)) < 0.005) return QStringLiteral("16:9");
        if (qAbs(ratio - (4.0 / 3.0)) < 0.005) return QStringLiteral("4:3");
        if (qAbs(ratio - 2.35) < 0.005) return QStringLiteral("2.35:1");
    }
    return raw;
}
} // namespace

MpvController::MpvController(double initialVolume, bool initialMuted, QObject *parent)
    : QObject(parent)
    , m_volume(qBound(0.0, initialVolume, 150.0))
    , m_muted(initialMuted)
{
    m_mpv = mpv_create();
    if (!m_mpv) {
        qFatal("Failed to create libmpv instance");
    }

    mpv_set_option_string(m_mpv, "terminal", "no");
    mpv_set_option_string(m_mpv, "msg-level", "all=warn");
    mpv_set_option_string(m_mpv, "vo", "libmpv");
    mpv_set_option_string(m_mpv, "video-timing-offset", "0");
    mpv_set_option_string(m_mpv, "idle", "yes");
    mpv_set_option_string(m_mpv, "keep-open", "yes");
    mpv_set_option_string(m_mpv, "osc", "no");
    mpv_set_option_string(m_mpv, "osd-level", "0");
    mpv_set_option_string(m_mpv, "hwdec", "auto-safe");
    mpv_set_option_string(m_mpv, "ytdl", "yes");
    mpv_set_option_string(m_mpv, "audio-pitch-correction", "yes");
    mpv_set_option_string(m_mpv, "audio-fallback-to-null", "yes");
    mpv_set_option_string(m_mpv, "audio-buffer", "0.08");
    mpv_set_option_string(m_mpv, "audio-client-name", "Rayhum");
    mpv_set_option_string(m_mpv, "sub-auto", "fuzzy");
    mpv_set_option_string(m_mpv, "volume-max", "150");
    mpv_set_option(m_mpv, "volume", MPV_FORMAT_DOUBLE, &m_volume);
    int muteFlag = m_muted ? 1 : 0;
    mpv_set_option(m_mpv, "mute", MPV_FORMAT_FLAG, &muteFlag);
    mpv_set_option_string(m_mpv, "cache", "auto");
    mpv_set_option_string(m_mpv, "demuxer-max-bytes", "24MiB");
    mpv_set_option_string(m_mpv, "demuxer-max-back-bytes", "8MiB");

    const QString picDir = QStandardPaths::writableLocation(QStandardPaths::PicturesLocation);
    if (!picDir.isEmpty()) {
        const QString shotDir = QDir(picDir).filePath(QStringLiteral("Rayhum"));
        QDir().mkpath(shotDir);
        mpv_set_option_string(m_mpv, "screenshot-dir", shotDir.toUtf8().constData());
    }

    if (mpv_initialize(m_mpv) < 0) {
        qFatal("Failed to initialize libmpv");
    }

    if (char *ver = mpv_get_property_string(m_mpv, "mpv-version")) {
        m_mpvVersion = QString::fromUtf8(ver);
        mpv_free(ver);
    }

    mpv_observe_property(m_mpv, PROP_PAUSE, "pause", MPV_FORMAT_FLAG);
    mpv_observe_property(m_mpv, PROP_IDLE_ACTIVE, "idle-active", MPV_FORMAT_FLAG);
    mpv_observe_property(m_mpv, PROP_TIME_POS, "time-pos", MPV_FORMAT_DOUBLE);
    mpv_observe_property(m_mpv, PROP_DURATION, "duration", MPV_FORMAT_DOUBLE);
    mpv_observe_property(m_mpv, PROP_VOLUME, "volume", MPV_FORMAT_DOUBLE);
    mpv_observe_property(m_mpv, PROP_MUTE, "mute", MPV_FORMAT_FLAG);
    mpv_observe_property(m_mpv, PROP_SPEED, "speed", MPV_FORMAT_DOUBLE);
    mpv_observe_property(m_mpv, PROP_MEDIA_TITLE, "media-title", MPV_FORMAT_STRING);
    mpv_observe_property(m_mpv, PROP_FILENAME, "filename", MPV_FORMAT_STRING);
    mpv_observe_property(m_mpv, PROP_PATH, "path", MPV_FORMAT_STRING);
    mpv_observe_property(m_mpv, PROP_TRACK_LIST, "track-list", MPV_FORMAT_NODE);
    mpv_observe_property(m_mpv, PROP_CHAPTER_LIST, "chapter-list", MPV_FORMAT_NODE);
    mpv_observe_property(m_mpv, PROP_CHAPTER, "chapter", MPV_FORMAT_INT64);
    mpv_observe_property(m_mpv, PROP_PLAYLIST, "playlist", MPV_FORMAT_NODE);
    mpv_observe_property(m_mpv, PROP_PLAYLIST_POS, "playlist-pos", MPV_FORMAT_INT64);
    mpv_observe_property(m_mpv, PROP_LOOP_FILE, "loop-file", MPV_FORMAT_STRING);
    mpv_observe_property(m_mpv, PROP_LOOP_PLAYLIST, "loop-playlist", MPV_FORMAT_STRING);
    mpv_observe_property(m_mpv, PROP_AB_LOOP_A, "ab-loop-a", MPV_FORMAT_DOUBLE);
    mpv_observe_property(m_mpv, PROP_AB_LOOP_B, "ab-loop-b", MPV_FORMAT_DOUBLE);
    mpv_observe_property(m_mpv, PROP_SUB_DELAY, "sub-delay", MPV_FORMAT_DOUBLE);
    mpv_observe_property(m_mpv, PROP_AUDIO_DELAY, "audio-delay", MPV_FORMAT_DOUBLE);
    mpv_observe_property(m_mpv, PROP_SUB_SCALE, "sub-scale", MPV_FORMAT_DOUBLE);
    mpv_observe_property(m_mpv, PROP_SUB_VISIBILITY, "sub-visibility", MPV_FORMAT_FLAG);
    mpv_observe_property(m_mpv, PROP_DEBAND, "deband", MPV_FORMAT_FLAG);
    mpv_observe_property(m_mpv, PROP_DEINTERLACE, "deinterlace", MPV_FORMAT_FLAG);
    mpv_observe_property(m_mpv, PROP_VIDEO_ROTATE, "video-rotate", MPV_FORMAT_INT64);
    mpv_observe_property(m_mpv, PROP_VIDEO_ZOOM, "video-zoom", MPV_FORMAT_DOUBLE);
    mpv_observe_property(m_mpv, PROP_ASPECT_OVERRIDE, "video-aspect-override", MPV_FORMAT_STRING);
    mpv_observe_property(m_mpv, PROP_HWDEC_CURRENT, "hwdec-current", MPV_FORMAT_STRING);
    mpv_observe_property(m_mpv, PROP_VIDEO_CODEC, "video-codec", MPV_FORMAT_STRING);
    mpv_observe_property(m_mpv, PROP_WIDTH, "width", MPV_FORMAT_INT64);
    mpv_observe_property(m_mpv, PROP_HEIGHT, "height", MPV_FORMAT_INT64);
    mpv_observe_property(m_mpv, PROP_CONTAINER_FPS, "container-fps", MPV_FORMAT_DOUBLE);
    mpv_observe_property(m_mpv, PROP_AUDIO_CODEC, "audio-codec-name", MPV_FORMAT_STRING);
    mpv_observe_property(m_mpv, PROP_AUDIO_BITRATE, "audio-bitrate", MPV_FORMAT_DOUBLE);
    mpv_observe_property(m_mpv, PROP_PAUSED_FOR_CACHE, "paused-for-cache", MPV_FORMAT_FLAG);
    mpv_observe_property(m_mpv, PROP_CACHE_BUFFERING, "cache-buffering-state", MPV_FORMAT_INT64);
    mpv_observe_property(m_mpv, PROP_METADATA, "metadata", MPV_FORMAT_NODE);
    mpv_observe_property(m_mpv, PROP_VID, "vid", MPV_FORMAT_INT64);
    mpv_observe_property(m_mpv, PROP_AID, "aid", MPV_FORMAT_INT64);
    mpv_observe_property(m_mpv, PROP_SID, "sid", MPV_FORMAT_INT64);
    mpv_observe_property(m_mpv, PROP_SECONDARY_SID, "secondary-sid", MPV_FORMAT_INT64);
    mpv_observe_property(m_mpv, PROP_AUDIO_PARAMS, "audio-params", MPV_FORMAT_NODE);
    mpv_observe_property(m_mpv, PROP_AUDIO_OUT_PARAMS, "audio-out-params", MPV_FORMAT_NODE);
    mpv_observe_property(m_mpv, PROP_CURRENT_AO, "current-ao", MPV_FORMAT_STRING);
    mpv_observe_property(m_mpv, PROP_AUDIO_DEVICE, "audio-device", MPV_FORMAT_STRING);
    mpv_observe_property(m_mpv, PROP_AUDIO_DEVICE_LIST, "audio-device-list", MPV_FORMAT_NODE);
    mpv_observe_property(m_mpv, PROP_REPLAYGAIN, "replaygain", MPV_FORMAT_STRING);
    mpv_observe_property(m_mpv, PROP_PITCH_CORRECTION, "audio-pitch-correction", MPV_FORMAT_FLAG);
    mpv_observe_property(m_mpv, PROP_AF, "af", MPV_FORMAT_NODE);
    mpv_observe_property(m_mpv, PROP_FILE_FORMAT, "file-format", MPV_FORMAT_STRING);
    mpv_observe_property(m_mpv, PROP_DEMUXER_VIA_NETWORK, "demuxer-via-network", MPV_FORMAT_FLAG);
    mpv_observe_property(m_mpv, PROP_SEEKABLE, "seekable", MPV_FORMAT_FLAG);
    mpv_observe_property(m_mpv, PROP_PARTIALLY_SEEKABLE, "partially-seekable", MPV_FORMAT_FLAG);
    mpv_observe_property(m_mpv, PROP_SUB_TEXT, "sub-text", MPV_FORMAT_STRING);
    mpv_observe_property(m_mpv, PROP_VIDEO_ASPECT, "video-params/aspect", MPV_FORMAT_DOUBLE);
    mpv_observe_property(m_mpv, PROP_OSD_DIMENSIONS, "osd-dimensions", MPV_FORMAT_NODE);

    mpv_hook_add(m_mpv, HOOK_ON_LOAD, "on_load", 50);
    mpv_hook_add(m_mpv, HOOK_ON_PRELOADED, "on_preloaded", 50);

    connect(this, &MpvController::mpvEventsPending,
            this, &MpvController::processMpvEvents,
            Qt::QueuedConnection);

    mpv_set_wakeup_callback(m_mpv, &MpvController::onMpvWakeup, this);
    m_progressTimer.start();
    m_posEmitTimer.start();

    m_pauseCheckpointTimer.setSingleShot(true);
    m_pauseCheckpointTimer.setInterval(350);
    connect(&m_pauseCheckpointTimer, &QTimer::timeout, this, [this]() {
        if (m_paused && m_fileLoaded && !m_restoringFile) {
            emitProgressCheckpoint();
        }
    });

    m_signalObs.idleActive = m_idleActive;
    m_signalObs.volume = m_volume;
    m_signalObs.muted = m_muted;
    m_signalObs.speed = m_speed;
    m_audioSignalPath = Rayhum::SignalPath::buildViewModel(m_signalObs);

    m_signalCheckTimer.setSingleShot(true);
    m_signalCheckTimer.setInterval(1200);
    connect(&m_signalCheckTimer, &QTimer::timeout, this, [this]() {
        if (!m_mpv || !m_signalObs.fileLoaded || m_signalObs.idleActive) return;
        readSignalPathOutputProperties();
        m_signalObs.outputCheckTimedOut = true;
        rebuildSignalPath();
        scheduleAsyncFlacPrecisionIfNeeded();
    });
}

MpvController::~MpvController()
{
    flushPlaybackState();
    if (m_mpv) {
        mpv_set_wakeup_callback(m_mpv, nullptr, nullptr);
        mpv_terminate_destroy(m_mpv);
        m_mpv = nullptr;
    }
}

void MpvController::setStateLookupCallback(StateLookupFn fn)
{
    m_stateLookup = std::move(fn);
}

void MpvController::setSessionQueueLookupCallback(SessionQueueLookupFn fn)
{
    m_sessionQueueLookup = std::move(fn);
}

void MpvController::setResumeEnabled(bool enabled)
{
    m_resumeEnabled = enabled;
}

void MpvController::syncHasMedia()
{
    const bool now = hasMedia();
    if (m_lastHasMedia != now) {
        m_lastHasMedia = now;
        emit hasMediaChanged();
    }
}

void MpvController::invalidateSignalPath(bool loadFailed)
{
    m_signalCheckTimer.stop();
    m_flacProbeInFlightGen = 0;
    m_flacProbeInFlightStreamId = 0;
    ++m_signalLoadGen;
    m_signalObs.resetForNewLoad(m_signalLoadGen);
    m_signalObs.idleActive = m_idleActive;
    m_signalObs.fileLoadFailed = loadFailed;
    rebuildSignalPath();
}

void MpvController::readSignalPathOutputProperties()
{
    if (!m_mpv) return;
    mpv_node node{};
    if (mpv_get_property(m_mpv, "audio-params", MPV_FORMAT_NODE, &node) >= 0) {
        m_signalObs.decoder = Rayhum::SignalPath::parseAudioParamsVariant(nodeToVariant(&node));
        mpv_free_node_contents(&node);
    } else {
        m_signalObs.decoder = {};
    }
    if (mpv_get_property(m_mpv, "audio-out-params", MPV_FORMAT_NODE, &node) >= 0) {
        m_signalObs.output = Rayhum::SignalPath::parseAudioParamsVariant(nodeToVariant(&node));
        mpv_free_node_contents(&node);
    } else {
        m_signalObs.output = {};
    }
    if (char *ao = mpv_get_property_string(m_mpv, "current-ao")) {
        m_signalObs.currentAo = QString::fromUtf8(ao).trimmed();
        mpv_free(ao);
    } else {
        m_signalObs.currentAo.clear();
    }
}

void MpvController::refreshSignalPathFromMpv(bool includeCoreState)
{
    if (!m_mpv) return;

    int flagVal = 0;
    double dVal = 0.0;
    int64_t iVal = 0;

    if (mpv_get_property(m_mpv, "idle-active", MPV_FORMAT_FLAG, &flagVal) >= 0) {
        const bool idle = (flagVal != 0);
        if (includeCoreState && m_idleActive != idle) {
            m_idleActive = idle;
            emit idleActiveChanged();
        }
        m_signalObs.idleActive = idle;
    } else {
        m_signalObs.idleActive = m_idleActive;
    }

    if (includeCoreState) {
        if (char *p = mpv_get_property_string(m_mpv, "path")) {
            const QString val = QString::fromUtf8(p);
            mpv_free(p);
            if (m_currentPath != val) {
                m_currentPath = val;
                emit currentPathChanged();
            }
        } else if (!m_currentPath.isEmpty()) {
            m_currentPath.clear();
            emit currentPathChanged();
        }
        mpv_node trackNode{};
        if (mpv_get_property(m_mpv, "track-list", MPV_FORMAT_NODE, &trackNode) >= 0) {
            updateTracksFromNode(&trackNode);
            mpv_free_node_contents(&trackNode);
        }
        m_currentAudioId = (mpv_get_property(m_mpv, "aid", MPV_FORMAT_INT64, &iVal) >= 0) ? static_cast<int>(iVal) : 0;
        m_currentVideoId = (mpv_get_property(m_mpv, "vid", MPV_FORMAT_INT64, &iVal) >= 0) ? static_cast<int>(iVal) : 0;
        if (mpv_get_property(m_mpv, "speed", MPV_FORMAT_DOUBLE, &dVal) >= 0) m_speed = dVal;
        if (mpv_get_property(m_mpv, "volume", MPV_FORMAT_DOUBLE, &dVal) >= 0) m_volume = dVal;
        if (mpv_get_property(m_mpv, "mute", MPV_FORMAT_FLAG, &flagVal) >= 0) m_muted = (flagVal != 0);
        if (mpv_get_property(m_mpv, "duration", MPV_FORMAT_DOUBLE, &dVal) >= 0) m_duration = dVal;
        if (char *ac = mpv_get_property_string(m_mpv, "audio-codec-name")) {
            m_audioCodec = QString::fromUtf8(ac);
            mpv_free(ac);
        } else {
            m_audioCodec.clear();
        }
        if (mpv_get_property(m_mpv, "audio-bitrate", MPV_FORMAT_DOUBLE, &dVal) >= 0 && dVal > 500.0) {
            m_audioBitrateKbps = static_cast<int>(qRound(dVal / 1000.0));
        }
        syncHasMedia();
    }

    const QString normPath = normalizeMediaPath(m_currentPath);
    m_signalObs.pathKnown = !normPath.isEmpty();
    m_signalObs.path = normPath;
    m_signalObs.pathIsLocalFile = Rayhum::SignalPath::isLocalMediaPath(normPath);
    m_signalObs.selectedAudioId = m_currentAudioId;
    m_signalObs.selectedVideoId = m_currentVideoId;
    m_signalObs.audioCodecName = m_audioCodec;
    m_signalObs.audioBitrateKbps = m_audioBitrateKbps;
    m_signalObs.durationSec = m_duration;
    m_signalObs.speed = m_speed;
    m_signalObs.volume = m_volume;
    m_signalObs.muted = m_muted;

    if (char *ff = mpv_get_property_string(m_mpv, "file-format")) {
        m_signalObs.fileFormat = QString::fromUtf8(ff).trimmed();
        mpv_free(ff);
    } else {
        m_signalObs.fileFormat.clear();
    }
    if (mpv_get_property(m_mpv, "demuxer-via-network", MPV_FORMAT_FLAG, &flagVal) >= 0) {
        m_signalObs.viaNetwork = (flagVal != 0);
    } else {
        m_signalObs.viaNetwork.reset();
    }
    if (mpv_get_property(m_mpv, "seekable", MPV_FORMAT_FLAG, &flagVal) >= 0) {
        m_signalObs.seekable = (flagVal != 0);
    } else {
        m_signalObs.seekable.reset();
    }
    if (mpv_get_property(m_mpv, "partially-seekable", MPV_FORMAT_FLAG, &flagVal) >= 0) {
        m_signalObs.partiallySeekable = (flagVal != 0);
    } else {
        m_signalObs.partiallySeekable.reset();
    }
    if (char *rg = mpv_get_property_string(m_mpv, "replaygain")) {
        m_signalObs.replayGainMode = QString::fromUtf8(rg).trimmed();
        mpv_free(rg);
    } else {
        m_signalObs.replayGainMode.clear();
    }
    if (mpv_get_property(m_mpv, "audio-pitch-correction", MPV_FORMAT_FLAG, &flagVal) >= 0) {
        m_signalObs.pitchCorrectionKnown = true;
        m_signalObs.pitchCorrection = (flagVal != 0);
    } else {
        m_signalObs.pitchCorrectionKnown = false;
    }

    mpv_node node{};
    if (mpv_get_property(m_mpv, "af", MPV_FORMAT_NODE, &node) >= 0) {
        m_signalObs.filtersKnown = true;
        m_signalObs.filters = Rayhum::SignalPath::parseFiltersVariant(nodeToVariant(&node));
        mpv_free_node_contents(&node);
    } else {
        m_signalObs.filtersKnown = false;
        m_signalObs.filters.clear();
    }
    if (char *dev = mpv_get_property_string(m_mpv, "audio-device")) {
        m_signalObs.audioDevicePref = QString::fromUtf8(dev).trimmed();
        mpv_free(dev);
    } else {
        m_signalObs.audioDevicePref.clear();
    }
    if (mpv_get_property(m_mpv, "audio-device-list", MPV_FORMAT_NODE, &node) >= 0) {
        m_signalObs.deviceList = Rayhum::SignalPath::parseDeviceListVariant(nodeToVariant(&node));
        mpv_free_node_contents(&node);
    }

    readSignalPathOutputProperties();

    if (includeCoreState) {
        m_signalObs.fileLoaded = !m_signalObs.idleActive
            && m_signalObs.pathKnown
            && m_signalObs.tracksKnown
            && !m_signalObs.fileFormat.isEmpty();
    } else {
        m_signalObs.fileLoaded = m_fileLoaded && !m_signalObs.idleActive;
    }

    m_signalObs.outputCheckTimedOut = false;
    const bool hasCompleteOutput = m_signalObs.decoder.valid && m_signalObs.decoder.sampleRate > 0
        && m_signalObs.output.valid && m_signalObs.output.sampleRate > 0
        && !m_signalObs.currentAo.isEmpty();
    if (m_signalObs.fileLoaded && !m_signalObs.idleActive && !hasCompleteOutput) {
        m_signalCheckTimer.start();
    } else {
        m_signalCheckTimer.stop();
    }

    rebuildSignalPath();
    scheduleAsyncFlacPrecisionIfNeeded();
}

void MpvController::rebuildSignalPath()
{
    const Rayhum::SignalPath::EligibilityResult elig = Rayhum::SignalPath::classifyEligibility(m_signalObs);
    if (!elig.eligible && !m_lastSignalEligible) {
        return;
    }
    QVariantMap next = Rayhum::SignalPath::buildViewModel(m_signalObs);
    if (elig.eligible && m_signalObs.decoder.valid && m_signalObs.decoder.sampleRate > 0
        && m_signalObs.output.valid && m_signalObs.output.sampleRate > 0
        && !m_signalObs.currentAo.isEmpty()) {
        m_signalCheckTimer.stop();
    }
    m_lastSignalEligible = elig.eligible;
    if (next != m_audioSignalPath) {
        m_audioSignalPath = std::move(next);
        emit audioSignalPathChanged();
    }
}

void MpvController::scheduleAsyncFlacPrecisionIfNeeded()
{
    const Rayhum::SignalPath::EligibilityResult elig = Rayhum::SignalPath::classifyEligibility(m_signalObs);
    if (!elig.eligible || elig.selectedAudioIndex < 0 || elig.selectedAudioIndex >= m_signalObs.tracks.size()) {
        return;
    }
    const Rayhum::SignalPath::TrackFact &track = m_signalObs.tracks[elig.selectedAudioIndex];
    if (track.external || track.codec.trimmed().toLower() != QLatin1String("flac")) {
        return;
    }
    bool isNativeFlac = false;
    for (const QString &part : m_signalObs.fileFormat.toLower().split(QLatin1Char(','), Qt::SkipEmptyParts)) {
        if (part.trimmed() == QLatin1String("flac")) {
            isNativeFlac = true;
            break;
        }
    }
    if (!isNativeFlac) return;
    if (m_signalObs.verifiedSourceBitDepth > 0
        && m_signalObs.verifiedSourceGen == m_signalObs.loadGeneration
        && m_signalObs.verifiedSourceStreamId == track.id
        && m_signalObs.verifiedSourcePath == m_signalObs.path) {
        return;
    }
    const uint64_t gen = m_signalObs.loadGeneration;
    const int streamId = track.id;
    if (m_flacProbeInFlightGen == gen && m_flacProbeInFlightStreamId == streamId) {
        return;
    }
    m_flacProbeInFlightGen = gen;
    m_flacProbeInFlightStreamId = streamId;

    const QString pathCopy = m_signalObs.path;
    const QPointer<MpvController> self(this);
    (void)QtConcurrent::run([self, gen, streamId, pathCopy]() {
        const Rayhum::SignalPath::FlacStreamInfo info = Rayhum::SignalPath::readFlacStreamInfoFromFile(pathCopy);
        QMetaObject::invokeMethod(self, [self, gen, streamId, pathCopy, info]() {
            if (!self) return;
            if (!info.valid) return;
            if (self->m_signalObs.applyVerifiedSourcePrecision(gen, streamId, pathCopy,
                                                               info.bitsPerSample, false,
                                                               info.sampleRate, info.channels)) {
                self->rebuildSignalPath();
            }
        }, Qt::QueuedConnection);
    });
}

void MpvController::onMpvWakeup(void *ctx)
{
    auto *self = static_cast<MpvController *>(ctx);
    if (!self->m_wakeupPending.exchange(true, std::memory_order_acq_rel)) {
        emit self->mpvEventsPending();
    }
}

void MpvController::processMpvEvents()
{
    m_wakeupPending.store(false, std::memory_order_release);
    while (m_mpv) {
        mpv_event *ev = mpv_wait_event(m_mpv, 0);
        if (!ev || ev->event_id == MPV_EVENT_NONE) {
            break;
        }
        switch (ev->event_id) {
        case MPV_EVENT_PROPERTY_CHANGE:
            handlePropertyChange(ev->reply_userdata, static_cast<mpv_event_property *>(ev->data));
            break;
        case MPV_EVENT_COMMAND_REPLY:
            handleCommandReply(ev->reply_userdata, ev->error, static_cast<mpv_event_command *>(ev->data));
            break;
        case MPV_EVENT_HOOK: {
            auto *hook = static_cast<mpv_event_hook *>(ev->data);
            if (hook) {
                if (ev->reply_userdata == HOOK_ON_LOAD) {
                    handleOnLoadHook();
                } else if (ev->reply_userdata == HOOK_ON_PRELOADED) {
                    handleOnPreloadedHook();
                }
                mpv_hook_continue(m_mpv, hook->id);
            }
            break;
        }
        case MPV_EVENT_START_FILE:
            m_fileLoaded = false;
            m_restoringFile = true;
            m_position = 0.0;
            clearTransientMetadata();
            invalidateSignalPath(false);
            emit positionChanged();
            emit fileStarted(m_currentPath);
            break;
        case MPV_EVENT_FILE_LOADED:
            mpv_set_property_string(m_mpv, "playlist-start", "auto");
            syncLoadedStateFromMpv();
            m_fileLoaded = true;
            m_restoringFile = false;
            m_loadingQueue = false;
            m_playCountAccumSec = 0.0;
            m_playCountLastPos = m_position;
            m_playCountedForTrack = false;
            m_lastEmittedPosition = -1.0;
            m_posEmitTimer.restart();
            refreshSignalPathFromMpv(false);
            syncHasMedia();
            emit positionChanged();
            emitProgressCheckpoint();
            emitSessionQueueNow();
            break;
        case MPV_EVENT_END_FILE: {
            const auto *ef = static_cast<const mpv_event_end_file *>(ev->data);
            const bool failed = ef && (ef->reason == MPV_END_FILE_REASON_ERROR);
            flushPlaybackState();
            m_fileLoaded = false;
            m_restoringFile = false;
            m_playCountAccumSec = 0.0;
            m_playCountLastPos = -1.0;
            m_playCountedForTrack = false;
            invalidateSignalPath(failed);
            break;
        }
        case MPV_EVENT_AUDIO_RECONFIG:
            m_signalObs.clearOutputFields();
            if (m_signalObs.fileLoaded && !m_signalObs.idleActive) {
                m_signalCheckTimer.start();
            }
            rebuildSignalPath();
            break;
        case MPV_EVENT_QUEUE_OVERFLOW:
            invalidateSignalPath(false);
            refreshSignalPathFromMpv(true);
            break;
        default:
            break;
        }
    }
}

void MpvController::handlePropertyChange(uint64_t propId, mpv_event_property *prop)
{
    if (!prop) return;

    switch (propId) {
    case PROP_PAUSE:
        if (prop->format == MPV_FORMAT_FLAG) {
            bool val = *static_cast<int *>(prop->data) != 0;
            if (m_paused != val) {
                m_paused = val;
                emit pausedChanged();
            }
            if (val) {
                m_pauseCheckpointTimer.start();
            } else {
                m_pauseCheckpointTimer.stop();
            }
        }
        break;
    case PROP_IDLE_ACTIVE:
        if (prop->format == MPV_FORMAT_FLAG) {
            bool val = *static_cast<int *>(prop->data) != 0;
            if (m_idleActive != val) {
                m_idleActive = val;
                m_signalObs.idleActive = val;
                if (m_idleActive) {
                    m_fileLoaded = false;
                    m_position = 0.0;
                    m_signalObs.pathKnown = false;
                    m_signalObs.path.clear();
                    m_signalObs.pathIsLocalFile = false;
                    invalidateSignalPath(false);
                    emit positionChanged();
                } else {
                    rebuildSignalPath();
                }
                emit idleActiveChanged();
                syncHasMedia();
            }
        }
        break;
    case PROP_TIME_POS:
        if (prop->format == MPV_FORMAT_DOUBLE) {
            double val = *static_cast<double *>(prop->data);
            if (!qFuzzyCompare(m_position, val)) {
                m_position = val;

                // Throttle high-frequency frame-rate time-pos emissions to keep the GUI thread idle
                // during smooth video playback (~5 Hz video, ~30 Hz audio for karaoke/waveform, instant on seek/pause).
                const bool jumped = (m_lastEmittedPosition < 0.0) || (qAbs(val - m_lastEmittedPosition) >= 0.45);
                const qint64 minIntervalMs = m_hasVideo ? 200 : 33;
                if (jumped || m_paused || !m_fileLoaded || m_posEmitTimer.elapsed() >= minIntervalMs) {
                    m_lastEmittedPosition = val;
                    m_posEmitTimer.restart();
                    emit positionChanged();
                }

                // Genuine audio-only play count: accumulate real contiguous listening seconds
                // (never double-counts pauses/seeks; resets cleanly if track loops back to start)
                if (m_fileLoaded && !m_paused && !m_hasVideo && !m_currentPath.isEmpty()) {
                    if (m_playCountLastPos >= 0.0) {
                        const double delta = val - m_playCountLastPos;
                        if (delta > 0.0 && delta <= 2.5) {
                            m_playCountAccumSec += delta;
                        } else if (m_playCountedForTrack && m_playCountLastPos > 10.0 && val < 2.0) {
                            m_playCountedForTrack = false;
                            m_playCountAccumSec = 0.0;
                        }
                    }
                    m_playCountLastPos = val;

                    if (!m_playCountedForTrack) {
                        const double threshold = (m_duration > 1.0)
                            ? qMin(25.0, qMax(4.0, m_duration * 0.35))
                            : 15.0;
                        if (m_playCountAccumSec >= threshold) {
                            m_playCountedForTrack = true;
                            emit audioPlayCounted(m_currentPath);
                        }
                    }
                } else {
                    m_playCountLastPos = val;
                }

                if (m_fileLoaded && m_progressTimer.elapsed() >= 10000) {
                    emitProgressCheckpoint();
                }
            }
        } else if (prop->format == MPV_FORMAT_NONE) {
            if (!m_fileLoaded) {
                m_position = 0.0;
                m_lastEmittedPosition = -1.0;
                emit positionChanged();
            }
        }
        break;
    case PROP_DURATION:
        if (prop->format == MPV_FORMAT_DOUBLE) {
            double val = *static_cast<double *>(prop->data);
            if (!qFuzzyCompare(m_duration, val)) {
                m_duration = val;
                emit durationChanged();
            }
        } else if (prop->format == MPV_FORMAT_NONE) {
            m_duration = 0.0;
            emit durationChanged();
        }
        break;
    case PROP_VOLUME:
        if (prop->format == MPV_FORMAT_DOUBLE) {
            double val = *static_cast<double *>(prop->data);
            if (!qFuzzyCompare(m_volume, val)) {
                m_volume = val;
                m_signalObs.volume = val;
                emit volumeChanged();
                rebuildSignalPath();
            }
        }
        break;
    case PROP_MUTE:
        if (prop->format == MPV_FORMAT_FLAG) {
            bool val = *static_cast<int *>(prop->data) != 0;
            if (m_muted != val) {
                m_muted = val;
                m_signalObs.muted = val;
                emit mutedChanged();
                rebuildSignalPath();
            }
        }
        break;
    case PROP_SPEED:
        if (prop->format == MPV_FORMAT_DOUBLE) {
            double val = *static_cast<double *>(prop->data);
            if (!qFuzzyCompare(m_speed, val)) {
                m_speed = val;
                m_signalObs.speed = val;
                emit speedChanged();
                rebuildSignalPath();
            }
        }
        break;
    case PROP_MEDIA_TITLE:
        if (prop->format == MPV_FORMAT_STRING) {
            QString val = QString::fromUtf8(*static_cast<char **>(prop->data));
            if (m_mediaTitle != val) {
                m_mediaTitle = val;
                emit mediaTitleChanged();
            }
        } else if (prop->format == MPV_FORMAT_NONE) {
            m_mediaTitle.clear();
            emit mediaTitleChanged();
        }
        break;
    case PROP_FILENAME:
        if (prop->format == MPV_FORMAT_STRING) {
            QString val = QString::fromUtf8(*static_cast<char **>(prop->data));
            if (m_filename != val) {
                m_filename = val;
                emit filenameChanged();
                emit mediaTitleChanged();
            }
        } else if (prop->format == MPV_FORMAT_NONE) {
            m_filename.clear();
            emit filenameChanged();
        }
        break;
    case PROP_PATH:
        if (prop->format == MPV_FORMAT_STRING) {
            QString val = QString::fromUtf8(*static_cast<char **>(prop->data));
            if (m_currentPath != val) {
                if (m_fileLoaded) {
                    flushPlaybackState();
                    m_fileLoaded = false;
                }
                clearTransientMetadata();
                m_currentPath = val;
                const QString normPath = normalizeMediaPath(val);
                m_signalObs.pathKnown = !normPath.isEmpty();
                m_signalObs.path = normPath;
                m_signalObs.pathIsLocalFile = Rayhum::SignalPath::isLocalMediaPath(normPath);
                m_signalObs.clearVerifiedSourcePrecision();
                emit currentPathChanged();
                syncHasMedia();
                rebuildSignalPath();
            }
        } else if (prop->format == MPV_FORMAT_NONE) {
            if (m_fileLoaded) {
                flushPlaybackState();
                m_fileLoaded = false;
            }
            if (!m_currentPath.isEmpty()) {
                clearTransientMetadata();
                m_currentPath.clear();
                m_signalObs.pathKnown = false;
                m_signalObs.path.clear();
                m_signalObs.pathIsLocalFile = false;
                invalidateSignalPath(false);
                emit currentPathChanged();
            }
            syncHasMedia();
        }
        break;
    case PROP_TRACK_LIST:
        if (prop->format == MPV_FORMAT_NODE) {
            updateTracksFromNode(static_cast<mpv_node *>(prop->data));
        }
        break;
    case PROP_CHAPTER_LIST:
        if (prop->format == MPV_FORMAT_NODE) {
            updateChaptersFromNode(static_cast<mpv_node *>(prop->data));
        }
        break;
    case PROP_CHAPTER:
        if (prop->format == MPV_FORMAT_INT64) {
            int val = static_cast<int>(*static_cast<int64_t *>(prop->data));
            if (m_currentChapter != val) {
                m_currentChapter = val;
                emit currentChapterChanged();
            }
        } else if (prop->format == MPV_FORMAT_NONE) {
            m_currentChapter = -1;
            emit currentChapterChanged();
        }
        break;
    case PROP_PLAYLIST:
        if (prop->format == MPV_FORMAT_NODE) {
            updatePlaylistFromNode(static_cast<mpv_node *>(prop->data));
        }
        break;
    case PROP_PLAYLIST_POS:
        if (prop->format == MPV_FORMAT_INT64) {
            int val = static_cast<int>(*static_cast<int64_t *>(prop->data));
            if (m_playlistPos != val) {
                m_playlistPos = val;
                emit playlistChanged();
                if (m_fileLoaded && !m_restoringFile && !m_loadingQueue) {
                    emitSessionQueueNow();
                }
            }
        } else if (prop->format == MPV_FORMAT_NONE) {
            m_playlistPos = -1;
            emit playlistChanged();
        }
        break;
    case PROP_LOOP_FILE:
    case PROP_LOOP_PLAYLIST: {
        char *lf = mpv_get_property_string(m_mpv, "loop-file");
        char *lp = mpv_get_property_string(m_mpv, "loop-playlist");
        QString sLf = lf ? QString::fromUtf8(lf) : QStringLiteral("no");
        QString sLp = lp ? QString::fromUtf8(lp) : QStringLiteral("no");
        if (lf) mpv_free(lf);
        if (lp) mpv_free(lp);

        QString mode = QStringLiteral("off");
        if (sLf == QStringLiteral("inf") || sLf == QStringLiteral("yes")) {
            mode = QStringLiteral("one");
        } else if (sLp == QStringLiteral("inf") || sLp == QStringLiteral("yes")) {
            mode = QStringLiteral("all");
        }
        if (m_loopMode != mode) {
            m_loopMode = mode;
            emit loopModeChanged();
        }
        break;
    }
    case PROP_AB_LOOP_A:
        m_abLoopA = (prop->format == MPV_FORMAT_DOUBLE) ? *static_cast<double *>(prop->data) : -1.0;
        emit abLoopChanged();
        break;
    case PROP_AB_LOOP_B:
        m_abLoopB = (prop->format == MPV_FORMAT_DOUBLE) ? *static_cast<double *>(prop->data) : -1.0;
        emit abLoopChanged();
        break;
    case PROP_SUB_DELAY:
        if (prop->format == MPV_FORMAT_DOUBLE) {
            m_subDelay = *static_cast<double *>(prop->data);
            emit subDelayChanged();
        }
        break;
    case PROP_AUDIO_DELAY:
        if (prop->format == MPV_FORMAT_DOUBLE) {
            m_audioDelay = *static_cast<double *>(prop->data);
            emit audioDelayChanged();
        }
        break;
    case PROP_SUB_SCALE:
        if (prop->format == MPV_FORMAT_DOUBLE) {
            m_subScale = *static_cast<double *>(prop->data);
            emit subScaleChanged();
        }
        break;
    case PROP_SUB_VISIBILITY:
        if (prop->format == MPV_FORMAT_FLAG) {
            m_subVisible = *static_cast<int *>(prop->data) != 0;
            emit subVisibleChanged();
        }
        break;
    case PROP_DEBAND:
        if (prop->format == MPV_FORMAT_FLAG) {
            m_deband = *static_cast<int *>(prop->data) != 0;
            emit videoSettingsChanged();
        }
        break;
    case PROP_DEINTERLACE:
        if (prop->format == MPV_FORMAT_FLAG) {
            m_deinterlace = *static_cast<int *>(prop->data) != 0;
            emit videoSettingsChanged();
        }
        break;
    case PROP_VIDEO_ROTATE:
        if (prop->format == MPV_FORMAT_INT64) {
            m_videoRotate = static_cast<int>(*static_cast<int64_t *>(prop->data));
            emit videoSettingsChanged();
            emit videoGeometryChanged();
        }
        break;
    case PROP_VIDEO_ZOOM:
        if (prop->format == MPV_FORMAT_DOUBLE) {
            m_videoZoom = *static_cast<double *>(prop->data);
            emit videoSettingsChanged();
            emit videoGeometryChanged();
        }
        break;
    case PROP_ASPECT_OVERRIDE:
        if (prop->format == MPV_FORMAT_STRING) {
            QString val = QString::fromUtf8(*static_cast<char **>(prop->data));
            m_aspectOverride = normalizeAspectString(val);
            emit videoSettingsChanged();
            emit videoGeometryChanged();
        }
        break;
    case PROP_HWDEC_CURRENT:
        m_hwdecCurrent = (prop->format == MPV_FORMAT_STRING)
            ? QString::fromUtf8(*static_cast<char **>(prop->data)) : QStringLiteral("no");
        emit techInfoChanged();
        break;
    case PROP_VIDEO_CODEC:
        m_videoCodec = (prop->format == MPV_FORMAT_STRING)
            ? QString::fromUtf8(*static_cast<char **>(prop->data)) : QString();
        emit techInfoChanged();
        break;
    case PROP_WIDTH:
        m_videoWidth = (prop->format == MPV_FORMAT_INT64)
            ? static_cast<int>(*static_cast<int64_t *>(prop->data)) : 0;
        emit techInfoChanged();
        emit videoGeometryChanged();
        break;
    case PROP_HEIGHT:
        m_videoHeight = (prop->format == MPV_FORMAT_INT64)
            ? static_cast<int>(*static_cast<int64_t *>(prop->data)) : 0;
        emit techInfoChanged();
        emit videoGeometryChanged();
        break;
    case PROP_SUB_TEXT: {
        const QString nextSub = (prop->format == MPV_FORMAT_STRING && prop->data)
            ? QString::fromUtf8(*static_cast<char **>(prop->data)).trimmed()
            : QString();
        if (m_currentSubText != nextSub) {
            m_currentSubText = nextSub;
            emit currentSubTextChanged();
        }
        break;
    }
    case PROP_VIDEO_ASPECT: {
        const double nextAspect = (prop->format == MPV_FORMAT_DOUBLE && prop->data)
            ? *static_cast<double *>(prop->data) : 0.0;
        if (!qFuzzyCompare(m_videoAspect + 1.0, nextAspect + 1.0)) {
            m_videoAspect = nextAspect;
            emit videoGeometryChanged();
        }
        break;
    }
    case PROP_OSD_DIMENSIONS: {
        QVariantMap nextDims;
        if (prop->format == MPV_FORMAT_NODE && prop->data) {
            nextDims = nodeToVariant(static_cast<const mpv_node *>(prop->data)).toMap();
        }
        if (m_osdDimensions != nextDims) {
            m_osdDimensions = nextDims;
            emit videoGeometryChanged();
        }
        break;
    }
    case PROP_CONTAINER_FPS:
        m_fps = (prop->format == MPV_FORMAT_DOUBLE) ? *static_cast<double *>(prop->data) : 0.0;
        emit techInfoChanged();
        break;
    case PROP_AUDIO_CODEC:
        m_audioCodec = (prop->format == MPV_FORMAT_STRING)
            ? QString::fromUtf8(*static_cast<char **>(prop->data)) : QString();
        m_signalObs.audioCodecName = m_audioCodec;
        emit techInfoChanged();
        rebuildSignalPath();
        break;
    case PROP_AUDIO_BITRATE:
        if (prop->format == MPV_FORMAT_DOUBLE) {
            const double bps = *static_cast<double *>(prop->data);
            const int kbps = bps > 500.0 ? static_cast<int>(qRound(bps / 1000.0)) : 0;
            // Suppress frequent VBR audio-bitrate signal churn during video playback (HUD badge is Audio-only)
            if (kbps > 0 && (m_audioBitrateKbps == 0 || (!m_hasVideo && qAbs(m_audioBitrateKbps - kbps) >= 4))) {
                m_audioBitrateKbps = kbps;
                m_signalObs.audioBitrateKbps = kbps;
                emit techInfoChanged();
                rebuildSignalPath();
            }
        }
        break;
    case PROP_PAUSED_FOR_CACHE:
        if (prop->format == MPV_FORMAT_FLAG) {
            m_pausedForCache = *static_cast<int *>(prop->data) != 0;
            emit pausedForCacheChanged();
        }
        break;
    case PROP_CACHE_BUFFERING:
        if (prop->format == MPV_FORMAT_INT64) {
            m_cacheBuffering = static_cast<int>(*static_cast<int64_t *>(prop->data));
            emit cacheBufferingChanged();
        }
        break;
    case PROP_METADATA:
        if (prop->format == MPV_FORMAT_NODE) {
            updateMetadataFromNode(static_cast<mpv_node *>(prop->data));
        }
        break;
    case PROP_VID:
        m_currentVideoId = (prop->format == MPV_FORMAT_INT64) ? static_cast<int>(*static_cast<int64_t *>(prop->data)) : 0;
        m_signalObs.selectedVideoId = m_currentVideoId;
        emit tracksChanged();
        rebuildSignalPath();
        break;
    case PROP_AID: {
        const int nextAid = (prop->format == MPV_FORMAT_INT64) ? static_cast<int>(*static_cast<int64_t *>(prop->data)) : 0;
        const bool aidChanged = (m_currentAudioId != nextAid);
        m_currentAudioId = nextAid;
        m_signalObs.selectedAudioId = nextAid;
        if (aidChanged) {
            m_signalObs.decoder = {};
            m_signalObs.clearOutputFields();
            m_signalObs.clearVerifiedSourcePrecision();
            m_flacProbeInFlightStreamId = 0;
            if (m_signalObs.fileLoaded && !m_signalObs.idleActive && nextAid > 0) {
                m_signalCheckTimer.start();
            } else {
                m_signalCheckTimer.stop();
            }
        }
        emit tracksChanged();
        rebuildSignalPath();
        if (aidChanged) {
            scheduleAsyncFlacPrecisionIfNeeded();
        }
        break;
    }
    case PROP_SID:
        m_currentSubId = (prop->format == MPV_FORMAT_INT64) ? static_cast<int>(*static_cast<int64_t *>(prop->data)) : 0;
        emit tracksChanged();
        break;
    case PROP_SECONDARY_SID:
        m_currentSecondarySubId = (prop->format == MPV_FORMAT_INT64) ? static_cast<int>(*static_cast<int64_t *>(prop->data)) : 0;
        emit tracksChanged();
        break;
    case PROP_AUDIO_PARAMS:
        m_signalObs.decoder = (prop->format == MPV_FORMAT_NODE)
            ? Rayhum::SignalPath::parseAudioParamsVariant(nodeToVariant(static_cast<mpv_node *>(prop->data)))
            : Rayhum::SignalPath::AudioParamsFact{};
        rebuildSignalPath();
        break;
    case PROP_AUDIO_OUT_PARAMS:
        m_signalObs.output = (prop->format == MPV_FORMAT_NODE)
            ? Rayhum::SignalPath::parseAudioParamsVariant(nodeToVariant(static_cast<mpv_node *>(prop->data)))
            : Rayhum::SignalPath::AudioParamsFact{};
        if (m_signalObs.output.valid) {
            // Re-read current-ao when fresh output params arrive (mpv does not re-emit
            // current-ao when the backend stays the same across an audio-reconfig).
            if (m_signalObs.currentAo.isEmpty() && m_mpv) {
                if (char *ao = mpv_get_property_string(m_mpv, "current-ao")) {
                    m_signalObs.currentAo = QString::fromUtf8(ao).trimmed();
                    mpv_free(ao);
                }
            }
        } else {
            m_signalObs.currentAo.clear();
        }
        rebuildSignalPath();
        break;
    case PROP_CURRENT_AO:
        m_signalObs.currentAo = (prop->format == MPV_FORMAT_STRING)
            ? QString::fromUtf8(*static_cast<char **>(prop->data)).trimmed()
            : QString();
        rebuildSignalPath();
        break;
    case PROP_AUDIO_DEVICE:
        m_signalObs.audioDevicePref = (prop->format == MPV_FORMAT_STRING)
            ? QString::fromUtf8(*static_cast<char **>(prop->data)).trimmed()
            : QString();
        rebuildSignalPath();
        break;
    case PROP_AUDIO_DEVICE_LIST:
        m_signalObs.deviceList = (prop->format == MPV_FORMAT_NODE)
            ? Rayhum::SignalPath::parseDeviceListVariant(nodeToVariant(static_cast<mpv_node *>(prop->data)))
            : QVector<Rayhum::SignalPath::DeviceFact>{};
        rebuildSignalPath();
        break;
    case PROP_REPLAYGAIN:
        m_signalObs.replayGainMode = (prop->format == MPV_FORMAT_STRING)
            ? QString::fromUtf8(*static_cast<char **>(prop->data)).trimmed()
            : QString();
        rebuildSignalPath();
        break;
    case PROP_PITCH_CORRECTION:
        if (prop->format == MPV_FORMAT_FLAG) {
            m_signalObs.pitchCorrectionKnown = true;
            m_signalObs.pitchCorrection = *static_cast<int *>(prop->data) != 0;
        } else {
            m_signalObs.pitchCorrectionKnown = false;
        }
        rebuildSignalPath();
        break;
    case PROP_AF:
        if (prop->format == MPV_FORMAT_NODE) {
            m_signalObs.filtersKnown = true;
            m_signalObs.filters = Rayhum::SignalPath::parseFiltersVariant(nodeToVariant(static_cast<mpv_node *>(prop->data)));
        } else {
            m_signalObs.filtersKnown = false;
            m_signalObs.filters.clear();
        }
        rebuildSignalPath();
        break;
    case PROP_FILE_FORMAT:
        m_signalObs.fileFormat = (prop->format == MPV_FORMAT_STRING)
            ? QString::fromUtf8(*static_cast<char **>(prop->data)).trimmed()
            : QString();
        rebuildSignalPath();
        scheduleAsyncFlacPrecisionIfNeeded();
        break;
    case PROP_DEMUXER_VIA_NETWORK:
        if (prop->format == MPV_FORMAT_FLAG) {
            m_signalObs.viaNetwork = (*static_cast<int *>(prop->data) != 0);
        } else {
            m_signalObs.viaNetwork.reset();
        }
        rebuildSignalPath();
        break;
    case PROP_SEEKABLE:
        if (prop->format == MPV_FORMAT_FLAG) {
            m_signalObs.seekable = (*static_cast<int *>(prop->data) != 0);
        } else {
            m_signalObs.seekable.reset();
        }
        rebuildSignalPath();
        break;
    case PROP_PARTIALLY_SEEKABLE:
        if (prop->format == MPV_FORMAT_FLAG) {
            m_signalObs.partiallySeekable = (*static_cast<int *>(prop->data) != 0);
        } else {
            m_signalObs.partiallySeekable.reset();
        }
        rebuildSignalPath();
        break;
    default:
        break;
    }
}

QVariant MpvController::nodeToVariant(const mpv_node *node)
{
    if (!node) return {};
    switch (node->format) {
    case MPV_FORMAT_STRING:
        return QString::fromUtf8(node->u.string);
    case MPV_FORMAT_FLAG:
        return node->u.flag != 0;
    case MPV_FORMAT_INT64:
        return static_cast<qlonglong>(node->u.int64);
    case MPV_FORMAT_DOUBLE:
        return node->u.double_;
    case MPV_FORMAT_NODE_ARRAY: {
        QVariantList list;
        if (node->u.list) {
            list.reserve(node->u.list->num);
            for (int i = 0; i < node->u.list->num; ++i) {
                list.append(nodeToVariant(&node->u.list->values[i]));
            }
        }
        return list;
    }
    case MPV_FORMAT_NODE_MAP: {
        QVariantMap map;
        if (node->u.list) {
            for (int i = 0; i < node->u.list->num; ++i) {
                map.insert(QString::fromUtf8(node->u.list->keys[i]),
                           nodeToVariant(&node->u.list->values[i]));
            }
        }
        return map;
    }
    default:
        return {};
    }
}

void MpvController::updateTracksFromNode(const mpv_node *node)
{
    m_videoTracks.clear();
    m_audioTracks.clear();
    m_subtitleTracks.clear();
    m_signalObs.tracks.clear();

    bool foundRealVideo = false;
    bool foundAudio = false;

    const QVariantList list = nodeToVariant(node).toList();
    m_signalObs.tracks.reserve(list.size());
    for (const QVariant &item : list) {
        QVariantMap t = item.toMap();
        const QString type = t.value(QStringLiteral("type")).toString();
        const int id = t.value(QStringLiteral("id")).toInt();
        const QString lang = t.value(QStringLiteral("lang")).toString();
        const QString title = t.value(QStringLiteral("title")).toString();
        const QString codec = t.value(QStringLiteral("codec")).toString();
        const bool selected = t.value(QStringLiteral("selected")).toBool();
        const bool isAlbumArt = t.value(QStringLiteral("albumart")).toBool() || t.value(QStringLiteral("image")).toBool();

        Rayhum::SignalPath::TrackFact fact;
        fact.id = id;
        fact.type = type;
        fact.selected = selected;
        fact.external = t.value(QStringLiteral("external")).toBool();
        fact.albumArt = t.value(QStringLiteral("albumart")).toBool(); // strict: do not promote arbitrary image
        fact.image = t.value(QStringLiteral("image")).toBool();
        fact.codec = codec;
        fact.codecDesc = t.value(QStringLiteral("codec-desc")).toString();
        fact.formatName = t.value(QStringLiteral("format-name")).toString();
        fact.demuxSampleRate = t.value(QStringLiteral("demux-samplerate")).toInt();
        fact.demuxChannelCount = t.value(QStringLiteral("demux-channel-count")).toInt();
        fact.demuxChannels = t.value(QStringLiteral("demux-channels")).toString();
        fact.demuxBitrate = t.value(QStringLiteral("demux-bitrate")).toLongLong();
        fact.ffIndex = t.contains(QStringLiteral("ff-index")) ? t.value(QStringLiteral("ff-index")).toInt() : -1;
        m_signalObs.tracks.append(std::move(fact));

        QStringList parts;
        if (!title.isEmpty()) parts << title;
        if (!lang.isEmpty()) parts << lang.toUpper();
        if (!codec.isEmpty()) parts << codec.toUpper();
        if (type == QStringLiteral("video")) {
            int w = t.value(QStringLiteral("demux-w")).toInt();
            int h = t.value(QStringLiteral("demux-h")).toInt();
            if (w > 0 && h > 0) parts << QStringLiteral("%1x%2").arg(w).arg(h);
        } else if (type == QStringLiteral("audio")) {
            int ch = t.value(QStringLiteral("demux-channel-count")).toInt();
            if (ch > 0) parts << QStringLiteral("%1ch").arg(ch);
        }
        if (t.value(QStringLiteral("forced")).toBool()) parts << QStringLiteral("Forced");
        if (t.value(QStringLiteral("external")).toBool()) parts << QStringLiteral("External");

        const bool isExternal = t.value(QStringLiteral("external")).toBool();
        const QString externalFilename = t.value(QStringLiteral("external-filename")).toString();

        QVariantMap entry;
        entry.insert(QStringLiteral("id"), id);
        entry.insert(QStringLiteral("selected"), selected);
        entry.insert(QStringLiteral("lang"), lang);
        entry.insert(QStringLiteral("title"), title);
        entry.insert(QStringLiteral("codec"), codec);
        entry.insert(QStringLiteral("external"), isExternal);
        entry.insert(QStringLiteral("externalFilename"), externalFilename);
        entry.insert(QStringLiteral("label"), parts.isEmpty() ? QStringLiteral("Track %1").arg(id) : parts.join(QStringLiteral("  ")));

        if (type == QStringLiteral("video")) {
            if (!isAlbumArt) foundRealVideo = true;
            m_videoTracks.append(entry);
        } else if (type == QStringLiteral("audio")) {
            foundAudio = true;
            m_audioTracks.append(entry);
        } else if (type == QStringLiteral("sub")) {
            m_subtitleTracks.append(entry);
        }
    }

    if (m_hasVideo != foundRealVideo) {
        m_hasVideo = foundRealVideo;
        emit hasVideoChanged();
    }
    if (m_hasAudio != foundAudio) {
        m_hasAudio = foundAudio;
        emit hasAudioChanged();
    }
    m_signalObs.tracksKnown = true;
    emit tracksChanged();
    rebuildSignalPath();
    scheduleAsyncFlacPrecisionIfNeeded();
}

void MpvController::updateChaptersFromNode(const mpv_node *node)
{
    m_chapters.clear();
    const QVariantList list = nodeToVariant(node).toList();
    for (int i = 0; i < list.size(); ++i) {
        const QVariantMap ch = list[i].toMap();
        QVariantMap entry;
        entry.insert(QStringLiteral("index"), i);
        entry.insert(QStringLiteral("time"), ch.value(QStringLiteral("time")).toDouble());
        QString title = ch.value(QStringLiteral("title")).toString();
        if (title.isEmpty()) title = QStringLiteral("Chapter %1").arg(i + 1);
        entry.insert(QStringLiteral("title"), title);
        entry.insert(QStringLiteral("timeText"), formatTime(entry.value(QStringLiteral("time")).toDouble()));
        m_chapters.append(entry);
    }
    emit chaptersChanged();
    emit currentChapterChanged();
}

void MpvController::updatePlaylistFromNode(const mpv_node *node)
{
    m_playlistItems.clear();
    const QVariantList list = nodeToVariant(node).toList();
    for (int i = 0; i < list.size(); ++i) {
        const QVariantMap item = list[i].toMap();
        const QString path = item.value(QStringLiteral("filename")).toString();
        QString title = item.value(QStringLiteral("title")).toString();
        if (title.isEmpty()) {
            title = QFileInfo(path).completeBaseName();
            if (title.isEmpty()) title = path;
        }
        QVariantMap entry;
        entry.insert(QStringLiteral("index"), i);
        entry.insert(QStringLiteral("path"), path);
        entry.insert(QStringLiteral("title"), title);
        entry.insert(QStringLiteral("current"), item.value(QStringLiteral("current")).toBool());
        m_playlistItems.append(entry);
    }
    emit playlistChanged();
    if (m_fileLoaded && !m_restoringFile && !m_loadingQueue && !m_playlistItems.isEmpty()) {
        emitSessionQueueNow();
        savePlaybackStateNow(false);
    }
}

void MpvController::updateMetadataFromNode(const mpv_node *node)
{
    const QVariantMap meta = nodeToVariant(node).toMap();
    auto findMeta = [&](const QStringList &keys) -> QString {
        for (const QString &k : keys) {
            for (auto it = meta.cbegin(); it != meta.cend(); ++it) {
                if (it.key().compare(k, Qt::CaseInsensitive) == 0) {
                    const QString v = it.value().toString().trimmed();
                    if (!v.isEmpty()) return v;
                }
            }
        }
        return {};
    };
    m_tagTitle = findMeta({QStringLiteral("title")});
    m_artist = findMeta({QStringLiteral("artist"), QStringLiteral("album_artist"), QStringLiteral("performer")});
    m_album = findMeta({QStringLiteral("album")});
    m_embeddedLyrics = findMeta({
        QStringLiteral("lyrics"),
        QStringLiteral("lyrics-eng"),
        QStringLiteral("unsyncedlyrics"),
        QStringLiteral("unsynced lyrics"),
        QStringLiteral("uslt"),
        QStringLiteral("sylt"),
    });
    if (m_embeddedLyrics.isEmpty()) {
        for (auto it = meta.cbegin(); it != meta.cend(); ++it) {
            if (it.key().startsWith(QStringLiteral("lyrics-"), Qt::CaseInsensitive)
                || it.key().startsWith(QStringLiteral("lyrics_"), Qt::CaseInsensitive)) {
                const QString v = it.value().toString().trimmed();
                if (!v.isEmpty()) {
                    m_embeddedLyrics = v;
                    break;
                }
            }
        }
    }
    emit metadataChanged();
    emit mediaTitleChanged();
}

void MpvController::clearTransientMetadata()
{
    const bool hadMeta = !m_tagTitle.isEmpty() || !m_artist.isEmpty() || !m_album.isEmpty() || !m_embeddedLyrics.isEmpty();
    const bool hadTitle = !m_mediaTitle.isEmpty() || !m_filename.isEmpty();
    const bool hadTech = !m_audioCodec.isEmpty() || m_audioBitrateKbps != 0;
    const bool hadDur = m_duration > 0.0;

    const bool hadSubText = !m_currentSubText.isEmpty();
    const bool hadAspect = m_videoAspect > 0.0 || !m_osdDimensions.isEmpty();

    m_tagTitle.clear();
    m_artist.clear();
    m_album.clear();
    m_embeddedLyrics.clear();
    m_mediaTitle.clear();
    m_filename.clear();
    m_audioCodec.clear();
    m_audioBitrateKbps = 0;
    m_duration = 0.0;
    m_currentSubText.clear();
    m_videoAspect = 0.0;
    m_osdDimensions.clear();

    if (hadMeta) emit metadataChanged();
    if (hadTitle || hadMeta) emit mediaTitleChanged();
    if (hadTech) emit techInfoChanged();
    if (hadDur) emit durationChanged();
    if (hadSubText) emit currentSubTextChanged();
    if (hadAspect) emit videoGeometryChanged();
}

QStringList MpvController::currentQueuePaths() const
{
    QStringList paths;
    paths.reserve(m_playlistItems.size());
    for (const QVariant &v : m_playlistItems) {
        const QString p = normalizeMediaKey(v.toMap().value(QStringLiteral("path")).toString());
        if (!p.isEmpty()) paths.append(p);
    }
    if (paths.isEmpty() && !m_currentPath.isEmpty()) {
        const QString cur = normalizeMediaKey(m_currentPath);
        if (!cur.isEmpty()) paths.append(cur);
    }
    return paths;
}

void MpvController::emitSessionQueueNow()
{
    if (!m_fileLoaded || m_restoringFile || m_loadingQueue) return;
    const QStringList paths = currentQueuePaths();
    if (paths.isEmpty()) return;
    emit sessionQueueUpdated(paths, m_playlistPos, m_shuffled, m_loopMode);
}

void MpvController::applyLoopModeInternal(const QString &mode)
{
    if (mode == QStringLiteral("all")) {
        mpv_set_property_string(m_mpv, "loop-playlist", "inf");
        mpv_set_property_string(m_mpv, "loop-file", "no");
    } else if (mode == QStringLiteral("one")) {
        mpv_set_property_string(m_mpv, "loop-playlist", "no");
        mpv_set_property_string(m_mpv, "loop-file", "inf");
    } else {
        mpv_set_property_string(m_mpv, "loop-playlist", "no");
        mpv_set_property_string(m_mpv, "loop-file", "no");
    }
    const QString norm = (mode == QStringLiteral("all") || mode == QStringLiteral("one")) ? mode : QStringLiteral("off");
    if (m_loopMode != norm) {
        m_loopMode = norm;
        emit loopModeChanged();
    }
}

void MpvController::loadQueueAroundIndex(const QStringList &paths, int startIndex, double startPos)
{
    if (paths.isEmpty()) return;
    const int targetIdx = qBound(0, startIndex, paths.size() - 1);

    m_loadingQueue = true;

    // Ensure startup prepare_playlist() picks targetIdx even if called right after mpv_initialize()
    int64_t startPosOpt = targetIdx;
    mpv_set_property(m_mpv, "playlist-start", MPV_FORMAT_INT64, &startPosOpt);

    // 1. Load the target track directly so track 0 never flashes when starting at index > 0
    const QByteArray targetUtf8 = paths[targetIdx].toUtf8();
    if (startPos > 1.0) {
        const QByteArray opts = QStringLiteral("start=%1").arg(startPos, 0, 'f', 2).toUtf8();
        const char *args[] = {"loadfile", targetUtf8.constData(), "replace", "-1", opts.constData(), nullptr};
        if (mpv_command(m_mpv, args) < 0) {
            const char *legacyArgs[] = {"loadfile", targetUtf8.constData(), "replace", opts.constData(), nullptr};
            mpv_command(m_mpv, legacyArgs);
        }
    } else {
        const char *args[] = {"loadfile", targetUtf8.constData(), "replace", nullptr};
        mpv_command(m_mpv, args);
    }

    // 2. Insert tracks before targetIdx cleanly ahead of the playing entry
    for (int i = 0; i < targetIdx; ++i) {
        const QByteArray utf8 = paths[i].toUtf8();
        const QByteArray idxStr = QByteArray::number(i);
        const char *insArgs[] = {"loadfile", utf8.constData(), "insert-at", idxStr.constData(), nullptr};
        if (mpv_command(m_mpv, insArgs) < 0) {
            const char *appArgs[] = {"loadfile", utf8.constData(), "append", nullptr};
            if (mpv_command(m_mpv, appArgs) >= 0) {
                const QByteArray lastStr = QByteArray::number(i + 1);
                const char *mvArgs[] = {"playlist-move", lastStr.constData(), idxStr.constData(), nullptr};
                mpv_command(m_mpv, mvArgs);
            }
        }
    }

    // 3. Append tracks after targetIdx
    for (int i = targetIdx + 1; i < paths.size(); ++i) {
        const QByteArray utf8 = paths[i].toUtf8();
        const char *appArgs[] = {"loadfile", utf8.constData(), "append", nullptr};
        mpv_command(m_mpv, appArgs);
    }

    // Sync playlist model immediately so UI shows the full queue without waiting for async ticks
    mpv_node plNode{};
    if (mpv_get_property(m_mpv, "playlist", MPV_FORMAT_NODE, &plNode) >= 0) {
        updatePlaylistFromNode(&plNode);
        mpv_free_node_contents(&plNode);
    }
    int64_t posVal = targetIdx;
    if (mpv_get_property(m_mpv, "playlist-pos", MPV_FORMAT_INT64, &posVal) >= 0) {
        m_playlistPos = static_cast<int>(posVal);
        emit playlistChanged();
    }

    m_loadingQueue = false;
}

void MpvController::handleOnLoadHook()
{
    m_fileLoaded = false;
    m_restoringFile = true;
    m_pendingState.clear();

    QString incomingPath;
    if (char *p = mpv_get_property_string(m_mpv, "path")) {
        incomingPath = normalizeMediaKey(QString::fromUtf8(p));
        mpv_free(p);
    }

    auto setFlagSync = [&](const char *prop, bool v) {
        int f = v ? 1 : 0;
        mpv_set_property(m_mpv, prop, MPV_FORMAT_FLAG, &f);
    };
    auto setDoubleSync = [&](const char *prop, double v) {
        mpv_set_property(m_mpv, prop, MPV_FORMAT_DOUBLE, &v);
    };
    auto setIntSync = [&](const char *prop, int64_t v) {
        mpv_set_property(m_mpv, prop, MPV_FORMAT_INT64, &v);
    };

    // Always reset per-file options to clean defaults first so settings from a
    // previous video never leak into an unrelated video.
    mpv_set_property_string(m_mpv, "vid", "auto");
    mpv_set_property_string(m_mpv, "aid", "auto");
    mpv_set_property_string(m_mpv, "sid", "auto");
    mpv_set_property_string(m_mpv, "secondary-sid", "no");
    setFlagSync("sub-visibility", true);
    setDoubleSync("sub-delay", 0.0);
    setDoubleSync("audio-delay", 0.0);
    setDoubleSync("sub-scale", 1.0);
    setDoubleSync("speed", 1.0);
    setFlagSync("deband", m_defaultDeband);
    setFlagSync("deinterlace", false);
    setIntSync("video-rotate", 0);
    setDoubleSync("video-zoom", 0.0);
    mpv_set_property_string(m_mpv, "video-aspect-override", "-1");
    mpv_set_property_string(m_mpv, "ab-loop-a", "no");
    mpv_set_property_string(m_mpv, "ab-loop-b", "no");

    if (!m_resumeEnabled || !m_stateLookup || incomingPath.isEmpty()) {
        return;
    }

    m_pendingState = m_stateLookup(incomingPath);
    if (m_pendingState.isEmpty()) {
        return;
    }

    // Resume timestamp cleanly via file-local start (unless caller already passed start=)
    QString currentStart = QStringLiteral("none");
    if (char *st = mpv_get_property_string(m_mpv, "start")) {
        currentStart = QString::fromUtf8(st);
        mpv_free(st);
    }
    if (m_forceStartFromZero) {
        m_forceStartFromZero = false;
    } else if (currentStart == QStringLiteral("none") || currentStart.isEmpty()) {
        const double pos = m_pendingState.value(QStringLiteral("position"), 0.0).toDouble();
        const double dur = m_pendingState.value(QStringLiteral("duration"), 0.0).toDouble();
        const bool isVideo = m_pendingState.value(QStringLiteral("isVideo"), true).toBool();
        if ((isVideo || dur >= 900.0 || m_allowAudioPositionResume) && dur > 10.0 && pos > 3.0 && pos < dur * 0.96) {
            const QByteArray startStr = QByteArray::number(pos, 'f', 2);
            mpv_set_property_string(m_mpv, "file-local-options/start", startStr.constData());
        }
    }
    m_allowAudioPositionResume = false;

    // Apply non-track per-file settings immediately before decoders/VO initialize
    if (m_pendingState.contains(QStringLiteral("subVisible"))) {
        setFlagSync("sub-visibility", m_pendingState.value(QStringLiteral("subVisible")).toBool());
    }
    if (m_pendingState.contains(QStringLiteral("subDelay"))) {
        setDoubleSync("sub-delay", m_pendingState.value(QStringLiteral("subDelay")).toDouble());
    }
    if (m_pendingState.contains(QStringLiteral("audioDelay"))) {
        setDoubleSync("audio-delay", m_pendingState.value(QStringLiteral("audioDelay")).toDouble());
    }
    if (m_pendingState.contains(QStringLiteral("subScale"))) {
        setDoubleSync("sub-scale", qBound(0.4, m_pendingState.value(QStringLiteral("subScale")).toDouble(), 3.0));
    }
    if (m_pendingState.contains(QStringLiteral("speed"))) {
        setDoubleSync("speed", qBound(0.25, m_pendingState.value(QStringLiteral("speed")).toDouble(), 8.0));
    }
    if (m_pendingState.contains(QStringLiteral("deband"))) {
        setFlagSync("deband", m_pendingState.value(QStringLiteral("deband")).toBool());
    }
    if (m_pendingState.contains(QStringLiteral("deinterlace"))) {
        setFlagSync("deinterlace", m_pendingState.value(QStringLiteral("deinterlace")).toBool());
    }
    if (m_pendingState.contains(QStringLiteral("videoRotate"))) {
        int rot = m_pendingState.value(QStringLiteral("videoRotate")).toInt() % 360;
        if (rot < 0) rot += 360;
        setIntSync("video-rotate", rot);
    }
    if (m_pendingState.contains(QStringLiteral("videoZoom"))) {
        setDoubleSync("video-zoom", qBound(-1.0, m_pendingState.value(QStringLiteral("videoZoom")).toDouble(), 2.0));
    }
    if (m_pendingState.contains(QStringLiteral("aspectOverride"))) {
        const QString asp = normalizeAspectString(m_pendingState.value(QStringLiteral("aspectOverride")).toString());
        const QByteArray val = (asp == QStringLiteral("auto")) ? QByteArray("-1") : asp.toUtf8();
        mpv_set_property_string(m_mpv, "video-aspect-override", val.constData());
    }
    if (m_pendingState.contains(QStringLiteral("abLoopA"))) {
        const double a = m_pendingState.value(QStringLiteral("abLoopA")).toDouble();
        if (a >= 0.0) setDoubleSync("ab-loop-a", a);
    }
    if (m_pendingState.contains(QStringLiteral("abLoopB"))) {
        const double b = m_pendingState.value(QStringLiteral("abLoopB")).toDouble();
        if (b >= 0.0) setDoubleSync("ab-loop-b", b);
    }
}

void MpvController::handleOnPreloadedHook()
{
    if (!m_resumeEnabled || m_pendingState.isEmpty()) {
        return;
    }

    auto queryTrackList = [&]() -> QVariantList {
        mpv_node node{};
        if (mpv_get_property(m_mpv, "track-list", MPV_FORMAT_NODE, &node) < 0) {
            return {};
        }
        QVariantList res = nodeToVariant(&node).toList();
        mpv_free_node_contents(&node);
        return res;
    };

    QVariantList tracks = queryTrackList();

    // Re-attach any manually loaded external subtitle files that aren't already auto-loaded
    QSet<QString> existingExtSubs;
    for (const QVariant &item : tracks) {
        const QVariantMap t = item.toMap();
        if (t.value(QStringLiteral("type")).toString() == QStringLiteral("sub")
            && t.value(QStringLiteral("external")).toBool()) {
            const QString ext = normalizeMediaKey(t.value(QStringLiteral("external-filename")).toString());
            if (!ext.isEmpty()) existingExtSubs.insert(ext);
        }
    }

    QStringList savedExtSubs = m_pendingState.value(QStringLiteral("externalSubs")).toStringList();
    const QString primarySubExt = normalizeMediaKey(m_pendingState.value(QStringLiteral("primarySubExternal")).toString());
    const QString secondarySubExt = normalizeMediaKey(m_pendingState.value(QStringLiteral("secondarySubExternal")).toString());
    if (!primarySubExt.isEmpty() && !savedExtSubs.contains(primarySubExt)) savedExtSubs.append(primarySubExt);
    if (!secondarySubExt.isEmpty() && !savedExtSubs.contains(secondarySubExt)) savedExtSubs.append(secondarySubExt);

    bool addedExternal = false;
    for (const QString &rawExt : savedExtSubs) {
        const QString extKey = normalizeMediaKey(rawExt);
        if (extKey.isEmpty() || existingExtSubs.contains(extKey)) continue;
        if (!extKey.contains(QStringLiteral("://")) && !QFileInfo::exists(extKey)) continue;
        const QByteArray utf8 = extKey.toUtf8();
        const char *args[] = {"sub-add", utf8.constData(), "auto", nullptr};
        if (mpv_command(m_mpv, args) >= 0) {
            existingExtSubs.insert(extKey);
            addedExternal = true;
        }
    }

    if (addedExternal) {
        tracks = queryTrackList();
    }

    QSet<int> videoIds;
    QSet<int> audioIds;
    QSet<int> subIds;
    QHash<QString, int> extSubPathToId;

    for (const QVariant &item : tracks) {
        const QVariantMap t = item.toMap();
        const QString type = t.value(QStringLiteral("type")).toString();
        const int id = t.value(QStringLiteral("id")).toInt();
        if (type == QStringLiteral("video")) {
            videoIds.insert(id);
        } else if (type == QStringLiteral("audio")) {
            audioIds.insert(id);
        } else if (type == QStringLiteral("sub")) {
            subIds.insert(id);
            if (t.value(QStringLiteral("external")).toBool()) {
                const QString ext = normalizeMediaKey(t.value(QStringLiteral("external-filename")).toString());
                if (!ext.isEmpty()) extSubPathToId.insert(ext, id);
            }
        }
    }

    // Restore video track selection
    if (m_pendingState.contains(QStringLiteral("vid"))) {
        const int savedVid = m_pendingState.value(QStringLiteral("vid")).toInt();
        if (savedVid <= 0) {
            if (m_pendingState.value(QStringLiteral("hadRealVideo"), false).toBool()) {
                mpv_set_property_string(m_mpv, "vid", "no");
            }
        } else if (videoIds.contains(savedVid)) {
            int64_t val = savedVid;
            mpv_set_property(m_mpv, "vid", MPV_FORMAT_INT64, &val);
        }
    }

    // Restore audio track selection
    if (m_pendingState.contains(QStringLiteral("aid"))) {
        const int savedAid = m_pendingState.value(QStringLiteral("aid")).toInt();
        if (savedAid <= 0) {
            mpv_set_property_string(m_mpv, "aid", "no");
        } else if (audioIds.contains(savedAid)) {
            int64_t val = savedAid;
            mpv_set_property(m_mpv, "aid", MPV_FORMAT_INT64, &val);
        }
    }

    // Restore primary subtitle track selection
    if (m_pendingState.contains(QStringLiteral("sid"))) {
        const int savedSid = m_pendingState.value(QStringLiteral("sid")).toInt();
        if (savedSid <= 0 && primarySubExt.isEmpty()) {
            mpv_set_property_string(m_mpv, "sid", "no");
        } else {
            int targetSid = -1;
            if (!primarySubExt.isEmpty() && extSubPathToId.contains(primarySubExt)) {
                targetSid = extSubPathToId.value(primarySubExt);
            } else if (savedSid > 0 && subIds.contains(savedSid)) {
                targetSid = savedSid;
            }
            if (targetSid > 0) {
                int64_t val = targetSid;
                mpv_set_property(m_mpv, "sid", MPV_FORMAT_INT64, &val);
            }
        }
    }

    // Restore secondary subtitle track selection
    if (m_pendingState.contains(QStringLiteral("secondarySid"))) {
        const int savedSecSid = m_pendingState.value(QStringLiteral("secondarySid")).toInt();
        if (savedSecSid <= 0 && secondarySubExt.isEmpty()) {
            mpv_set_property_string(m_mpv, "secondary-sid", "no");
        } else {
            int targetSecSid = -1;
            if (!secondarySubExt.isEmpty() && extSubPathToId.contains(secondarySubExt)) {
                targetSecSid = extSubPathToId.value(secondarySubExt);
            } else if (savedSecSid > 0 && subIds.contains(savedSecSid)) {
                targetSecSid = savedSecSid;
            }
            if (targetSecSid > 0) {
                int64_t val = targetSecSid;
                mpv_set_property(m_mpv, "secondary-sid", MPV_FORMAT_INT64, &val);
            }
        }
    }

    // Ensure subtitle visibility matches saved state after track selection
    if (m_pendingState.contains(QStringLiteral("subVisible"))) {
        int flag = m_pendingState.value(QStringLiteral("subVisible")).toBool() ? 1 : 0;
        mpv_set_property(m_mpv, "sub-visibility", MPV_FORMAT_FLAG, &flag);
    }
}

void MpvController::syncLoadedStateFromMpv()
{
    if (!m_mpv) return;

    if (char *p = mpv_get_property_string(m_mpv, "path")) {
        const QString val = QString::fromUtf8(p);
        mpv_free(p);
        if (m_currentPath != val) {
            m_currentPath = val;
            emit currentPathChanged();
        }
    }

    if (char *fn = mpv_get_property_string(m_mpv, "filename")) {
        m_filename = QString::fromUtf8(fn);
        mpv_free(fn);
        emit filenameChanged();
    }
    if (char *mt = mpv_get_property_string(m_mpv, "media-title")) {
        m_mediaTitle = QString::fromUtf8(mt);
        mpv_free(mt);
    }
    mpv_node metaNode{};
    if (mpv_get_property(m_mpv, "metadata", MPV_FORMAT_NODE, &metaNode) >= 0) {
        updateMetadataFromNode(&metaNode);
        mpv_free_node_contents(&metaNode);
    } else {
        emit mediaTitleChanged();
    }

    mpv_node trackNode{};
    if (mpv_get_property(m_mpv, "track-list", MPV_FORMAT_NODE, &trackNode) >= 0) {
        updateTracksFromNode(&trackNode);
        mpv_free_node_contents(&trackNode);
    }

    auto readTrackId = [&](const char *prop) -> int {
        int64_t v = 0;
        return (mpv_get_property(m_mpv, prop, MPV_FORMAT_INT64, &v) >= 0) ? static_cast<int>(v) : 0;
    };
    m_currentVideoId = readTrackId("vid");
    m_currentAudioId = readTrackId("aid");
    m_currentSubId = readTrackId("sid");
    m_currentSecondarySubId = readTrackId("secondary-sid");
    emit tracksChanged();

    double dVal = 0.0;
    int flagVal = 0;
    int64_t iVal = 0;

    if (mpv_get_property(m_mpv, "duration", MPV_FORMAT_DOUBLE, &dVal) >= 0) {
        m_duration = dVal;
        emit durationChanged();
    }
    if (mpv_get_property(m_mpv, "time-pos", MPV_FORMAT_DOUBLE, &dVal) >= 0) {
        m_position = dVal;
        emit positionChanged();
    }
    if (mpv_get_property(m_mpv, "speed", MPV_FORMAT_DOUBLE, &dVal) >= 0) {
        m_speed = dVal;
        emit speedChanged();
    }
    if (mpv_get_property(m_mpv, "sub-delay", MPV_FORMAT_DOUBLE, &dVal) >= 0) {
        m_subDelay = dVal;
        emit subDelayChanged();
    }
    if (mpv_get_property(m_mpv, "audio-delay", MPV_FORMAT_DOUBLE, &dVal) >= 0) {
        m_audioDelay = dVal;
        emit audioDelayChanged();
    }
    if (mpv_get_property(m_mpv, "sub-scale", MPV_FORMAT_DOUBLE, &dVal) >= 0) {
        m_subScale = dVal;
        emit subScaleChanged();
    }
    if (mpv_get_property(m_mpv, "sub-visibility", MPV_FORMAT_FLAG, &flagVal) >= 0) {
        m_subVisible = (flagVal != 0);
        emit subVisibleChanged();
    }
    if (mpv_get_property(m_mpv, "deband", MPV_FORMAT_FLAG, &flagVal) >= 0) {
        m_deband = (flagVal != 0);
    }
    if (mpv_get_property(m_mpv, "deinterlace", MPV_FORMAT_FLAG, &flagVal) >= 0) {
        m_deinterlace = (flagVal != 0);
    }
    if (mpv_get_property(m_mpv, "video-rotate", MPV_FORMAT_INT64, &iVal) >= 0) {
        m_videoRotate = static_cast<int>(iVal);
    }
    if (mpv_get_property(m_mpv, "video-zoom", MPV_FORMAT_DOUBLE, &dVal) >= 0) {
        m_videoZoom = dVal;
    }
    if (char *asp = mpv_get_property_string(m_mpv, "video-aspect-override")) {
        const QString val = QString::fromUtf8(asp);
        mpv_free(asp);
        m_aspectOverride = normalizeAspectString(val);
    }
    emit videoSettingsChanged();

    m_abLoopA = (mpv_get_property(m_mpv, "ab-loop-a", MPV_FORMAT_DOUBLE, &dVal) >= 0) ? dVal : -1.0;
    m_abLoopB = (mpv_get_property(m_mpv, "ab-loop-b", MPV_FORMAT_DOUBLE, &dVal) >= 0) ? dVal : -1.0;
    emit abLoopChanged();

    if (char *ac = mpv_get_property_string(m_mpv, "audio-codec-name")) {
        m_audioCodec = QString::fromUtf8(ac);
        mpv_free(ac);
    }
    if (mpv_get_property(m_mpv, "audio-bitrate", MPV_FORMAT_DOUBLE, &dVal) >= 0 && dVal > 500.0) {
        m_audioBitrateKbps = static_cast<int>(qRound(dVal / 1000.0));
    } else if (!m_hasVideo && m_duration > 1.0 && !m_currentPath.isEmpty() && !m_currentPath.contains(QStringLiteral("://"))) {
        const QFileInfo fi(m_currentPath);
        if (fi.exists() && fi.size() > 0) {
            m_audioBitrateKbps = static_cast<int>(qRound((static_cast<double>(fi.size()) * 8.0 / m_duration) / 1000.0));
        }
    }
    emit techInfoChanged();
}

QVariantMap MpvController::capturePlaybackState(bool queryLiveTime)
{
    double pos = m_position;
    double dur = m_duration;
    if (queryLiveTime && m_mpv) {
        double livePos = 0.0;
        if (mpv_get_property(m_mpv, "time-pos", MPV_FORMAT_DOUBLE, &livePos) >= 0 && livePos >= 0.0) {
            pos = livePos;
            m_position = livePos;
        }
        double liveDur = 0.0;
        if (mpv_get_property(m_mpv, "duration", MPV_FORMAT_DOUBLE, &liveDur) >= 0 && liveDur > 0.0) {
            dur = liveDur;
            m_duration = liveDur;
        }
    }

    QStringList externalSubs;
    QString primarySubExternal;
    QString secondarySubExternal;

    for (const QVariant &item : m_subtitleTracks) {
        const QVariantMap t = item.toMap();
        const int id = t.value(QStringLiteral("id")).toInt();
        const bool isExt = t.value(QStringLiteral("external")).toBool();
        const QString extPath = normalizeMediaKey(t.value(QStringLiteral("externalFilename")).toString());
        if (isExt && !extPath.isEmpty()) {
            if (!externalSubs.contains(extPath)) {
                externalSubs.append(extPath);
            }
            if (id == m_currentSubId) {
                primarySubExternal = extPath;
            }
            if (id == m_currentSecondarySubId) {
                secondarySubExternal = extPath;
            }
        }
    }

    return QVariantMap{
        {QStringLiteral("position"), pos},
        {QStringLiteral("duration"), dur},
        {QStringLiteral("isVideo"), m_hasVideo},
        {QStringLiteral("hadRealVideo"), m_hasVideo},
        {QStringLiteral("vid"), m_currentVideoId},
        {QStringLiteral("aid"), m_currentAudioId},
        {QStringLiteral("sid"), m_currentSubId},
        {QStringLiteral("secondarySid"), m_currentSecondarySubId},
        {QStringLiteral("subVisible"), m_subVisible},
        {QStringLiteral("externalSubs"), externalSubs},
        {QStringLiteral("primarySubExternal"), primarySubExternal},
        {QStringLiteral("secondarySubExternal"), secondarySubExternal},
        {QStringLiteral("subDelay"), m_subDelay},
        {QStringLiteral("audioDelay"), m_audioDelay},
        {QStringLiteral("subScale"), m_subScale},
        {QStringLiteral("speed"), m_speed},
        {QStringLiteral("deband"), m_deband},
        {QStringLiteral("deinterlace"), m_deinterlace},
        {QStringLiteral("videoRotate"), m_videoRotate},
        {QStringLiteral("videoZoom"), m_videoZoom},
        {QStringLiteral("aspectOverride"), m_aspectOverride},
        {QStringLiteral("abLoopA"), m_abLoopA},
        {QStringLiteral("abLoopB"), m_abLoopB},
        {QStringLiteral("queuePaths"), currentQueuePaths()},
        {QStringLiteral("loopMode"), m_loopMode},
        {QStringLiteral("shuffled"), m_shuffled},
    };
}

void MpvController::savePlaybackStateNow(bool queryLiveTime)
{
    if (!m_fileLoaded || m_restoringFile || m_currentPath.isEmpty()) return;
    const QString key = normalizeMediaKey(m_currentPath);
    if (m_deletedPathsSuppress.contains(key)) return;
    if (!key.contains(QStringLiteral("://")) && !QFileInfo::exists(key)) return;
    emit playbackStateUpdated(m_currentPath, capturePlaybackState(queryLiveTime));
}

void MpvController::flushPlaybackState()
{
    if (!m_fileLoaded || m_restoringFile || m_currentPath.isEmpty()) return;
    const QString key = normalizeMediaKey(m_currentPath);
    if (m_deletedPathsSuppress.contains(key)) return;
    if (!key.contains(QStringLiteral("://")) && !QFileInfo::exists(key)) return;
    const QVariantMap state = capturePlaybackState(true);
    emit playbackStateUpdated(m_currentPath, state);
    emitSessionQueueNow();
    m_progressTimer.restart();
    if (m_duration > 1.0 && m_position > 0.5) {
        emit playbackProgress(m_currentPath, mediaTitle(), m_position, m_duration, m_hasVideo);
    }
}

void MpvController::emitProgressNow()
{
    m_progressTimer.restart();
    if (!m_fileLoaded || m_restoringFile || m_currentPath.isEmpty()) return;
    const QString key = normalizeMediaKey(m_currentPath);
    if (m_deletedPathsSuppress.contains(key)) return;
    if (!key.contains(QStringLiteral("://")) && !QFileInfo::exists(key)) return;
    if (m_duration > 1.0 && m_position > 0.5) {
        emit playbackProgress(m_currentPath, mediaTitle(), m_position, m_duration, m_hasVideo);
    }
    emit playbackStateUpdated(m_currentPath, capturePlaybackState(false));
}

void MpvController::emitProgressCheckpoint()
{
    m_progressTimer.restart();
    if (!m_fileLoaded || m_restoringFile || m_currentPath.isEmpty()) return;
    const QString key = normalizeMediaKey(m_currentPath);
    if (m_deletedPathsSuppress.contains(key)) return;
    if (!key.contains(QStringLiteral("://")) && !QFileInfo::exists(key)) return;
    emit playbackProgressCheckpoint(m_currentPath, mediaTitle(), m_position, m_duration,
                                    m_hasVideo, capturePlaybackState(false));
}

QString MpvController::mediaTitle() const
{
    if (!m_tagTitle.isEmpty()) return m_tagTitle;
    const QString currentBaseFile = !m_filename.isEmpty()
        ? m_filename
        : (!m_currentPath.isEmpty() && !m_currentPath.contains(QStringLiteral("://"))
            ? QFileInfo(m_currentPath).fileName() : QString());
    if (!m_mediaTitle.isEmpty() && m_mediaTitle != currentBaseFile) return m_mediaTitle;
    if (!currentBaseFile.isEmpty()) return QFileInfo(currentBaseFile).completeBaseName();
    if (!m_mediaTitle.isEmpty()) return QFileInfo(m_mediaTitle).completeBaseName();
    return QString();
}

QString MpvController::audioFormat() const
{
    const QString c = m_audioCodec.trimmed().toLower();
    if (!c.isEmpty()) {
        if (c.startsWith(QStringLiteral("pcm"))) return QStringLiteral("PCM");
        if (c == QStringLiteral("vorbis")) return QStringLiteral("OGG");
        if (c.startsWith(QStringLiteral("wma"))) return QStringLiteral("WMA");
        if (c == QStringLiteral("wavpack")) return QStringLiteral("WV");
        if (c == QStringLiteral("mp3float") || c == QStringLiteral("mp3")) return QStringLiteral("MP3");
        if (c == QStringLiteral("aac")) return QStringLiteral("AAC");
        if (c == QStringLiteral("flac")) return QStringLiteral("FLAC");
        if (c == QStringLiteral("opus")) return QStringLiteral("OPUS");
        if (c == QStringLiteral("alac")) return QStringLiteral("ALAC");
        if (c == QStringLiteral("ape")) return QStringLiteral("APE");
        if (c == QStringLiteral("eac3")) return QStringLiteral("EAC3");
        if (c == QStringLiteral("ac3")) return QStringLiteral("AC3");
        if (c == QStringLiteral("dts")) return QStringLiteral("DTS");
        return c.toUpper();
    }
    if (!m_currentPath.isEmpty() && !m_currentPath.contains(QStringLiteral("://"))) {
        const QString ext = QFileInfo(m_currentPath).suffix().trimmed().toUpper();
        if (!ext.isEmpty()) return ext;
    }
    return {};
}

QString MpvController::audioBitrateText() const
{
    if (m_audioBitrateKbps <= 0) return {};
    return QStringLiteral("%1 kbps").arg(m_audioBitrateKbps);
}

QString MpvController::currentChapterTitle() const
{
    if (m_currentChapter >= 0 && m_currentChapter < m_chapters.size()) {
        return m_chapters[m_currentChapter].toMap().value(QStringLiteral("title")).toString();
    }
    return QString();
}

void MpvController::openFile(const QString &path, bool append, double startPos)
{
    const QString clean = normalizeMediaPath(path);
    if (clean.isEmpty()) return;
    m_deletedPathsSuppress.remove(normalizeMediaKey(clean));

    if (!append) {
        flushPlaybackState();
        m_fileLoaded = false;
        clearTransientMetadata();
        invalidateSignalPath(false);
        m_allowAudioPositionResume = (startPos <= 0.0);

        // When resuming a file/song that belonged to a multi-item queue, restore its full queue!
        if (m_resumeEnabled) {
            const QString cleanKey = normalizeMediaKey(clean);
            QStringList candidateQueue;
            QString savedLoop;
            bool savedShuffled = false;

            if (m_stateLookup) {
                const QVariantMap st = m_stateLookup(cleanKey);
                const QStringList q = st.value(QStringLiteral("queuePaths")).toStringList();
                if (q.size() > 1) {
                    candidateQueue = q;
                    savedLoop = st.value(QStringLiteral("loopMode")).toString();
                    savedShuffled = st.value(QStringLiteral("shuffled")).toBool();
                }
            }
            if (candidateQueue.isEmpty() && m_sessionQueueLookup) {
                const QVariantMap sq = m_sessionQueueLookup();
                const QStringList q = sq.value(QStringLiteral("paths")).toStringList();
                if (q.size() > 1) {
                    candidateQueue = q;
                    savedLoop = sq.value(QStringLiteral("loopMode")).toString();
                    savedShuffled = sq.value(QStringLiteral("shuffled")).toBool();
                }
            }

            if (candidateQueue.size() > 1) {
                QStringList validQueue;
                validQueue.reserve(candidateQueue.size());
                int targetIdx = -1;
                for (const QString &raw : candidateQueue) {
                    const QString k = normalizeMediaKey(raw);
                    if (k.isEmpty()) continue;
                    if (!k.contains(QStringLiteral("://")) && !QFileInfo::exists(k)) continue;
                    if (targetIdx < 0 && k == cleanKey) {
                        targetIdx = validQueue.size();
                    }
                    validQueue.append(k);
                }
                if (targetIdx >= 0 && validQueue.size() > 1) {
                    if (m_currentPath != cleanKey) {
                        m_currentPath = cleanKey;
                        emit currentPathChanged();
                        syncHasMedia();
                    }
                    loadQueueAroundIndex(validQueue, targetIdx, startPos);
                    if (!savedLoop.isEmpty()) {
                        applyLoopModeInternal(savedLoop);
                    }
                    if (m_shuffled != savedShuffled) {
                        m_shuffled = savedShuffled;
                        emit shuffledChanged();
                    }
                    setPaused(false);
                    return;
                }
            }
        }

        if (m_shuffled) {
            m_shuffled = false;
            emit shuffledChanged();
        }
    }

    const QByteArray pathUtf8 = clean.toUtf8();
    const char *mode = append ? "append-play" : "replace";

    if (!append && startPos > 1.0) {
        const QByteArray opts = QStringLiteral("start=%1").arg(startPos, 0, 'f', 2).toUtf8();
        const char *args[] = {"loadfile", pathUtf8.constData(), mode, "-1", opts.constData(), nullptr};
        if (mpv_command(m_mpv, args) < 0) {
            // Compatibility with libmpv < 0.38 where loadfile had 3 args (no index)
            const char *legacyArgs[] = {"loadfile", pathUtf8.constData(), mode, opts.constData(), nullptr};
            mpv_command(m_mpv, legacyArgs);
        }
    } else {
        const char *args[] = {"loadfile", pathUtf8.constData(), mode, nullptr};
        mpv_command(m_mpv, args);
    }

    if (!append) {
        setPaused(false);
    } else {
        emit toastMessage(QStringLiteral("Added to play queue"));
    }
}

void MpvController::openFiles(const QStringList &paths, int startIndex, bool append)
{
    if (paths.isEmpty()) return;

    QStringList cleanPaths;
    cleanPaths.reserve(paths.size());
    for (const QString &p : paths) {
        const QString c = normalizeMediaPath(p);
        if (!c.isEmpty()) {
            m_deletedPathsSuppress.remove(normalizeMediaKey(c));
            cleanPaths.append(c);
        }
    }
    if (cleanPaths.isEmpty()) return;

    if (!append) {
        flushPlaybackState();
        m_fileLoaded = false;
        m_allowAudioPositionResume = false;
        clearTransientMetadata();
        invalidateSignalPath(false);
        if (m_shuffled) {
            m_shuffled = false;
            emit shuffledChanged();
        }
        const int targetIdx = qBound(0, startIndex, cleanPaths.size() - 1);
        const QString targetKey = normalizeMediaKey(cleanPaths[targetIdx]);
        if (m_currentPath != targetKey) {
            m_currentPath = targetKey;
            emit currentPathChanged();
            syncHasMedia();
        }
        loadQueueAroundIndex(cleanPaths, targetIdx, 0.0);
        setPaused(false);
        return;
    }

    for (const QString &clean : cleanPaths) {
        const QByteArray utf8 = clean.toUtf8();
        const char *args[] = {"loadfile", utf8.constData(), "append", nullptr};
        mpv_command(m_mpv, args);
    }
    setPaused(false);
}

void MpvController::openUrl(const QString &url, bool append)
{
    const QString trimmed = url.trimmed();
    if (trimmed.isEmpty()) return;
    openFile(trimmed, append, 0.0);
}

void MpvController::playNext(const QString &path)
{
    const QString clean = normalizeMediaPath(path);
    if (clean.isEmpty()) return;
    m_deletedPathsSuppress.remove(normalizeMediaKey(clean));

    if (!hasMedia() || m_playlistItems.isEmpty()) {
        openFile(clean, false, 0.0);
        return;
    }

    int64_t curPos = 0;
    mpv_get_property(m_mpv, "playlist-pos", MPV_FORMAT_INT64, &curPos);

    const QByteArray pathUtf8 = clean.toUtf8();
    const char *loadArgs[] = {"loadfile", pathUtf8.constData(), "append", nullptr};
    mpv_command(m_mpv, loadArgs);

    int64_t countAfter = 0;
    mpv_get_property(m_mpv, "playlist-count", MPV_FORMAT_INT64, &countAfter);
    const int64_t insertedIdx = countAfter - 1;
    const int64_t targetIdx = qBound<int64_t>(0, curPos + 1, insertedIdx);

    if (insertedIdx > targetIdx) {
        const QByteArray fromStr = QByteArray::number(static_cast<qlonglong>(insertedIdx));
        const QByteArray toStr   = QByteArray::number(static_cast<qlonglong>(targetIdx));
        const char *moveArgs[] = {"playlist-move", fromStr.constData(), toStr.constData(), nullptr};
        mpv_command(m_mpv, moveArgs);
    }

    emit toastMessage(QStringLiteral("Playing next"));
}

void MpvController::playFromStart(const QString &path)
{
    m_deletedPathsSuppress.remove(normalizeMediaKey(path));
    m_forceStartFromZero = true;
    openFile(path, false, 0.0);
}

void MpvController::handleFileDeleted(const QString &path)
{
    const QString key = normalizeMediaKey(path);
    if (key.isEmpty()) return;
    m_deletedPathsSuppress.insert(key);

    if (!m_mpv) return;

    QList<int> matchingIndices;
    for (int i = 0; i < m_playlistItems.size(); ++i) {
        const QString itemPath = normalizeMediaKey(m_playlistItems[i].toMap().value(QStringLiteral("path")).toString());
        if (itemPath == key) {
            matchingIndices.append(i);
        }
    }

    const bool isCurrent = (normalizeMediaKey(m_currentPath) == key);
    const bool anyOthersRemain = m_playlistItems.size() > matchingIndices.size();

    if (isCurrent && !anyOthersRemain) {
        m_fileLoaded = false;
        m_restoringFile = false;
        clearTransientMetadata();
        m_currentPath.clear();
        m_playlistItems.clear();
        m_playlistPos = -1;
        m_position = 0.0;
        m_duration = 0.0;
        m_hasVideo = false;
        m_hasAudio = false;
        m_idleActive = true;
        m_signalObs.pathKnown = false;
        m_signalObs.path.clear();
        m_signalObs.pathIsLocalFile = false;
        invalidateSignalPath(false);

        const char *stopArgs[] = {"stop", nullptr};
        mpv_command(m_mpv, stopArgs);
        const char *clearArgs[] = {"playlist-clear", nullptr};
        mpv_command(m_mpv, clearArgs);

        emit sessionQueueUpdated({}, 0, false, m_loopMode);
        emit playlistChanged();
        emit currentPathChanged();
        emit positionChanged();
        emit durationChanged();
        emit hasVideoChanged();
        emit hasAudioChanged();
        emit idleActiveChanged();
        syncHasMedia();
        return;
    }

    if (isCurrent) {
        m_fileLoaded = false;
        invalidateSignalPath(false);
    }

    // Remove matching entries from highest index down so lower indices stay valid
    for (int k = matchingIndices.size() - 1; k >= 0; --k) {
        const QByteArray idxStr = QByteArray::number(matchingIndices[k]);
        const char *args[] = {"playlist-remove", idxStr.constData(), nullptr};
        mpv_command(m_mpv, args);
    }

    if (!matchingIndices.isEmpty()) {
        emitSessionQueueNow();
    }
}

void MpvController::handleFileUpdated(const QString &oldPath, const QString &newPath,
                                      const QString &newTitle, const QString &newArtist,
                                      const QString &newAlbum)
{
    const QString oldKey = normalizeMediaKey(oldPath);
    const QString newKey = normalizeMediaKey(newPath.isEmpty() ? oldPath : newPath);
    if (oldKey.isEmpty() || newKey.isEmpty()) return;

    const bool pathChanged = (oldKey != newKey);
    const bool isCurrent = (normalizeMediaKey(m_currentPath) == oldKey);

    if (isCurrent) {
        if (pathChanged) {
            m_currentPath = newKey;
            m_filename = QFileInfo(newKey).fileName();
            emit currentPathChanged();
            emit filenameChanged();
        }
        const QString displayTitle = !newTitle.isEmpty() ? newTitle : QFileInfo(newKey).completeBaseName();
        if (!displayTitle.isEmpty() && m_mediaTitle != displayTitle) {
            m_mediaTitle = displayTitle;
            emit mediaTitleChanged();
        }
        bool metaChanged = false;
        if (!newArtist.isNull() && m_artist != newArtist) {
            m_artist = newArtist;
            metaChanged = true;
        }
        if (!newAlbum.isNull() && m_album != newAlbum) {
            m_album = newAlbum;
            metaChanged = true;
        }
        if (metaChanged) {
            emit metadataChanged();
        }
    }

    bool playlistDirty = false;
    QList<int> renamedNonCurrent;
    for (int i = 0; i < m_playlistItems.size(); ++i) {
        QVariantMap item = m_playlistItems[i].toMap();
        if (normalizeMediaKey(item.value(QStringLiteral("path")).toString()) == oldKey) {
            if (pathChanged) {
                item.insert(QStringLiteral("path"), newKey);
                if (i != m_playlistPos) {
                    renamedNonCurrent.append(i);
                }
            }
            if (!newTitle.isEmpty()) {
                item.insert(QStringLiteral("title"), newTitle);
            } else if (pathChanged) {
                item.insert(QStringLiteral("title"), QFileInfo(newKey).completeBaseName());
            }
            m_playlistItems[i] = item;
            playlistDirty = true;
        }
    }

    if (pathChanged && m_mpv && !renamedNonCurrent.isEmpty()) {
        // Update non-current renamed items inside mpv's internal playlist so Next/Prev finds them
        const QByteArray newUtf8 = newKey.toUtf8();
        for (int idx : renamedNonCurrent) {
            int64_t count = 0;
            if (mpv_get_property(m_mpv, "playlist-count", MPV_FORMAT_INT64, &count) < 0) break;
            if (idx < 0 || idx >= count) continue;
            const char *addArgs[] = {"loadfile", newUtf8.constData(), "append", nullptr};
            if (mpv_command(m_mpv, addArgs) == 0) {
                const QByteArray fromStr = QByteArray::number(count);
                const QByteArray toStr = QByteArray::number(idx);
                const char *mvArgs[] = {"playlist-move", fromStr.constData(), toStr.constData(), nullptr};
                mpv_command(m_mpv, mvArgs);
                const QByteArray rmStr = QByteArray::number(idx + 1);
                const char *rmArgs[] = {"playlist-remove", rmStr.constData(), nullptr};
                mpv_command(m_mpv, rmArgs);
            }
        }
    }

    if (playlistDirty) {
        emit playlistChanged();
        emitSessionQueueNow();
    }
}

void MpvController::playPlaylistIndex(int index)
{
    if (index < 0 || index >= m_playlistItems.size()) return;
    flushPlaybackState();
    m_fileLoaded = false;
    m_allowAudioPositionResume = false;
    clearTransientMetadata();

    const QString nextPath = m_playlistItems[index].toMap().value(QStringLiteral("path")).toString();
    for (int i = 0; i < m_playlistItems.size(); ++i) {
        QVariantMap item = m_playlistItems[i].toMap();
        item.insert(QStringLiteral("current"), i == index);
        m_playlistItems[i] = item;
    }
    m_playlistPos = index;
    emit playlistChanged();

    if (!nextPath.isEmpty() && m_currentPath != nextPath) {
        m_currentPath = nextPath;
        emit currentPathChanged();
        syncHasMedia();
    }
    invalidateSignalPath(false);

    int64_t val = index;
    mpv_set_property(m_mpv, "playlist-pos", MPV_FORMAT_INT64, &val);
    setPaused(false);
}

void MpvController::removePlaylistIndex(int index)
{
    const QByteArray idxStr = QByteArray::number(index);
    const char *args[] = {"playlist-remove", idxStr.constData(), nullptr};
    mpv_command(m_mpv, args);
}

void MpvController::movePlaylistItem(int fromIndex, int toIndex)
{
    const QByteArray fromStr = QByteArray::number(fromIndex);
    const QByteArray toStr = QByteArray::number(toIndex);
    const char *args[] = {"playlist-move", fromStr.constData(), toStr.constData(), nullptr};
    mpv_command(m_mpv, args);
}

void MpvController::clearPlaylist()
{
    const char *args[] = {"playlist-clear", nullptr};
    mpv_command(m_mpv, args);
}

void MpvController::togglePause()
{
    setPaused(!m_paused);
}

void MpvController::setPaused(bool pause)
{
    if (!m_mpv) return;
    // Dispatch pause/play to libmpv FIRST so audio/video responds immediately,
    // before any QML bindings, library timers, or D-Bus listeners run.
    int flag = pause ? 1 : 0;
    mpv_set_property_async(m_mpv, 0, "pause", MPV_FORMAT_FLAG, &flag);

    if (m_paused != pause) {
        m_paused = pause;
        emit pausedChanged();
    }
    if (pause) {
        m_pauseCheckpointTimer.start();
    } else {
        m_pauseCheckpointTimer.stop();
    }
}

void MpvController::stop()
{
    flushPlaybackState();
    m_fileLoaded = false;
    invalidateSignalPath(false);
    emit sessionQueueUpdated({}, 0, false, QStringLiteral("off"));
    const char *args[] = {"stop", nullptr};
    mpv_command_async(m_mpv, 0, args);
}

bool MpvController::restoreLastSession()
{
    if (!m_mpv || !m_resumeEnabled || !m_sessionQueueLookup) return false;

    const QVariantMap sq = m_sessionQueueLookup();
    const QStringList rawPaths = sq.value(QStringLiteral("paths")).toStringList();
    if (rawPaths.isEmpty()) return false;

    const int savedIdx = sq.value(QStringLiteral("currentIndex"), 0).toInt();
    const QString savedLoop = sq.value(QStringLiteral("loopMode")).toString();
    const bool savedShuffled = sq.value(QStringLiteral("shuffled")).toBool();

    QStringList validQueue;
    validQueue.reserve(rawPaths.size());
    int targetIdx = 0;
    for (int i = 0; i < rawPaths.size(); ++i) {
        const QString k = normalizeMediaKey(rawPaths[i]);
        if (k.isEmpty()) continue;
        if (!k.contains(QStringLiteral("://")) && !QFileInfo::exists(k)) continue;
        if (i == savedIdx) {
            targetIdx = validQueue.size();
        }
        validQueue.append(k);
    }
    if (validQueue.isEmpty()) return false;
    targetIdx = qBound(0, targetIdx, validQueue.size() - 1);

    const QString targetPath = validQueue[targetIdx];
    double startPos = 0.0;
    if (m_stateLookup) {
        const QVariantMap st = m_stateLookup(targetPath);
        const double pos = st.value(QStringLiteral("position"), 0.0).toDouble();
        const double dur = st.value(QStringLiteral("duration"), 0.0).toDouble();
        if (dur > 10.0 && pos > 1.0 && pos < dur * 0.96) {
            startPos = pos;
        }
    }

    // Pause synchronously BEFORE loading so zero audio leaks on app startup
    int pauseFlag = 1;
    mpv_set_property(m_mpv, "pause", MPV_FORMAT_FLAG, &pauseFlag);
    if (!m_paused) {
        m_paused = true;
        emit pausedChanged();
    }

    m_fileLoaded = false;
    m_allowAudioPositionResume = true;
    clearTransientMetadata();
    invalidateSignalPath(false);

    const bool wasIdle = m_idleActive;
    m_idleActive = false;
    if (m_currentPath != targetPath) {
        m_currentPath = targetPath;
        emit currentPathChanged();
    }
    if (wasIdle) {
        emit idleActiveChanged();
    }
    syncHasMedia();
    if (startPos > 0.0) {
        m_position = startPos;
        emit positionChanged();
    }

    loadQueueAroundIndex(validQueue, targetIdx, startPos);

    if (!savedLoop.isEmpty()) {
        applyLoopModeInternal(savedLoop);
    }
    if (m_shuffled != savedShuffled) {
        m_shuffled = savedShuffled;
        emit shuffledChanged();
    }
    return true;
}

void MpvController::seekAbsolute(double seconds)
{
    const QByteArray s = QByteArray::number(qMax(0.0, seconds), 'f', 3);
    const char *args[] = {"seek", s.constData(), "absolute", nullptr};
    mpv_command_async(m_mpv, 0, args);
}

void MpvController::seekRelative(double seconds)
{
    seekRelativeAdvanced(seconds, false, false, true);
}

void MpvController::seekRelativeAdvanced(double seconds, bool exact, bool keyframesOnly,
                                         bool showToast, const QString &toastOverride)
{
    const QByteArray s = QByteArray::number(seconds, 'f', 2);
    const char *flags = exact ? "relative+exact" : (keyframesOnly ? "relative+keyframes" : "relative");
    const char *args[] = {"seek", s.constData(), flags, nullptr};
    mpv_command_async(m_mpv, 0, args);
    if (showToast) {
        if (!toastOverride.isEmpty()) {
            emit toastMessage(toastOverride);
        } else {
            const QString sign = seconds >= 0 ? QStringLiteral("+") : QStringLiteral("");
            emit toastMessage(QStringLiteral("%1%2s").arg(sign).arg(qRound(seconds)));
        }
    }
}

void MpvController::frameStep()
{
    const char *args[] = {"frame-step", nullptr};
    mpv_command_async(m_mpv, 0, args);
    emit toastMessage(QStringLiteral("Next frame"));
}

void MpvController::frameBackStep()
{
    const char *args[] = {"frame-back-step", nullptr};
    mpv_command_async(m_mpv, 0, args);
    emit toastMessage(QStringLiteral("Previous frame"));
}

void MpvController::next()
{
    const int count = m_playlistItems.size();
    if (count > 1 && m_playlistPos >= 0) {
        int targetIdx = -1;
        if (m_playlistPos + 1 < count) targetIdx = m_playlistPos + 1;
        else if (m_loopMode == QStringLiteral("all")) targetIdx = 0;
        if (targetIdx >= 0) {
            playPlaylistIndex(targetIdx);
            return;
        }
    }
    flushPlaybackState();
    const char *args[] = {"playlist-next", "weak", nullptr};
    mpv_command_async(m_mpv, 0, args);
}

void MpvController::previous()
{
    if (m_position > 5.0) {
        seekAbsolute(0.0);
        return;
    }
    const int count = m_playlistItems.size();
    if (count > 1 && m_playlistPos >= 0) {
        int targetIdx = -1;
        if (m_playlistPos > 0) targetIdx = m_playlistPos - 1;
        else if (m_loopMode == QStringLiteral("all")) targetIdx = count - 1;
        if (targetIdx >= 0) {
            playPlaylistIndex(targetIdx);
            return;
        }
    }
    flushPlaybackState();
    const char *args[] = {"playlist-prev", "weak", nullptr};
    mpv_command_async(m_mpv, 0, args);
}

void MpvController::nextChapter()
{
    const char *args[] = {"add", "chapter", "1", nullptr};
    mpv_command_async(m_mpv, 0, args);
}

void MpvController::prevChapter()
{
    const char *args[] = {"add", "chapter", "-1", nullptr};
    mpv_command_async(m_mpv, 0, args);
}

void MpvController::jumpToChapter(int index)
{
    int64_t val = index;
    mpv_set_property_async(m_mpv, 0, "chapter", MPV_FORMAT_INT64, &val);
}

void MpvController::setVolume(double vol)
{
    double clamped = qBound(0.0, vol, 150.0);
    if (!qFuzzyCompare(m_volume, clamped)) {
        m_volume = clamped;
        emit volumeChanged();
    }
    mpv_set_property_async(m_mpv, 0, "volume", MPV_FORMAT_DOUBLE, &clamped);
}

void MpvController::adjustVolume(double delta)
{
    double next = qBound(0.0, m_volume + delta, 150.0);
    setVolume(next);
    emit toastMessage(QStringLiteral("Volume %1%").arg(qRound(next)));
}

void MpvController::setMuted(bool mute)
{
    if (m_muted != mute) {
        m_muted = mute;
        emit mutedChanged();
    }
    int flag = mute ? 1 : 0;
    mpv_set_property_async(m_mpv, 0, "mute", MPV_FORMAT_FLAG, &flag);
}

void MpvController::toggleMute()
{
    bool next = !m_muted;
    setMuted(next);
    emit toastMessage(next ? QStringLiteral("Muted") : QStringLiteral("Unmuted"));
}

void MpvController::setSpeed(double speed)
{
    double clamped = qBound(0.25, qRound(speed * 100.0) / 100.0, 8.0);
    if (!qFuzzyCompare(m_speed, clamped)) {
        m_speed = clamped;
        emit speedChanged();
    }
    mpv_set_property_async(m_mpv, 0, "speed", MPV_FORMAT_DOUBLE, &clamped);
    savePlaybackStateNow(true);
    emit toastMessage(QStringLiteral("Speed %1x").arg(clamped, 0, 'g', 3));
}

void MpvController::setLoopMode(const QString &mode)
{
    const QString norm = (mode == QStringLiteral("all") || mode == QStringLiteral("one"))
        ? mode : QStringLiteral("off");
    if (m_loopMode == norm) return;
    applyLoopModeInternal(norm);
    emitSessionQueueNow();
    savePlaybackStateNow(false);
}

void MpvController::cycleLoopMode()
{
    if (m_loopMode == QStringLiteral("off")) {
        applyLoopModeInternal(QStringLiteral("all"));
        emit toastMessage(QStringLiteral("Repeat all"));
    } else if (m_loopMode == QStringLiteral("all")) {
        applyLoopModeInternal(QStringLiteral("one"));
        emit toastMessage(QStringLiteral("Repeat one"));
    } else {
        applyLoopModeInternal(QStringLiteral("off"));
        emit toastMessage(QStringLiteral("Repeat off"));
    }
    emitSessionQueueNow();
    savePlaybackStateNow(false);
}

void MpvController::toggleShuffle()
{
    m_shuffled = !m_shuffled;
    const char *args[] = {m_shuffled ? "playlist-shuffle" : "playlist-unshuffle", nullptr};
    mpv_command(m_mpv, args);
    emit shuffledChanged();
    mpv_node plNode{};
    if (mpv_get_property(m_mpv, "playlist", MPV_FORMAT_NODE, &plNode) >= 0) {
        updatePlaylistFromNode(&plNode);
        mpv_free_node_contents(&plNode);
    }
    emit toastMessage(m_shuffled ? QStringLiteral("Queue shuffled") : QStringLiteral("Queue order restored"));
}

void MpvController::toggleAbLoop()
{
    const char *args[] = {"ab-loop", nullptr};
    mpv_command(m_mpv, args);
    double val = 0.0;
    m_abLoopA = (mpv_get_property(m_mpv, "ab-loop-a", MPV_FORMAT_DOUBLE, &val) >= 0) ? val : -1.0;
    m_abLoopB = (mpv_get_property(m_mpv, "ab-loop-b", MPV_FORMAT_DOUBLE, &val) >= 0) ? val : -1.0;
    emit abLoopChanged();
    savePlaybackStateNow(true);
    if (m_abLoopA >= 0 && m_abLoopB < 0) {
        emit toastMessage(QStringLiteral("A-B loop start set"));
    } else if (m_abLoopA >= 0 && m_abLoopB >= 0) {
        emit toastMessage(QStringLiteral("A-B loop active"));
    } else {
        emit toastMessage(QStringLiteral("A-B loop cleared"));
    }
}

void MpvController::selectVideoTrack(int id)
{
    m_currentVideoId = qMax(0, id);
    emit tracksChanged();
    if (id <= 0) {
        mpv_set_property_string(m_mpv, "vid", "no");
    } else {
        int64_t val = id;
        mpv_set_property(m_mpv, "vid", MPV_FORMAT_INT64, &val);
    }
    savePlaybackStateNow(true);
}

void MpvController::selectAudioTrack(int id)
{
    m_currentAudioId = qMax(0, id);
    emit tracksChanged();
    if (id <= 0) {
        mpv_set_property_string(m_mpv, "aid", "no");
    } else {
        int64_t val = id;
        mpv_set_property(m_mpv, "aid", MPV_FORMAT_INT64, &val);
    }
    savePlaybackStateNow(true);
}

void MpvController::selectSubtitleTrack(int id)
{
    m_currentSubId = qMax(0, id);
    if (id <= 0) {
        emit tracksChanged();
        mpv_set_property_string(m_mpv, "sid", "no");
    } else {
        if (!m_subVisible) {
            m_subVisible = true;
            emit subVisibleChanged();
            int flag = 1;
            mpv_set_property(m_mpv, "sub-visibility", MPV_FORMAT_FLAG, &flag);
        }
        emit tracksChanged();
        int64_t val = id;
        mpv_set_property(m_mpv, "sid", MPV_FORMAT_INT64, &val);
    }
    savePlaybackStateNow(true);
}

void MpvController::selectSecondarySubtitleTrack(int id)
{
    m_currentSecondarySubId = qMax(0, id);
    emit tracksChanged();
    if (id <= 0) {
        mpv_set_property_string(m_mpv, "secondary-sid", "no");
    } else {
        int64_t val = id;
        mpv_set_property(m_mpv, "secondary-sid", MPV_FORMAT_INT64, &val);
    }
    savePlaybackStateNow(true);
}

void MpvController::addSubtitleFile(const QString &path)
{
    const QString clean = normalizeMediaPath(path);
    if (clean.isEmpty()) return;
    m_deletedPathsSuppress.remove(normalizeMediaKey(clean));
    const QByteArray utf8 = clean.toUtf8();
    const char *args[] = {"sub-add", utf8.constData(), "select", nullptr};
    if (mpv_command(m_mpv, args) >= 0) {
        if (!m_subVisible) {
            m_subVisible = true;
            emit subVisibleChanged();
            int flag = 1;
            mpv_set_property(m_mpv, "sub-visibility", MPV_FORMAT_FLAG, &flag);
        }
        mpv_node trackNode{};
        if (mpv_get_property(m_mpv, "track-list", MPV_FORMAT_NODE, &trackNode) >= 0) {
            updateTracksFromNode(&trackNode);
            mpv_free_node_contents(&trackNode);
        }
        int64_t sidVal = 0;
        if (mpv_get_property(m_mpv, "sid", MPV_FORMAT_INT64, &sidVal) >= 0) {
            m_currentSubId = static_cast<int>(sidVal);
            emit tracksChanged();
        }
        savePlaybackStateNow(true);
        emit toastMessage(QStringLiteral("Subtitle loaded"));
    }
}

void MpvController::setSubDelay(double sec)
{
    double rounded = qRound(sec * 1000.0) / 1000.0;
    if (qAbs(rounded) < 0.0005) rounded = 0.0;
    if (!qFuzzyCompare(m_subDelay + 100.0, rounded + 100.0)) {
        m_subDelay = rounded;
        emit subDelayChanged();
    }
    mpv_set_property_async(m_mpv, 0, "sub-delay", MPV_FORMAT_DOUBLE, &rounded);
    savePlaybackStateNow(true);
    const int ms = static_cast<int>(qRound(rounded * 1000.0));
    const QString sign = (ms > 0) ? QStringLiteral("+") : QString();
    emit toastMessage(QStringLiteral("Subtitle delay %1%2 ms").arg(sign).arg(ms));
}

void MpvController::setAudioDelay(double sec)
{
    double rounded = qRound(sec * 100.0) / 100.0;
    if (!qFuzzyCompare(m_audioDelay, rounded)) {
        m_audioDelay = rounded;
        emit audioDelayChanged();
    }
    mpv_set_property_async(m_mpv, 0, "audio-delay", MPV_FORMAT_DOUBLE, &rounded);
    savePlaybackStateNow(true);
    emit toastMessage(QStringLiteral("Audio delay %1%2s").arg(rounded >= 0 ? QStringLiteral("+") : QString()).arg(rounded, 0, 'f', 1));
}

void MpvController::setSubScale(double scale)
{
    double clamped = qBound(0.4, qRound(scale * 100.0) / 100.0, 3.0);
    if (!qFuzzyCompare(m_subScale, clamped)) {
        m_subScale = clamped;
        emit subScaleChanged();
    }
    mpv_set_property_async(m_mpv, 0, "sub-scale", MPV_FORMAT_DOUBLE, &clamped);
    savePlaybackStateNow(true);
    emit toastMessage(QStringLiteral("Sub size %1%").arg(qRound(clamped * 100)));
}

void MpvController::setSubVisible(bool visible)
{
    if (m_subVisible != visible) {
        m_subVisible = visible;
        emit subVisibleChanged();
    }
    int flag = visible ? 1 : 0;
    mpv_set_property_async(m_mpv, 0, "sub-visibility", MPV_FORMAT_FLAG, &flag);
    savePlaybackStateNow(true);
    emit toastMessage(visible ? QStringLiteral("Subtitles on") : QStringLiteral("Subtitles hidden"));
}

void MpvController::setDeband(bool enabled)
{
    if (m_deband != enabled) {
        m_deband = enabled;
        emit videoSettingsChanged();
    }
    int flag = enabled ? 1 : 0;
    mpv_set_property_async(m_mpv, 0, "deband", MPV_FORMAT_FLAG, &flag);
    savePlaybackStateNow(true);
    emit toastMessage(enabled ? QStringLiteral("Deband on") : QStringLiteral("Deband off"));
}

void MpvController::setDeinterlace(bool enabled)
{
    if (m_deinterlace != enabled) {
        m_deinterlace = enabled;
        emit videoSettingsChanged();
    }
    int flag = enabled ? 1 : 0;
    mpv_set_property_async(m_mpv, 0, "deinterlace", MPV_FORMAT_FLAG, &flag);
    savePlaybackStateNow(true);
    emit toastMessage(enabled ? QStringLiteral("Deinterlace on") : QStringLiteral("Deinterlace off"));
}

void MpvController::rotateClockwise()
{
    int64_t nextRot = (m_videoRotate + 90) % 360;
    m_videoRotate = static_cast<int>(nextRot);
    emit videoSettingsChanged();
    emit videoGeometryChanged();
    mpv_set_property_async(m_mpv, 0, "video-rotate", MPV_FORMAT_INT64, &nextRot);
    savePlaybackStateNow(true);
    emit toastMessage(QStringLiteral("Rotation %1°").arg(nextRot));
}

void MpvController::setVideoZoom(double zoom)
{
    double clamped = qBound(-1.0, qRound(zoom * 100.0) / 100.0, 2.0);
    if (!qFuzzyCompare(m_videoZoom, clamped)) {
        m_videoZoom = clamped;
        emit videoSettingsChanged();
        emit videoGeometryChanged();
    }
    mpv_set_property_async(m_mpv, 0, "video-zoom", MPV_FORMAT_DOUBLE, &clamped);
    savePlaybackStateNow(true);
}

void MpvController::setAspectOverride(const QString &aspect)
{
    const QString normalized = normalizeAspectString(aspect);
    if (m_aspectOverride != normalized) {
        m_aspectOverride = normalized;
        emit videoSettingsChanged();
        emit videoGeometryChanged();
    }
    const QByteArray val = (normalized == QStringLiteral("auto")) ? QByteArray("-1") : normalized.toUtf8();
    mpv_set_property_string(m_mpv, "video-aspect-override", val.constData());
    savePlaybackStateNow(true);
}

void MpvController::resetVideoTransforms()
{
    m_videoZoom = 0.0;
    m_aspectOverride = QStringLiteral("auto");
    m_videoRotate = 0;
    emit videoSettingsChanged();
    emit videoGeometryChanged();

    double zeroZoom = 0.0;
    mpv_set_property_async(m_mpv, 0, "video-zoom", MPV_FORMAT_DOUBLE, &zeroZoom);
    mpv_set_property_string(m_mpv, "video-aspect-override", "-1");
    int64_t zero = 0;
    mpv_set_property_async(m_mpv, 0, "video-rotate", MPV_FORMAT_INT64, &zero);
    savePlaybackStateNow(true);
    emit toastMessage(QStringLiteral("Video geometry reset"));
}

void MpvController::takeScreenshot(bool includeSubtitles)
{
    if (!m_mpv || !m_hasVideo) {
        emit toastMessage(QStringLiteral("No video frame to capture"));
        return;
    }
    emit screenshotRequested(includeSubtitles);
}

QSize MpvController::nativeFrameSize() const
{
    if (!m_mpv || !m_hasVideo) return {};

    int64_t w = 0;
    int64_t h = 0;
    if (mpv_get_property(m_mpv, "video-out-params/dw", MPV_FORMAT_INT64, &w) < 0 || w <= 0) {
        mpv_get_property(m_mpv, "video-out-params/w", MPV_FORMAT_INT64, &w);
    }
    if (mpv_get_property(m_mpv, "video-out-params/dh", MPV_FORMAT_INT64, &h) < 0 || h <= 0) {
        mpv_get_property(m_mpv, "video-out-params/h", MPV_FORMAT_INT64, &h);
    }
    if (w <= 0 || h <= 0) {
        mpv_get_property(m_mpv, "video-params/dw", MPV_FORMAT_INT64, &w);
        mpv_get_property(m_mpv, "video-params/dh", MPV_FORMAT_INT64, &h);
    }
    if (w <= 0 || h <= 0) {
        w = m_videoWidth;
        h = m_videoHeight;
    }
    if (w <= 0 || h <= 0) return {};

    int64_t rot = 0;
    if (mpv_get_property(m_mpv, "video-out-params/rotate", MPV_FORMAT_INT64, &rot) >= 0) {
        const int normRot = static_cast<int>(((rot % 360) + 360) % 360);
        if (normRot == 90 || normRot == 270) {
            std::swap(w, h);
        }
    }
    return QSize(static_cast<int>(w), static_cast<int>(h));
}

bool MpvController::prepareNativeScreenshot(bool includeSubtitles)
{
    if (!m_mpv) return false;
    bool changed = false;

    int curSubVis = m_subVisible ? 1 : 0;
    mpv_get_property(m_mpv, "sub-visibility", MPV_FORMAT_FLAG, &curSubVis);
    const bool wantSubVis = includeSubtitles;
    if ((curSubVis != 0) != wantSubVis) {
        if (!m_shotOverrodeSub) {
            m_shotOrigSubVisible = (curSubVis != 0);
            m_shotOverrodeSub = true;
        }
        int flag = wantSubVis ? 1 : 0;
        mpv_set_property(m_mpv, "sub-visibility", MPV_FORMAT_FLAG, &flag);
        changed = true;
    }

    double curZoom = m_videoZoom;
    mpv_get_property(m_mpv, "video-zoom", MPV_FORMAT_DOUBLE, &curZoom);
    if (qAbs(curZoom) > 0.001) {
        if (!m_shotOverrodeZoom) {
            m_shotOrigZoom = curZoom;
            m_shotOverrodeZoom = true;
        }
        double zero = 0.0;
        mpv_set_property(m_mpv, "video-zoom", MPV_FORMAT_DOUBLE, &zero);
        changed = true;
    }

    return changed;
}

void MpvController::finishNativeScreenshot()
{
    if (!m_mpv) {
        m_shotOverrodeSub = false;
        m_shotOverrodeZoom = false;
        return;
    }
    if (m_shotOverrodeSub) {
        int flag = m_shotOrigSubVisible ? 1 : 0;
        mpv_set_property(m_mpv, "sub-visibility", MPV_FORMAT_FLAG, &flag);
        m_shotOverrodeSub = false;
    }
    if (m_shotOverrodeZoom) {
        double z = m_shotOrigZoom;
        mpv_set_property(m_mpv, "video-zoom", MPV_FORMAT_DOUBLE, &z);
        m_shotOverrodeZoom = false;
    }
}

void MpvController::captureScreenshotFrame(bool includeSubtitles)
{
    if (!m_mpv || !m_hasVideo) {
        emit screenshotFrameFailed();
        return;
    }

    const uint64_t reqSeq = ++m_screenshotReqSeq;
    const char *mode = includeSubtitles ? "subtitles" : "video";
    mpv_node items[3]{};
    items[0].format = MPV_FORMAT_STRING;
    items[0].u.string = const_cast<char *>("screenshot-raw");
    items[1].format = MPV_FORMAT_STRING;
    items[1].u.string = const_cast<char *>(mode);
    items[2].format = MPV_FORMAT_STRING;
    items[2].u.string = const_cast<char *>("rgba");

    mpv_node_list list{};
    list.num = 3;
    list.values = items;
    list.keys = nullptr;

    mpv_node cmd{};
    cmd.format = MPV_FORMAT_NODE_ARRAY;
    cmd.u.list = &list;

    if (mpv_command_node_async(m_mpv, kScreenshotReplyBase + reqSeq, &cmd) < 0) {
        emit screenshotFrameFailed();
    }
}

void MpvController::handleCommandReply(uint64_t replyId, int error, mpv_event_command *cmd)
{
    if (replyId < kScreenshotReplyBase || replyId > kScreenshotReplyBase + m_screenshotReqSeq) {
        return;
    }
    // Drop stale replies if the user toggled subtitles before an earlier capture finished
    if (replyId != kScreenshotReplyBase + m_screenshotReqSeq) {
        return;
    }

    if (error < 0 || !cmd || cmd->result.format != MPV_FORMAT_NODE_MAP || !cmd->result.u.list) {
        emit screenshotFrameFailed();
        return;
    }

    int64_t w = 0;
    int64_t h = 0;
    int64_t stride = 0;
    QByteArray formatName;
    const uchar *rawData = nullptr;
    size_t rawSize = 0;

    const mpv_node_list *map = cmd->result.u.list;
    for (int i = 0; i < map->num; ++i) {
        const char *k = map->keys ? map->keys[i] : nullptr;
        if (!k) continue;
        const mpv_node &v = map->values[i];
        if (std::strcmp(k, "w") == 0 && v.format == MPV_FORMAT_INT64) {
            w = v.u.int64;
        } else if (std::strcmp(k, "h") == 0 && v.format == MPV_FORMAT_INT64) {
            h = v.u.int64;
        } else if (std::strcmp(k, "stride") == 0 && v.format == MPV_FORMAT_INT64) {
            stride = v.u.int64;
        } else if (std::strcmp(k, "format") == 0 && v.format == MPV_FORMAT_STRING && v.u.string) {
            formatName = QByteArray(v.u.string).toLower();
        } else if (std::strcmp(k, "data") == 0 && v.format == MPV_FORMAT_BYTE_ARRAY && v.u.ba) {
            rawData = static_cast<const uchar *>(v.u.ba->data);
            rawSize = v.u.ba->size;
        }
    }

    if (w <= 0 || h <= 0 || stride < w * 4 || !rawData || rawSize < static_cast<size_t>(stride) * static_cast<size_t>(h)) {
        emit screenshotFrameFailed();
        return;
    }

    const bool isBgr = (formatName == "bgra" || formatName == "bgr0");
    QImage img(static_cast<int>(w), static_cast<int>(h), QImage::Format_RGBA8888);
    if (img.isNull()) {
        emit screenshotFrameFailed();
        return;
    }

    for (int y = 0; y < h; ++y) {
        const uchar *srcRow = rawData + static_cast<size_t>(y) * static_cast<size_t>(stride);
        uchar *dstRow = img.scanLine(y);
        if (!isBgr) {
            std::memcpy(dstRow, srcRow, static_cast<size_t>(w) * 4);
            for (int x = 0; x < w; ++x) {
                dstRow[x * 4 + 3] = 0xFF;
            }
        } else {
            for (int x = 0; x < w; ++x) {
                dstRow[x * 4 + 0] = srcRow[x * 4 + 2];
                dstRow[x * 4 + 1] = srcRow[x * 4 + 1];
                dstRow[x * 4 + 2] = srcRow[x * 4 + 0];
                dstRow[x * 4 + 3] = 0xFF;
            }
        }
    }

    // Apply effective rotation (container metadata + manual R rotation) since vo=libmpv SW screenshot returns unrotated frames
    int64_t rot = 0;
    if (m_mpv && mpv_get_property(m_mpv, "video-out-params/rotate", MPV_FORMAT_INT64, &rot) >= 0) {
        const int normRot = static_cast<int>(((rot % 360) + 360) % 360);
        if (normRot == 90 || normRot == 180 || normRot == 270) {
            img = img.transformed(QTransform().rotate(normRot), Qt::SmoothTransformation);
        }
    }

    finishNativeScreenshot();
    emit screenshotFrameCaptured(img);
}

void MpvController::applyEngineSettings(const QVariantMap &s)
{
    if (!m_mpv) return;

    auto setStr = [&](const char *prop, const QString &key, const QString &fallback) {
        const QString val = s.value(key, fallback).toString();
        mpv_set_property_string(m_mpv, prop, val.toUtf8().constData());
    };
    auto setBool = [&](const char *prop, const QString &key, bool fallback) {
        int flag = s.value(key, fallback).toBool() ? 1 : 0;
        mpv_set_property(m_mpv, prop, MPV_FORMAT_FLAG, &flag);
    };

    const QString profile = s.value(QStringLiteral("qualityProfile"), QStringLiteral("high-quality")).toString();
    if (profile == QStringLiteral("high-quality") || profile == QStringLiteral("fast") || profile == QStringLiteral("low-latency")) {
        const QByteArray p = profile.toUtf8();
        const char *args[] = {"apply-profile", p.constData(), nullptr};
        mpv_command(m_mpv, args);
    }

    const bool newDefaultDeband = s.value(QStringLiteral("deband"), false).toBool();
    const bool debandDefaultChanged = (newDefaultDeband != m_defaultDeband);
    m_resumeEnabled = s.value(QStringLiteral("resumePlayback"), true).toBool();
    m_defaultDeband = newDefaultDeband;

    setStr("hwdec", QStringLiteral("hwdec"), QStringLiteral("auto-safe"));
    setStr("tone-mapping", QStringLiteral("toneMapping"), QStringLiteral("auto"));
    setStr("slang", QStringLiteral("preferredSubLang"), QStringLiteral("en,eng"));
    setStr("alang", QStringLiteral("preferredAudioLang"), QStringLiteral("en,eng"));
    setStr("replaygain", QStringLiteral("replayGain"), QStringLiteral("no"));
    if (!m_fileLoaded || debandDefaultChanged) {
        setBool("deband", QStringLiteral("deband"), false);
    }
    setBool("audio-pitch-correction", QStringLiteral("pitchCorrection"), true);

    const QString ytdlFmt = s.value(QStringLiteral("ytdlMaxRes"), QStringLiteral("best")).toString();
    if (ytdlFmt == QStringLiteral("1080")) {
        mpv_set_property_string(m_mpv, "ytdl-format", "bestvideo[height<=?1080]+bestaudio/best");
    } else if (ytdlFmt == QStringLiteral("720")) {
        mpv_set_property_string(m_mpv, "ytdl-format", "bestvideo[height<=?720]+bestaudio/best");
    } else {
        mpv_set_property_string(m_mpv, "ytdl-format", "bestvideo*+bestaudio/best");
    }
}

void MpvController::applySubtitleSettings(const QVariantMap &subSettings)
{
    if (!m_mpv) return;

    const auto cfg = Rayhum::Subtitles::SubtitleConfig::fromVariantMap(subSettings);
    const QString resolvedFont = subSettings.value(QStringLiteral("resolvedSubFont"), cfg.fontFamily).toString();
    const bool hasNativeWeight = subSettings.value(QStringLiteral("subFontHasNativeWeight"), false).toBool();
    const auto props = Rayhum::Subtitles::computeMpvSubtitleProps(cfg, resolvedFont, hasNativeWeight);

    auto setStr = [&](const char *name, const QString &val) {
        const QByteArray utf8 = val.toUtf8();
        mpv_set_property_string(m_mpv, name, utf8.constData());
    };
    auto setFlag = [&](const char *name, bool val) {
        int flag = val ? 1 : 0;
        mpv_set_property_async(m_mpv, 0, name, MPV_FORMAT_FLAG, &flag);
    };
    auto setDouble = [&](const char *name, double val) {
        mpv_set_property_async(m_mpv, 0, name, MPV_FORMAT_DOUBLE, &val);
    };
    auto setInt = [&](const char *name, int64_t val) {
        mpv_set_property_async(m_mpv, 0, name, MPV_FORMAT_INT64, &val);
    };

    // Apply all subtitle properties directly in libmpv for instant real-time updates
    // without restarting playback or reloading the video/subtitle track.
    setStr("sub-font", props.subFont);
    setDouble("sub-font-size", props.subFontSize);
    setFlag("sub-bold", props.subBold);
    setFlag("sub-italic", props.subItalic);
    setStr("sub-color", props.subColor);
    setStr("sub-border-style", props.subBorderStyle);
    setStr("sub-outline-color", props.subOutlineColor);
    setDouble("sub-outline-size", props.subOutlineSize);
    setStr("sub-back-color", props.subBackColor);
    setDouble("sub-shadow-offset", props.subShadowOffset);
    setDouble("sub-blur", props.subBlur);
    setDouble("sub-line-spacing", props.subLineSpacing);
    setDouble("sub-spacing", props.subSpacing);
    setFlag("sub-use-margins", props.subUseMargins);
    setFlag("sub-scale-with-window", props.subScaleWithWindow);
    setFlag("sub-ass-force-margins", props.subAssForceMargins);
    setDouble("sub-pos", props.subPos);
    setStr("sub-align-x", props.subAlignX);
    setStr("sub-justify", props.subJustify);
    setInt("sub-margin-x", props.subMarginX);
    setInt("sub-margin-y", props.subMarginY);
    setStr("sub-ass-override", props.subAssOverride);
    setFlag("sub-filter-sdh", props.subFilterSdh);
}

QVariantMap MpvController::computeVideoRect(double viewportW, double viewportH) const
{
    const auto rect = Rayhum::Subtitles::computeRenderedVideoRect(
        viewportW, viewportH,
        m_videoWidth, m_videoHeight,
        m_videoAspect,
        m_aspectOverride,
        m_videoZoom,
        m_videoRotate);
    return rect.toVariantMap();
}

QVariantMap MpvController::computeSubtitleBounds(double viewportW, double viewportH,
                                                 bool keepInsideVideoFrame,
                                                 int maxWidthPct,
                                                 int verticalPosPct) const
{
    const auto videoRect = Rayhum::Subtitles::computeRenderedVideoRect(
        viewportW, viewportH,
        m_videoWidth, m_videoHeight,
        m_videoAspect,
        m_aspectOverride,
        m_videoZoom,
        m_videoRotate);
    return Rayhum::Subtitles::computeSubtitleBoundsRect(
        videoRect, viewportW, viewportH,
        keepInsideVideoFrame, maxWidthPct, verticalPosPct).toVariantMap();
}

void MpvController::setProperty(const QString &name, const QVariant &value)
{
    if (!m_mpv) return;
    const QByteArray n = name.toUtf8();
    if (value.typeId() == QMetaType::Bool) {
        int flag = value.toBool() ? 1 : 0;
        mpv_set_property_async(m_mpv, 0, n.constData(), MPV_FORMAT_FLAG, &flag);
    } else if (value.typeId() == QMetaType::Double || value.typeId() == QMetaType::Float) {
        double d = value.toDouble();
        mpv_set_property_async(m_mpv, 0, n.constData(), MPV_FORMAT_DOUBLE, &d);
    } else if (value.typeId() == QMetaType::Int || value.typeId() == QMetaType::LongLong) {
        int64_t v = value.toLongLong();
        mpv_set_property_async(m_mpv, 0, n.constData(), MPV_FORMAT_INT64, &v);
    } else {
        const QByteArray s = value.toString().toUtf8();
        mpv_set_property_string(m_mpv, n.constData(), s.constData());
    }
}

void MpvController::command(const QVariantList &args)
{
    if (!m_mpv || args.isEmpty()) return;
    QList<QByteArray> storage;
    QVector<const char *> ptrs;
    storage.reserve(args.size());
    ptrs.reserve(args.size() + 1);
    for (const QVariant &a : args) {
        storage.append(a.toString().toUtf8());
        ptrs.append(storage.last().constData());
    }
    ptrs.append(nullptr);
    mpv_command_async(m_mpv, 0, ptrs.data());
}

QString MpvController::formatTime(double seconds)
{
    if (seconds < 0.0 || !qIsFinite(seconds)) return QStringLiteral("0:00");
    qint64 total = static_cast<qint64>(seconds);
    qint64 h = total / 3600;
    qint64 m = (total % 3600) / 60;
    qint64 s = total % 60;
    if (h > 0) {
        return QStringLiteral("%1:%2:%3")
            .arg(h)
            .arg(m, 2, 10, QLatin1Char('0'))
            .arg(s, 2, 10, QLatin1Char('0'));
    }
    return QStringLiteral("%1:%2")
        .arg(m)
        .arg(s, 2, 10, QLatin1Char('0'));
}
