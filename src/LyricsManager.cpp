// SPDX-License-Identifier: GPL-3.0-or-later
// Portions of the TTML/LRC/QRC lyrics parsing, caching, and provider preference
// logic in this file are adapted from ytm-rs by grapedjuice
// (https://github.com/grapedjuice/ytm-rs), licensed under GPL-3.0.
// Online lyrics may also be retrieved from Unison (https://unison.betterlyrics.org,
// Unison Community License) and LRCLIB (https://lrclib.net, MIT).
#include "LyricsManager.h"

#include <QClipboard>
#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkRequest>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QUrl>
#include <QUrlQuery>
#include <QXmlStreamReader>
#include <algorithm>
#include <climits>
#include <cmath>
#include <memory>

namespace {
constexpr int kInstrumentalGapMs = 5000;
constexpr qint64 kCacheTtlFoundSec = 14LL * 24 * 3600;
constexpr qint64 kCacheTtlEmptySec = 3LL * 24 * 3600;
constexpr int kMemCacheCap = 16;
constexpr int kCacheVersion = 1;

#ifndef RAYHUM_DEFAULT_LYRICS_PROXY_URL
#define RAYHUM_DEFAULT_LYRICS_PROXY_URL ""
#endif

const QString kUnisonApi = QStringLiteral("https://unison.betterlyrics.org/lyrics");
const QString kLrclibSearch = QStringLiteral("https://lrclib.net/api/search");
const QByteArray kUserAgent = QByteArrayLiteral("Rayhum/1.0 (Desktop Media Player; Qt6)");

QString normalizeLocalPath(const QString &path)
{
    const QString t = path.trimmed();
    if (t.startsWith(QStringLiteral("file://"))) {
        const QString local = QUrl(t).toLocalFile();
        if (!local.isEmpty()) return QFileInfo(local).absoluteFilePath();
    }
    if (t.contains(QStringLiteral("://")) || t.isEmpty()) return {};
    return QFileInfo(t).absoluteFilePath();
}

bool isCreditLabel(const QString &rawName)
{
    QString n = rawName.toLower();
    n.remove(QRegularExpression(QStringLiteral("\\s+")));
    static const QSet<QString> kTags = {
        QStringLiteral("词"), QStringLiteral("詞"), QStringLiteral("作词"), QStringLiteral("作詞"),
        QStringLiteral("曲"), QStringLiteral("作曲"), QStringLiteral("词曲"), QStringLiteral("詞曲"),
        QStringLiteral("作词作曲"), QStringLiteral("作詞作曲"),
        QStringLiteral("writtenby"), QStringLiteral("lyricsby"), QStringLiteral("composedby"),
        QStringLiteral("lyricist"), QStringLiteral("composer"),
        QStringLiteral("编曲"), QStringLiteral("編曲"), QStringLiteral("和声"), QStringLiteral("和聲"),
        QStringLiteral("混音"), QStringLiteral("制作人"), QStringLiteral("製作人"),
        QStringLiteral("演唱"), QStringLiteral("原唱"), QStringLiteral("翻唱"),
        QStringLiteral("producedby"), QStringLiteral("arrangedby"), QStringLiteral("mixing"),
        QStringLiteral("mastering"), QStringLiteral("producer"), QStringLiteral("arranger"),
    };
    return kTags.contains(n);
}

bool isWriterLabel(const QString &rawName)
{
    QString n = rawName.toLower();
    n.remove(QRegularExpression(QStringLiteral("\\s+")));
    static const QSet<QString> kWriterTags = {
        QStringLiteral("词"), QStringLiteral("詞"), QStringLiteral("作词"), QStringLiteral("作詞"),
        QStringLiteral("曲"), QStringLiteral("作曲"), QStringLiteral("词曲"), QStringLiteral("詞曲"),
        QStringLiteral("writtenby"), QStringLiteral("lyricsby"), QStringLiteral("composedby"),
        QStringLiteral("lyricist"), QStringLiteral("composer"),
    };
    return kWriterTags.contains(n);
}

bool splitCreditLabel(const QString &line, QString &labelOut, QString &restOut)
{
    const QString t = line.trimmed();
    int idx = t.indexOf(QLatin1Char(':'));
    const int fullIdx = t.indexOf(QChar(0xFF1A)); // '：'
    if (fullIdx >= 0 && (idx < 0 || fullIdx < idx)) idx = fullIdx;
    if (idx > 0) {
        labelOut = t.left(idx).trimmed();
        restOut = t.mid(idx + 1).trimmed();
        return !labelOut.isEmpty() && !restOut.isEmpty();
    }
    static const QRegularExpression noColonRe(
        QStringLiteral("^(written by|lyrics by|composed by|produced by|arranged by)\\s+(.+)$"),
        QRegularExpression::CaseInsensitiveOption);
    const auto m = noColonRe.match(t);
    if (m.hasMatch()) {
        labelOut = m.captured(1).trimmed();
        restOut = m.captured(2).trimmed();
        return !restOut.isEmpty();
    }
    return false;
}

bool isCreditLine(const QString &line)
{
    QString label, rest;
    return splitCreditLabel(line, label, rest) && isCreditLabel(label);
}

QStringList extractWritersFromLine(const QString &line)
{
    QString label, rest;
    if (!splitCreditLabel(line, label, rest) || !isWriterLabel(label)) return {};
    static const QRegularExpression sep(QStringLiteral("[/、，,]"));
    QStringList out;
    for (const QString &part : rest.split(sep, Qt::SkipEmptyParts)) {
        const QString clean = part.trimmed();
        if (!clean.isEmpty() && !out.contains(clean)) out.append(clean);
    }
    return out;
}

int parseLrcTimestampMs(const QString &ts)
{
    const QStringList parts = ts.trimmed().split(QLatin1Char(':'));
    double ms = 0.0;
    if (parts.size() == 1) {
        ms = parts[0].toDouble() * 1000.0;
    } else if (parts.size() == 2) {
        ms = std::trunc(parts[0].toDouble()) * 60000.0 + parts[1].toDouble() * 1000.0;
    } else if (parts.size() == 3) {
        ms = std::trunc(parts[0].toDouble()) * 3600000.0
           + std::trunc(parts[1].toDouble()) * 60000.0
           + parts[2].toDouble() * 1000.0;
    }
    return static_cast<int>(std::lround(ms));
}

int parseTtmlTimeMs(const QString &raw)
{
    const QString t = raw.trimmed();
    if (t.isEmpty()) return 0;

    auto trySuffix = [&](const QString &suf, double mul, int &out) -> bool {
        if (!t.endsWith(suf)) return false;
        const QString num = t.left(t.size() - suf.size());
        bool ok = false;
        const double v = num.toDouble(&ok);
        if (!ok) return false;
        out = static_cast<int>(std::lround(v * mul));
        return true;
    };
    int val = 0;
    if (trySuffix(QStringLiteral("ms"), 1.0, val)) return val;
    if (trySuffix(QStringLiteral("h"), 3600000.0, val)) return val;
    if (trySuffix(QStringLiteral("m"), 60000.0, val)) return val;
    if (trySuffix(QStringLiteral("s"), 1000.0, val)) return val;

    return parseLrcTimestampMs(t);
}

// Port of ytm-rs bind_prefixes(): declare unbound XML namespace prefixes on <tt ...>
// so QXmlStreamReader never rejects Apple/BetterLyrics TTML files with missing xmlns:ttm / xmlns:itunes.
QString bindUnboundTtmlPrefixes(const QString &input)
{
    const int ttStart = input.indexOf(QStringLiteral("<tt"));
    if (ttStart < 0) return input;
    const int ttEnd = input.indexOf(QLatin1Char('>'), ttStart);
    if (ttEnd < 0) return input;

    const QString openTag = input.mid(ttStart, ttEnd - ttStart + 1);
    QSet<QString> declared = {QStringLiteral("xml"), QStringLiteral("xmlns")};
    static const QRegularExpression xmlnsRe(QStringLiteral("xmlns:([A-Za-z][A-Za-z0-9_.-]*)"));
    auto it = xmlnsRe.globalMatch(openTag);
    while (it.hasNext()) {
        declared.insert(it.next().captured(1));
    }

    QSet<QString> used;
    static const QRegularExpression prefixRe(QStringLiteral("(?:</?|\\s)([A-Za-z][A-Za-z0-9_.-]*):[A-Za-z0-9_.-]+(?:\\s*=|\\s|>|/)"));
    auto uit = prefixRe.globalMatch(input);
    while (uit.hasNext()) {
        const QString p = uit.next().captured(1);
        if (!declared.contains(p)) used.insert(p);
    }
    if (used.isEmpty()) return input;

    QString extra;
    for (const QString &p : used) {
        extra += QStringLiteral(" xmlns:%1=\"urn:rayhum:unbound:%1\"").arg(p);
    }
    QString fixed = input;
    fixed.insert(ttEnd, extra);
    return fixed;
}

QString normCompare(const QString &s)
{
    return s.normalized(QString::NormalizationForm_KC).toLower().simplified();
}

struct SpeedEditInfo {
    QString originalTitle;
    bool slowed = false; // false = sped up
    bool valid = false;
};

SpeedEditInfo detectSpeedEdit(const QString &title)
{
    static const QRegularExpression bracketRe(
        QStringLiteral("^(.*?)\\s*[\\(\\[\\{]\\s*(slowed(?:\\s+down)?|super\\s+slowed|daycore|sped\\s+up|speed\\s+up|nightcore)(?:\\s*\\+\\s*reverb)?\\s*[\\)\\]\\}]\\s*(.*)$"),
        QRegularExpression::CaseInsensitiveOption);
    auto m = bracketRe.match(title.trimmed());
    if (m.hasMatch()) {
        const QString base = (m.captured(1).trimmed() + QLatin1Char(' ') + m.captured(3).trimmed()).trimmed();
        const QString marker = m.captured(2).toLower();
        if (!base.isEmpty()) {
            const bool isSlowed = marker.contains(QStringLiteral("slow")) || marker.contains(QStringLiteral("daycore"));
            return {base, isSlowed, true};
        }
    }
    return {};
}

QJsonObject sourceToJson(const LyricsManager::Source &src)
{
    QJsonArray linesArr;
    for (const auto &l : src.lines) {
        QJsonObject lo;
        lo.insert(QStringLiteral("s"), l.startMs);
        lo.insert(QStringLiteral("d"), l.durMs);
        lo.insert(QStringLiteral("t"), l.text);
        if (l.instrumental) lo.insert(QStringLiteral("i"), true);
        if (!l.agent.isEmpty()) lo.insert(QStringLiteral("a"), l.agent);
        if (!l.romanization.isEmpty()) lo.insert(QStringLiteral("r"), l.romanization);
        if (!l.translation.isEmpty()) lo.insert(QStringLiteral("tr"), l.translation);
        if (!l.parts.isEmpty()) {
            QJsonArray pArr;
            for (const auto &p : l.parts) {
                QJsonObject po;
                po.insert(QStringLiteral("s"), p.startMs);
                po.insert(QStringLiteral("d"), p.durMs);
                po.insert(QStringLiteral("t"), p.text);
                if (p.bg) po.insert(QStringLiteral("bg"), true);
                pArr.append(po);
            }
            lo.insert(QStringLiteral("p"), pArr);
        }
        linesArr.append(lo);
    }
    QJsonObject obj;
    obj.insert(QStringLiteral("key"), src.key);
    obj.insert(QStringLiteral("name"), src.name);
    obj.insert(QStringLiteral("syncKind"), src.syncKind);
    obj.insert(QStringLiteral("syncType"), src.syncType);
    obj.insert(QStringLiteral("language"), src.language);
    obj.insert(QStringLiteral("songwriters"), QJsonArray::fromStringList(src.songwriters));
    obj.insert(QStringLiteral("lines"), linesArr);
    return obj;
}

LyricsManager::Source sourceFromJson(const QJsonObject &obj)
{
    LyricsManager::Source src;
    src.key = obj.value(QStringLiteral("key")).toString();
    src.name = obj.value(QStringLiteral("name")).toString();
    src.syncKind = obj.value(QStringLiteral("syncKind")).toString();
    src.syncType = obj.value(QStringLiteral("syncType")).toString();
    src.language = obj.value(QStringLiteral("language")).toString();
    for (const QJsonValue &sw : obj.value(QStringLiteral("songwriters")).toArray()) {
        src.songwriters.append(sw.toString());
    }
    for (const QJsonValue &lv : obj.value(QStringLiteral("lines")).toArray()) {
        const QJsonObject lo = lv.toObject();
        LyricsManager::Line l;
        l.startMs = lo.value(QStringLiteral("s")).toInt();
        l.durMs = lo.value(QStringLiteral("d")).toInt();
        l.text = lo.value(QStringLiteral("t")).toString();
        l.instrumental = lo.value(QStringLiteral("i")).toBool();
        l.agent = lo.value(QStringLiteral("a")).toString();
        l.romanization = lo.value(QStringLiteral("r")).toString();
        l.translation = lo.value(QStringLiteral("tr")).toString();
        for (const QJsonValue &pv : lo.value(QStringLiteral("p")).toArray()) {
            const QJsonObject po = pv.toObject();
            l.parts.append({
                po.value(QStringLiteral("s")).toInt(),
                po.value(QStringLiteral("d")).toInt(),
                po.value(QStringLiteral("t")).toString(),
                po.value(QStringLiteral("bg")).toBool(),
            });
        }
        src.lines.append(std::move(l));
    }
    return src;
}
} // namespace

LyricsManager::LyricsManager(QObject *parent)
    : QObject(parent)
    , m_providerOrder(defaultProviderOrder())
{
    loadPrefs();
}

LyricsManager::~LyricsManager()
{
    cancelPendingReplies();
}

void LyricsManager::cancelPendingReplies()
{
    for (auto &reply : m_activeReplies) {
        if (reply) {
            reply->disconnect(this);
            reply->abort();
            reply->deleteLater();
        }
    }
    m_activeReplies.clear();
}

QString LyricsManager::cleanSongTitle(const QString &raw)
{
    QString t = raw.trimmed();
    // Strip common audio filename prefix "Artist - Title" if still present
    static const QRegularExpression extRe(QStringLiteral("\\.(flac|mp3|m4a|aac|ogg|opus|wav|alac|wma)$"),
                                          QRegularExpression::CaseInsensitiveOption);
    t.remove(extRe);

    // Strip [Explicit], (Official Video), (Official Audio), (Official Music Video), (Lyric Video), (Visualizer), (Remastered ...)
    static const QRegularExpression noiseRe(
        QStringLiteral("\\s*[\\(\\[]\\s*(?:explicit|clean|official\\s+(?:music\\s+|lyric\\s+)?(?:video|audio|visualizer)|lyric\\s+video|audio|hd|4k|hq|remaster(?:ed)?(?:\\s+\\d{4})?|\\d{4}\\s+remaster(?:ed)?|from\\s+\"[^\"]+\")\\s*[\\)\\]]"),
        QRegularExpression::CaseInsensitiveOption);
    t.remove(noiseRe);

    // Strip trailing "(feat. ...)" / "(ft. ...)" / "[with ...]"
    static const QRegularExpression featRe(
        QStringLiteral("\\s*[\\(\\[]\\s*(?:feat\\.?|ft\\.?|featuring|with)\\s+[^\\)\\]]+[\\)\\]]"),
        QRegularExpression::CaseInsensitiveOption);
    t.remove(featRe);

    return t.simplified();
}

QString LyricsManager::cleanMainArtist(const QString &raw)
{
    QString a = raw.trimmed();
    // Split on common multi-artist delimiters used in ID3/Vorbis/FLAC tags
    static const QRegularExpression sepRe(
        QStringLiteral("\\s*(?:;|\\s+x\\s+|\\s+&\\s+|\\s+feat\\.?\\s+|\\s+ft\\.?\\s+|,\\s*)"),
        QRegularExpression::CaseInsensitiveOption);
    const QStringList parts = a.split(sepRe, Qt::SkipEmptyParts);
    return parts.isEmpty() ? a : parts.first().trimmed();
}

QVector<LyricsManager::ProviderEntry> LyricsManager::defaultProviderOrder()
{
    return {
        {QStringLiteral("local-ttml"),         QStringLiteral("Local TTML"),      QStringLiteral("syllable"), true},
        {QStringLiteral("local-lrc"),          QStringLiteral("Local LRC"),       QStringLiteral("line"),     true},
        {QStringLiteral("embedded-synced"),    QStringLiteral("Embedded Lyrics"), QStringLiteral("line"),     true},
        {QStringLiteral("bLyrics-richsynced"), QStringLiteral("Better Lyrics"),   QStringLiteral("syllable"), true},
        {QStringLiteral("unison-richsynced"),  QStringLiteral("Unison"),          QStringLiteral("syllable"), true},
        {QStringLiteral("binimum-richsynced"), QStringLiteral("BiniLyrics"),      QStringLiteral("syllable"), true},
        {QStringLiteral("unison-wordsynced"),  QStringLiteral("Unison"),          QStringLiteral("word"),     true},
        {QStringLiteral("portato-richsynced"), QStringLiteral("QQ Music"),        QStringLiteral("word"),     true},
        {QStringLiteral("bLyrics-synced"),     QStringLiteral("Better Lyrics"),   QStringLiteral("line"),     true},
        {QStringLiteral("unison-synced"),      QStringLiteral("Unison"),          QStringLiteral("line"),     true},
        {QStringLiteral("binimum-synced"),     QStringLiteral("BiniLyrics"),      QStringLiteral("line"),     true},
        {QStringLiteral("lrclib-synced"),      QStringLiteral("LRCLib"),          QStringLiteral("line"),     true},
        {QStringLiteral("legato-synced"),      QStringLiteral("KuGou"),           QStringLiteral("line"),     true},
        {QStringLiteral("original-retimed"),   QStringLiteral("LRCLib Retimed"),  QStringLiteral("line"),     true},
        {QStringLiteral("embedded-plain"),     QStringLiteral("Embedded Lyrics"), QStringLiteral("unsynced"), true},
        {QStringLiteral("unison-plain"),       QStringLiteral("Unison"),          QStringLiteral("unsynced"), true},
        {QStringLiteral("lrclib-plain"),       QStringLiteral("LRCLib"),          QStringLiteral("unsynced"), true},
    };
}

int LyricsManager::providerPriority(const QString &key) const
{
    for (int i = 0; i < m_providerOrder.size(); ++i) {
        if (m_providerOrder[i].key == key) return i;
    }
    return 999;
}

bool LyricsManager::isProviderEnabled(const QString &key) const
{
    for (const auto &entry : m_providerOrder) {
        if (entry.key == key) return entry.enabled;
    }
    return true;
}

double LyricsManager::effectiveOffset() const
{
    double trim = 0.0;
    if (m_syncType == QStringLiteral("word")) trim = m_wordTrim;
    else if (m_syncType == QStringLiteral("line")) trim = m_lineTrim;
    return m_globalOffset + m_timingOffset + trim;
}

void LyricsManager::setTextScale(double scale)
{
    const double clamped = std::round(qBound(0.6, scale, 1.8) * 100.0) / 100.0;
    if (std::abs(m_textScale - clamped) < 0.001) return;
    m_textScale = clamped;
    savePrefs();
    emit prefsChanged();
}

void LyricsManager::setFontWeight(const QString &weight)
{
    const QString w = weight.trimmed().toLower();
    const QString norm = (w == QStringLiteral("medium") || w == QStringLiteral("semibold")
                          || w == QStringLiteral("bold") || w == QStringLiteral("extrabold"))
        ? w : QStringLiteral("bold");
    if (m_fontWeight == norm) return;
    m_fontWeight = norm;
    savePrefs();
    emit prefsChanged();
}

void LyricsManager::setShowBgVocals(bool show)
{
    if (m_showBgVocals == show) return;
    m_showBgVocals = show;
    savePrefs();
    emit prefsChanged();
}

void LyricsManager::setShowSubLines(bool show)
{
    if (m_showSubLines == show) return;
    m_showSubLines = show;
    savePrefs();
    emit prefsChanged();
}

void LyricsManager::setQuickScroll(bool quick)
{
    if (m_quickScroll == quick) return;
    m_quickScroll = quick;
    savePrefs();
    emit prefsChanged();
}

QString LyricsManager::defaultProxyUrl() const
{
    return QString::fromUtf8(RAYHUM_DEFAULT_LYRICS_PROXY_URL).trimmed();
}

QString LyricsManager::effectiveProxyUrl() const
{
    const QString custom = m_proxyUrl.trimmed();
    if (!custom.isEmpty()) return custom;
    return defaultProxyUrl();
}

void LyricsManager::setProxyUrl(const QString &url)
{
    const QString clean = url.trimmed();
    if (m_proxyUrl == clean) return;
    m_proxyUrl = clean;
    m_proxyDownUntilMs = 0;
    savePrefs();
    emit prefsChanged();

    // Clear cached results for active track and refresh immediately if playing
    if (!m_req.cacheKey.isEmpty()) {
        m_memCache.remove(m_req.cacheKey);
        m_memOrder.removeAll(m_req.cacheKey);
        QFile::remove(cacheFileFor(m_req.cacheKey));
        m_req.cacheKey.clear();
    }
    if (!m_req.mediaPath.isEmpty() && !m_req.song.isEmpty()) {
        const QString p = m_req.mediaPath;
        const QString t = m_req.song;
        const QString ar = m_req.artist;
        const QString al = m_req.album;
        const double d = static_cast<double>(m_req.durationSec);
        const QString emb = m_req.embeddedLyrics;
        requestLyrics(p, t, ar, al, d, emb);
    }
}

void LyricsManager::resetProxyUrl()
{
    setProxyUrl(QString());
}

QVariantList LyricsManager::providerOrder() const
{
    QVariantList out;
    out.reserve(m_providerOrder.size());
    for (const auto &e : m_providerOrder) {
        out.append(QVariantMap{
            {QStringLiteral("key"), e.key},
            {QStringLiteral("name"), e.name},
            {QStringLiteral("syncKind"), e.syncKind},
            {QStringLiteral("enabled"), e.enabled},
        });
    }
    return out;
}

int LyricsManager::cachedTrackCount() const
{
    const QDir dir(cacheDir());
    if (!dir.exists()) return 0;
    return static_cast<int>(dir.entryList({QStringLiteral("*.json")}, QDir::Files).size());
}

QString LyricsManager::currentTrackLabel() const
{
    if (m_req.song.isEmpty()) return {};
    if (m_req.artist.isEmpty()) return m_req.song;
    return m_req.song + QStringLiteral(" — ") + m_req.artist;
}

bool LyricsManager::isUsableSource(const Source &s)
{
    for (const auto &l : s.lines) {
        if (!l.instrumental && !l.text.trimmed().isEmpty()) return true;
    }
    return false;
}

QString LyricsManager::deriveSyncType(const QVector<Line> &lines)
{
    for (const auto &l : lines) {
        if (!l.instrumental) {
            for (const auto &p : l.parts) {
                if (p.durMs > 0) return QStringLiteral("word");
            }
        }
    }
    bool allZero = true;
    for (const auto &l : lines) {
        if (l.startMs > 0) {
            allZero = false;
            break;
        }
    }
    return allZero ? QStringLiteral("none") : QStringLiteral("line");
}

QVector<LyricsManager::Line> LyricsManager::insertInstrumentals(QVector<Line> lines, int songMs)
{
    if (lines.isEmpty()) return lines;

    for (int i = 0; i < lines.size(); ++i) {
        if (lines[i].durMs < 0) {
            const int until = (i + 1 < lines.size()) ? lines[i + 1].startMs : songMs;
            lines[i].durMs = qMax(0, until - lines[i].startMs);
        }
    }

    auto makeGap = [](int start, int dur) {
        Line g;
        g.startMs = start;
        g.durMs = dur;
        g.instrumental = true;
        return g;
    };

    QVector<Line> out;
    out.reserve(lines.size() + 6);
    if (lines.first().startMs > kInstrumentalGapMs) {
        out.append(makeGap(0, lines.first().startMs));
    }

    int lastEnd = 0;
    for (const auto &l : lines) {
        lastEnd = qMax(lastEnd, l.startMs + l.durMs);
    }

    for (int i = 0; i < lines.size(); ++i) {
        out.append(lines[i]);
        if (i + 1 < lines.size()) {
            const int endMs = lines[i].startMs + lines[i].durMs;
            const int gap = lines[i + 1].startMs - endMs;
            if (gap > kInstrumentalGapMs) {
                out.append(makeGap(endMs, gap));
            }
        }
    }

    if (songMs > 0 && (songMs - lastEnd) > kInstrumentalGapMs) {
        out.append(makeGap(lastEnd, songMs - lastEnd));
    }
    return out;
}

QVariantList LyricsManager::linesToVariant(const QVector<Line> &lines)
{
    QVariantList out;
    out.reserve(lines.size());
    for (int i = 0; i < lines.size(); ++i) {
        const auto &l = lines[i];
        QVariantList mainParts;
        QStringList bgPieces;
        for (const auto &p : l.parts) {
            if (p.bg) {
                if (!p.text.trimmed().isEmpty()) bgPieces.append(p.text);
            } else {
                mainParts.append(QVariantMap{
                    {QStringLiteral("text"), p.text},
                    {QStringLiteral("startMs"), p.startMs},
                    {QStringLiteral("durMs"), p.durMs},
                    {QStringLiteral("bg"), false},
                });
            }
        }

        // Compose clean display text (main vocals only; bg vocals shown on their own subtle sub-line)
        QString displayText = l.text.trimmed();
        if (!mainParts.isEmpty()) {
            QString joined;
            for (const auto &p : l.parts) {
                if (!p.bg) joined += p.text;
            }
            const QString clean = joined.simplified();
            if (!clean.isEmpty()) displayText = clean;
        }

        out.append(QVariantMap{
            {QStringLiteral("index"), i},
            {QStringLiteral("startMs"), l.startMs},
            {QStringLiteral("endMs"), l.startMs + l.durMs},
            {QStringLiteral("durMs"), l.durMs},
            {QStringLiteral("text"), displayText},
            {QStringLiteral("bgText"), bgPieces.join(QString()).simplified()},
            {QStringLiteral("instrumental"), l.instrumental},
            {QStringLiteral("agent"), l.agent},
            {QStringLiteral("parts"), mainParts},
            {QStringLiteral("romanization"), l.romanization},
            {QStringLiteral("translation"), l.translation},
        });
    }
    return out;
}

// ============================================================================
// PARSERS (Ported faithfully from ytm-rs/src/lyrics.rs)
// ============================================================================

QVector<LyricsManager::Line> LyricsManager::parseLrc(const QString &text, int songMs, QStringList *songwritersOut)
{
    static const QRegularExpression metaTagRe(QStringLiteral("^\\[([A-Za-z_#]+):(.*)\\]$"));
    static const QRegularExpression lineStampRe(QStringLiteral("\\[(\\d+:\\d+(?:\\.\\d+)?)\\]"));
    static const QRegularExpression wordStampRe(QStringLiteral("<(\\d+:\\d+(?:\\.\\d+)?)>"));
    static const QSet<QString> kMetaTags = {
        QStringLiteral("ti"), QStringLiteral("ar"), QStringLiteral("al"), QStringLiteral("au"),
        QStringLiteral("lr"), QStringLiteral("length"), QStringLiteral("by"), QStringLiteral("offset"),
        QStringLiteral("re"), QStringLiteral("tool"), QStringLiteral("ve"), QStringLiteral("#"),
    };

    QVector<Line> lines;
    QStringList writers;
    int offsetMs = 0;

    const QStringList rawLines = text.split(QLatin1Char('\n'));
    for (const QString &raw : rawLines) {
        const QString a = raw.trimmed();
        if (a.isEmpty()) continue;

        auto mm = metaTagRe.match(a);
        if (mm.hasMatch()) {
            const QString tag = mm.captured(1).toLower();
            const QString val = mm.captured(2).trimmed();
            if (kMetaTags.contains(tag)) {
                if (tag == QStringLiteral("offset")) {
                    offsetMs = static_cast<int>(std::lround(val.toDouble()));
                } else if ((tag == QStringLiteral("au") || tag == QStringLiteral("lr")) && !val.isEmpty()) {
                    for (const QString &w : val.split(QRegularExpression(QStringLiteral("[/、，,]")), Qt::SkipEmptyParts)) {
                        const QString cw = w.trimmed();
                        if (!cw.isEmpty() && !writers.contains(cw)) writers.append(cw);
                    }
                }
                continue;
            }
        }

        // Standalone [bg: ...] line attaches background vocals to the preceding emitted line(s)
        if (a.startsWith(QStringLiteral("[bg:"), Qt::CaseInsensitive) && a.endsWith(QLatin1Char(']'))) {
            const QString bgText = a.mid(4, a.size() - 5).trimmed();
            if (!bgText.isEmpty() && !lines.isEmpty()) {
                Line &prev = lines.last();
                auto wit = wordStampRe.globalMatch(bgText);
                if (!wit.hasNext()) {
                    prev.parts.append({prev.startMs, prev.durMs, bgText, true});
                } else {
                    int cursor = 0;
                    int prevTime = -1;
                    while (wit.hasNext()) {
                        auto wm = wit.next();
                        const QString seg = bgText.mid(cursor, wm.capturedStart() - cursor);
                        if (!seg.isEmpty() && !prev.parts.isEmpty() && prev.parts.last().bg) {
                            prev.parts.last().text += seg;
                        }
                        const int tMs = parseLrcTimestampMs(wm.captured(1));
                        if (prevTime >= 0 && !prev.parts.isEmpty() && prev.parts.last().bg) {
                            prev.parts.last().durMs = qMax(0, tMs - prevTime);
                        }
                        prev.parts.append({tMs, 0, QString(), true});
                        prevTime = tMs;
                        cursor = wm.capturedEnd();
                    }
                    const QString tail = bgText.mid(cursor);
                    if (!tail.isEmpty() && !prev.parts.isEmpty() && prev.parts.last().bg) {
                        prev.parts.last().text += tail;
                    }
                }
            }
            continue;
        }

        QVector<int> timestamps;
        auto it = lineStampRe.globalMatch(a);
        while (it.hasNext()) {
            timestamps.append(parseLrcTimestampMs(it.next().captured(1)));
        }
        if (timestamps.isEmpty()) continue;

        QString body = a;
        body.remove(lineStampRe);
        body = body.trimmed();

        // Handle optional [bg: ...] background vocals at end of line
        QString mainPart = body;
        QString bgPart;
        const int bgIdx = body.lastIndexOf(QStringLiteral("[bg:"));
        if (bgIdx >= 0 && body.endsWith(QLatin1Char(']'))) {
            mainPart = body.left(bgIdx).trimmed();
            bgPart = body.mid(bgIdx + 4, body.size() - bgIdx - 5).trimmed();
        }

        // Check for credit lines
        QString plainMain = mainPart;
        plainMain.remove(wordStampRe);
        plainMain = plainMain.trimmed();
        if (isCreditLine(plainMain)) {
            for (const QString &w : extractWritersFromLine(plainMain)) {
                if (!writers.contains(w)) writers.append(w);
            }
            continue;
        }

        // Parse enhanced word timestamps <mm:ss.xx>
        auto parseWordParts = [&](const QString &src, bool isBg, QVector<Part> &partsOut, QString &plainAcc) {
            auto wit = wordStampRe.globalMatch(src);
            if (!wit.hasNext()) {
                plainAcc += src;
                if (isBg && !src.trimmed().isEmpty()) {
                    partsOut.append({timestamps.first(), 0, src.trimmed(), true});
                }
                return;
            }
            int cursor = 0;
            int prevTime = -1;
            while (wit.hasNext()) {
                auto wm = wit.next();
                const QString seg = src.mid(cursor, wm.capturedStart() - cursor);
                if (!seg.isEmpty()) {
                    plainAcc += seg;
                    if (!partsOut.isEmpty()) partsOut.last().text += seg;
                }
                const int tMs = parseLrcTimestampMs(wm.captured(1));
                if (prevTime >= 0 && !partsOut.isEmpty()) {
                    partsOut.last().durMs = qMax(0, tMs - prevTime);
                }
                partsOut.append({tMs, 0, QString(), isBg});
                prevTime = tMs;
                cursor = wm.capturedEnd();
            }
            const QString tail = src.mid(cursor);
            if (!tail.isEmpty()) {
                plainAcc += tail;
                if (!partsOut.isEmpty()) partsOut.last().text += tail;
            }
        };

        // If a line carries multiple [mm:ss.xx] chorus stamps, emit an entry for each stamp
        for (int stampMs : timestamps) {
            QVector<Part> parts;
            QString combinedText;
            parseWordParts(mainPart, false, parts, combinedText);
            if (!bgPart.isEmpty()) {
                QString dummy;
                parseWordParts(bgPart, true, parts, dummy);
            }

            // Drop empty spacer lines only if they have no parts (they still mark end of previous line via timestamp sorting)
            Line l;
            l.startMs = stampMs;
            l.durMs = 0;
            l.text = combinedText.trimmed();
            l.parts = std::move(parts);
            lines.append(std::move(l));
        }
    }

    std::stable_sort(lines.begin(), lines.end(), [](const Line &a, const Line &b) {
        return a.startMs < b.startMs;
    });

    // Compute line durations from next line's start timestamp
    for (int i = 0; i < lines.size(); ++i) {
        const int nextStart = (i + 1 < lines.size()) ? lines[i + 1].startMs : (songMs > 0 ? songMs : lines[i].startMs + 4000);
        if (lines[i].durMs <= 0) {
            lines[i].durMs = qMax(0, nextStart - lines[i].startMs);
        }
        if (!lines[i].parts.isEmpty() && lines[i].parts.last().durMs <= 0) {
            lines[i].parts.last().durMs = qMax(0, nextStart - lines[i].parts.last().startMs);
        }
    }

    // Apply LRC [offset:] tag
    if (offsetMs != 0) {
        for (auto &l : lines) {
            l.startMs = qMax(0, l.startMs - offsetMs);
            for (auto &p : l.parts) {
                p.startMs = qMax(0, p.startMs - offsetMs);
            }
        }
    }

    // Remove blank marker lines (used in LRC to terminate prior line before instrumental)
    QVector<Line> sungOnly;
    sungOnly.reserve(lines.size());
    for (auto &l : lines) {
        if (!l.text.trimmed().isEmpty()) {
            sungOnly.append(std::move(l));
        }
    }

    if (songwritersOut) *songwritersOut = writers;
    return insertInstrumentals(std::move(sungOnly), songMs);
}

QVector<LyricsManager::Line> LyricsManager::parseTtml(const QString &text, int songMs,
                                                      bool *wordSyncedOut, QString *langOut,
                                                      QStringList *songwritersOut)
{
    if (wordSyncedOut) *wordSyncedOut = false;
    if (langOut) langOut->clear();
    if (songwritersOut) songwritersOut->clear();

    QString unescaped = text;
    unescaped.replace(QStringLiteral("\\\""), QStringLiteral("\""));
    const QString src = bindUnboundTtmlPrefixes(unescaped);

    QXmlStreamReader xml(src);
    QHash<QString, QString> agents;
    int personCounter = 0;
    QStringList writers;
    QString lang;
    int bodyDurMs = songMs;

    QVector<Line> lines;
    QHash<QString, QVector<int>> keyToLines;
    bool anyWordTimed = false;

    auto getAttr = [&](const QXmlStreamAttributes &attrs, const QString &localName) -> QString {
        for (const auto &a : attrs) {
            if (a.name() == localName) return a.value().toString();
        }
        return {};
    };

    // Recursively read a <p> or <span role="x-bg"> element into timed parts
    auto readParts = [&](auto &&self, int lineStartMs, bool inheritedBg,
                         QVector<Part> &parts, QString &plainText, bool &timedFound) -> void {
        while (!xml.atEnd()) {
            const auto token = xml.readNext();
            if (token == QXmlStreamReader::EndElement) {
                return;
            }
            if (token == QXmlStreamReader::Characters) {
                const QString ch = xml.text().toString();
                if (!ch.isEmpty()) {
                    plainText += ch;
                    const int s = parts.isEmpty() ? lineStartMs : (parts.last().startMs + parts.last().durMs);
                    parts.append({s, 0, ch, inheritedBg});
                }
            } else if (token == QXmlStreamReader::StartElement) {
                if (xml.name() == QLatin1String("span")) {
                    const auto attrs = xml.attributes();
                    const QString role = getAttr(attrs, QStringLiteral("role"));
                    const bool isBg = inheritedBg || (role == QStringLiteral("x-bg"));
                    const QString beginStr = getAttr(attrs, QStringLiteral("begin"));
                    const QString endStr = getAttr(attrs, QStringLiteral("end"));

                    if (!beginStr.isEmpty()) {
                        const int b = parseTtmlTimeMs(beginStr);
                        const int e = endStr.isEmpty() ? b : parseTtmlTimeMs(endStr);
                        QString innerText;
                        int depth = 1;
                        while (!xml.atEnd() && depth > 0) {
                            const auto sub = xml.readNext();
                            if (sub == QXmlStreamReader::StartElement) ++depth;
                            else if (sub == QXmlStreamReader::EndElement) --depth;
                            else if (sub == QXmlStreamReader::Characters) innerText += xml.text().toString();
                        }
                        if (!innerText.isEmpty()) {
                            parts.append({b, qMax(0, e - b), innerText, isBg});
                            plainText += innerText;
                            timedFound = true;
                        }
                    } else {
                        self(self, lineStartMs, isBg, parts, plainText, timedFound);
                    }
                } else if (xml.name() == QLatin1String("br")) {
                    plainText += QLatin1Char(' ');
                    xml.skipCurrentElement();
                } else {
                    xml.skipCurrentElement();
                }
            }
        }
    };

    bool inHead = false;
    bool inBody = false;
    while (!xml.atEnd()) {
        const auto token = xml.readNext();
        if (token == QXmlStreamReader::StartElement) {
            const QString tag = xml.name().toString();
            const auto attrs = xml.attributes();

            if (tag == QLatin1String("tt")) {
                lang = getAttr(attrs, QStringLiteral("lang"));
            } else if (tag == QLatin1String("head")) {
                inHead = true;
            } else if (tag == QLatin1String("body")) {
                inBody = true;
                if (lang.isEmpty()) lang = getAttr(attrs, QStringLiteral("lang"));
                const QString dStr = getAttr(attrs, QStringLiteral("dur"));
                if (!dStr.isEmpty()) bodyDurMs = parseTtmlTimeMs(dStr);
            } else if (inHead && tag == QLatin1String("agent")) {
                const QString id = getAttr(attrs, QStringLiteral("id"));
                const QString kind = getAttr(attrs, QStringLiteral("type"));
                if (!id.isEmpty()) {
                    if (kind == QLatin1String("person") || kind == QLatin1String("character")) {
                        ++personCounter;
                        agents.insert(id, QStringLiteral("v%1").arg(personCounter));
                    } else {
                        agents.insert(id, QStringLiteral("v1000"));
                    }
                }
            } else if (inHead && tag == QLatin1String("songwriter")) {
                const QString w = xml.readElementText().trimmed();
                if (!w.isEmpty() && !writers.contains(w)) writers.append(w);
            } else if (inHead && tag == QLatin1String("meta")) {
                const QString k = getAttr(attrs, QStringLiteral("key"));
                const QString v = getAttr(attrs, QStringLiteral("value")).trimmed();
                if ((k == QLatin1String("songwriter") || k == QLatin1String("songwriters")) && !v.isEmpty()) {
                    if (!writers.contains(v)) writers.append(v);
                }
            } else if (inBody && tag == QLatin1String("p")) {
                const QString beginStr = getAttr(attrs, QStringLiteral("begin"));
                if (beginStr.isEmpty()) {
                    xml.skipCurrentElement();
                    continue;
                }
                const int startMs = parseTtmlTimeMs(beginStr);
                const QString endStr = getAttr(attrs, QStringLiteral("end"));
                const int endMs = endStr.isEmpty() ? startMs : parseTtmlTimeMs(endStr);
                const QString rawAgent = getAttr(attrs, QStringLiteral("agent"));
                const QString key = getAttr(attrs, QStringLiteral("key"));

                QVector<Part> parts;
                QString plainText;
                bool timed = false;
                readParts(readParts, startMs, false, parts, plainText, timed);
                if (!timed) parts.clear();
                anyWordTimed |= timed;

                const QString cleanText = plainText.simplified();
                if (cleanText.isEmpty()) continue;

                Line l;
                l.startMs = startMs;
                l.durMs = endMs - startMs;
                l.text = cleanText;
                l.parts = std::move(parts);
                if (!rawAgent.isEmpty()) {
                    l.agent = agents.value(rawAgent, rawAgent);
                }
                if (!key.isEmpty()) {
                    keyToLines[key].append(lines.size());
                }
                lines.append(std::move(l));
            }
        } else if (token == QXmlStreamReader::EndElement) {
            if (xml.name() == QLatin1String("head")) inHead = false;
            else if (xml.name() == QLatin1String("body")) inBody = false;
        }
    }

    if (wordSyncedOut) *wordSyncedOut = anyWordTimed;
    if (langOut) *langOut = lang;
    if (songwritersOut) *songwritersOut = writers;
    return insertInstrumentals(std::move(lines), bodyDurMs > 0 ? bodyDurMs : songMs);
}

QVector<LyricsManager::Line> LyricsManager::parseQrc(const QString &text, int songMs, QStringList *songwritersOut)
{
    if (text.isEmpty()) return {};
    QString content = text;
    const int lcIdx = text.indexOf(QStringLiteral("LyricContent=\""));
    if (lcIdx >= 0) {
        const QString rest = text.mid(lcIdx + 14);
        const int endQuote = rest.lastIndexOf(QLatin1Char('"'));
        if (endQuote > 0) {
            content = rest.left(endQuote);
            content.replace(QStringLiteral("&quot;"), QStringLiteral("\""));
            content.replace(QStringLiteral("&amp;"), QStringLiteral("&"));
        }
    }

    static const QRegularExpression hdrRe(QStringLiteral("^\\[(\\d+),(\\d+)\\](.*)$"));
    static const QRegularExpression sylRe(QStringLiteral("([^\\(]*)\\((\\d+),(\\d+)\\)"));

    QVector<Line> lines;
    QStringList writers;
    for (const QString &raw : content.split(QLatin1Char('\n'))) {
        const QString line = raw.trimmed();
        auto hm = hdrRe.match(line);
        if (!hm.hasMatch()) continue;

        const int startMs = hm.captured(1).toInt();
        const int durMs = hm.captured(2).toInt();
        const QString rest = hm.captured(3);

        QVector<Part> parts;
        QString fullText;
        auto it = sylRe.globalMatch(rest);
        while (it.hasNext()) {
            auto sm = it.next();
            const QString txt = sm.captured(1);
            const int ps = sm.captured(2).toInt();
            const int pd = sm.captured(3).toInt();
            parts.append({ps, pd, txt, false});
            fullText += txt;
        }
        const QString clean = fullText.trimmed();
        if (clean.isEmpty()) continue;
        if (isCreditLine(clean)) {
            for (const QString &w : extractWritersFromLine(clean)) {
                if (!writers.contains(w)) writers.append(w);
            }
            continue;
        }

        Line l;
        l.startMs = startMs;
        l.durMs = durMs;
        l.text = clean;
        l.parts = std::move(parts);
        lines.append(std::move(l));
    }

    if (songwritersOut) *songwritersOut = writers;
    return insertInstrumentals(std::move(lines), songMs);
}

QVector<LyricsManager::Line> LyricsManager::parsePlain(const QString &text)
{
    QVector<Line> lines;
    for (const QString &raw : text.split(QLatin1Char('\n'))) {
        const QString clean = raw.trimmed();
        if (clean.isEmpty() || isCreditLine(clean)) continue;
        Line l;
        l.text = clean;
        lines.append(std::move(l));
    }
    return lines;
}

QVector<LyricsManager::Source> LyricsManager::parseBetterLyricsSse(const QString &body, int songMs)
{
    QVector<Source> out;
    int durMs = songMs;

    auto pushSource = [&](Source s) {
        if (!isUsableSource(s)) return;
        for (int i = 0; i < out.size(); ++i) {
            if (out[i].key == s.key) {
                out[i] = std::move(s);
                return;
            }
        }
        out.append(std::move(s));
    };

    const QString normalized = QString(body).replace(QStringLiteral("\r\n"), QStringLiteral("\n"));
    const QStringList blocks = normalized.split(QStringLiteral("\n\n"), Qt::SkipEmptyParts);
    for (const QString &block : blocks) {
        QString eventName;
        QString dataStr;
        for (const QString &line : block.split(QLatin1Char('\n'))) {
            if (line.startsWith(QStringLiteral("event:"))) {
                eventName = line.mid(6).trimmed();
            } else if (line.startsWith(QStringLiteral("data:"))) {
                dataStr += line.mid(5).trimmed();
            }
        }
        if (dataStr.isEmpty() || dataStr == QStringLiteral("[DONE]")) continue;

        const QJsonDocument doc = QJsonDocument::fromJson(dataStr.toUtf8());
        if (!doc.isObject()) continue;
        const QJsonObject obj = doc.object();

        if (eventName == QStringLiteral("metadata")) {
            const QJsonValue dv = obj.value(QStringLiteral("duration"));
            const double d = dv.isString() ? dv.toString().toDouble() : dv.toDouble();
            if (d > 0.0) durMs = static_cast<int>(std::lround(d * 1000.0));
            continue;
        }

        const QString provider = obj.value(QStringLiteral("provider")).toString();
        const QJsonObject res = obj.value(QStringLiteral("results")).toObject();

        auto getStr = [&](const QString &k) -> QString {
            return res.value(k).toString();
        };

        if (provider == QStringLiteral("golyrics")) {
            const QString raw = getStr(QStringLiteral("lyrics"));
            if (raw.isEmpty()) continue;
            QString ttml = raw;
            const QJsonDocument inner = QJsonDocument::fromJson(raw.toUtf8());
            if (inner.isObject() && inner.object().contains(QStringLiteral("ttml"))) {
                ttml = inner.object().value(QStringLiteral("ttml")).toString();
            }
            bool wordSynced = false;
            QString lang;
            QStringList writers;
            auto lines = parseTtml(ttml, durMs, &wordSynced, &lang, &writers);
            Source s;
            s.key = wordSynced ? QStringLiteral("bLyrics-richsynced") : QStringLiteral("bLyrics-synced");
            s.name = QStringLiteral("Better Lyrics");
            s.syncKind = wordSynced ? QStringLiteral("syllable") : QStringLiteral("line");
            s.syncType = deriveSyncType(lines);
            s.lines = std::move(lines);
            s.language = lang;
            s.songwriters = writers;
            pushSource(std::move(s));
        } else if (provider == QStringLiteral("binimum")) {
            const QString raw = getStr(QStringLiteral("lyrics"));
            if (raw.isEmpty()) continue;
            bool wordSynced = false;
            QString lang;
            QStringList writers;
            auto lines = parseTtml(raw, durMs, &wordSynced, &lang, &writers);
            const QString tt = res.value(QStringLiteral("timingType")).toString();
            if (tt == QStringLiteral("syllable")) wordSynced = true;
            else if (tt == QStringLiteral("line")) wordSynced = false;
            Source s;
            s.key = wordSynced ? QStringLiteral("binimum-richsynced") : QStringLiteral("binimum-synced");
            s.name = QStringLiteral("BiniLyrics");
            s.syncKind = wordSynced ? QStringLiteral("syllable") : QStringLiteral("line");
            s.syncType = deriveSyncType(lines);
            s.lines = std::move(lines);
            s.language = lang;
            s.songwriters = writers;
            pushSource(std::move(s));
        } else if (provider == QStringLiteral("qq")) {
            const QString raw = getStr(QStringLiteral("lyrics"));
            const QJsonDocument inner = QJsonDocument::fromJson(raw.toUtf8());
            const QString qrc = inner.isObject() ? inner.object().value(QStringLiteral("lyrics")).toString() : raw;
            if (qrc.isEmpty()) continue;
            QStringList writers;
            auto lines = parseQrc(qrc, durMs, &writers);
            Source s;
            s.key = QStringLiteral("portato-richsynced");
            s.name = QStringLiteral("QQ Music");
            s.syncKind = QStringLiteral("word");
            s.syncType = deriveSyncType(lines);
            s.lines = std::move(lines);
            s.songwriters = writers;
            pushSource(std::move(s));
        } else if (provider == QStringLiteral("kugou")) {
            const QString raw = getStr(QStringLiteral("lyrics"));
            const QJsonDocument inner = QJsonDocument::fromJson(raw.toUtf8());
            const QString lrc = inner.isObject() ? inner.object().value(QStringLiteral("lyrics")).toString() : raw;
            if (lrc.isEmpty()) continue;
            QStringList writers;
            auto lines = parseLrc(lrc, durMs, &writers);
            Source s;
            s.key = QStringLiteral("legato-synced");
            s.name = QStringLiteral("KuGou");
            s.syncKind = QStringLiteral("line");
            s.syncType = deriveSyncType(lines);
            s.lines = std::move(lines);
            s.songwriters = writers;
            pushSource(std::move(s));
        } else if (provider == QStringLiteral("lrclib")) {
            const QString synced = getStr(QStringLiteral("synced"));
            if (!synced.isEmpty()) {
                QStringList writers;
                auto lines = parseLrc(synced, durMs, &writers);
                Source s;
                s.key = QStringLiteral("lrclib-synced");
                s.name = QStringLiteral("LRCLib");
                s.syncKind = QStringLiteral("line");
                s.syncType = deriveSyncType(lines);
                s.lines = std::move(lines);
                s.songwriters = writers;
                pushSource(std::move(s));
            }
            const QString plain = getStr(QStringLiteral("plain"));
            if (!plain.isEmpty()) {
                Source s;
                s.key = QStringLiteral("lrclib-plain");
                s.name = QStringLiteral("LRCLib");
                s.syncKind = QStringLiteral("unsynced");
                s.syncType = QStringLiteral("none");
                s.lines = parsePlain(plain);
                pushSource(std::move(s));
            }
        }
    }
    return out;
}

// ============================================================================
// LOCAL + CACHED + NETWORK PIPELINE
// ============================================================================

void LyricsManager::loadLocalSources(const QString &mediaPath, const QString &embeddedLyrics,
                                     int songMs, QVector<Source> &out) const
{
    const QString local = normalizeLocalPath(mediaPath);
    if (!local.isEmpty()) {
        const QFileInfo fi(local);
        const QString basePath = fi.dir().filePath(fi.completeBaseName());

        // 1. Sidecar .ttml
        QFile ttmlFile(basePath + QStringLiteral(".ttml"));
        if (ttmlFile.exists() && ttmlFile.open(QIODevice::ReadOnly | QIODevice::Text)) {
            bool wordSynced = false;
            QString lang;
            QStringList writers;
            auto lines = parseTtml(QString::fromUtf8(ttmlFile.readAll()), songMs, &wordSynced, &lang, &writers);
            Source s;
            s.key = QStringLiteral("local-ttml");
            s.name = QStringLiteral("Local TTML");
            s.syncKind = wordSynced ? QStringLiteral("syllable") : QStringLiteral("line");
            s.syncType = deriveSyncType(lines);
            s.lines = std::move(lines);
            s.language = lang;
            s.songwriters = writers;
            if (isUsableSource(s)) out.append(std::move(s));
        }

        // 2. Sidecar .lrc
        QFile lrcFile(basePath + QStringLiteral(".lrc"));
        if (lrcFile.exists() && lrcFile.open(QIODevice::ReadOnly | QIODevice::Text)) {
            QStringList writers;
            const QString raw = QString::fromUtf8(lrcFile.readAll());
            auto lines = parseLrc(raw, songMs, &writers);
            Source s;
            s.key = QStringLiteral("local-lrc");
            s.name = QStringLiteral("Local LRC");
            s.syncType = deriveSyncType(lines);
            s.syncKind = (s.syncType == QStringLiteral("word")) ? QStringLiteral("word") : QStringLiteral("line");
            s.lines = std::move(lines);
            s.songwriters = writers;
            if (isUsableSource(s)) out.append(std::move(s));
        }
    }

    // 3. Embedded lyrics metadata tag from audio container (FLAC/MP3/M4A)
    const QString emb = embeddedLyrics.trimmed();
    if (!emb.isEmpty()) {
        QStringList writers;
        auto synced = parseLrc(emb, songMs, &writers);
        if (!synced.isEmpty()) {
            Source s;
            s.key = QStringLiteral("embedded-synced");
            s.name = QStringLiteral("Embedded Lyrics");
            s.syncType = deriveSyncType(synced);
            s.syncKind = (s.syncType == QStringLiteral("word")) ? QStringLiteral("word") : QStringLiteral("line");
            s.lines = std::move(synced);
            s.songwriters = writers;
            if (isUsableSource(s)) out.append(std::move(s));
        } else {
            Source s;
            s.key = QStringLiteral("embedded-plain");
            s.name = QStringLiteral("Embedded Lyrics");
            s.syncKind = QStringLiteral("unsynced");
            s.syncType = QStringLiteral("none");
            s.lines = parsePlain(emb);
            if (isUsableSource(s)) out.append(std::move(s));
        }
    }
}

void LyricsManager::requestLyrics(const QString &mediaPath,
                                  const QString &title,
                                  const QString &artist,
                                  const QString &album,
                                  double durationSec,
                                  const QString &embeddedLyrics)
{
    QString song = title.trimmed();
    QString art = artist.trimmed();

    // If title looks like "Artist - Song" and artist is missing, split cleanly
    if (art.isEmpty()) {
        const int dash = song.indexOf(QStringLiteral(" - "));
        if (dash > 0) {
            art = song.left(dash).trimmed();
            song = song.mid(dash + 3).trimmed();
        }
    } else {
        // If title redundantly starts with "Artist - ", strip the artist prefix
        const QString prefix = art + QStringLiteral(" - ");
        if (song.startsWith(prefix, Qt::CaseInsensitive)) {
            song = song.mid(prefix.size()).trimmed();
        }
    }

    const QString bareSong = cleanSongTitle(song);
    const QString mainArtist = cleanMainArtist(art);
    const int durInt = durationSec > 0.5 ? static_cast<int>(std::lround(durationSec)) : 0;

    if (bareSong.isEmpty()) {
        clear();
        return;
    }

    const QString key = QStringLiteral("%1|%2|%3")
        .arg(normCompare(bareSong), normCompare(mainArtist))
        .arg(durInt);

    // Avoid redundant fetches for the exact same track & metadata
    if (key == m_req.cacheKey && (m_loading || !m_req.sources.isEmpty() || !m_statusText.isEmpty())) {
        // Still allow embedded lyrics to enrich if they just arrived after FILE_LOADED
        if (!embeddedLyrics.trimmed().isEmpty()) {
            QVector<Source> localOnly;
            loadLocalSources(mediaPath, embeddedLyrics, durInt * 1000, localOnly);
            if (!localOnly.isEmpty()) {
                mergeSources(m_req.seq, localOnly);
            }
        }
        return;
    }

    cancelPendingReplies();
    ++m_seq;

    m_req = TrackRequest{};
    m_req.seq = m_seq;
    m_req.cacheKey = key;
    m_req.mediaPath = mediaPath;
    m_req.song = song;
    m_req.bareSong = bareSong;
    m_req.artist = art;
    m_req.mainArtist = mainArtist;
    m_req.album = album.trimmed();
    m_req.embeddedLyrics = embeddedLyrics;
    m_req.durationSec = durInt;

    // Reset published UI immediately so previous track's lyrics never linger
    m_lines.clear();
    m_availableSources.clear();
    m_songwriters.clear();
    m_providerKey.clear();
    m_providerName.clear();
    m_syncType = QStringLiteral("none");
    m_syncKind = QStringLiteral("unsynced");
    m_timingOffset = 0.0;

    // 1. Instant local sidecar / embedded lyrics
    QVector<Source> localSources;
    loadLocalSources(mediaPath, embeddedLyrics, durInt * 1000, localSources);
    if (!localSources.isEmpty()) {
        m_req.sources = localSources;
    }

    // 2. Instant in-memory LRU cache hit
    if (m_memCache.contains(key)) {
        mergeSources(m_req.seq, m_memCache.value(key));
        m_loading = false;
        publishBestSource();
        return;
    }

    // 3. Instant disk cache hit
    QVector<Source> diskSources;
    if (loadFromDiskCache(key, diskSources)) {
        mergeSources(m_req.seq, diskSources);
        m_memCache.insert(key, m_req.sources);
        m_memOrder.removeAll(key);
        m_memOrder.append(key);
        m_loading = false;
        publishBestSource();
        return;
    }

    // Publish local sources immediately if available while network enriches with word-synced lyrics
    if (!m_req.sources.isEmpty()) {
        m_loading = false;
        publishBestSource();
    } else {
        m_loading = true;
        m_statusText = QStringLiteral("Loading lyrics…");
        emit lyricsChanged();
        emit timingOffsetChanged();
    }

    // 4. Parallel network fetches (Better Lyrics SSE proxy + Unison + LRCLib)
    const uint64_t seq = m_req.seq;
    fetchBetterLyricsStream(seq);
    fetchUnison(seq);
    if (!m_req.bareSong.isEmpty() && !m_req.mainArtist.isEmpty() && m_req.durationSec > 0) {
        m_req.lrclibFallbackFired = true;
        fetchLrclibDirect(seq);
    }

    if (m_req.pendingReplies == 0) {
        m_loading = false;
        publishBestSource();
    }
}

void LyricsManager::clear()
{
    cancelPendingReplies();
    ++m_seq;
    m_req = TrackRequest{};
    m_loading = false;
    m_lines.clear();
    m_availableSources.clear();
    m_songwriters.clear();
    m_providerKey.clear();
    m_providerName.clear();
    m_syncType = QStringLiteral("none");
    m_syncKind = QStringLiteral("unsynced");
    m_timingOffset = 0.0;
    m_statusText.clear();
    emit lyricsChanged();
    emit timingOffsetChanged();
}

void LyricsManager::fetchBetterLyricsStream(uint64_t seq)
{
    const QString proxy = effectiveProxyUrl();
    if (proxy.isEmpty()
        || (!proxy.startsWith(QStringLiteral("https://")) && !proxy.startsWith(QStringLiteral("http://")))) {
        return;
    }
    if (QDateTime::currentMSecsSinceEpoch() < m_proxyDownUntilMs) {
        return;
    }

    QNetworkRequest req{QUrl(proxy)};
    req.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/x-www-form-urlencoded"));
    req.setRawHeader("User-Agent", kUserAgent);
    req.setTransferTimeout(14000);

    QUrlQuery form;
    form.addQueryItem(QStringLiteral("song"), m_req.bareSong);
    if (!m_req.artist.isEmpty()) form.addQueryItem(QStringLiteral("artist"), m_req.artist);
    if (m_req.durationSec > 0) form.addQueryItem(QStringLiteral("duration"), QString::number(m_req.durationSec));
    if (!m_req.album.isEmpty()) form.addQueryItem(QStringLiteral("album"), m_req.album);
    form.addQueryItem(QStringLiteral("alwaysFetchMetadata"), QStringLiteral("false"));

    ++m_req.pendingReplies;
    QNetworkReply *reply = m_nam.post(req, form.toString(QUrl::FullyEncoded).toUtf8());
    m_activeReplies.append(reply);

    auto fullBuf = std::make_shared<QString>();
    auto parsedPos = std::make_shared<qsizetype>(0);

    connect(reply, &QNetworkReply::readyRead, this, [this, reply, seq, fullBuf, parsedPos]() {
        if (seq != m_req.seq) return;
        fullBuf->append(QString::fromUtf8(reply->readAll()));
        // Parse any completed SSE event frames immediately so fast providers appear right away
        const qsizetype lastDelim = fullBuf->lastIndexOf(QStringLiteral("\n\n"));
        if (lastDelim > *parsedPos) {
            const QString chunk = fullBuf->mid(*parsedPos, lastDelim + 2 - *parsedPos);
            *parsedPos = lastDelim + 2;
            const auto partial = parseBetterLyricsSse(chunk, m_req.durationSec * 1000);
            if (!partial.isEmpty()) {
                mergeSources(seq, partial);
            }
        }
    });

    connect(reply, &QNetworkReply::finished, this, [this, reply, seq, fullBuf, parsedPos]() {
        reply->deleteLater();
        if (seq != m_req.seq) return;

        fullBuf->append(QString::fromUtf8(reply->readAll()));
        const int httpStatus = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        bool ok = false;
        if (reply->error() == QNetworkReply::NoError && httpStatus == 200) {
            const QString &body = *fullBuf;
            const bool clean = (body.contains(QStringLiteral("event: metadata"))
                                || body.contains(QStringLiteral("event: done"))
                                || body.contains(QStringLiteral("event:metadata"))
                                || body.contains(QStringLiteral("event:done")))
                               && !body.contains(QStringLiteral("event: error"))
                               && !body.contains(QStringLiteral("event:error"));
            ok = clean;
            const QString tail = (*parsedPos < body.size()) ? body.mid(*parsedPos) : QString();
            const auto parsed = (*parsedPos == 0)
                ? parseBetterLyricsSse(body, m_req.durationSec * 1000)
                : parseBetterLyricsSse(tail, m_req.durationSec * 1000);
            if (!parsed.isEmpty()) {
                mergeSources(seq, parsed);
            }
        } else if (httpStatus == 404 || httpStatus >= 500 || reply->error() == QNetworkReply::ConnectionRefusedError
                   || reply->error() == QNetworkReply::HostNotFoundError) {
            m_proxyDownUntilMs = QDateTime::currentMSecsSinceEpoch() + 60000;
        }
        onNetworkBranchFinished(seq, ok);
    });
}

void LyricsManager::fetchUnison(uint64_t seq)
{
    QUrl url(kUnisonApi);
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("song"), m_req.bareSong);
    if (!m_req.artist.isEmpty()) q.addQueryItem(QStringLiteral("artist"), m_req.artist);
    q.addQueryItem(QStringLiteral("duration"), QString::number(m_req.durationSec));
    if (!m_req.album.isEmpty()) q.addQueryItem(QStringLiteral("album"), m_req.album);
    url.setQuery(q);

    QNetworkRequest req(url);
    req.setRawHeader("User-Agent", kUserAgent);
    req.setTransferTimeout(10000);

    ++m_req.pendingReplies;
    QNetworkReply *reply = m_nam.get(req);
    m_activeReplies.append(reply);

    connect(reply, &QNetworkReply::finished, this, [this, reply, seq]() {
        reply->deleteLater();
        if (seq != m_req.seq) return;

        const int httpStatus = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        bool ok = (httpStatus == 404);
        if (reply->error() == QNetworkReply::NoError && httpStatus == 200) {
            ok = true;
            const QJsonDocument doc = QJsonDocument::fromJson(reply->readAll());
            const QJsonObject data = doc.object().value(QStringLiteral("data")).toObject();
            const QString fmt = data.value(QStringLiteral("format")).toString();
            const QString text = data.value(QStringLiteral("lyrics")).toString();
            if (!text.isEmpty()) {
                QVector<Source> incoming;
                const int durMs = m_req.durationSec * 1000;
                if (fmt == QStringLiteral("ttml")) {
                    bool wordSynced = false;
                    QString lang;
                    QStringList writers;
                    auto lines = parseTtml(text, durMs, &wordSynced, &lang, &writers);
                    Source s;
                    s.key = wordSynced ? QStringLiteral("unison-richsynced") : QStringLiteral("unison-synced");
                    s.name = QStringLiteral("Unison");
                    s.syncKind = wordSynced ? QStringLiteral("syllable") : QStringLiteral("line");
                    s.syncType = deriveSyncType(lines);
                    s.lines = std::move(lines);
                    s.language = lang;
                    s.songwriters = writers;
                    if (isUsableSource(s)) incoming.append(std::move(s));
                } else if (fmt == QStringLiteral("lrc")) {
                    QStringList writers;
                    auto lines = parseLrc(text, durMs, &writers);
                    const bool rich = (data.value(QStringLiteral("syncType")).toString() == QStringLiteral("richsync"));
                    Source s;
                    s.key = rich ? QStringLiteral("unison-wordsynced") : QStringLiteral("unison-synced");
                    s.name = QStringLiteral("Unison");
                    s.syncKind = rich ? QStringLiteral("word") : QStringLiteral("line");
                    s.syncType = deriveSyncType(lines);
                    s.lines = std::move(lines);
                    s.songwriters = writers;
                    if (isUsableSource(s)) incoming.append(std::move(s));
                } else if (fmt == QStringLiteral("plain")) {
                    Source s;
                    s.key = QStringLiteral("unison-plain");
                    s.name = QStringLiteral("Unison");
                    s.syncKind = QStringLiteral("unsynced");
                    s.syncType = QStringLiteral("none");
                    s.lines = parsePlain(text);
                    if (isUsableSource(s)) incoming.append(std::move(s));
                }
                if (!incoming.isEmpty()) mergeSources(seq, incoming);
            }
        }
        onNetworkBranchFinished(seq, ok);
    });
}

void LyricsManager::fetchLrclibDirect(uint64_t seq, const QString &titleOverride, double retimeRatio)
{
    const QString queryTitle = titleOverride.isEmpty() ? m_req.bareSong : titleOverride;
    QUrl url(kLrclibSearch);
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("track_name"), queryTitle);
    if (!m_req.mainArtist.isEmpty()) {
        q.addQueryItem(QStringLiteral("artist_name"), m_req.mainArtist);
    }
    url.setQuery(q);

    QNetworkRequest req(url);
    req.setRawHeader("User-Agent", kUserAgent);
    req.setTransferTimeout(10000);

    ++m_req.pendingReplies;
    QNetworkReply *reply = m_nam.get(req);
    m_activeReplies.append(reply);

    connect(reply, &QNetworkReply::finished, this, [this, reply, seq, titleOverride, retimeRatio]() {
        reply->deleteLater();
        if (seq != m_req.seq) return;

        bool ok = false;
        if (reply->error() == QNetworkReply::NoError) {
            ok = true;
            const QJsonDocument doc = QJsonDocument::fromJson(reply->readAll());
            if (doc.isArray()) {
                const QJsonArray hits = doc.array();
                const int targetMs = m_req.durationSec * 1000;
                const bool isRetimedSearch = !titleOverride.isEmpty();

                int bestIdx = -1;
                bool bestHasSynced = false;
                int bestDelta = INT_MAX;
                double bestHitDur = 0.0;

                for (int i = 0; i < hits.size(); ++i) {
                    const QJsonObject h = hits[i].toObject();
                    if (h.value(QStringLiteral("instrumental")).toBool()) continue;
                    const double hDur = h.value(QStringLiteral("duration")).toDouble();
                    const QString synced = h.value(QStringLiteral("syncedLyrics")).toString().trimmed();
                    const QString plain = h.value(QStringLiteral("plainLyrics")).toString().trimmed();
                    if (synced.isEmpty() && plain.isEmpty()) continue;

                    if (isRetimedSearch) {
                        if (synced.isEmpty() || hDur <= 1.0) continue;
                        if (normCompare(h.value(QStringLiteral("trackName")).toString()) != normCompare(titleOverride)) continue;
                        const double ratio = static_cast<double>(m_req.durationSec) / hDur;
                        const bool validRatio = (retimeRatio > 0.0) ? (ratio >= 1.02 && ratio <= 2.0) : (ratio >= 0.5 && ratio <= 0.98);
                        if (!validRatio) continue;
                        bestIdx = i;
                        bestHitDur = hDur;
                        break;
                    } else {
                        const int delta = targetMs > 0 ? std::abs(static_cast<int>(std::lround(hDur * 1000.0)) - targetMs) : 0;
                        if (targetMs > 0 && delta > 3500) continue;
                        const bool hasSynced = !synced.isEmpty();
                        if (bestIdx < 0 || (hasSynced && !bestHasSynced) || (hasSynced == bestHasSynced && delta < bestDelta)) {
                            bestIdx = i;
                            bestHasSynced = hasSynced;
                            bestDelta = delta;
                            bestHitDur = hDur;
                        }
                    }
                }

                if (bestIdx >= 0) {
                    const QJsonObject best = hits[bestIdx].toObject();
                    QVector<Source> incoming;
                    const QString synced = best.value(QStringLiteral("syncedLyrics")).toString().trimmed();
                    const QString plain = best.value(QStringLiteral("plainLyrics")).toString().trimmed();

                    if (!synced.isEmpty()) {
                        QStringList writers;
                        auto lines = parseLrc(synced, static_cast<int>(std::lround(bestHitDur * 1000.0)), &writers);
                        if (isRetimedSearch && bestHitDur > 1.0) {
                            const double ratio = static_cast<double>(m_req.durationSec) / bestHitDur;
                            for (auto &l : lines) {
                                l.startMs = static_cast<int>(std::lround(l.startMs * ratio));
                                l.durMs = static_cast<int>(std::lround(l.durMs * ratio));
                                for (auto &p : l.parts) {
                                    p.startMs = static_cast<int>(std::lround(p.startMs * ratio));
                                    p.durMs = static_cast<int>(std::lround(p.durMs * ratio));
                                }
                            }
                        }
                        Source s;
                        s.key = isRetimedSearch ? QStringLiteral("original-retimed") : QStringLiteral("lrclib-synced");
                        s.name = isRetimedSearch ? QStringLiteral("LRCLib (Retimed)") : QStringLiteral("LRCLib");
                        s.syncKind = QStringLiteral("line");
                        s.syncType = deriveSyncType(lines);
                        s.lines = std::move(lines);
                        s.songwriters = writers;
                        if (isUsableSource(s)) incoming.append(std::move(s));
                    }
                    if (!isRetimedSearch && !plain.isEmpty()) {
                        Source s;
                        s.key = QStringLiteral("lrclib-plain");
                        s.name = QStringLiteral("LRCLib");
                        s.syncKind = QStringLiteral("unsynced");
                        s.syncType = QStringLiteral("none");
                        s.lines = parsePlain(plain);
                        if (isUsableSource(s)) incoming.append(std::move(s));
                    }
                    if (!incoming.isEmpty()) mergeSources(seq, incoming);
                }
            }
        }
        onNetworkBranchFinished(seq, ok);
    });
}

void LyricsManager::mergeSources(uint64_t seq, const QVector<Source> &incoming)
{
    if (seq != m_req.seq || incoming.isEmpty()) return;

    for (const auto &s : incoming) {
        if (!isUsableSource(s)) continue;
        bool replaced = false;
        for (int i = 0; i < m_req.sources.size(); ++i) {
            if (m_req.sources[i].key == s.key) {
                m_req.sources[i] = s;
                replaced = true;
                break;
            }
        }
        if (!replaced) m_req.sources.append(s);
    }

    std::sort(m_req.sources.begin(), m_req.sources.end(), [this](const Source &a, const Source &b) {
        return providerPriority(a.key) < providerPriority(b.key);
    });

    if (!m_req.sources.isEmpty()) {
        m_loading = false;
        publishBestSource();
    }
}

void LyricsManager::onNetworkBranchFinished(uint64_t seq, bool ok)
{
    if (seq != m_req.seq) return;
    m_req.allNetworkOk &= ok;
    m_req.pendingReplies = qMax(0, m_req.pendingReplies - 1);

    if (m_req.pendingReplies == 0) {
        // Speed-edit retimed lookup if no synced lyrics were found yet (e.g. "(Slowed)" / "(Sped Up)")
        bool hasSynced = false;
        for (const auto &s : m_req.sources) {
            if (s.syncType != QStringLiteral("none")) {
                hasSynced = true;
                break;
            }
        }
        if (!hasSynced && !m_req.retimedFired && m_req.durationSec > 0 && !m_req.mainArtist.isEmpty()) {
            const SpeedEditInfo edit = detectSpeedEdit(m_req.bareSong);
            if (edit.valid && edit.originalTitle.compare(m_req.bareSong, Qt::CaseInsensitive) != 0) {
                m_req.retimedFired = true;
                fetchLrclibDirect(seq, edit.originalTitle, edit.slowed ? 1.0 : -1.0);
                return;
            }
        }

        m_loading = false;
        publishBestSource();

        // Update in-memory LRU cache & disk cache (only non-local network results or complete answers)
        if (!m_req.sources.isEmpty()) {
            m_memCache.insert(m_req.cacheKey, m_req.sources);
            m_memOrder.removeAll(m_req.cacheKey);
            m_memOrder.append(m_req.cacheKey);
            while (m_memOrder.size() > kMemCacheCap) {
                m_memCache.remove(m_memOrder.takeFirst());
            }
        }
        if (m_req.allNetworkOk && m_req.durationSec > 0) {
            // Only cache network sources (local files are always read fresh from disk)
            QVector<Source> networkSources;
            for (const auto &s : m_req.sources) {
                if (!s.key.startsWith(QStringLiteral("local-")) && !s.key.startsWith(QStringLiteral("embedded-"))) {
                    networkSources.append(s);
                }
            }
            saveToDiskCache(m_req.cacheKey, networkSources);
            emit cacheChanged();
        }
    }
}

void LyricsManager::publishBestSource()
{
    QVector<int> enabledIndices;
    for (int i = 0; i < m_req.sources.size(); ++i) {
        if (isProviderEnabled(m_req.sources[i].key)) {
            enabledIndices.append(i);
        }
    }

    if (enabledIndices.isEmpty()) {
        m_lines.clear();
        m_availableSources.clear();
        m_songwriters.clear();
        m_providerKey.clear();
        m_providerName.clear();
        m_syncType = QStringLiteral("none");
        m_syncKind = QStringLiteral("unsynced");
        m_timingOffset = 0.0;
        m_statusText = m_loading ? QStringLiteral("Loading lyrics…") : QStringLiteral("No lyrics available");
        emit lyricsChanged();
        emit timingOffsetChanged();
        return;
    }

    // Choose pinned provider if still enabled & present, otherwise highest-priority enabled source
    const QString pinned = m_pinnedProviders.value(m_req.cacheKey);
    int chosenIdx = enabledIndices.first();
    if (!pinned.isEmpty()) {
        for (int idx : enabledIndices) {
            if (m_req.sources[idx].key == pinned) {
                chosenIdx = idx;
                break;
            }
        }
    }
    applySource(m_req.sources[chosenIdx]);
}

void LyricsManager::applySource(const Source &src)
{
    m_providerKey = src.key;
    m_providerName = src.name;
    m_syncKind = src.syncKind;
    m_syncType = src.syncType;
    m_songwriters = src.songwriters;
    m_lines = linesToVariant(src.lines);
    m_statusText.clear();

    m_availableSources.clear();
    for (const auto &s : m_req.sources) {
        if (!isProviderEnabled(s.key)) continue;
        m_availableSources.append(QVariantMap{
            {QStringLiteral("key"), s.key},
            {QStringLiteral("name"), s.name},
            {QStringLiteral("syncKind"), s.syncKind},
            {QStringLiteral("active"), s.key == m_providerKey},
        });
    }

    m_timingOffset = m_timingOffsets.value(offsetKey(m_req.cacheKey, m_providerKey), 0.0);
    emit lyricsChanged();
    emit timingOffsetChanged();
}

void LyricsManager::selectProvider(const QString &providerKey)
{
    if (!isProviderEnabled(providerKey)) return;
    for (const auto &s : m_req.sources) {
        if (s.key == providerKey) {
            m_pinnedProviders.insert(m_req.cacheKey, providerKey);
            savePrefs();
            applySource(s);
            return;
        }
    }
}

void LyricsManager::cycleProvider()
{
    QVector<QString> keys;
    for (const auto &s : m_req.sources) {
        if (isProviderEnabled(s.key)) keys.append(s.key);
    }
    if (keys.size() <= 1) return;
    const int cur = qMax(0, keys.indexOf(m_providerKey));
    const int next = (cur + 1) % keys.size();
    selectProvider(keys[next]);
}

void LyricsManager::adjustTimingOffset(double deltaSec)
{
    if (m_req.cacheKey.isEmpty() || m_providerKey.isEmpty()) return;
    double next = std::round((m_timingOffset + deltaSec) * 10.0) / 10.0;
    next = qBound(-15.0, next, 15.0);
    if (std::abs(next) < 0.05) next = 0.0;
    m_timingOffset = next;
    const QString k = offsetKey(m_req.cacheKey, m_providerKey);
    if (next == 0.0) m_timingOffsets.remove(k);
    else m_timingOffsets.insert(k, next);
    savePrefs();
    emit timingOffsetChanged();
}

void LyricsManager::resetTimingOffset()
{
    if (m_timingOffset == 0.0) return;
    m_timingOffset = 0.0;
    m_timingOffsets.remove(offsetKey(m_req.cacheKey, m_providerKey));
    savePrefs();
    emit timingOffsetChanged();
}

void LyricsManager::adjustGlobalOffset(double deltaSec)
{
    double next = std::round((m_globalOffset + deltaSec) * 10.0) / 10.0;
    next = qBound(-15.0, next, 15.0);
    if (std::abs(next) < 0.05) next = 0.0;
    if (std::abs(m_globalOffset - next) < 0.001) return;
    m_globalOffset = next;
    savePrefs();
    emit timingOffsetChanged();
}

void LyricsManager::resetGlobalOffset()
{
    if (m_globalOffset == 0.0) return;
    m_globalOffset = 0.0;
    savePrefs();
    emit timingOffsetChanged();
}

void LyricsManager::adjustWordTrim(double deltaSec)
{
    double next = std::round((m_wordTrim + deltaSec) * 10.0) / 10.0;
    next = qBound(-5.0, next, 5.0);
    if (std::abs(next) < 0.05) next = 0.0;
    if (std::abs(m_wordTrim - next) < 0.001) return;
    m_wordTrim = next;
    savePrefs();
    emit timingOffsetChanged();
}

void LyricsManager::resetWordTrim()
{
    if (m_wordTrim == 0.0) return;
    m_wordTrim = 0.0;
    savePrefs();
    emit timingOffsetChanged();
}

void LyricsManager::adjustLineTrim(double deltaSec)
{
    double next = std::round((m_lineTrim + deltaSec) * 10.0) / 10.0;
    next = qBound(-5.0, next, 5.0);
    if (std::abs(next) < 0.05) next = 0.0;
    if (std::abs(m_lineTrim - next) < 0.001) return;
    m_lineTrim = next;
    savePrefs();
    emit timingOffsetChanged();
}

void LyricsManager::resetLineTrim()
{
    if (m_lineTrim == 0.0) return;
    m_lineTrim = 0.0;
    savePrefs();
    emit timingOffsetChanged();
}

void LyricsManager::setProviderEnabled(const QString &providerKey, bool enabled)
{
    bool changed = false;
    for (auto &e : m_providerOrder) {
        if (e.key == providerKey) {
            if (e.enabled != enabled) {
                e.enabled = enabled;
                changed = true;
            }
            break;
        }
    }
    if (!changed) return;
    savePrefs();
    emit prefsChanged();
    if (!m_req.sources.isEmpty()) {
        publishBestSource();
    }
}

void LyricsManager::moveProvider(int fromIndex, int toIndex)
{
    if (fromIndex < 0 || toIndex < 0 || fromIndex >= m_providerOrder.size()
        || toIndex >= m_providerOrder.size() || fromIndex == toIndex) {
        return;
    }
    m_providerOrder.move(fromIndex, toIndex);
    savePrefs();
    emit prefsChanged();
    if (!m_req.sources.isEmpty()) {
        std::sort(m_req.sources.begin(), m_req.sources.end(), [this](const Source &a, const Source &b) {
            return providerPriority(a.key) < providerPriority(b.key);
        });
        publishBestSource();
    }
}

void LyricsManager::clearCache()
{
    m_memCache.clear();
    m_memOrder.clear();
    QDir dir(cacheDir());
    if (dir.exists()) {
        const QStringList files = dir.entryList({QStringLiteral("*.json")}, QDir::Files);
        for (const QString &f : files) {
            dir.remove(f);
        }
    }
    emit cacheChanged();
    emit toastMessage(QStringLiteral("Lyrics cache cleared"));
}

void LyricsManager::resetLyricsDefaults()
{
    m_globalOffset = 0.0;
    m_wordTrim = 0.0;
    m_lineTrim = 0.0;
    m_textScale = 1.0;
    m_fontWeight = QStringLiteral("bold");
    m_showBgVocals = true;
    m_showSubLines = true;
    m_quickScroll = false;
    m_providerOrder = defaultProviderOrder();
    m_pinnedProviders.clear();
    m_timingOffsets.clear();
    m_timingOffset = 0.0;
    savePrefs();
    emit prefsChanged();
    emit timingOffsetChanged();
    if (!m_req.sources.isEmpty()) {
        std::sort(m_req.sources.begin(), m_req.sources.end(), [this](const Source &a, const Source &b) {
            return providerPriority(a.key) < providerPriority(b.key);
        });
        publishBestSource();
    }
    emit toastMessage(QStringLiteral("Lyrics settings reset"));
}

QString LyricsManager::copyableText() const
{
    QStringList out;
    for (const QVariant &v : m_lines) {
        const QVariantMap m = v.toMap();
        if (m.value(QStringLiteral("instrumental")).toBool()) continue;
        const QString t = m.value(QStringLiteral("text")).toString().trimmed();
        if (!t.isEmpty()) out.append(t);
    }
    return out.join(QLatin1Char('\n'));
}

void LyricsManager::copyToClipboard() const
{
    const QString txt = copyableText();
    if (txt.isEmpty()) return;
    if (auto *cb = QGuiApplication::clipboard()) {
        cb->setText(txt);
    }
    emit const_cast<LyricsManager *>(this)->toastMessage(QStringLiteral("Lyrics copied"));
}

// ============================================================================
// DISK CACHE & PREFERENCES (Ported from ytm-rs lyrics_cache.rs & lyric_prefs.rs)
// ============================================================================

QString LyricsManager::cacheDir() const
{
    return QDir(QStandardPaths::writableLocation(QStandardPaths::AppDataLocation))
        .filePath(QStringLiteral("lyrics_cache"));
}

QString LyricsManager::cacheFileFor(const QString &cacheKey) const
{
    const QByteArray hash = QCryptographicHash::hash(cacheKey.toUtf8(), QCryptographicHash::Sha256).toHex().left(24);
    return QDir(cacheDir()).filePath(QString::fromLatin1(hash) + QStringLiteral(".json"));
}

bool LyricsManager::loadFromDiskCache(const QString &cacheKey, QVector<Source> &out) const
{
    const QString path = cacheFileFor(cacheKey);
    QFile f(path);
    if (!f.exists() || !f.open(QIODevice::ReadOnly)) return false;

    const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
    if (!doc.isObject()) {
        QFile::remove(path);
        return false;
    }
    const QJsonObject obj = doc.object();
    if (obj.value(QStringLiteral("version")).toInt() != kCacheVersion
        || obj.value(QStringLiteral("key")).toString() != cacheKey) {
        QFile::remove(path);
        return false;
    }

    const qint64 saved = obj.value(QStringLiteral("saved")).toInteger();
    const QJsonArray arr = obj.value(QStringLiteral("sources")).toArray();
    const qint64 ttl = arr.isEmpty() ? kCacheTtlEmptySec : kCacheTtlFoundSec;
    const qint64 now = QDateTime::currentSecsSinceEpoch();
    if (now - saved >= ttl) {
        QFile::remove(path);
        return false;
    }

    for (const QJsonValue &sv : arr) {
        Source s = sourceFromJson(sv.toObject());
        if (isUsableSource(s)) out.append(std::move(s));
    }
    return true;
}

void LyricsManager::saveToDiskCache(const QString &cacheKey, const QVector<Source> &sources) const
{
    QDir().mkpath(cacheDir());
    QJsonArray arr;
    for (const auto &s : sources) {
        arr.append(sourceToJson(s));
    }
    QJsonObject obj;
    obj.insert(QStringLiteral("version"), kCacheVersion);
    obj.insert(QStringLiteral("saved"), QDateTime::currentSecsSinceEpoch());
    obj.insert(QStringLiteral("key"), cacheKey);
    obj.insert(QStringLiteral("sources"), arr);

    const QString path = cacheFileFor(cacheKey);
    const QString tmp = path + QStringLiteral(".tmp");
    QFile f(tmp);
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        f.write(QJsonDocument(obj).toJson(QJsonDocument::Compact));
        f.close();
        QFile::remove(path);
        QFile::rename(tmp, path);
    }
}

QString LyricsManager::prefsFilePath() const
{
    return QDir(QStandardPaths::writableLocation(QStandardPaths::AppDataLocation))
        .filePath(QStringLiteral("lyrics_prefs.json"));
}

QString LyricsManager::offsetKey(const QString &trackKey, const QString &providerKey) const
{
    return trackKey + QStringLiteral("::") + providerKey;
}

void LyricsManager::loadPrefs()
{
    m_providerOrder = defaultProviderOrder();
    QFile f(prefsFilePath());
    if (!f.open(QIODevice::ReadOnly)) return;
    const QJsonObject obj = QJsonDocument::fromJson(f.readAll()).object();
    const QJsonObject pins = obj.value(QStringLiteral("pins")).toObject();
    for (auto it = pins.begin(); it != pins.end(); ++it) {
        m_pinnedProviders.insert(it.key(), it.value().toString());
    }
    const QJsonObject offs = obj.value(QStringLiteral("offsets")).toObject();
    for (auto it = offs.begin(); it != offs.end(); ++it) {
        m_timingOffsets.insert(it.key(), it.value().toDouble());
    }

    m_globalOffset = qBound(-15.0, obj.value(QStringLiteral("globalOffset")).toDouble(0.0), 15.0);
    m_wordTrim = qBound(-5.0, obj.value(QStringLiteral("wordTrim")).toDouble(0.0), 5.0);
    m_lineTrim = qBound(-5.0, obj.value(QStringLiteral("lineTrim")).toDouble(0.0), 5.0);
    m_textScale = qBound(0.6, obj.value(QStringLiteral("textScale")).toDouble(1.0), 1.8);
    const QString w = obj.value(QStringLiteral("fontWeight")).toString(QStringLiteral("bold")).toLower();
    if (w == QStringLiteral("medium") || w == QStringLiteral("semibold")
        || w == QStringLiteral("bold") || w == QStringLiteral("extrabold")) {
        m_fontWeight = w;
    }
    m_showBgVocals = obj.value(QStringLiteral("showBgVocals")).toBool(true);
    m_showSubLines = obj.value(QStringLiteral("showSubLines")).toBool(true);
    m_quickScroll = obj.value(QStringLiteral("quickScroll")).toBool(false);
    m_proxyUrl = obj.value(QStringLiteral("proxyUrl")).toString().trimmed();

    // Restore saved provider order & enabled states, merging in any newly added providers cleanly
    const QJsonArray orderArr = obj.value(QStringLiteral("providerOrder")).toArray();
    if (!orderArr.isEmpty()) {
        const auto defaults = defaultProviderOrder();
        QHash<QString, ProviderEntry> byKey;
        for (const auto &d : defaults) byKey.insert(d.key, d);

        QVector<ProviderEntry> merged;
        QSet<QString> seen;
        for (const QJsonValue &v : orderArr) {
            const QJsonObject eo = v.toObject();
            const QString k = eo.value(QStringLiteral("key")).toString();
            if (!byKey.contains(k) || seen.contains(k)) continue;
            ProviderEntry entry = byKey.value(k);
            entry.enabled = eo.value(QStringLiteral("enabled")).toBool(true);
            merged.append(entry);
            seen.insert(k);
        }
        for (const auto &d : defaults) {
            if (!seen.contains(d.key)) merged.append(d);
        }
        m_providerOrder = std::move(merged);
    }
}

void LyricsManager::savePrefs() const
{
    QDir().mkpath(QFileInfo(prefsFilePath()).absolutePath());
    QJsonObject pins;
    for (auto it = m_pinnedProviders.cbegin(); it != m_pinnedProviders.cend(); ++it) {
        pins.insert(it.key(), it.value());
    }
    QJsonObject offs;
    for (auto it = m_timingOffsets.cbegin(); it != m_timingOffsets.cend(); ++it) {
        offs.insert(it.key(), it.value());
    }
    QJsonArray orderArr;
    for (const auto &e : m_providerOrder) {
        orderArr.append(QJsonObject{
            {QStringLiteral("key"), e.key},
            {QStringLiteral("enabled"), e.enabled},
        });
    }

    QJsonObject root;
    root.insert(QStringLiteral("pins"), pins);
    root.insert(QStringLiteral("offsets"), offs);
    root.insert(QStringLiteral("globalOffset"), m_globalOffset);
    root.insert(QStringLiteral("wordTrim"), m_wordTrim);
    root.insert(QStringLiteral("lineTrim"), m_lineTrim);
    root.insert(QStringLiteral("textScale"), m_textScale);
    root.insert(QStringLiteral("fontWeight"), m_fontWeight);
    root.insert(QStringLiteral("showBgVocals"), m_showBgVocals);
    root.insert(QStringLiteral("showSubLines"), m_showSubLines);
    root.insert(QStringLiteral("quickScroll"), m_quickScroll);
    root.insert(QStringLiteral("proxyUrl"), m_proxyUrl);
    root.insert(QStringLiteral("providerOrder"), orderArr);

    QFile f(prefsFilePath());
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        f.write(QJsonDocument(root).toJson(QJsonDocument::Compact));
    }
}
