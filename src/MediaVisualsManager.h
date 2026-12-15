#pragma once

#include <QHash>
#include <QImage>
#include <QNetworkAccessManager>
#include <QObject>
#include <QQueue>
#include <QSet>
#include <QString>
#include <QStringList>
#include <atomic>
#include <cstdint>
#include <memory>

class MediaVisualsManager : public QObject {
    Q_OBJECT

    // Active Home Hero visuals:
    //  - Audio hero: verified artist photos (heroSlides) for Ken Burns slideshow (falls back to album art if none found)
    //  - Video hero: 100% local muted looping clip montage MP4 (heroVideoClip) + instant rich poster frame (heroVideoPoster)
    Q_PROPERTY(QStringList heroSlides READ heroSlides NOTIFY heroVisualsChanged)
    Q_PROPERTY(QString heroVideoClip READ heroVideoClip NOTIFY heroVisualsChanged)
    Q_PROPERTY(QString heroVideoPoster READ heroVideoPoster NOTIFY heroVisualsChanged)
    Q_PROPERTY(QString heroVisualKind READ heroVisualKind NOTIFY heroVisualsChanged) // "artist" | "video-montage" | ""
    Q_PROPERTY(bool heroLoading READ heroLoading NOTIFY heroVisualsChanged)

    // Bumped whenever any artist portrait finishes downloading so Music->Artists refreshes reactively
    Q_PROPERTY(int artistRevision READ artistRevision NOTIFY artistRevisionChanged)

public:
    explicit MediaVisualsManager(QObject *parent = nullptr);
    ~MediaVisualsManager() override;

    QStringList heroSlides() const { return m_heroSlides; }
    QString heroVideoClip() const { return m_heroVideoClip; }
    QString heroVideoPoster() const { return m_heroVideoPoster; }
    QString heroVisualKind() const { return m_heroVisualKind; }
    bool heroLoading() const { return m_heroLoading; }
    int artistRevision() const { return m_artistRevision; }

    // Home Hero requestors:
    //  - Audio hero: fetches verified music-catalog artist photos ONLY (TheAudioDB + Deezer exact match);
    //                if none exist, leaves heroSlides empty so HomeView cleanly shows album art.
    //  - Video hero: 100% local offline ffmpeg extraction of short moving clips stitched into a looping montage MP4.
    Q_INVOKABLE void requestHeroAudio(const QString &artistRaw, const QString &fallbackAlbumPath = QString());
    Q_INVOKABLE void requestHeroVideo(const QString &filePath, double durationSeconds = 0.0);
    Q_INVOKABLE void clearHero();

    // Music -> Artists tab real portraits (falls back cleanly to album art fallbackUrl if not found)
    Q_INVOKABLE QString artistAvatarUrl(const QString &artistRaw, const QString &fallbackUrl = QString());
    // Individual Artist Page hero banner (prefers widescreen fanart, then high-res portrait, then fallbackUrl)
    Q_INVOKABLE QString artistBannerUrl(const QString &artistRaw, const QString &fallbackUrl = QString());
    Q_INVOKABLE void prefetchArtistAvatars(const QStringList &artists);

    Q_INVOKABLE void clearCache();

    static QStringList splitArtistNames(const QString &raw);
    static QString primaryArtistName(const QString &raw);
    static double scoreFrameRichness(const QImage &img);

signals:
    void heroVisualsChanged();
    void artistRevisionChanged();

private:
    struct ArtistCacheEntry {
        QString avatarFile;
        QStringList slideFiles;
        bool hasMeta = false;
        bool slidesFetched = false;
        bool isFreshMiss = false;
    };

    struct ArtistFetchJob {
        QString artistKey;
        QString displayName;
        bool wantSlides = false;
        uint64_t heroToken = 0;

        QString deezerAvatarUrl;
        QString audioDbAvatarUrl;
        QStringList candidateSlideUrls;
        QStringList downloadedSlideFiles;
        QString downloadedAvatarFile;

        bool deezerDone = false;
        bool audioDbDone = false;
        bool anyApiReached = false;
        int pendingDownloads = 0;
    };

    static QString artistCacheRoot();
    static QString montageCacheRoot();
    static QString artistHash(const QString &normalizedName);
    static QString normalizeArtistKey(const QString &name);
    static QString stripParenthetical(const QString &name);
    static QString normalizeLocalPath(const QString &path);
    static bool isGenericUnknownArtist(const QString &name);

    ArtistCacheEntry loadArtistCache(const QString &artistKey) const;
    void saveArtistCache(const QString &artistKey, const QString &avatarFile,
                         const QStringList &slideFiles, bool found, bool slidesFetched) const;

    void enqueueArtistFetch(const QString &artistName, bool wantSlides, uint64_t heroToken);
    void pumpArtistQueue();
    void startArtistJob(const std::shared_ptr<ArtistFetchJob> &job);
    void fetchDeezerArtist(const std::shared_ptr<ArtistFetchJob> &job, const QString &queryName, bool isRetry);
    void fetchAudioDbArtist(const std::shared_ptr<ArtistFetchJob> &job, const QString &queryName, bool isRetry);
    void maybeStartJobDownloads(const std::shared_ptr<ArtistFetchJob> &job);
    void downloadImageToFile(const std::shared_ptr<ArtistFetchJob> &job, const QString &url,
                             const QString &destPath, bool isAvatar);
    void finalizeArtistJob(const std::shared_ptr<ArtistFetchJob> &job);
    void rebuildHeroArtistSlides(uint64_t token);

    QNetworkAccessManager m_nam;

    uint64_t m_heroToken = 0;
    QString m_activeHeroKey;
    QString m_heroVisualKind;
    QStringList m_heroSlides;
    QString m_heroVideoClip;
    QString m_heroVideoPoster;
    bool m_heroLoading = false;
    QStringList m_heroArtistKeys;
    int m_heroPendingArtists = 0;

    QHash<QString, QString> m_avatarMemCache;
    QSet<QString> m_inFlightKeys;
    QSet<QString> m_inFlightSlidesKeys;
    QQueue<std::shared_ptr<ArtistFetchJob>> m_pendingJobs;
    int m_activeNetworkJobs = 0;
    int m_artistRevision = 0;

    std::shared_ptr<std::atomic<bool>> m_alive;
    std::shared_ptr<std::atomic<uint64_t>> m_montageToken;
};
