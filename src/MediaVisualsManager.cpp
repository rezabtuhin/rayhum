#include "MediaVisualsManager.h"
#include "ToolLocator.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMetaObject>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QProcess>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QUrl>
#include <QUrlQuery>
#include <QtConcurrent>
#include <QtMath>
#include <algorithm>
#include <cmath>

namespace {
constexpr int kMaxConcurrentArtistJobs = 3;
constexpr int kMaxHeroSlides = 6;
constexpr int kHttpTimeoutMs = 8000;
constexpr qint64 kMissTtlSecs = 24 * 3600;

QNetworkRequest makeApiRequest(const QUrl &url)
{
    QNetworkRequest req(url);
    req.setHeader(QNetworkRequest::UserAgentHeader,
                  QStringLiteral("Rayhum/1.0 (Desktop Media Player; Qt6)"));
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute,
                     QNetworkRequest::NoLessSafeRedirectPolicy);
    req.setTransferTimeout(kHttpTimeoutMs);
    return req;
}

QString toFileUrl(const QString &localPath)
{
    if (localPath.isEmpty()) return {};
    return QUrl::fromLocalFile(localPath).toString();
}

QString foldComparisonName(const QString &s)
{
    QString out = s.trimmed().toLower();
    // Normalize common ligatures/punctuation while keeping Unicode letters intact
    out.replace(QLatin1String("&"), QLatin1String("and"));
    out.remove(QRegularExpression(QStringLiteral("[^a-z0-9\\p{L}]")));
    return out;
}

bool exactArtistNameMatches(const QString &candidate, const QString &query)
{
    const QString c = foldComparisonName(candidate);
    const QString q = foldComparisonName(query);
    if (c.isEmpty() || q.isEmpty()) return false;
    return c == q;
}

bool isValidDeezerArtistPic(const QString &url)
{
    if (url.isEmpty() || !url.startsWith(QStringLiteral("http"))) return false;
    if (url.contains(QStringLiteral("/images/artist//")) ||
        url.contains(QStringLiteral("d41d8cd98f00b204e9800998ecf8427e"))) {
        return false;
    }
    return true;
}

double probeDurationSeconds(const QString &filePath)
{
    QProcess p;
    RayhumTools::configureSilentProcess(p);
    p.start(RayhumTools::findTool(QStringLiteral("ffprobe")), {
        QStringLiteral("-v"), QStringLiteral("error"),
        QStringLiteral("-show_entries"), QStringLiteral("format=duration"),
        QStringLiteral("-of"), QStringLiteral("default=noprint_wrappers=1:nokey=1"),
        filePath
    });
    if (!p.waitForFinished(4000)) {
        p.kill();
        return 0.0;
    }
    const QString out = QString::fromUtf8(p.readAllStandardOutput()).trimmed();
    bool ok = false;
    const double d = out.toDouble(&ok);
    return (ok && std::isfinite(d) && d > 0.0) ? d : 0.0;
}

bool extractPosterFrame(const QString &filePath, double sec, const QString &outFile)
{
    QProcess proc;
    RayhumTools::configureSilentProcess(proc);
    proc.start(RayhumTools::findTool(QStringLiteral("ffmpeg")), {
        QStringLiteral("-y"),
        QStringLiteral("-loglevel"), QStringLiteral("error"),
        QStringLiteral("-threads"), QStringLiteral("2"),
        QStringLiteral("-ss"), QString::number(qMax(0.0, sec), 'f', 2),
        QStringLiteral("-i"), filePath,
        QStringLiteral("-an"), QStringLiteral("-sn"),
        QStringLiteral("-frames:v"), QStringLiteral("1"),
        QStringLiteral("-vf"), QStringLiteral("scale='min(960,iw)':-2"),
        QStringLiteral("-q:v"), QStringLiteral("3"),
        outFile
    });
    if (!proc.waitForFinished(5000)) {
        proc.kill();
        QFile::remove(outFile);
        return false;
    }
    if (!QFileInfo::exists(outFile) || QFileInfo(outFile).size() < 1024) {
        QFile::remove(outFile);
        return false;
    }
    return true;
}

bool runFfmpegMontage(const QString &filePath,
                      const QList<double> &starts,
                      double clipDuration,
                      bool useXfade,
                      const QString &outFile)
{
    if (starts.isEmpty()) return false;

    QStringList args = {
        QStringLiteral("-y"),
        QStringLiteral("-loglevel"), QStringLiteral("error")
    };

    for (double t : starts) {
        args << QStringLiteral("-ss") << QString::number(qMax(0.0, t), 'f', 2)
             << QStringLiteral("-t") << QString::number(clipDuration, 'f', 2)
             << QStringLiteral("-i") << filePath;
    }

    const int n = starts.size();
    const double fadeDur = 0.40;
    QString filter;

    for (int i = 0; i < n; ++i) {
        filter += QStringLiteral("[%1:v]scale='min(960,iw)':-2:flags=fast_bilinear,fps=24,"
                                 "format=yuv420p,setsar=1,trim=duration=%2,setpts=PTS-STARTPTS[v%1];")
                      .arg(i)
                      .arg(QString::number(clipDuration, 'f', 2));
    }

    double totalDur = clipDuration;
    if (n == 1) {
        filter += QStringLiteral("[v0]fade=t=in:st=0:d=0.35,fade=t=out:st=%1:d=0.35[vout]")
                      .arg(QString::number(qMax(0.1, clipDuration - 0.35), 'f', 2));
    } else if (useXfade && clipDuration > fadeDur * 2.2) {
        QString prevLabel = QStringLiteral("v0");
        double offset = clipDuration - fadeDur;
        for (int i = 1; i < n; ++i) {
            const QString nextLabel = (i == n - 1) ? QStringLiteral("xmerged") : QStringLiteral("x%1").arg(i);
            filter += QStringLiteral("[%1][v%2]xfade=transition=fade:duration=%3:offset=%4[%5];")
                          .arg(prevLabel)
                          .arg(i)
                          .arg(QString::number(fadeDur, 'f', 2))
                          .arg(QString::number(offset, 'f', 2))
                          .arg(nextLabel);
            prevLabel = nextLabel;
            if (i < n - 1) {
                offset += (clipDuration - fadeDur);
            }
        }
        totalDur = n * clipDuration - (n - 1) * fadeDur;
        filter += QStringLiteral("[xmerged]fade=t=in:st=0:d=0.35,fade=t=out:st=%1:d=0.35[vout]")
                      .arg(QString::number(qMax(0.1, totalDur - 0.35), 'f', 2));
    } else {
        // Fallback: simple concat without xfade (guaranteed compatible on any exotic stream)
        for (int i = 0; i < n; ++i) {
            filter += QStringLiteral("[v%1]").arg(i);
        }
        totalDur = n * clipDuration;
        filter += QStringLiteral("concat=n=%1:v=1:a=0,fade=t=in:st=0:d=0.35,fade=t=out:st=%2:d=0.35[vout]")
                      .arg(n)
                      .arg(QString::number(qMax(0.1, totalDur - 0.35), 'f', 2));
    }

    args << QStringLiteral("-filter_complex") << filter
         << QStringLiteral("-map") << QStringLiteral("[vout]")
         << QStringLiteral("-an") << QStringLiteral("-sn")
         << QStringLiteral("-threads") << QStringLiteral("2")
         << QStringLiteral("-c:v") << QStringLiteral("libx264")
         << QStringLiteral("-preset") << QStringLiteral("ultrafast")
         << QStringLiteral("-crf") << QStringLiteral("25")
         << QStringLiteral("-pix_fmt") << QStringLiteral("yuv420p")
         << QStringLiteral("-movflags") << QStringLiteral("+faststart")
         << outFile;

    QProcess proc;
    RayhumTools::configureSilentProcess(proc);
    proc.start(RayhumTools::findTool(QStringLiteral("ffmpeg")), args);
    if (!proc.waitForFinished(25000)) {
        proc.kill();
        QFile::remove(outFile);
        return false;
    }
    if (proc.exitStatus() != QProcess::NormalExit || proc.exitCode() != 0 ||
        !QFileInfo::exists(outFile) || QFileInfo(outFile).size() < 4096) {
        QFile::remove(outFile);
        return false;
    }
    return true;
}
} // namespace

MediaVisualsManager::MediaVisualsManager(QObject *parent)
    : QObject(parent)
    , m_alive(std::make_shared<std::atomic<bool>>(true))
    , m_montageToken(std::make_shared<std::atomic<uint64_t>>(0))
{
    // Clean up legacy v1 artist cache (which could contain fuzzy Wikimedia hits) so only verified music photos appear
    const QString base = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
    if (!base.isEmpty()) {
        QDir legacy(QDir(base).filePath(QStringLiteral("artist-visuals")));
        if (legacy.exists()) {
            legacy.removeRecursively();
        }
    }
}

MediaVisualsManager::~MediaVisualsManager()
{
    m_alive->store(false);
    m_montageToken->fetch_add(1);
}

QString MediaVisualsManager::artistCacheRoot()
{
    const QString base = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
    const QString dir = QDir(base.isEmpty() ? QDir::tempPath() : base).filePath(QStringLiteral("artist-visuals-v2"));
    QDir().mkpath(dir);
    return dir;
}

QString MediaVisualsManager::montageCacheRoot()
{
    const QString base = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
    const QString dir = QDir(base.isEmpty() ? QDir::tempPath() : base).filePath(QStringLiteral("video-montage-v2"));
    QDir().mkpath(dir);
    return dir;
}

QString MediaVisualsManager::normalizeLocalPath(const QString &path)
{
    const QString trimmed = path.trimmed();
    if (trimmed.isEmpty()) return {};
    if (trimmed.startsWith(QStringLiteral("file://"))) {
        return QDir::cleanPath(QUrl(trimmed).toLocalFile());
    }
    return QDir::cleanPath(trimmed);
}

bool MediaVisualsManager::isGenericUnknownArtist(const QString &name)
{
    const QString lo = name.trimmed().toLower();
    return lo.isEmpty()
        || lo == QStringLiteral("unknown")
        || lo == QStringLiteral("unknown artist")
        || lo == QStringLiteral("various artists")
        || lo == QStringLiteral("various")
        || lo == QStringLiteral("va")
        || lo == QStringLiteral("none");
}

QString MediaVisualsManager::stripParenthetical(const QString &name)
{
    QString out = name;
    out.remove(QRegularExpression(QStringLiteral("\\s*[\\(\\[][^\\)\\]]*[\\)\\]]")));
    return out.trimmed();
}

QStringList MediaVisualsManager::splitArtistNames(const QString &raw)
{
    const QString trimmed = raw.trimmed();
    if (isGenericUnknownArtist(trimmed)) return {};

    static const QRegularExpression splitRe(
        QStringLiteral("\\s*(?:;|\\s+/\\s+|\\s+feat\\.?\\s+|\\s+ft\\.?\\s+|\\s+featuring\\s+|\\s+×\\s+)\\s*"),
        QRegularExpression::CaseInsensitiveOption);

    const QStringList rawParts = trimmed.split(splitRe, Qt::SkipEmptyParts);
    QStringList out;
    QSet<QString> seen;

    for (const QString &part : rawParts) {
        const QString clean = part.trimmed();
        if (isGenericUnknownArtist(clean)) continue;
        const QString key = clean.toLower();
        if (!seen.contains(key)) {
            seen.insert(key);
            out.append(clean);
        }
    }
    return out;
}

QString MediaVisualsManager::primaryArtistName(const QString &raw)
{
    const QStringList parts = splitArtistNames(raw);
    return parts.isEmpty() ? QString() : parts.first();
}

QString MediaVisualsManager::normalizeArtistKey(const QString &name)
{
    return name.trimmed().toLower().simplified();
}

QString MediaVisualsManager::artistHash(const QString &normalizedName)
{
    return QString::fromLatin1(
        QCryptographicHash::hash(normalizedName.toUtf8(), QCryptographicHash::Sha1).toHex());
}

double MediaVisualsManager::scoreFrameRichness(const QImage &img)
{
    if (img.isNull() || img.width() < 32 || img.height() < 32) return 0.0;
    const QImage small = img.scaled(64, 36, Qt::IgnoreAspectRatio, Qt::SmoothTransformation)
                            .convertToFormat(QImage::Format_RGB32);

    const int w = small.width();
    const int h = small.height();
    const int n = w * h;
    if (n <= 0) return 0.0;

    double sumL = 0.0;
    double sumL2 = 0.0;
    double sumSat = 0.0;
    int nonBlack = 0;
    int nonWhite = 0;

    for (int y = 0; y < h; ++y) {
        const QRgb *line = reinterpret_cast<const QRgb *>(small.constScanLine(y));
        for (int x = 0; x < w; ++x) {
            const int r = qRed(line[x]);
            const int g = qGreen(line[x]);
            const int b = qBlue(line[x]);
            const double luma = 0.299 * r + 0.587 * g + 0.114 * b;
            sumL += luma;
            sumL2 += luma * luma;
            if (luma > 24.0) ++nonBlack;
            if (luma < 242.0) ++nonWhite;
            const int cmax = qMax(r, qMax(g, b));
            const int cmin = qMin(r, qMin(g, b));
            sumSat += (cmax - cmin);
        }
    }

    const double meanL = sumL / n;
    const double varL = qMax(0.0, (sumL2 / n) - (meanL * meanL));
    const double stdL = std::sqrt(varL);
    const double activeRatio = static_cast<double>(nonBlack) / n;
    const double nonWhiteRatio = static_cast<double>(nonWhite) / n;
    const double meanSat = sumSat / n;

    if (meanL < 18.0 || meanL > 242.0) return 0.05;
    if (activeRatio < 0.34 || nonWhiteRatio < 0.25) return 0.12;
    if (stdL < 16.0) return 0.20;

    const double exposureScore = 1.0 - qAbs(meanL - 105.0) / 135.0;
    return qBound(0.0, stdL / 58.0, 1.2) * 0.45
         + qBound(0.0, activeRatio, 1.0) * 0.25
         + qBound(0.0, meanSat / 55.0, 1.0) * 0.20
         + qBound(0.0, exposureScore, 1.0) * 0.10;
}

MediaVisualsManager::ArtistCacheEntry MediaVisualsManager::loadArtistCache(const QString &artistKey) const
{
    ArtistCacheEntry entry;
    const QDir dir(QDir(artistCacheRoot()).filePath(artistHash(artistKey)));
    QFile f(dir.filePath(QStringLiteral("meta.json")));
    if (!f.open(QIODevice::ReadOnly)) return entry;

    const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
    if (!doc.isObject()) return entry;

    const QJsonObject obj = doc.object();
    entry.hasMeta = true;
    entry.slidesFetched = obj.value(QStringLiteral("slidesFetched")).toBool(false);
    const qint64 fetchedAt = obj.value(QStringLiteral("fetchedAt")).toInteger(0);
    const QString status = obj.value(QStringLiteral("status")).toString();
    const qint64 age = QDateTime::currentSecsSinceEpoch() - fetchedAt;

    const QString avName = obj.value(QStringLiteral("avatar")).toString();
    if (!avName.isEmpty()) {
        const QString fullAv = dir.filePath(avName);
        if (QFileInfo::exists(fullAv) && QFileInfo(fullAv).size() > 512) {
            entry.avatarFile = fullAv;
        }
    }

    const QJsonArray arr = obj.value(QStringLiteral("slides")).toArray();
    for (const QJsonValue &v : arr) {
        const QString sName = v.toString();
        if (sName.isEmpty()) continue;
        const QString fullS = dir.filePath(sName);
        if (QFileInfo::exists(fullS) && QFileInfo(fullS).size() > 512) {
            entry.slideFiles.append(fullS);
        }
    }

    if (status == QStringLiteral("miss") && age < kMissTtlSecs) {
        entry.isFreshMiss = true;
    }
    return entry;
}

void MediaVisualsManager::saveArtistCache(const QString &artistKey, const QString &avatarFile,
                                          const QStringList &slideFiles, bool found, bool slidesFetched) const
{
    const QDir dir(QDir(artistCacheRoot()).filePath(artistHash(artistKey)));
    QDir().mkpath(dir.absolutePath());

    QJsonObject obj;
    obj.insert(QStringLiteral("artistKey"), artistKey);
    obj.insert(QStringLiteral("fetchedAt"), QDateTime::currentSecsSinceEpoch());
    obj.insert(QStringLiteral("status"), found ? QStringLiteral("ok") : QStringLiteral("miss"));
    obj.insert(QStringLiteral("slidesFetched"), slidesFetched);
    if (!avatarFile.isEmpty()) {
        obj.insert(QStringLiteral("avatar"), QFileInfo(avatarFile).fileName());
    }
    QJsonArray arr;
    for (const QString &s : slideFiles) {
        arr.append(QFileInfo(s).fileName());
    }
    obj.insert(QStringLiteral("slides"), arr);

    QFile f(dir.filePath(QStringLiteral("meta.json")));
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        f.write(QJsonDocument(obj).toJson(QJsonDocument::Compact));
    }
}

QString MediaVisualsManager::artistAvatarUrl(const QString &artistRaw, const QString &fallbackUrl)
{
    const QString primary = primaryArtistName(artistRaw);
    if (primary.isEmpty()) return fallbackUrl;

    const QString key = normalizeArtistKey(primary);
    auto it = m_avatarMemCache.constFind(key);
    if (it != m_avatarMemCache.constEnd()) {
        return it.value().isEmpty() ? fallbackUrl : toFileUrl(it.value());
    }

    const ArtistCacheEntry cached = loadArtistCache(key);
    if (!cached.avatarFile.isEmpty()) {
        m_avatarMemCache.insert(key, cached.avatarFile);
        return toFileUrl(cached.avatarFile);
    }
    if (cached.isFreshMiss) {
        m_avatarMemCache.insert(key, QString());
        return fallbackUrl;
    }

    enqueueArtistFetch(primary, false, 0);
    return fallbackUrl;
}

QString MediaVisualsManager::artistBannerUrl(const QString &artistRaw, const QString &fallbackUrl)
{
    const QString primary = primaryArtistName(artistRaw);
    if (primary.isEmpty()) return fallbackUrl;

    const QString key = normalizeArtistKey(primary);
    const ArtistCacheEntry cached = loadArtistCache(key);

    // If widescreen fanart/slides haven't been fetched for this artist yet, request them asynchronously
    if (!cached.slidesFetched && !(cached.hasMeta && cached.isFreshMiss)) {
        enqueueArtistFetch(primary, true, 0);
    }

    if (!cached.slideFiles.isEmpty()) {
        return toFileUrl(cached.slideFiles.first());
    }
    if (!cached.avatarFile.isEmpty()) {
        return toFileUrl(cached.avatarFile);
    }
    return fallbackUrl;
}

void MediaVisualsManager::prefetchArtistAvatars(const QStringList &artists)
{
    for (const QString &raw : artists) {
        const QString primary = primaryArtistName(raw);
        if (primary.isEmpty()) continue;
        const QString key = normalizeArtistKey(primary);
        if (m_avatarMemCache.contains(key)) continue;

        const ArtistCacheEntry cached = loadArtistCache(key);
        if (!cached.avatarFile.isEmpty()) {
            m_avatarMemCache.insert(key, cached.avatarFile);
            continue;
        }
        if (cached.isFreshMiss) {
            m_avatarMemCache.insert(key, QString());
            continue;
        }
        enqueueArtistFetch(primary, false, 0);
    }
}

void MediaVisualsManager::clearHero()
{
    ++m_heroToken;
    m_montageToken->fetch_add(1);
    m_activeHeroKey.clear();
    m_heroArtistKeys.clear();
    m_heroPendingArtists = 0;
    const bool changed = !m_heroSlides.isEmpty() || !m_heroVideoClip.isEmpty()
                      || !m_heroVideoPoster.isEmpty() || !m_heroVisualKind.isEmpty() || m_heroLoading;
    m_heroSlides.clear();
    m_heroVideoClip.clear();
    m_heroVideoPoster.clear();
    m_heroVisualKind.clear();
    m_heroLoading = false;
    if (changed) emit heroVisualsChanged();
}

void MediaVisualsManager::requestHeroAudio(const QString &artistRaw, const QString &fallbackAlbumPath)
{
    Q_UNUSED(fallbackAlbumPath);
    const QStringList artists = splitArtistNames(artistRaw);
    const QString reqKey = QStringLiteral("audio:") + artists.join(QStringLiteral("|")).toLower();
    if (reqKey == m_activeHeroKey && m_heroVisualKind == QStringLiteral("artist")) {
        return;
    }

    ++m_heroToken;
    m_montageToken->fetch_add(1);
    const uint64_t token = m_heroToken;
    m_activeHeroKey = reqKey;
    m_heroVisualKind = QStringLiteral("artist");
    m_heroVideoClip.clear();
    m_heroVideoPoster.clear();
    m_heroArtistKeys.clear();
    m_heroPendingArtists = 0;

    if (artists.isEmpty()) {
        m_heroSlides.clear();
        m_heroLoading = false;
        emit heroVisualsChanged();
        return;
    }

    const int count = qMin(3, artists.size());
    for (int i = 0; i < count; ++i) {
        const QString aName = artists[i];
        const QString key = normalizeArtistKey(aName);
        m_heroArtistKeys.append(key);

        const ArtistCacheEntry cached = loadArtistCache(key);
        if (cached.slidesFetched || (cached.hasMeta && cached.isFreshMiss)) {
            continue;
        }
        ++m_heroPendingArtists;
        enqueueArtistFetch(aName, true, token);
    }

    m_heroLoading = (m_heroPendingArtists > 0);
    rebuildHeroArtistSlides(token);
}

void MediaVisualsManager::rebuildHeroArtistSlides(uint64_t token)
{
    if (token != m_heroToken || m_heroVisualKind != QStringLiteral("artist")) return;

    QStringList urls;
    QSet<QString> seen;

    auto addFile = [&](const QString &path) {
        if (path.isEmpty() || !QFileInfo::exists(path)) return;
        if (seen.contains(path) || urls.size() >= kMaxHeroSlides) return;
        seen.insert(path);
        urls.append(toFileUrl(path));
    };

    QList<QStringList> perArtistSlides;
    QStringList perArtistAvatars;
    for (const QString &key : m_heroArtistKeys) {
        const ArtistCacheEntry cached = loadArtistCache(key);
        perArtistSlides.append(cached.slideFiles);
        if (!cached.avatarFile.isEmpty()) {
            perArtistAvatars.append(cached.avatarFile);
        }
    }

    for (int round = 0; round < kMaxHeroSlides && urls.size() < kMaxHeroSlides; ++round) {
        for (const QStringList &list : perArtistSlides) {
            if (round < list.size()) {
                addFile(list[round]);
            }
        }
    }
    for (const QString &av : perArtistAvatars) {
        addFile(av);
    }

    // If zero verified artist photos were found, m_heroSlides stays empty -> HomeView cleanly displays album art!
    m_heroSlides = urls;
    emit heroVisualsChanged();
}

void MediaVisualsManager::enqueueArtistFetch(const QString &artistName, bool wantSlides, uint64_t heroToken)
{
    const QString key = normalizeArtistKey(artistName);
    if (key.isEmpty()) return;

    if (wantSlides) {
        if (m_inFlightSlidesKeys.contains(key)) return;
        m_inFlightSlidesKeys.insert(key);
    } else {
        if (m_inFlightKeys.contains(key) || m_inFlightSlidesKeys.contains(key)) return;
    }
    m_inFlightKeys.insert(key);

    auto job = std::make_shared<ArtistFetchJob>();
    job->artistKey = key;
    job->displayName = artistName.trimmed();
    job->wantSlides = wantSlides;
    job->heroToken = heroToken;

    const ArtistCacheEntry existing = loadArtistCache(key);
    if (!existing.avatarFile.isEmpty()) {
        job->downloadedAvatarFile = existing.avatarFile;
    }

    if (wantSlides) {
        m_pendingJobs.prepend(job);
    } else {
        m_pendingJobs.enqueue(job);
    }
    pumpArtistQueue();
}

void MediaVisualsManager::pumpArtistQueue()
{
    while (m_activeNetworkJobs < kMaxConcurrentArtistJobs && !m_pendingJobs.isEmpty()) {
        auto job = m_pendingJobs.dequeue();
        ++m_activeNetworkJobs;
        startArtistJob(job);
    }
}

void MediaVisualsManager::startArtistJob(const std::shared_ptr<ArtistFetchJob> &job)
{
    // Strictly music-only verified catalogs:
    //  1) Deezer official music artist catalog (exact name match only)
    //  2) TheAudioDB curated music artist fanarts & thumbs (exact name match only)
    // Zero general-web / Wikimedia fuzzy searches -> zero irrelevant images!
    fetchDeezerArtist(job, job->displayName, false);
    if (job->wantSlides) {
        fetchAudioDbArtist(job, job->displayName, false);
    } else {
        job->audioDbDone = true;
    }
}

void MediaVisualsManager::fetchDeezerArtist(const std::shared_ptr<ArtistFetchJob> &job,
                                            const QString &queryName, bool isRetry)
{
    QUrl url(QStringLiteral("https://api.deezer.com/search/artist"));
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("q"), queryName);
    q.addQueryItem(QStringLiteral("limit"), QStringLiteral("8"));
    url.setQuery(q);

    QNetworkReply *reply = m_nam.get(makeApiRequest(url));
    connect(reply, &QNetworkReply::finished, this, [this, reply, job, queryName, isRetry]() {
        reply->deleteLater();
        QString bestPic;

        if (reply->error() == QNetworkReply::NoError) {
            job->anyApiReached = true;
            const QJsonDocument doc = QJsonDocument::fromJson(reply->readAll());
            const QJsonArray data = doc.object().value(QStringLiteral("data")).toArray();

            int bestFans = -1;
            for (const QJsonValue &v : data) {
                const QJsonObject obj = v.toObject();
                const QString candName = obj.value(QStringLiteral("name")).toString();
                // STRICT EXACT NAME MATCH ONLY so short names never collide with unrelated artists
                if (!exactArtistNameMatches(candName, queryName)) continue;

                const QString pic = obj.value(QStringLiteral("picture_xl")).toString().isEmpty()
                    ? obj.value(QStringLiteral("picture_big")).toString()
                    : obj.value(QStringLiteral("picture_xl")).toString();
                if (!isValidDeezerArtistPic(pic)) continue;

                const int fans = obj.value(QStringLiteral("nb_fan")).toInt(0);
                if (fans > bestFans) {
                    bestFans = fans;
                    bestPic = pic;
                }
            }
        }

        if (bestPic.isEmpty() && !isRetry) {
            const QString stripped = stripParenthetical(queryName);
            if (!stripped.isEmpty() && stripped != queryName) {
                fetchDeezerArtist(job, stripped, true);
                return;
            }
        }

        job->deezerAvatarUrl = bestPic;
        job->deezerDone = true;

        // If avatar-only lookup missed on Deezer, try TheAudioDB exact match before falling back to album art
        if (!job->wantSlides && bestPic.isEmpty()) {
            job->audioDbDone = false;
            fetchAudioDbArtist(job, job->displayName, false);
            return;
        }

        maybeStartJobDownloads(job);
    });
}

void MediaVisualsManager::fetchAudioDbArtist(const std::shared_ptr<ArtistFetchJob> &job,
                                             const QString &queryName, bool isRetry)
{
    QUrl url(QStringLiteral("https://www.theaudiodb.com/api/v1/json/123/search.php"));
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("s"), queryName);
    url.setQuery(q);

    QNetworkReply *reply = m_nam.get(makeApiRequest(url));
    connect(reply, &QNetworkReply::finished, this, [this, reply, job, queryName, isRetry]() {
        reply->deleteLater();
        bool foundArtist = false;

        if (reply->error() == QNetworkReply::NoError) {
            job->anyApiReached = true;
            const QJsonDocument doc = QJsonDocument::fromJson(reply->readAll());
            const QJsonArray artists = doc.object().value(QStringLiteral("artists")).toArray();

            for (const QJsonValue &val : artists) {
                const QJsonObject a = val.toObject();
                const QString mainName = a.value(QStringLiteral("strArtist")).toString();
                const QString altNames = a.value(QStringLiteral("strArtistAlternate")).toString();

                bool matched = exactArtistNameMatches(mainName, queryName);
                if (!matched && !altNames.isEmpty()) {
                    const QStringList alts = altNames.split(QRegularExpression(QStringLiteral("[,;/]")), Qt::SkipEmptyParts);
                    for (const QString &alt : alts) {
                        if (exactArtistNameMatches(alt, queryName)) {
                            matched = true;
                            break;
                        }
                    }
                }
                if (!matched) continue;

                foundArtist = true;
                const QString thumb = a.value(QStringLiteral("strArtistThumb")).toString().trimmed();
                if (thumb.startsWith(QStringLiteral("http"))) {
                    job->audioDbAvatarUrl = thumb;
                }

                // Curated 16:9 widescreen artist fanarts (ideal for Home Hero)
                static const QStringList fanartKeys = {
                    QStringLiteral("strArtistFanart"),
                    QStringLiteral("strArtistFanart2"),
                    QStringLiteral("strArtistFanart3"),
                    QStringLiteral("strArtistFanart4"),
                    QStringLiteral("strArtistWideThumb")
                };
                for (const QString &k : fanartKeys) {
                    const QString u = a.value(k).toString().trimmed();
                    if (u.startsWith(QStringLiteral("http")) && !job->candidateSlideUrls.contains(u)) {
                        job->candidateSlideUrls.append(u);
                    }
                }
                break;
            }
        }

        if (!foundArtist && !isRetry) {
            const QString stripped = stripParenthetical(queryName);
            if (!stripped.isEmpty() && stripped != queryName) {
                fetchAudioDbArtist(job, stripped, true);
                return;
            }
        }

        job->audioDbDone = true;
        maybeStartJobDownloads(job);
    });
}

void MediaVisualsManager::maybeStartJobDownloads(const std::shared_ptr<ArtistFetchJob> &job)
{
    if (!job->deezerDone || !job->audioDbDone) return;

    const QDir dir(QDir(artistCacheRoot()).filePath(artistHash(job->artistKey)));
    QDir().mkpath(dir.absolutePath());

    QString bestAvatarUrl = job->deezerAvatarUrl;
    if (bestAvatarUrl.isEmpty()) bestAvatarUrl = job->audioDbAvatarUrl;

    if (job->wantSlides) {
        if (!job->deezerAvatarUrl.isEmpty() && !job->candidateSlideUrls.contains(job->deezerAvatarUrl)) {
            job->candidateSlideUrls.append(job->deezerAvatarUrl);
        }
        if (!job->audioDbAvatarUrl.isEmpty() && !job->candidateSlideUrls.contains(job->audioDbAvatarUrl)) {
            job->candidateSlideUrls.append(job->audioDbAvatarUrl);
        }
    }

    if (job->downloadedAvatarFile.isEmpty() && !bestAvatarUrl.isEmpty()) {
        ++job->pendingDownloads;
        downloadImageToFile(job, bestAvatarUrl, dir.filePath(QStringLiteral("avatar.jpg")), true);
    }

    if (job->wantSlides) {
        const int limit = qMin(kMaxHeroSlides, job->candidateSlideUrls.size());
        for (int i = 0; i < limit; ++i) {
            const QString dest = dir.filePath(QStringLiteral("slide_%1.jpg").arg(i));
            if (QFileInfo::exists(dest) && QFileInfo(dest).size() > 1024) {
                job->downloadedSlideFiles.append(dest);
                continue;
            }
            ++job->pendingDownloads;
            downloadImageToFile(job, job->candidateSlideUrls[i], dest, false);
        }
    }

    if (job->pendingDownloads == 0) {
        finalizeArtistJob(job);
    }
}

void MediaVisualsManager::downloadImageToFile(const std::shared_ptr<ArtistFetchJob> &job,
                                              const QString &url,
                                              const QString &destPath,
                                              bool isAvatar)
{
    QNetworkReply *reply = m_nam.get(makeApiRequest(QUrl(url)));
    connect(reply, &QNetworkReply::finished, this, [this, reply, job, destPath, isAvatar]() {
        reply->deleteLater();
        if (reply->error() == QNetworkReply::NoError) {
            const QByteArray bytes = reply->readAll();
            QImage img;
            if (bytes.size() > 512 && img.loadFromData(bytes)) {
                const int minW = isAvatar ? 120 : 320;
                const int minH = isAvatar ? 120 : 200;
                if (img.width() >= minW && img.height() >= minH) {
                    const int maxDim = isAvatar ? 512 : 1440;
                    if (img.width() > maxDim || img.height() > maxDim) {
                        img = img.scaled(maxDim, maxDim, Qt::KeepAspectRatio, Qt::SmoothTransformation);
                    }
                    if (img.save(destPath, "JPG", 88)) {
                        if (isAvatar) {
                            job->downloadedAvatarFile = destPath;
                        } else if (!job->downloadedSlideFiles.contains(destPath)) {
                            job->downloadedSlideFiles.append(destPath);
                        }
                    }
                }
            }
        }

        --job->pendingDownloads;
        if (job->pendingDownloads <= 0) {
            finalizeArtistJob(job);
        }
    });
}

void MediaVisualsManager::finalizeArtistJob(const std::shared_ptr<ArtistFetchJob> &job)
{
    const ArtistCacheEntry prev = loadArtistCache(job->artistKey);
    QString finalAvatar = job->downloadedAvatarFile.isEmpty() ? prev.avatarFile : job->downloadedAvatarFile;
    QStringList finalSlides = job->downloadedSlideFiles.isEmpty() ? prev.slideFiles : job->downloadedSlideFiles;
    std::sort(finalSlides.begin(), finalSlides.end());

    const bool foundAny = !finalAvatar.isEmpty() || !finalSlides.isEmpty();
    const bool slidesDone = prev.slidesFetched || (job->wantSlides && (foundAny || job->anyApiReached));
    if (foundAny || job->anyApiReached) {
        saveArtistCache(job->artistKey, finalAvatar, finalSlides, foundAny, slidesDone);
    }

    const bool avatarChanged = (!finalAvatar.isEmpty() && m_avatarMemCache.value(job->artistKey) != finalAvatar);
    const bool slidesChanged = (job->wantSlides && !finalSlides.isEmpty() && finalSlides != prev.slideFiles);
    m_avatarMemCache.insert(job->artistKey, finalAvatar);

    m_inFlightKeys.remove(job->artistKey);
    if (job->wantSlides) {
        m_inFlightSlidesKeys.remove(job->artistKey);
    }

    if (avatarChanged || slidesChanged) {
        ++m_artistRevision;
        emit artistRevisionChanged();
    }

    if (job->wantSlides && job->heroToken == m_heroToken) {
        m_heroPendingArtists = qMax(0, m_heroPendingArtists - 1);
        m_heroLoading = (m_heroPendingArtists > 0);
        rebuildHeroArtistSlides(job->heroToken);
    }

    m_activeNetworkJobs = qMax(0, m_activeNetworkJobs - 1);
    pumpArtistQueue();
}

// =============================================================================
// 100% LOCAL OFFLINE VIDEO MONTAGE GENERATOR (NO INTERNET!)
// Extracts 3-5 real moving 3-second clips from across the video and stitches
// them with smooth crossfades into a cached, muted looping montage.mp4!
// =============================================================================
void MediaVisualsManager::requestHeroVideo(const QString &filePath, double durationSeconds)
{
    const QString localPath = normalizeLocalPath(filePath);
    if (localPath.isEmpty() || localPath.contains(QStringLiteral("://")) || !QFileInfo::exists(localPath)) {
        clearHero();
        return;
    }

    const QFileInfo fi(localPath);
    const QString reqKey = QStringLiteral("video-clip:%1|%2|%3")
        .arg(fi.absoluteFilePath())
        .arg(fi.lastModified().toSecsSinceEpoch())
        .arg(fi.size());

    if (reqKey == m_activeHeroKey && m_heroVisualKind == QStringLiteral("video-montage")) {
        return;
    }

    ++m_heroToken;
    const uint64_t heroTok = m_heroToken;
    const uint64_t montageTok = m_montageToken->fetch_add(1) + 1;
    m_activeHeroKey = reqKey;
    m_heroVisualKind = QStringLiteral("video-montage");
    m_heroSlides.clear();
    m_heroArtistKeys.clear();
    m_heroPendingArtists = 0;

    const QString hash = QString::fromLatin1(
        QCryptographicHash::hash((reqKey + QStringLiteral("|clip_v1")).toUtf8(), QCryptographicHash::Sha1).toHex());
    const QDir cacheDir(QDir(montageCacheRoot()).filePath(hash));
    const QString clipFile = cacheDir.filePath(QStringLiteral("montage.mp4"));
    const QString posterFile = cacheDir.filePath(QStringLiteral("poster.jpg"));

    // Fast path: cached moving montage MP4 already on disk -> 0 ms instant playback!
    if (QFileInfo::exists(clipFile) && QFileInfo(clipFile).size() > 4096) {
        m_heroVideoClip = clipFile;
        m_heroVideoPoster = (QFileInfo::exists(posterFile) && QFileInfo(posterFile).size() > 1024)
            ? toFileUrl(posterFile) : QString();
        m_heroLoading = false;
        emit heroVisualsChanged();
        return;
    }

    m_heroVideoClip.clear();
    m_heroVideoPoster = (QFileInfo::exists(posterFile) && QFileInfo(posterFile).size() > 1024)
        ? toFileUrl(posterFile) : QString();
    m_heroLoading = true;
    emit heroVisualsChanged();

    const QString cacheDirPath = cacheDir.absolutePath();
    auto alive = m_alive;
    auto montageTokenAtom = m_montageToken;

    (void)QtConcurrent::run([this, alive, montageTokenAtom, heroTok, montageTok,
                             localPath, durationSeconds, cacheDirPath]() {
        auto isCancelled = [&]() {
            return !alive->load() || montageTokenAtom->load() != montageTok;
        };

        if (isCancelled()) return;
        QDir().mkpath(cacheDirPath);
        const QDir outDir(cacheDirPath);
        const QString posterPath = outDir.filePath(QStringLiteral("poster.jpg"));
        const QString tempClipPath = outDir.filePath(QStringLiteral("montage.tmp.mp4"));
        const QString finalClipPath = outDir.filePath(QStringLiteral("montage.mp4"));

        double dur = durationSeconds;
        if (dur <= 1.0) {
            dur = probeDurationSeconds(localPath);
        }
        if (isCancelled()) return;

        // Choose evenly spread clip anchor timestamps safely past studio logo intros & end credits
        QList<double> rawAnchors;
        double clipLen = 3.0;

        if (dur >= 90.0) {
            // Long movies/episodes: 5 x 3.0s clips (~13.4s seamless looping montage)
            const double startSafe = qMin(dur * 0.22, qMax(85.0, dur * 0.08));
            const double endSafe = qMax(startSafe + 15.0, dur * 0.88 - clipLen);
            const double span = qMax(5.0, endSafe - startSafe);
            for (int i = 0; i < 5; ++i) {
                rawAnchors.append(startSafe + (span * i) / 4.0);
            }
        } else if (dur >= 18.0) {
            // Medium clips: 3 x 3.0s clips (~8.2s seamless looping montage)
            const double startSafe = dur * 0.12;
            const double endSafe = qMax(startSafe + 4.0, dur * 0.88 - clipLen);
            const double span = qMax(2.0, endSafe - startSafe);
            for (int i = 0; i < 3; ++i) {
                rawAnchors.append(startSafe + (span * i) / 2.0);
            }
        } else if (dur >= 4.0) {
            // Short clip (e.g. 11s 4K sample): single smooth trimmed portion
            clipLen = qMin(9.0, qMax(3.0, dur - 0.5));
            rawAnchors.append(qMax(0.0, (dur - clipLen) * 0.35));
        } else {
            clipLen = qMax(1.0, dur > 0.2 ? dur : 3.0);
            rawAnchors.append(0.0);
        }

        // Validate each clip start timestamp so we avoid black fades/logo cards,
        // and immediately surface the first rich frame as heroVideoPoster (~150ms)!
        QList<double> verifiedStarts;
        bool posterPublished = QFileInfo::exists(posterPath) && QFileInfo(posterPath).size() > 1024;
        const double maxValidStart = qMax(0.0, dur - clipLen - 0.5);
        const double nudge = (dur >= 90.0) ? 18.0 : qMax(1.0, dur * 0.05);

        for (int i = 0; i < rawAnchors.size(); ++i) {
            if (isCancelled()) return;
            double bestT = qBound(0.0, rawAnchors[i], maxValidStart);
            double bestScore = -1.0;
            QString bestProbeImg;

            const int tries = (dur >= 18.0) ? 2 : 1;
            for (int a = 0; a < tries; ++a) {
                if (isCancelled()) {
                    if (!bestProbeImg.isEmpty()) QFile::remove(bestProbeImg);
                    return;
                }
                const double candT = qBound(0.0, rawAnchors[i] + a * nudge, maxValidStart);
                const QString probeFile = outDir.filePath(QStringLiteral("probe_%1_%2.jpg").arg(i).arg(a));
                if (!extractPosterFrame(localPath, candT + 0.5, probeFile)) continue;

                const double sc = scoreFrameRichness(QImage(probeFile));
                if (sc > bestScore) {
                    if (!bestProbeImg.isEmpty()) QFile::remove(bestProbeImg);
                    bestScore = sc;
                    bestT = candT;
                    bestProbeImg = probeFile;
                } else {
                    QFile::remove(probeFile);
                }
                if (bestScore >= 0.40) break;
            }

            verifiedStarts.append(bestT);

            if (!posterPublished && !bestProbeImg.isEmpty()) {
                QFile::remove(posterPath);
                if (QFile::rename(bestProbeImg, posterPath)) {
                    posterPublished = true;
                    const QString posterUrl = toFileUrl(posterPath);
                    QMetaObject::invokeMethod(this, [this, alive, heroTok, posterUrl]() {
                        if (!alive->load() || heroTok != m_heroToken) return;
                        m_heroVideoPoster = posterUrl;
                        emit heroVisualsChanged();
                    }, Qt::QueuedConnection);
                } else {
                    QFile::remove(bestProbeImg);
                }
            } else if (!bestProbeImg.isEmpty()) {
                QFile::remove(bestProbeImg);
            }
        }

        if (isCancelled() || verifiedStarts.isEmpty()) return;

        // Stitch verified moving clips with smooth xfade dissolves (with concat fallback)
        QFile::remove(tempClipPath);
        bool ok = runFfmpegMontage(localPath, verifiedStarts, clipLen, true, tempClipPath);
        if (!ok && !isCancelled()) {
            ok = runFfmpegMontage(localPath, verifiedStarts, clipLen, false, tempClipPath);
        }

        if (isCancelled()) {
            QFile::remove(tempClipPath);
            return;
        }

        QString readyClip;
        if (ok) {
            QFile::remove(finalClipPath);
            if (QFile::rename(tempClipPath, finalClipPath)) {
                readyClip = finalClipPath;
            } else {
                QFile::remove(tempClipPath);
            }
        }

        QMetaObject::invokeMethod(this, [this, alive, heroTok, readyClip]() {
            if (!alive->load() || heroTok != m_heroToken) return;
            m_heroVideoClip = readyClip;
            m_heroLoading = false;
            emit heroVisualsChanged();
        }, Qt::QueuedConnection);
    });
}

void MediaVisualsManager::clearCache()
{
    QDir(artistCacheRoot()).removeRecursively();
    QDir(montageCacheRoot()).removeRecursively();
    m_avatarMemCache.clear();
    m_activeHeroKey.clear();
    ++m_artistRevision;
    emit artistRevisionChanged();
}
