// SPDX-License-Identifier: GPL-3.0-or-later
// Lyrics parser, cache, and provider prioritization adapted from ytm-rs
// by grapedjuice (https://github.com/grapedjuice/ytm-rs, GPL-3.0).
#pragma once

#include <QDateTime>
#include <QHash>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QObject>
#include <QPointer>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>
#include <QVector>
#include <cstdint>

class LyricsManager : public QObject {
    Q_OBJECT

    Q_PROPERTY(bool loading READ loading NOTIFY lyricsChanged)
    Q_PROPERTY(bool hasLyrics READ hasLyrics NOTIFY lyricsChanged)
    Q_PROPERTY(QVariantList lines READ lines NOTIFY lyricsChanged)
    Q_PROPERTY(QString syncType READ syncType NOTIFY lyricsChanged)       // "word" | "line" | "none"
    Q_PROPERTY(QString providerKey READ providerKey NOTIFY lyricsChanged)
    Q_PROPERTY(QString providerName READ providerName NOTIFY lyricsChanged)
    Q_PROPERTY(QString syncKind READ syncKind NOTIFY lyricsChanged)       // "syllable" | "word" | "line" | "unsynced"
    Q_PROPERTY(QVariantList availableSources READ availableSources NOTIFY lyricsChanged)
    Q_PROPERTY(QStringList songwriters READ songwriters NOTIFY lyricsChanged)
    Q_PROPERTY(double timingOffset READ timingOffset NOTIFY timingOffsetChanged)
    Q_PROPERTY(double effectiveOffset READ effectiveOffset NOTIFY timingOffsetChanged)
    Q_PROPERTY(double globalOffset READ globalOffset NOTIFY timingOffsetChanged)
    Q_PROPERTY(double wordTrim READ wordTrim NOTIFY timingOffsetChanged)
    Q_PROPERTY(double lineTrim READ lineTrim NOTIFY timingOffsetChanged)
    Q_PROPERTY(double textScale READ textScale WRITE setTextScale NOTIFY prefsChanged)
    Q_PROPERTY(QString fontWeight READ fontWeight WRITE setFontWeight NOTIFY prefsChanged)
    Q_PROPERTY(bool showBgVocals READ showBgVocals WRITE setShowBgVocals NOTIFY prefsChanged)
    Q_PROPERTY(bool showSubLines READ showSubLines WRITE setShowSubLines NOTIFY prefsChanged)
    Q_PROPERTY(bool quickScroll READ quickScroll WRITE setQuickScroll NOTIFY prefsChanged)
    Q_PROPERTY(QVariantList providerOrder READ providerOrder NOTIFY prefsChanged)
    Q_PROPERTY(QString proxyUrl READ proxyUrl WRITE setProxyUrl NOTIFY prefsChanged)
    Q_PROPERTY(QString defaultProxyUrl READ defaultProxyUrl CONSTANT)
    Q_PROPERTY(QString effectiveProxyUrl READ effectiveProxyUrl NOTIFY prefsChanged)
    Q_PROPERTY(int cachedTrackCount READ cachedTrackCount NOTIFY cacheChanged)
    Q_PROPERTY(QString currentTrackLabel READ currentTrackLabel NOTIFY lyricsChanged)
    Q_PROPERTY(QString statusText READ statusText NOTIFY lyricsChanged)

public:
    struct Part {
        int startMs = 0;
        int durMs = 0;
        QString text;
        bool bg = false;
    };

    struct Line {
        int startMs = 0;
        int durMs = 0;
        QString text;
        QVector<Part> parts;
        QString agent;
        bool instrumental = false;
        QString romanization;
        QString translation;
    };

    struct Source {
        QString key;
        QString name;
        QString syncKind; // "syllable" | "word" | "line" | "unsynced"
        QString syncType; // "word" | "line" | "none"
        QVector<Line> lines;
        QStringList songwriters;
        QString language;
    };

    explicit LyricsManager(QObject *parent = nullptr);
    ~LyricsManager() override;

    bool loading() const { return m_loading; }
    bool hasLyrics() const { return !m_lines.isEmpty(); }
    QVariantList lines() const { return m_lines; }
    QString syncType() const { return m_syncType; }
    QString providerKey() const { return m_providerKey; }
    QString providerName() const { return m_providerName; }
    QString syncKind() const { return m_syncKind; }
    QVariantList availableSources() const { return m_availableSources; }
    QStringList songwriters() const { return m_songwriters; }
    double timingOffset() const { return m_timingOffset; }
    double effectiveOffset() const;
    double globalOffset() const { return m_globalOffset; }
    double wordTrim() const { return m_wordTrim; }
    double lineTrim() const { return m_lineTrim; }
    double textScale() const { return m_textScale; }
    void setTextScale(double scale);
    QString fontWeight() const { return m_fontWeight; }
    void setFontWeight(const QString &weight);
    bool showBgVocals() const { return m_showBgVocals; }
    void setShowBgVocals(bool show);
    bool showSubLines() const { return m_showSubLines; }
    void setShowSubLines(bool show);
    bool quickScroll() const { return m_quickScroll; }
    void setQuickScroll(bool quick);
    QVariantList providerOrder() const;
    QString proxyUrl() const { return m_proxyUrl; }
    void setProxyUrl(const QString &url);
    QString defaultProxyUrl() const;
    QString effectiveProxyUrl() const;
    int cachedTrackCount() const;
    QString currentTrackLabel() const;
    QString statusText() const { return m_statusText; }

    Q_INVOKABLE void requestLyrics(const QString &mediaPath,
                                   const QString &title,
                                   const QString &artist,
                                   const QString &album,
                                   double durationSec,
                                   const QString &embeddedLyrics = QString());
    Q_INVOKABLE void clear();
    Q_INVOKABLE void selectProvider(const QString &providerKey);
    Q_INVOKABLE void cycleProvider();
    Q_INVOKABLE void adjustTimingOffset(double deltaSec);
    Q_INVOKABLE void resetTimingOffset();
    Q_INVOKABLE void adjustGlobalOffset(double deltaSec);
    Q_INVOKABLE void resetGlobalOffset();
    Q_INVOKABLE void adjustWordTrim(double deltaSec);
    Q_INVOKABLE void resetWordTrim();
    Q_INVOKABLE void adjustLineTrim(double deltaSec);
    Q_INVOKABLE void resetLineTrim();
    Q_INVOKABLE void setProviderEnabled(const QString &providerKey, bool enabled);
    Q_INVOKABLE void moveProvider(int fromIndex, int toIndex);
    Q_INVOKABLE void resetProxyUrl();
    Q_INVOKABLE void clearCache();
    Q_INVOKABLE void resetLyricsDefaults();
    Q_INVOKABLE QString copyableText() const;
    Q_INVOKABLE void copyToClipboard() const;

    // Public static parsers for unit testing and reuse (ported from ytm-rs/src/lyrics.rs)
    static QVector<Line> parseLrc(const QString &text, int songMs, QStringList *songwritersOut = nullptr);
    static QVector<Line> parseTtml(const QString &text, int songMs, bool *wordSyncedOut = nullptr,
                                   QString *langOut = nullptr, QStringList *songwritersOut = nullptr);
    static QVector<Line> parseQrc(const QString &text, int songMs, QStringList *songwritersOut = nullptr);
    static QVector<Line> parsePlain(const QString &text);
    static QVector<Source> parseBetterLyricsSse(const QString &body, int songMs);
    static QString cleanSongTitle(const QString &raw);
    static QString cleanMainArtist(const QString &raw);

signals:
    void lyricsChanged();
    void timingOffsetChanged();
    void prefsChanged();
    void cacheChanged();
    void toastMessage(const QString &msg);

private:
    struct ProviderEntry {
        QString key;
        QString name;
        QString syncKind;
        bool enabled = true;
    };
    struct TrackRequest {
        uint64_t seq = 0;
        QString cacheKey;
        QString mediaPath;
        QString song;
        QString bareSong;
        QString artist;
        QString mainArtist;
        QString album;
        QString embeddedLyrics;
        int durationSec = 0;
        int pendingReplies = 0;
        bool allNetworkOk = true;
        bool lrclibFallbackFired = false;
        bool retimedFired = false;
        QVector<Source> sources;
    };

    void cancelPendingReplies();
    void loadLocalSources(const QString &mediaPath, const QString &embeddedLyrics, int songMs, QVector<Source> &out) const;
    void fetchBetterLyricsStream(uint64_t seq);
    void fetchUnison(uint64_t seq);
    void fetchLrclibDirect(uint64_t seq, const QString &titleOverride = QString(), double retimeRatio = 0.0);
    void mergeSources(uint64_t seq, const QVector<Source> &incoming);
    void onNetworkBranchFinished(uint64_t seq, bool ok);
    void publishBestSource();
    void applySource(const Source &src);

    QString cacheDir() const;
    QString cacheFileFor(const QString &cacheKey) const;
    bool loadFromDiskCache(const QString &cacheKey, QVector<Source> &out) const;
    void saveToDiskCache(const QString &cacheKey, const QVector<Source> &sources) const;

    QString prefsFilePath() const;
    void loadPrefs();
    void savePrefs() const;
    QString offsetKey(const QString &trackKey, const QString &providerKey) const;

    int providerPriority(const QString &key) const;
    bool isProviderEnabled(const QString &key) const;
    static QVector<ProviderEntry> defaultProviderOrder();
    static bool isUsableSource(const Source &s);
    static QString deriveSyncType(const QVector<Line> &lines);
    static QVector<Line> insertInstrumentals(QVector<Line> lines, int songMs);
    static QVariantList linesToVariant(const QVector<Line> &lines);

    QNetworkAccessManager m_nam;
    QVector<QPointer<QNetworkReply>> m_activeReplies;
    TrackRequest m_req;
    uint64_t m_seq = 0;

    bool m_loading = false;
    QVariantList m_lines;
    QString m_syncType = QStringLiteral("none");
    QString m_providerKey;
    QString m_providerName;
    QString m_syncKind = QStringLiteral("unsynced");
    QVariantList m_availableSources;
    QStringList m_songwriters;
    double m_timingOffset = 0.0;
    QString m_statusText;

    // Proxy backoff (60s when proxy is unreachable or 5xx, matching ytm-rs PROXY_RETRY_ALONE)
    qint64 m_proxyDownUntilMs = 0;

    // Fast in-memory LRU cache (16 tracks)
    QHash<QString, QVector<Source>> m_memCache;
    QStringList m_memOrder;

    // Per-song pinned provider & per-(song, provider) timing offset
    QHash<QString, QString> m_pinnedProviders;
    QHash<QString, double> m_timingOffsets;

    // Global Lyrics preferences (Settings > Lyrics, mirroring ytm-rs lyric_prefs.rs)
    double m_globalOffset = 0.0;
    double m_wordTrim = 0.0;
    double m_lineTrim = 0.0;
    double m_textScale = 1.0;
    QString m_fontWeight = QStringLiteral("bold");
    bool m_showBgVocals = true;
    bool m_showSubLines = true;
    bool m_quickScroll = false;
    QString m_proxyUrl;
    QVector<ProviderEntry> m_providerOrder;
};
