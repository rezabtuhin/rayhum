#pragma once

#include <QImage>
#include <QObject>
#include <QSet>
#include <QSize>
#include <QString>
#include <QStringList>
#include <QVariant>
#include <QVariantList>
#include <QVariantMap>
#include <QElapsedTimer>
#include <QTimer>
#include <atomic>
#include <functional>

#include <mpv/client.h>

#include "AudioSignalPath.h"

class MpvController : public QObject {
    Q_OBJECT

    Q_PROPERTY(bool paused READ paused NOTIFY pausedChanged)
    Q_PROPERTY(bool idleActive READ idleActive NOTIFY idleActiveChanged)
    Q_PROPERTY(bool hasMedia READ hasMedia NOTIFY hasMediaChanged)
    Q_PROPERTY(bool hasVideo READ hasVideo NOTIFY hasVideoChanged)
    Q_PROPERTY(bool hasAudio READ hasAudio NOTIFY hasAudioChanged)
    Q_PROPERTY(bool pausedForCache READ pausedForCache NOTIFY pausedForCacheChanged)
    Q_PROPERTY(int cacheBuffering READ cacheBuffering NOTIFY cacheBufferingChanged)

    Q_PROPERTY(QString mediaTitle READ mediaTitle NOTIFY mediaTitleChanged)
    Q_PROPERTY(QString tagTitle READ tagTitle NOTIFY metadataChanged)
    Q_PROPERTY(QString filename READ filename NOTIFY filenameChanged)
    Q_PROPERTY(QString currentPath READ currentPath NOTIFY currentPathChanged)
    Q_PROPERTY(QString artist READ artist NOTIFY metadataChanged)
    Q_PROPERTY(QString album READ album NOTIFY metadataChanged)
    Q_PROPERTY(QString embeddedLyrics READ embeddedLyrics NOTIFY metadataChanged)

    Q_PROPERTY(double position READ position NOTIFY positionChanged)
    Q_PROPERTY(double duration READ duration NOTIFY durationChanged)
    Q_PROPERTY(double volume READ volume WRITE setVolume NOTIFY volumeChanged)
    Q_PROPERTY(bool muted READ muted WRITE setMuted NOTIFY mutedChanged)
    Q_PROPERTY(double speed READ speed WRITE setSpeed NOTIFY speedChanged)

    Q_PROPERTY(QString loopMode READ loopMode NOTIFY loopModeChanged)
    Q_PROPERTY(bool shuffled READ shuffled NOTIFY shuffledChanged)
    Q_PROPERTY(double abLoopA READ abLoopA NOTIFY abLoopChanged)
    Q_PROPERTY(double abLoopB READ abLoopB NOTIFY abLoopChanged)

    Q_PROPERTY(QVariantList videoTracks READ videoTracks NOTIFY tracksChanged)
    Q_PROPERTY(QVariantList audioTracks READ audioTracks NOTIFY tracksChanged)
    Q_PROPERTY(QVariantList subtitleTracks READ subtitleTracks NOTIFY tracksChanged)
    Q_PROPERTY(int currentVideoId READ currentVideoId NOTIFY tracksChanged)
    Q_PROPERTY(int currentAudioId READ currentAudioId NOTIFY tracksChanged)
    Q_PROPERTY(int currentSubId READ currentSubId NOTIFY tracksChanged)
    Q_PROPERTY(int currentSecondarySubId READ currentSecondarySubId NOTIFY tracksChanged)

    Q_PROPERTY(QVariantList chapters READ chapters NOTIFY chaptersChanged)
    Q_PROPERTY(int currentChapter READ currentChapter NOTIFY currentChapterChanged)
    Q_PROPERTY(QString currentChapterTitle READ currentChapterTitle NOTIFY currentChapterChanged)

    Q_PROPERTY(QVariantList playlistItems READ playlistItems NOTIFY playlistChanged)
    Q_PROPERTY(int playlistPos READ playlistPos NOTIFY playlistChanged)
    Q_PROPERTY(int playlistCount READ playlistCount NOTIFY playlistChanged)

    Q_PROPERTY(double subDelay READ subDelay WRITE setSubDelay NOTIFY subDelayChanged)
    Q_PROPERTY(double audioDelay READ audioDelay WRITE setAudioDelay NOTIFY audioDelayChanged)
    Q_PROPERTY(double subScale READ subScale WRITE setSubScale NOTIFY subScaleChanged)
    Q_PROPERTY(bool subVisible READ subVisible WRITE setSubVisible NOTIFY subVisibleChanged)
    Q_PROPERTY(QString currentSubText READ currentSubText NOTIFY currentSubTextChanged)
    Q_PROPERTY(double videoAspect READ videoAspect NOTIFY videoGeometryChanged)
    Q_PROPERTY(QVariantMap osdDimensions READ osdDimensions NOTIFY videoGeometryChanged)

    Q_PROPERTY(bool deband READ deband WRITE setDeband NOTIFY videoSettingsChanged)
    Q_PROPERTY(bool deinterlace READ deinterlace WRITE setDeinterlace NOTIFY videoSettingsChanged)
    Q_PROPERTY(int videoRotate READ videoRotate NOTIFY videoSettingsChanged)
    Q_PROPERTY(double videoZoom READ videoZoom WRITE setVideoZoom NOTIFY videoSettingsChanged)
    Q_PROPERTY(QString aspectOverride READ aspectOverride WRITE setAspectOverride NOTIFY videoSettingsChanged)

    Q_PROPERTY(QString hwdecCurrent READ hwdecCurrent NOTIFY techInfoChanged)
    Q_PROPERTY(QString videoCodec READ videoCodec NOTIFY techInfoChanged)
    Q_PROPERTY(int videoWidth READ videoWidth NOTIFY techInfoChanged)
    Q_PROPERTY(int videoHeight READ videoHeight NOTIFY techInfoChanged)
    Q_PROPERTY(double fps READ fps NOTIFY techInfoChanged)
    Q_PROPERTY(QString audioCodec READ audioCodec NOTIFY techInfoChanged)
    Q_PROPERTY(QString audioFormat READ audioFormat NOTIFY techInfoChanged)
    Q_PROPERTY(int audioBitrateKbps READ audioBitrateKbps NOTIFY techInfoChanged)
    Q_PROPERTY(QString audioBitrateText READ audioBitrateText NOTIFY techInfoChanged)
    Q_PROPERTY(QString mpvVersion READ mpvVersion CONSTANT)
    Q_PROPERTY(QVariantMap audioSignalPath READ audioSignalPath NOTIFY audioSignalPathChanged)

public:
    explicit MpvController(double initialVolume = 100.0, bool initialMuted = false, QObject *parent = nullptr);
    ~MpvController() override;

    mpv_handle *handle() const { return m_mpv; }

    bool paused() const { return m_paused; }
    bool idleActive() const { return m_idleActive; }
    bool hasMedia() const { return !m_idleActive && !m_currentPath.isEmpty(); }
    bool hasVideo() const { return m_hasVideo; }
    bool hasAudio() const { return m_hasAudio; }
    bool pausedForCache() const { return m_pausedForCache; }
    int cacheBuffering() const { return m_cacheBuffering; }

    QString mediaTitle() const;
    QString tagTitle() const { return m_tagTitle; }
    QString filename() const { return m_filename; }
    QString currentPath() const { return m_currentPath; }
    QString artist() const { return m_artist; }
    QString album() const { return m_album; }
    QString embeddedLyrics() const { return m_embeddedLyrics; }

    double position() const { return m_position; }
    double duration() const { return m_duration; }
    double volume() const { return m_volume; }
    bool muted() const { return m_muted; }
    double speed() const { return m_speed; }

    QString loopMode() const { return m_loopMode; }
    bool shuffled() const { return m_shuffled; }
    double abLoopA() const { return m_abLoopA; }
    double abLoopB() const { return m_abLoopB; }

    QVariantList videoTracks() const { return m_videoTracks; }
    QVariantList audioTracks() const { return m_audioTracks; }
    QVariantList subtitleTracks() const { return m_subtitleTracks; }
    int currentVideoId() const { return m_currentVideoId; }
    int currentAudioId() const { return m_currentAudioId; }
    int currentSubId() const { return m_currentSubId; }
    int currentSecondarySubId() const { return m_currentSecondarySubId; }

    QVariantList chapters() const { return m_chapters; }
    int currentChapter() const { return m_currentChapter; }
    QString currentChapterTitle() const;

    QVariantList playlistItems() const { return m_playlistItems; }
    int playlistPos() const { return m_playlistPos; }
    int playlistCount() const { return m_playlistItems.size(); }

    double subDelay() const { return m_subDelay; }
    double audioDelay() const { return m_audioDelay; }
    double subScale() const { return m_subScale; }
    bool subVisible() const { return m_subVisible; }
    QString currentSubText() const { return m_currentSubText; }
    double videoAspect() const { return m_videoAspect; }
    QVariantMap osdDimensions() const { return m_osdDimensions; }

    bool deband() const { return m_deband; }
    bool deinterlace() const { return m_deinterlace; }
    int videoRotate() const { return m_videoRotate; }
    double videoZoom() const { return m_videoZoom; }
    QString aspectOverride() const { return m_aspectOverride; }

    QString hwdecCurrent() const { return m_hwdecCurrent; }
    QString videoCodec() const { return m_videoCodec; }
    int videoWidth() const { return m_videoWidth; }
    int videoHeight() const { return m_videoHeight; }
    double fps() const { return m_fps; }
    QString audioCodec() const { return m_audioCodec; }
    QString audioFormat() const;
    int audioBitrateKbps() const { return m_audioBitrateKbps; }
    QString audioBitrateText() const;
    QString mpvVersion() const { return m_mpvVersion; }
    QVariantMap audioSignalPath() const { return m_audioSignalPath; }

    Q_INVOKABLE void openFile(const QString &path, bool append = false, double startPos = 0.0);
    Q_INVOKABLE void openFiles(const QStringList &paths, int startIndex = 0, bool append = false);
    Q_INVOKABLE void openUrl(const QString &url, bool append = false);
    Q_INVOKABLE void playNext(const QString &path);
    Q_INVOKABLE void playFromStart(const QString &path);
    Q_INVOKABLE void handleFileDeleted(const QString &path);
    Q_INVOKABLE void handleFileUpdated(const QString &oldPath, const QString &newPath,
                                       const QString &newTitle = QString(),
                                       const QString &newArtist = QString(),
                                       const QString &newAlbum = QString());
    Q_INVOKABLE void playPlaylistIndex(int index);
    Q_INVOKABLE void removePlaylistIndex(int index);
    Q_INVOKABLE void movePlaylistItem(int fromIndex, int toIndex);
    Q_INVOKABLE void clearPlaylist();

    Q_INVOKABLE void togglePause();
    Q_INVOKABLE void setPaused(bool pause);
    Q_INVOKABLE void stop();
    Q_INVOKABLE void seekAbsolute(double seconds);
    Q_INVOKABLE void seekRelative(double seconds);
    void seekRelativeAdvanced(double seconds, bool exact, bool keyframesOnly,
                              bool showToast, const QString &toastOverride = {});
    Q_INVOKABLE void frameStep();
    Q_INVOKABLE void frameBackStep();
    Q_INVOKABLE void next();
    Q_INVOKABLE void previous();
    Q_INVOKABLE void nextChapter();
    Q_INVOKABLE void prevChapter();
    Q_INVOKABLE void jumpToChapter(int index);

    Q_INVOKABLE void setVolume(double vol);
    Q_INVOKABLE void adjustVolume(double delta);
    Q_INVOKABLE void setMuted(bool mute);
    Q_INVOKABLE void toggleMute();
    Q_INVOKABLE void setSpeed(double speed);

    Q_INVOKABLE void setLoopMode(const QString &mode);
    Q_INVOKABLE void cycleLoopMode();
    Q_INVOKABLE void toggleShuffle();
    Q_INVOKABLE void toggleAbLoop();

    Q_INVOKABLE void selectVideoTrack(int id);
    Q_INVOKABLE void selectAudioTrack(int id);
    Q_INVOKABLE void selectSubtitleTrack(int id);
    Q_INVOKABLE void selectSecondarySubtitleTrack(int id);
    Q_INVOKABLE void addSubtitleFile(const QString &path);
    Q_INVOKABLE void setSubDelay(double sec);
    Q_INVOKABLE void setAudioDelay(double sec);
    Q_INVOKABLE void setSubScale(double scale);
    Q_INVOKABLE void setSubVisible(bool visible);

    Q_INVOKABLE void setDeband(bool enabled);
    Q_INVOKABLE void setDeinterlace(bool enabled);
    Q_INVOKABLE void rotateClockwise();
    Q_INVOKABLE void setVideoZoom(double zoom);
    Q_INVOKABLE void setAspectOverride(const QString &aspect);
    Q_INVOKABLE void resetVideoTransforms();
    Q_INVOKABLE void takeScreenshot(bool includeSubtitles = true);
    Q_INVOKABLE QSize nativeFrameSize() const;
    Q_INVOKABLE bool prepareNativeScreenshot(bool includeSubtitles);
    Q_INVOKABLE void finishNativeScreenshot();
    Q_INVOKABLE void captureScreenshotFrame(bool includeSubtitles = true);

    Q_INVOKABLE void applyEngineSettings(const QVariantMap &settings);
    Q_INVOKABLE void applySubtitleSettings(const QVariantMap &subSettings);
    Q_INVOKABLE QVariantMap computeVideoRect(double viewportW, double viewportH) const;
    Q_INVOKABLE QVariantMap computeSubtitleBounds(double viewportW, double viewportH,
                                                  bool keepInsideVideoFrame,
                                                  int maxWidthPct,
                                                  int verticalPosPct) const;
    Q_INVOKABLE void flushPlaybackState();
    Q_INVOKABLE bool restoreLastSession();
    Q_INVOKABLE void setProperty(const QString &name, const QVariant &value);
    Q_INVOKABLE void command(const QVariantList &args);

    using StateLookupFn = std::function<QVariantMap(const QString &)>;
    using SessionQueueLookupFn = std::function<QVariantMap()>;
    void setStateLookupCallback(StateLookupFn fn);
    void setSessionQueueLookupCallback(SessionQueueLookupFn fn);
    void setResumeEnabled(bool enabled);

    Q_INVOKABLE static QString formatTime(double seconds);

signals:
    void pausedChanged();
    void idleActiveChanged();
    void hasMediaChanged();
    void hasVideoChanged();
    void hasAudioChanged();
    void pausedForCacheChanged();
    void cacheBufferingChanged();
    void mediaTitleChanged();
    void filenameChanged();
    void currentPathChanged();
    void metadataChanged();
    void positionChanged();
    void durationChanged();
    void volumeChanged();
    void mutedChanged();
    void speedChanged();
    void loopModeChanged();
    void shuffledChanged();
    void abLoopChanged();
    void tracksChanged();
    void chaptersChanged();
    void currentChapterChanged();
    void playlistChanged();
    void subDelayChanged();
    void audioDelayChanged();
    void subScaleChanged();
    void subVisibleChanged();
    void currentSubTextChanged();
    void videoGeometryChanged();
    void videoSettingsChanged();
    void techInfoChanged();
    void audioSignalPathChanged();

    void toastMessage(const QString &message);
    void screenshotRequested(bool includeSubtitles);
    void screenshotFrameCaptured(const QImage &image);
    void screenshotFrameFailed();
    void playbackProgress(const QString &path, const QString &title, double position, double duration, bool isVideo);
    void playbackProgressCheckpoint(const QString &path, const QString &title, double position, double duration, bool isVideo, const QVariantMap &state);
    void audioPlayCounted(const QString &path);
    void playbackStateUpdated(const QString &path, const QVariantMap &state);
    void sessionQueueUpdated(const QStringList &paths, int currentIndex, bool shuffled, const QString &loopMode);
    void fileStarted(const QString &path);
    void mpvEventsPending();

private slots:
    void processMpvEvents();

private:
    static void onMpvWakeup(void *ctx);
    void handlePropertyChange(uint64_t propId, mpv_event_property *prop);
    void handleCommandReply(uint64_t replyId, int error, mpv_event_command *cmd);
    void updateTracksFromNode(const mpv_node *node);
    void updateChaptersFromNode(const mpv_node *node);
    void updatePlaylistFromNode(const mpv_node *node);
    void updateMetadataFromNode(const mpv_node *node);
    void handleOnLoadHook();
    void handleOnPreloadedHook();
    void syncLoadedStateFromMpv();
    void clearTransientMetadata();
    void loadQueueAroundIndex(const QStringList &paths, int startIndex, double startPos);
    void applyLoopModeInternal(const QString &mode);
    QStringList currentQueuePaths() const;
    void emitSessionQueueNow();
    QVariantMap capturePlaybackState(bool queryLiveTime = false);
    void savePlaybackStateNow(bool queryLiveTime = false);
    void emitProgressNow();
    void emitProgressCheckpoint();
    void syncHasMedia();
    void invalidateSignalPath(bool loadFailed);
    void readSignalPathOutputProperties();
    void refreshSignalPathFromMpv(bool includeCoreState);
    void rebuildSignalPath();
    void scheduleAsyncFlacPrecisionIfNeeded();
    static QVariant nodeToVariant(const mpv_node *node);

    mpv_handle *m_mpv = nullptr;
    StateLookupFn m_stateLookup;
    SessionQueueLookupFn m_sessionQueueLookup;
    bool m_resumeEnabled = true;
    bool m_defaultDeband = false;
    bool m_fileLoaded = false;
    bool m_restoringFile = false;
    bool m_loadingQueue = false;
    bool m_allowAudioPositionResume = false;
    QVariantMap m_pendingState;

    bool m_paused = false;
    bool m_idleActive = true;
    bool m_lastHasMedia = false;
    bool m_hasVideo = false;
    bool m_hasAudio = false;
    bool m_pausedForCache = false;
    int m_cacheBuffering = 100;

    QString m_mediaTitle;
    QString m_tagTitle;
    QString m_filename;
    QString m_currentPath;
    QString m_artist;
    QString m_album;
    QString m_embeddedLyrics;

    double m_position = 0.0;
    double m_duration = 0.0;
    double m_playCountAccumSec = 0.0;
    double m_playCountLastPos = -1.0;
    bool m_playCountedForTrack = false;
    double m_volume = 100.0;
    bool m_muted = false;
    double m_speed = 1.0;
    bool m_forceStartFromZero = false;

    QString m_loopMode = QStringLiteral("off");
    bool m_shuffled = false;
    double m_abLoopA = -1.0;
    double m_abLoopB = -1.0;

    QVariantList m_videoTracks;
    QVariantList m_audioTracks;
    QVariantList m_subtitleTracks;
    int m_currentVideoId = 0;
    int m_currentAudioId = 0;
    int m_currentSubId = 0;
    int m_currentSecondarySubId = 0;

    QVariantList m_chapters;
    int m_currentChapter = -1;

    QVariantList m_playlistItems;
    int m_playlistPos = -1;

    double m_subDelay = 0.0;
    double m_audioDelay = 0.0;
    double m_subScale = 1.0;
    bool m_subVisible = true;
    QString m_currentSubText;
    double m_videoAspect = 0.0;
    QVariantMap m_osdDimensions;

    bool m_deband = false;
    bool m_deinterlace = false;
    int m_videoRotate = 0;
    double m_videoZoom = 0.0;
    QString m_aspectOverride = QStringLiteral("auto");

    QString m_hwdecCurrent = QStringLiteral("no");
    QString m_videoCodec;
    int m_videoWidth = 0;
    int m_videoHeight = 0;
    double m_fps = 0.0;
    QString m_audioCodec;
    int m_audioBitrateKbps = 0;
    QString m_mpvVersion;

    QElapsedTimer m_progressTimer;
    QElapsedTimer m_posEmitTimer;
    QTimer m_pauseCheckpointTimer;
    double m_lastEmittedPosition = -1.0;
    std::atomic<bool> m_wakeupPending{false};
    uint64_t m_screenshotReqSeq = 0;
    bool m_shotOverrodeSub = false;
    bool m_shotOrigSubVisible = true;
    bool m_shotOverrodeZoom = false;
    double m_shotOrigZoom = 0.0;
    QSet<QString> m_deletedPathsSuppress;

    uint64_t m_signalLoadGen = 0;
    uint64_t m_flacProbeInFlightGen = 0;
    int m_flacProbeInFlightStreamId = 0;
    Rayhum::SignalPath::ObservationSnapshot m_signalObs;
    QVariantMap m_audioSignalPath;
    bool m_lastSignalEligible = false;
    QTimer m_signalCheckTimer;
};
