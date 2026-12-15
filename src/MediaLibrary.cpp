#include "MediaLibrary.h"
#include "MpvController.h"
#include "ThumbnailProvider.h"
#include "ToolLocator.h"

#include <QClipboard>
#include <QDateTime>
#include <QDesktopServices>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QImage>
#ifdef MPV_HAS_MPRIS
#include <QDBusConnection>
#include <QDBusMessage>
#endif
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMetaObject>
#include <QProcess>
#include <QRegularExpression>
#include <QSqlError>
#include <QSqlQuery>
#include <QStandardPaths>
#include <QTextStream>
#include <QUrl>
#include <QtConcurrent>
#include <QtMath>
#include <algorithm>
#include <array>

namespace {
const QStringList kVideoExts = {
    QStringLiteral("mkv"), QStringLiteral("mp4"), QStringLiteral("webm"),
    QStringLiteral("avi"), QStringLiteral("mov"), QStringLiteral("m4v"),
    QStringLiteral("ts"), QStringLiteral("m2ts"), QStringLiteral("flv"),
    QStringLiteral("wmv"), QStringLiteral("mpg"), QStringLiteral("mpeg"),
    QStringLiteral("ogv"), QStringLiteral("3gp"), QStringLiteral("iso")
};

const QStringList kAudioExts = {
    QStringLiteral("mp3"), QStringLiteral("flac"), QStringLiteral("m4a"),
    QStringLiteral("ogg"), QStringLiteral("opus"), QStringLiteral("wav"),
    QStringLiteral("aac"), QStringLiteral("wma"), QStringLiteral("aiff"),
    QStringLiteral("ape"), QStringLiteral("wv"), QStringLiteral("mka"),
    QStringLiteral("alac")
};

const QStringList kIgnoredDirs = {
    QStringLiteral("/CMakeFiles/"),
    QStringLiteral("/node_modules/"),
    QStringLiteral("/.git/"),
    QStringLiteral("/__pycache__/"),
    QStringLiteral("/.cache/")
};

bool isLikelyNonVideoTs(const QFileInfo &fi)
{
    if (fi.suffix().toLower() != QStringLiteral("ts")) return false;
    // CMake compiler_depend.ts and TypeScript source files are tiny or lack MPEG-TS 0x47 sync bytes.
    if (fi.size() < 65536) return true;
    QFile f(fi.absoluteFilePath());
    if (f.open(QIODevice::ReadOnly)) {
        const QByteArray head = f.read(377);
        if (head.size() >= 189 && static_cast<unsigned char>(head[0]) == 0x47
            && static_cast<unsigned char>(head[188]) == 0x47) {
            return false;
        }
        return true;
    }
    return true;
}

bool isIgnoredMediaPath(const QString &filePath)
{
    for (const QString &seg : kIgnoredDirs) {
        if (filePath.contains(seg)) return true;
    }
    return false;
}

QString normalizeLocalPath(const QString &input)
{
    if (input.startsWith(QStringLiteral("file://"))) {
        return QDir::cleanPath(QUrl(input).toLocalFile());
    }
    return QDir::cleanPath(input);
}

QString normalizeMediaKey(const QString &input)
{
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

QString formatFileSize(qint64 bytes)
{
    if (bytes <= 0) return QStringLiteral("—");
    const double kb = 1024.0;
    const double mb = kb * 1024.0;
    const double gb = mb * 1024.0;
    if (bytes >= gb) return QString::number(bytes / gb, 'f', 2) + QStringLiteral(" GB");
    if (bytes >= mb) return QString::number(bytes / mb, 'f', 1) + QStringLiteral(" MB");
    if (bytes >= kb) return QString::number(bytes / kb, 'f', 0) + QStringLiteral(" KB");
    return QString::number(bytes) + QStringLiteral(" B");
}

QVariantMap rowToMediaMap(const QSqlQuery &q)
{
    const QString path = q.value(0).toString();
    const QString fileName = q.value(2).toString();
    const QString dirPath = q.value(3).toString();
    const double duration = q.value(8).toDouble();
    const int width = q.value(9).toInt();
    const int height = q.value(10).toInt();
    const qint64 fileSize = q.value(11).toLongLong();
    const double lastPos = q.value(12).toDouble();
    double progress = (duration > 1.0 && lastPos > 0.0) ? qBound(0.0, lastPos / duration, 1.0) : 0.0;
    const QString ext = QFileInfo(fileName).suffix().toUpper();
    const QString folderName = QFileInfo(dirPath).fileName().isEmpty() ? dirPath : QFileInfo(dirPath).fileName();
    QString resText;
    if (width > 0 && height > 0) {
        if (height >= 2100 || width >= 3800) resText = QStringLiteral("4K");
        else if (height >= 1400) resText = QStringLiteral("1440p");
        else if (height >= 1000) resText = QStringLiteral("1080p");
        else if (height >= 700) resText = QStringLiteral("720p");
        else resText = QString::number(height) + QStringLiteral("p");
    }

    return {
        {QStringLiteral("path"), path},
        {QStringLiteral("title"), q.value(1).toString()},
        {QStringLiteral("fileName"), fileName},
        {QStringLiteral("dirPath"), dirPath},
        {QStringLiteral("folderName"), folderName},
        {QStringLiteral("fileExt"), ext},
        {QStringLiteral("kind"), q.value(4).toString()},
        {QStringLiteral("artist"), q.value(5).toString()},
        {QStringLiteral("album"), q.value(6).toString()},
        {QStringLiteral("genre"), q.value(7).toString()},
        {QStringLiteral("duration"), duration},
        {QStringLiteral("durationText"), duration > 0.0 ? MpvController::formatTime(duration) : QString()},
        {QStringLiteral("width"), width},
        {QStringLiteral("height"), height},
        {QStringLiteral("resolutionText"), resText},
        {QStringLiteral("fileSize"), fileSize},
        {QStringLiteral("fileSizeText"), formatFileSize(fileSize)},
        {QStringLiteral("lastPosition"), lastPos},
        {QStringLiteral("lastPositionText"), MpvController::formatTime(lastPos)},
        {QStringLiteral("progress"), progress},
        {QStringLiteral("lastPlayed"), q.value(13).toLongLong()},
        {QStringLiteral("playCount"), q.value(14).toInt()},
        {QStringLiteral("liked"), q.value(15).toInt() != 0},
        {QStringLiteral("thumbUrl"), MediaLibrary::thumbUrl(path)},
    };
}
} // namespace

MediaLibrary::AdaptivePalette MediaLibrary::extractAdaptivePalette(const QImage &src)
{
    MediaLibrary::AdaptivePalette pal;
    if (src.isNull()) return pal;

    const QImage small = src.scaled(40, 40, Qt::IgnoreAspectRatio, Qt::SmoothTransformation)
                            .convertToFormat(QImage::Format_RGB32);

    struct HueBin {
        double weight = 0.0;
        double sumR = 0.0;
        double sumG = 0.0;
        double sumB = 0.0;
        double sumSat = 0.0;
        int count = 0;
    };
    std::array<HueBin, 18> bins{};
    double totalChromaWeight = 0.0;
    double grayLumaSum = 0.0;
    int grayCount = 0;

    for (int y = 0; y < small.height(); ++y) {
        const QRgb *line = reinterpret_cast<const QRgb *>(small.constScanLine(y));
        for (int x = 0; x < small.width(); ++x) {
            const QColor c = QColor::fromRgb(line[x]);
            float h = 0.0f, s = 0.0f, l = 0.0f;
            c.getHslF(&h, &s, &l);
            grayLumaSum += l;
            ++grayCount;

            if (l < 0.05f || l > 0.95f || s < 0.11f || h < 0.0f) {
                continue;
            }
            const int binIdx = qBound(0, static_cast<int>(h * 18.0f) % 18, 17);
            const double midLight = 1.0 - qAbs(static_cast<double>(l) - 0.48) * 1.15;
            const double w = (0.35 + 1.55 * static_cast<double>(s)) * qMax(0.15, midLight);
            HueBin &b = bins[binIdx];
            b.weight += w;
            b.sumR += c.redF() * w;
            b.sumG += c.greenF() * w;
            b.sumB += c.blueF() * w;
            b.sumSat += s * w;
            ++b.count;
            totalChromaWeight += w;
        }
    }

    // Monochrome / grayscale cover art fallback
    if (totalChromaWeight < 12.0) {
        const double avgL = grayCount > 0 ? (grayLumaSum / grayCount) : 0.35;
        pal.deep = QColor::fromHslF(0.61f, 0.10f, 0.09f);
        pal.primary = QColor::fromHslF(0.61f, 0.11f, qBound(0.17f, static_cast<float>(avgL * 0.45), 0.27f));
        pal.secondary = QColor::fromHslF(0.60f, 0.12f, qBound(0.25f, static_cast<float>(avgL * 0.62), 0.38f));
        pal.accent = QColor(QStringLiteral("#E2E8F0"));
        pal.wave2 = QColor(QStringLiteral("#8AB4F8"));
        pal.wave3 = QColor(QStringLiteral("#D4B5FF"));
        return pal;
    }

    std::array<int, 18> order{};
    for (int i = 0; i < 18; ++i) order[i] = i;
    std::sort(order.begin(), order.end(), [&](int a, int b) {
        return bins[a].weight > bins[b].weight;
    });

    auto binColor = [&](int idx) -> QColor {
        const HueBin &b = bins[idx];
        if (b.weight <= 0.0) return QColor(QStringLiteral("#3B2C42"));
        return QColor::fromRgbF(
            qBound(0.0, b.sumR / b.weight, 1.0),
            qBound(0.0, b.sumG / b.weight, 1.0),
            qBound(0.0, b.sumB / b.weight, 1.0)
        );
    };

    const int primaryIdx = order[0];
    const QColor primRaw = binColor(primaryIdx);
    float ph = 0.0f, ps = 0.0f, pl = 0.0f;
    primRaw.getHslF(&ph, &ps, &pl);
    if (ph < 0.0f) ph = 0.0f;

    // Pick a distinct secondary hue (at least 2 bins = 40 deg away) if strong enough
    int secondaryIdx = -1;
    for (int k = 1; k < 6; ++k) {
        const int cand = order[k];
        if (bins[cand].weight < bins[primaryIdx].weight * 0.16) break;
        const int dist = qMin(qAbs(cand - primaryIdx), 18 - qAbs(cand - primaryIdx));
        if (dist >= 2) {
            secondaryIdx = cand;
            break;
        }
    }

    float sh = ph + 0.065f;
    if (sh >= 1.0f) sh -= 1.0f;
    float ss = qBound(0.28f, ps * 0.95f, 0.70f);
    float sl = qBound(0.28f, pl * 0.68f, 0.43f);
    if (secondaryIdx >= 0) {
        const QColor secRaw = binColor(secondaryIdx);
        secRaw.getHslF(&sh, &ss, &sl);
        if (sh < 0.0f) sh = ph;
        ss = qBound(0.26f, ss * 0.92f, 0.72f);
        sl = qBound(0.26f, sl * 0.65f, 0.42f);
    }

    // Pick vibrant seekbar accent from top 3 bins (highest saturation * log-weight)
    int accentIdx = primaryIdx;
    double bestAccentScore = -1.0;
    for (int k = 0; k < 3; ++k) {
        const int cand = order[k];
        if (bins[cand].weight < bins[primaryIdx].weight * 0.14) break;
        const double avgSat = bins[cand].sumSat / bins[cand].weight;
        const double score = avgSat * (0.65 + 0.35 * (bins[cand].weight / bins[primaryIdx].weight));
        if (score > bestAccentScore) {
            bestAccentScore = score;
            accentIdx = cand;
        }
    }
    float ah = ph, as = ps, al = pl;
    binColor(accentIdx).getHslF(&ah, &as, &al);
    if (ah < 0.0f) ah = ph;

    pal.deep = QColor::fromHslF(ph, qBound(0.16f, ps * 0.75f, 0.46f), qBound(0.08f, pl * 0.26f, 0.14f));
    pal.primary = QColor::fromHslF(ph, qBound(0.22f, ps * 0.85f, 0.60f), qBound(0.19f, pl * 0.54f, 0.31f));
    pal.secondary = QColor::fromHslF(sh, ss, sl);
    pal.accent = QColor::fromHslF(ah, qBound(0.58f, qMax(as, 0.62f), 0.92f), 0.64f);

    // Pick 2 vibrant companion hues from album art for the multi-layered One UI audio waveform
    auto wrapHue = [](float h) -> float {
        while (h < 0.0f) h += 1.0f;
        while (h >= 1.0f) h -= 1.0f;
        return h;
    };
    auto binDist = [](int a, int b) -> int {
        return qMin(qAbs(a - b), 18 - qAbs(a - b));
    };

    int wave2Idx = -1;
    for (int k = 0; k < 7; ++k) {
        const int cand = order[k];
        if (bins[cand].weight < bins[primaryIdx].weight * 0.08) break;
        if (binDist(cand, accentIdx) >= 2) {
            wave2Idx = cand;
            break;
        }
    }
    if (wave2Idx >= 0) {
        float w2h = ah, w2s = as, w2l = al;
        binColor(wave2Idx).getHslF(&w2h, &w2s, &w2l);
        if (w2h < 0.0f) w2h = wrapHue(ah + 0.16f);
        pal.wave2 = QColor::fromHslF(w2h, qBound(0.70f, qMax(w2s, 0.74f), 0.96f), 0.62f);
    } else {
        pal.wave2 = QColor::fromHslF(wrapHue(ah + 0.16f), 0.86f, 0.63f);
    }

    int wave3Idx = -1;
    for (int k = 0; k < 8; ++k) {
        const int cand = order[k];
        if (bins[cand].weight < bins[primaryIdx].weight * 0.05) break;
        if (binDist(cand, accentIdx) >= 2 && (wave2Idx < 0 || binDist(cand, wave2Idx) >= 2)) {
            wave3Idx = cand;
            break;
        }
    }
    if (wave3Idx >= 0) {
        float w3h = ah, w3s = as, w3l = al;
        binColor(wave3Idx).getHslF(&w3h, &w3s, &w3l);
        if (w3h < 0.0f) w3h = wrapHue(ah - 0.12f);
        pal.wave3 = QColor::fromHslF(w3h, qBound(0.68f, qMax(w3s, 0.72f), 0.94f), 0.72f);
    } else {
        pal.wave3 = QColor::fromHslF(wrapHue(ah - 0.12f), 0.82f, 0.73f);
    }

    return pal;
}

MediaLibrary::MediaLibrary(QObject *parent)
    : QObject(parent)
    , m_alive(std::make_shared<std::atomic<bool>>(true))
    , m_persistSeq(std::make_shared<std::atomic<uint64_t>>(0))
    , m_writeMutex(std::make_shared<QMutex>())
{
    if (initDatabase()) {
        seedDefaultFolders();
        reloadFoldersModel();
        reloadAllModels();
        reloadPlaylistsModel();
        reloadNetworkModel();
        rescan();
    }
}

MediaLibrary::~MediaLibrary()
{
    m_cancelScan.store(true);
    if (m_alive) m_alive->store(false);
    if (m_persistSeq) m_persistSeq->fetch_add(1);
    // Ensure any in-flight background WAL checkpoint finishes cleanly before closing DB
    QMutexLocker writeLock(m_writeMutex.get());
    if (m_db.isOpen()) {
        m_db.close();
    }
    const QString connName = m_db.connectionName();
    m_db = QSqlDatabase();
    if (!connName.isEmpty()) {
        QSqlDatabase::removeDatabase(connName);
    }
}

bool MediaLibrary::initDatabase()
{
    const QString dataDir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    QDir().mkpath(dataDir);
    m_dbPath = QDir(dataDir).filePath(QStringLiteral("library.db"));

    m_db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), QStringLiteral("mpv_desktop_main"));
    m_db.setDatabaseName(m_dbPath);
    if (!m_db.open()) {
        qWarning("MediaLibrary: Could not open SQLite database: %s",
                 qPrintable(m_db.lastError().text()));
        return false;
    }

    QSqlQuery q(m_db);
    q.exec(QStringLiteral("PRAGMA journal_mode=WAL"));
    q.exec(QStringLiteral("PRAGMA synchronous=NORMAL"));
    q.exec(QStringLiteral("PRAGMA busy_timeout=5000"));
    q.exec(QStringLiteral("PRAGMA foreign_keys=ON"));

    q.exec(QStringLiteral(
        "CREATE TABLE IF NOT EXISTS folders ("
        "  id INTEGER PRIMARY KEY AUTOINCREMENT,"
        "  path TEXT UNIQUE NOT NULL,"
        "  kind TEXT NOT NULL"
        ")"));

    q.exec(QStringLiteral(
        "CREATE TABLE IF NOT EXISTS media_items ("
        "  path TEXT PRIMARY KEY,"
        "  title TEXT NOT NULL,"
        "  file_name TEXT NOT NULL,"
        "  dir_path TEXT NOT NULL,"
        "  kind TEXT NOT NULL,"
        "  artist TEXT DEFAULT '',"
        "  album TEXT DEFAULT '',"
        "  genre TEXT DEFAULT '',"
        "  duration REAL DEFAULT 0,"
        "  width INTEGER DEFAULT 0,"
        "  height INTEGER DEFAULT 0,"
        "  file_size INTEGER DEFAULT 0,"
        "  mtime INTEGER DEFAULT 0,"
        "  last_position REAL DEFAULT 0,"
        "  last_played INTEGER DEFAULT 0,"
        "  play_count INTEGER DEFAULT 0,"
        "  liked INTEGER DEFAULT 0,"
        "  liked_at INTEGER DEFAULT 0,"
        "  added_at INTEGER DEFAULT 0,"
        "  probed INTEGER DEFAULT 0"
        ")"));

    q.exec(QStringLiteral(
        "CREATE TABLE IF NOT EXISTS app_meta ("
        "  k TEXT PRIMARY KEY,"
        "  v TEXT NOT NULL"
        ")"));

    // Migrate existing library.db schemas cleanly (add liked/liked_at columns & normalize old inflated play_counts once)
    {
        bool hasLiked = false;
        bool hasLikedAt = false;
        QSqlQuery pragma(m_db);
        if (pragma.exec(QStringLiteral("PRAGMA table_info(media_items)"))) {
            while (pragma.next()) {
                const QString col = pragma.value(1).toString();
                if (col == QStringLiteral("liked")) hasLiked = true;
                else if (col == QStringLiteral("liked_at")) hasLikedAt = true;
            }
        }
        if (!hasLiked) {
            q.exec(QStringLiteral("ALTER TABLE media_items ADD COLUMN liked INTEGER DEFAULT 0"));
        }
        if (!hasLikedAt) {
            q.exec(QStringLiteral("ALTER TABLE media_items ADD COLUMN liked_at INTEGER DEFAULT 0"));
        }

        QSqlQuery chk(m_db);
        chk.prepare(QStringLiteral("SELECT v FROM app_meta WHERE k = 'play_count_v2_normalized'"));
        if (!chk.exec() || !chk.next()) {
            // Prior versions incremented play_count on every 3s progress save; normalize previously played songs to 1.
            q.exec(QStringLiteral("UPDATE media_items SET play_count = CASE WHEN last_played > 0 THEN 1 ELSE 0 END WHERE kind = 'music' AND play_count > 1"));
            q.exec(QStringLiteral("UPDATE media_items SET play_count = 0 WHERE kind != 'music'"));
            QSqlQuery ins(m_db);
            ins.prepare(QStringLiteral("INSERT OR REPLACE INTO app_meta(k, v) VALUES('play_count_v2_normalized', '1')"));
            ins.exec();
        }
    }

    q.exec(QStringLiteral(
        "CREATE TABLE IF NOT EXISTS playlists ("
        "  id INTEGER PRIMARY KEY AUTOINCREMENT,"
        "  name TEXT UNIQUE NOT NULL,"
        "  created_at INTEGER NOT NULL"
        ")"));

    q.exec(QStringLiteral(
        "CREATE TABLE IF NOT EXISTS playlist_entries ("
        "  id INTEGER PRIMARY KEY AUTOINCREMENT,"
        "  playlist_id INTEGER NOT NULL,"
        "  path TEXT NOT NULL,"
        "  title TEXT NOT NULL,"
        "  position INTEGER NOT NULL DEFAULT 0,"
        "  FOREIGN KEY(playlist_id) REFERENCES playlists(id) ON DELETE CASCADE"
        ")"));

    q.exec(QStringLiteral(
        "CREATE TABLE IF NOT EXISTS network_history ("
        "  url TEXT PRIMARY KEY,"
        "  title TEXT NOT NULL,"
        "  last_played INTEGER NOT NULL"
        ")"));

    q.exec(QStringLiteral(
        "CREATE TABLE IF NOT EXISTS playback_states ("
        "  path TEXT PRIMARY KEY,"
        "  state_json TEXT NOT NULL,"
        "  updated_at INTEGER NOT NULL"
        ")"));

    q.exec(QStringLiteral("CREATE INDEX IF NOT EXISTS idx_media_kind ON media_items(kind)"));
    q.exec(QStringLiteral("CREATE INDEX IF NOT EXISTS idx_media_last_played ON media_items(last_played DESC)"));
    return true;
}

void MediaLibrary::seedDefaultFolders()
{
    QSqlQuery check(m_db);
    check.exec(QStringLiteral("SELECT COUNT(*) FROM folders"));
    if (check.next() && check.value(0).toInt() > 0) {
        return;
    }

    auto maybeAdd = [&](QStandardPaths::StandardLocation loc, const QString &kind) {
        const QString dir = QStandardPaths::writableLocation(loc);
        if (!dir.isEmpty() && QDir(dir).exists()) {
            QSqlQuery ins(m_db);
            ins.prepare(QStringLiteral("INSERT OR IGNORE INTO folders(path, kind) VALUES(?, ?)"));
            ins.addBindValue(QDir::cleanPath(dir));
            ins.addBindValue(kind);
            ins.exec();
        }
    };

    maybeAdd(QStandardPaths::MoviesLocation, QStringLiteral("video"));
    maybeAdd(QStandardPaths::MusicLocation, QStringLiteral("music"));
    maybeAdd(QStandardPaths::DownloadLocation, QStringLiteral("video"));
}

void MediaLibrary::setSearchQuery(const QString &q)
{
    if (m_searchQuery == q) return;
    m_searchQuery = q;
    emit searchQueryChanged();
    reloadAllModels();
}

void MediaLibrary::setVideoSort(const QString &sort)
{
    if (m_videoSort == sort) return;
    m_videoSort = sort;
    m_videoSortAsc = (sort == QStringLiteral("title"));
    emit sortChanged();
    reloadAllModels();
}

void MediaLibrary::setVideoSortAsc(bool asc)
{
    if (m_videoSortAsc == asc) return;
    m_videoSortAsc = asc;
    emit sortChanged();
    reloadAllModels();
}

void MediaLibrary::toggleVideoSort(const QString &column)
{
    if (m_videoSort == column) {
        m_videoSortAsc = !m_videoSortAsc;
    } else {
        m_videoSort = column;
        m_videoSortAsc = (column == QStringLiteral("title"));
    }
    emit sortChanged();
    reloadAllModels();
}

void MediaLibrary::setMusicSort(const QString &sort)
{
    if (m_musicSort == sort) return;
    m_musicSort = sort;
    emit sortChanged();
    reloadAllModels();
}

void MediaLibrary::setMusicSortAsc(bool asc)
{
    if (m_musicSortAsc == asc) return;
    m_musicSortAsc = asc;
    emit sortChanged();
    reloadAllModels();
}

void MediaLibrary::toggleMusicSort(const QString &column)
{
    if (m_musicSort == column) {
        m_musicSortAsc = !m_musicSortAsc;
    } else {
        m_musicSort = column;
        // Text columns default to A -> Z (ascending); numeric / boolean columns default to highest / liked first (descending)
        m_musicSortAsc = (column == QStringLiteral("title")
                       || column == QStringLiteral("artist")
                       || column == QStringLiteral("album"));
    }
    emit sortChanged();
    reloadAllModels();
}

void MediaLibrary::restoreSortPreferences(const QString &videoSort, bool videoAsc,
                                          const QString &musicSort, bool musicAsc)
{
    const QString cleanV = (videoSort == QStringLiteral("recent") || videoSort == QStringLiteral("duration")
                            || videoSort == QStringLiteral("size") || videoSort == QStringLiteral("resolution"))
        ? videoSort : QStringLiteral("title");
    const QString cleanM = (musicSort == QStringLiteral("artist") || musicSort == QStringLiteral("album")
                            || musicSort == QStringLiteral("plays") || musicSort == QStringLiteral("duration")
                            || musicSort == QStringLiteral("recent"))
        ? musicSort : QStringLiteral("title");
    if (m_videoSort == cleanV && m_videoSortAsc == videoAsc
        && m_musicSort == cleanM && m_musicSortAsc == musicAsc) {
        return;
    }
    m_videoSort = cleanV;
    m_videoSortAsc = videoAsc;
    m_musicSort = cleanM;
    m_musicSortAsc = musicAsc;
    reloadAllModels();
}

void MediaLibrary::addFolder(const QString &path, const QString &kind)
{
    const QString clean = normalizeLocalPath(path);
    if (clean.isEmpty() || !QDir(clean).exists()) return;

    QSqlQuery q(m_db);
    q.prepare(QStringLiteral("INSERT OR REPLACE INTO folders(path, kind) VALUES(?, ?)"));
    q.addBindValue(clean);
    q.addBindValue(kind == QStringLiteral("music") ? QStringLiteral("music") : QStringLiteral("video"));
    q.exec();

    reloadFoldersModel();
    rescan();
}

void MediaLibrary::removeFolder(const QString &path)
{
    const QString clean = normalizeLocalPath(path);
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral("DELETE FROM folders WHERE path = ?"));
    q.addBindValue(clean);
    q.exec();

    QSqlQuery prune(m_db);
    prune.prepare(QStringLiteral("DELETE FROM media_items WHERE (dir_path = ? OR dir_path LIKE ?) AND last_played = 0"));
    prune.addBindValue(clean);
    prune.addBindValue(clean + QStringLiteral("/%"));
    prune.exec();

    reloadFoldersModel();
    reloadAllModels();
}

QString MediaLibrary::cleanTitleFromFilename(const QString &fileName)
{
    QString base = QFileInfo(fileName).completeBaseName();
    base.replace(QLatin1Char('_'), QLatin1Char(' '));
    base.replace(QLatin1Char('.'), QLatin1Char(' '));
    return base.simplified();
}

MediaLibrary::ProbeResult MediaLibrary::probeFileMetadata(const QString &path)
{
    ProbeResult res;
    res.path = path;

    QProcess proc;
    RayhumTools::configureSilentProcess(proc);
    proc.start(RayhumTools::findTool(QStringLiteral("ffprobe")), {
        QStringLiteral("-v"), QStringLiteral("quiet"),
        QStringLiteral("-print_format"), QStringLiteral("json"),
        QStringLiteral("-show_format"),
        QStringLiteral("-show_streams"),
        path
    });
    if (!proc.waitForFinished(4000) || proc.exitCode() != 0) {
        return res;
    }

    const QJsonDocument doc = QJsonDocument::fromJson(proc.readAllStandardOutput());
    if (!doc.isObject()) return res;

    const QJsonObject root = doc.object();
    const QJsonObject fmt = root.value(QStringLiteral("format")).toObject();
    res.duration = fmt.value(QStringLiteral("duration")).toString().toDouble();

    const QJsonObject tags = fmt.value(QStringLiteral("tags")).toObject();
    const QJsonArray streams = root.value(QStringLiteral("streams")).toArray();
    QJsonObject audioStreamTags;
    for (const QJsonValue &sv : streams) {
        const QJsonObject s = sv.toObject();
        if (s.value(QStringLiteral("codec_type")).toString() == QStringLiteral("audio")) {
            audioStreamTags = s.value(QStringLiteral("tags")).toObject();
            break;
        }
    }
    auto findTag = [&](const QStringList &keys) -> QString {
        for (const QJsonObject &src : {tags, audioStreamTags}) {
            for (const QString &k : keys) {
                for (auto it = src.constBegin(); it != src.constEnd(); ++it) {
                    if (it.key().compare(k, Qt::CaseInsensitive) == 0) {
                        const QString v = it.value().toString().trimmed();
                        if (!v.isEmpty()) return v;
                    }
                }
            }
        }
        return {};
    };

    res.title = findTag({QStringLiteral("title")});
    res.artist = findTag({QStringLiteral("artist"), QStringLiteral("album_artist"), QStringLiteral("performer")});
    res.album = findTag({QStringLiteral("album")});
    res.genre = findTag({QStringLiteral("genre")});

    for (const QJsonValue &sv : streams) {
        const QJsonObject s = sv.toObject();
        if (s.value(QStringLiteral("codec_type")).toString() == QStringLiteral("video")) {
            int w = s.value(QStringLiteral("width")).toInt();
            int h = s.value(QStringLiteral("height")).toInt();
            if (w > 0 && h > 0) {
                res.width = w;
                res.height = h;
                break;
            }
        }
    }
    return res;
}

void MediaLibrary::rescan()
{
    if (m_scanning.exchange(true)) return;
    emit scanningChanged();

    QList<QPair<QString, QString>> folders;
    {
        QSqlQuery q(m_db);
        q.exec(QStringLiteral("SELECT path, kind FROM folders"));
        while (q.next()) {
            folders.append({q.value(0).toString(), q.value(1).toString()});
        }
    }

    const QString dbPath = m_dbPath;
    auto future = QtConcurrent::run([this, folders, dbPath]() {
        const QString connName = QStringLiteral("mpv_desktop_scanner");
        {
            QSqlDatabase sdb = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), connName);
            sdb.setDatabaseName(dbPath);
            if (!sdb.open()) {
                m_scanning.store(false);
                QMetaObject::invokeMethod(this, &MediaLibrary::scanningChanged, Qt::QueuedConnection);
                return;
            }

            QSqlQuery pragma(sdb);
            pragma.exec(QStringLiteral("PRAGMA busy_timeout=5000"));

            const qint64 now = QDateTime::currentSecsSinceEpoch();
            QStringList unprobedPaths;

            sdb.transaction();
            QSqlQuery upsert(sdb);
            upsert.prepare(QStringLiteral(
                "INSERT INTO media_items(path, title, file_name, dir_path, kind, file_size, mtime, added_at) "
                "VALUES(?, ?, ?, ?, ?, ?, ?, ?) "
                "ON CONFLICT(path) DO UPDATE SET "
                "  file_size = excluded.file_size, "
                "  mtime = excluded.mtime, "
                "  probed = CASE WHEN media_items.mtime != excluded.mtime THEN 0 ELSE media_items.probed END"
            ));

            for (const auto &entry : folders) {
                if (m_cancelScan.load()) break;
                const QString &rootPath = entry.first;
                const QString &folderKind = entry.second;
                if (!QDir(rootPath).exists()) continue;

                QDirIterator it(rootPath, QDir::Files | QDir::Readable, QDirIterator::Subdirectories);
                while (it.hasNext() && !m_cancelScan.load()) {
                    const QString filePath = QDir::cleanPath(it.next());
                    if (isIgnoredMediaPath(filePath)) continue;
                    const QFileInfo fi(filePath);
                    if (fi.fileName().startsWith(QLatin1Char('.'))) continue;

                    const QString ext = fi.suffix().toLower();
                    QString itemKind;
                    if (kVideoExts.contains(ext)) {
                        if (isLikelyNonVideoTs(fi)) continue;
                        itemKind = QStringLiteral("video");
                    } else if (kAudioExts.contains(ext)) {
                        itemKind = QStringLiteral("music");
                    } else {
                        continue;
                    }
                    // Keep music folders focused on audio unless files match
                    if (folderKind == QStringLiteral("music") && itemKind != QStringLiteral("music")) {
                        continue;
                    }

                    upsert.addBindValue(filePath);
                    upsert.addBindValue(cleanTitleFromFilename(fi.fileName()));
                    upsert.addBindValue(fi.fileName());
                    upsert.addBindValue(QDir::cleanPath(fi.absolutePath()));
                    upsert.addBindValue(itemKind);
                    upsert.addBindValue(fi.size());
                    upsert.addBindValue(fi.lastModified().toSecsSinceEpoch());
                    upsert.addBindValue(now);
                    upsert.exec();
                }
            }
            sdb.commit();

            // Remove deleted files and previously indexed non-video .ts / build artifacts from DB
            {
                QSqlQuery checkAll(sdb);
                checkAll.exec(QStringLiteral("SELECT path FROM media_items"));
                QStringList missing;
                while (checkAll.next()) {
                    const QString p = checkAll.value(0).toString();
                    if (!p.contains(QStringLiteral("://"))) {
                        const QFileInfo fi(p);
                        if (!fi.exists() || isIgnoredMediaPath(p) || isLikelyNonVideoTs(fi)) {
                            missing.append(p);
                        }
                    }
                }
                if (!missing.isEmpty()) {
                    sdb.transaction();
                    QSqlQuery del(sdb);
                    del.prepare(QStringLiteral("DELETE FROM media_items WHERE path = ?"));
                    for (const QString &p : missing) {
                        del.addBindValue(p);
                        del.exec();
                    }
                    sdb.commit();
                }
            }

            // Refresh UI immediately with newly discovered files
            QMetaObject::invokeMethod(this, &MediaLibrary::reloadAllModels, Qt::QueuedConnection);

            // Probe metadata for items not yet probed
            {
                QSqlQuery qUnprobed(sdb);
                qUnprobed.exec(QStringLiteral("SELECT path FROM media_items WHERE probed = 0 LIMIT 250"));
                while (qUnprobed.next()) {
                    unprobedPaths.append(qUnprobed.value(0).toString());
                }
            }

            QSqlQuery updateMeta(sdb);
            updateMeta.prepare(QStringLiteral(
                "UPDATE media_items SET "
                "  title = CASE WHEN ? != '' THEN ? ELSE title END, "
                "  artist = ?, album = ?, genre = ?, duration = ?, width = ?, height = ?, probed = 1 "
                "WHERE path = ?"
            ));

            int batchCount = 0;
            for (const QString &p : unprobedPaths) {
                if (m_cancelScan.load()) break;
                const ProbeResult pr = probeFileMetadata(p);
                updateMeta.addBindValue(pr.title);
                updateMeta.addBindValue(pr.title);
                updateMeta.addBindValue(pr.artist);
                updateMeta.addBindValue(pr.album);
                updateMeta.addBindValue(pr.genre);
                updateMeta.addBindValue(pr.duration);
                updateMeta.addBindValue(pr.width);
                updateMeta.addBindValue(pr.height);
                updateMeta.addBindValue(p);
                updateMeta.exec();

                if (++batchCount % 12 == 0) {
                    QMetaObject::invokeMethod(this, &MediaLibrary::reloadAllModels, Qt::QueuedConnection);
                }
            }

            sdb.close();
        }
        QSqlDatabase::removeDatabase(connName);

        m_scanning.store(false);
        QMetaObject::invokeMethod(this, [this]() {
            reloadAllModels();
            emit scanningChanged();
        }, Qt::QueuedConnection);
    });
    Q_UNUSED(future);
}

void MediaLibrary::recordProgress(const QString &path, const QString &title,
                                  double position, double duration, bool isVideo)
{
    if (path.isEmpty()) return;

    if (path.contains(QStringLiteral("://")) && !path.startsWith(QStringLiteral("file://"))) {
        recordNetworkStream(path, title);
        return;
    }

    const QString clean = normalizeLocalPath(path);
    const QFileInfo fi(clean);
    const qint64 now = QDateTime::currentSecsSinceEpoch();
    const QString kind = isVideo ? QStringLiteral("video")
                                 : (isAudioFile(clean) ? QStringLiteral("music") : QStringLiteral("video"));
    const QString displayTitle = !title.isEmpty() ? title : cleanTitleFromFilename(fi.fileName());

    m_persistSeq->fetch_add(1);
    {
        QMutexLocker writeLock(m_writeMutex.get());
        QSqlQuery q(m_db);
        q.prepare(QStringLiteral(
            "INSERT INTO media_items(path, title, file_name, dir_path, kind, duration, file_size, mtime, last_position, last_played, play_count, added_at) "
            "VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?) "
            "ON CONFLICT(path) DO UPDATE SET "
            "  title = CASE WHEN media_items.title = '' THEN excluded.title ELSE media_items.title END, "
            "  duration = CASE WHEN excluded.duration > 0 THEN excluded.duration ELSE media_items.duration END, "
            "  last_position = excluded.last_position, "
            "  last_played = excluded.last_played"
        ));
        q.addBindValue(clean);
        q.addBindValue(displayTitle);
        q.addBindValue(fi.fileName());
        q.addBindValue(QDir::cleanPath(fi.absolutePath()));
        q.addBindValue(kind);
        q.addBindValue(duration);
        q.addBindValue(fi.exists() ? fi.size() : 0);
        q.addBindValue(fi.exists() ? fi.lastModified().toSecsSinceEpoch() : 0);
        q.addBindValue(position);
        q.addBindValue(now);
        q.addBindValue(now);
        q.exec();
    }

    // Update in-memory index immediately without triggering a full-library QML rebuild during playback
    auto it = m_mediaIndex.find(clean);
    if (it != m_mediaIndex.end()) {
        const double dur = duration > 0.0 ? duration : it.value().value(QStringLiteral("duration")).toDouble();
        it.value().insert(QStringLiteral("lastPosition"), position);
        it.value().insert(QStringLiteral("lastPositionText"), MpvController::formatTime(position));
        it.value().insert(QStringLiteral("progress"), (dur > 1.0 && position > 0.0) ? qBound(0.0, position / dur, 1.0) : 0.0);
        it.value().insert(QStringLiteral("lastPlayed"), now);
    }
    m_modelsDirty = true;
}

void MediaLibrary::saveProgressCheckpointAsync(const QString &path, const QString &title,
                                               double position, double duration, bool isVideo,
                                               const QVariantMap &state)
{
    if (path.isEmpty() || m_dbPath.isEmpty()) return;

    const bool isNetwork = path.contains(QStringLiteral("://")) && !path.startsWith(QStringLiteral("file://"));
    const QString key = normalizeMediaKey(path);
    if (key.isEmpty()) return;

    const qint64 now = QDateTime::currentSecsSinceEpoch();
    const QByteArray stateJson = state.isEmpty()
        ? QByteArray()
        : QJsonDocument::fromVariant(state).toJson(QJsonDocument::Compact);

    QString fileName;
    QString dirPath;
    QString kind;
    QString displayTitle = title;
    qint64 fileSize = 0;
    qint64 mtime = 0;

    if (!isNetwork) {
        const QFileInfo fi(key);
        fileName = fi.fileName();
        dirPath = QDir::cleanPath(fi.absolutePath());
        kind = isVideo ? QStringLiteral("video")
                       : (isAudioFile(key) ? QStringLiteral("music") : QStringLiteral("video"));
        if (displayTitle.isEmpty()) displayTitle = cleanTitleFromFilename(fileName);
        if (fi.exists()) {
            fileSize = fi.size();
            mtime = fi.lastModified().toSecsSinceEpoch();
        }

        auto it = m_mediaIndex.find(key);
        if (it != m_mediaIndex.end()) {
            const double dur = duration > 0.0 ? duration : it.value().value(QStringLiteral("duration")).toDouble();
            it.value().insert(QStringLiteral("lastPosition"), position);
            it.value().insert(QStringLiteral("lastPositionText"), MpvController::formatTime(position));
            it.value().insert(QStringLiteral("progress"), (dur > 1.0 && position > 0.0) ? qBound(0.0, position / dur, 1.0) : 0.0);
            it.value().insert(QStringLiteral("lastPlayed"), now);
        }
        m_modelsDirty = true;
    }

    const uint64_t mySeq = m_persistSeq->fetch_add(1) + 1;
    const QString dbPath = m_dbPath;
    auto alive = m_alive;
    auto seqPtr = m_persistSeq;
    auto mtx = m_writeMutex;

    auto future = QtConcurrent::run([=]() {
        QMutexLocker lock(mtx.get());
        if (!alive->load() || seqPtr->load() != mySeq) return;

        const QString connName = QStringLiteral("mpv_desktop_ckpt_%1").arg(mySeq);
        {
            QSqlDatabase wdb = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), connName);
            wdb.setDatabaseName(dbPath);
            if (wdb.open()) {
                QSqlQuery pragma(wdb);
                pragma.exec(QStringLiteral("PRAGMA journal_mode=WAL"));
                pragma.exec(QStringLiteral("PRAGMA synchronous=NORMAL"));
                pragma.exec(QStringLiteral("PRAGMA busy_timeout=2000"));

                wdb.transaction();
                if (!isNetwork && duration > 1.0 && position > 0.5) {
                    QSqlQuery q(wdb);
                    q.prepare(QStringLiteral(
                        "INSERT INTO media_items(path, title, file_name, dir_path, kind, duration, file_size, mtime, last_position, last_played, play_count, added_at) "
                        "VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?) "
                        "ON CONFLICT(path) DO UPDATE SET "
                        "  title = CASE WHEN media_items.title = '' THEN excluded.title ELSE media_items.title END, "
                        "  duration = CASE WHEN excluded.duration > 0 THEN excluded.duration ELSE media_items.duration END, "
                        "  last_position = excluded.last_position, "
                        "  last_played = excluded.last_played"
                    ));
                    q.addBindValue(key);
                    q.addBindValue(displayTitle);
                    q.addBindValue(fileName);
                    q.addBindValue(dirPath);
                    q.addBindValue(kind);
                    q.addBindValue(duration);
                    q.addBindValue(fileSize);
                    q.addBindValue(mtime);
                    q.addBindValue(position);
                    q.addBindValue(now);
                    q.addBindValue(now);
                    q.exec();
                }
                if (!stateJson.isEmpty()) {
                    QSqlQuery sq(wdb);
                    sq.prepare(QStringLiteral(
                        "INSERT INTO playback_states(path, state_json, updated_at) VALUES(?, ?, ?) "
                        "ON CONFLICT(path) DO UPDATE SET state_json = excluded.state_json, updated_at = excluded.updated_at"
                    ));
                    sq.addBindValue(key);
                    sq.addBindValue(QString::fromUtf8(stateJson));
                    sq.addBindValue(now);
                    sq.exec();
                }
                wdb.commit();
                wdb.close();
            }
        }
        QSqlDatabase::removeDatabase(connName);
    });
    Q_UNUSED(future);
}

void MediaLibrary::refreshLibraryModelsIfDirty()
{
    if (!m_modelsDirty) return;
    reloadAllModels();
}

void MediaLibrary::incrementPlayCount(const QString &path)
{
    if (!m_db.isOpen() || path.isEmpty()) return;
    if (path.contains(QStringLiteral("://")) && !path.startsWith(QStringLiteral("file://"))) return;

    const QString clean = normalizeLocalPath(path);
    if (!isAudioFile(clean)) return;

    const QFileInfo fi(clean);
    const qint64 now = QDateTime::currentSecsSinceEpoch();

    QSqlQuery q(m_db);
    q.prepare(QStringLiteral(
        "INSERT INTO media_items(path, title, file_name, dir_path, kind, file_size, mtime, last_played, play_count, added_at) "
        "VALUES(?, ?, ?, ?, 'music', ?, ?, ?, 1, ?) "
        "ON CONFLICT(path) DO UPDATE SET "
        "  play_count = COALESCE(media_items.play_count, 0) + 1, "
        "  last_played = excluded.last_played"
    ));
    q.addBindValue(clean);
    q.addBindValue(cleanTitleFromFilename(fi.fileName()));
    q.addBindValue(fi.fileName());
    q.addBindValue(QDir::cleanPath(fi.absolutePath()));
    q.addBindValue(fi.exists() ? fi.size() : 0);
    q.addBindValue(fi.exists() ? fi.lastModified().toSecsSinceEpoch() : 0);
    q.addBindValue(now);
    q.addBindValue(now);
    if (q.exec()) {
        ++m_statsRevision;
        reloadAllModels();
        emit statsRevisionChanged();
    }
}

bool MediaLibrary::toggleLike(const QString &path)
{
    if (!m_db.isOpen() || path.isEmpty()) return false;
    if (path.contains(QStringLiteral("://")) && !path.startsWith(QStringLiteral("file://"))) return false;

    const QString clean = normalizeLocalPath(path);
    if (!isAudioFile(clean)) return false;

    const bool currentlyLiked = isLiked(clean);
    const bool nextLiked = !currentlyLiked;
    const QFileInfo fi(clean);
    const qint64 now = QDateTime::currentSecsSinceEpoch();

    QSqlQuery q(m_db);
    q.prepare(QStringLiteral(
        "INSERT INTO media_items(path, title, file_name, dir_path, kind, file_size, mtime, liked, liked_at, added_at) "
        "VALUES(?, ?, ?, ?, 'music', ?, ?, ?, ?, ?) "
        "ON CONFLICT(path) DO UPDATE SET "
        "  liked = excluded.liked, "
        "  liked_at = excluded.liked_at"
    ));
    q.addBindValue(clean);
    q.addBindValue(cleanTitleFromFilename(fi.fileName()));
    q.addBindValue(fi.fileName());
    q.addBindValue(QDir::cleanPath(fi.absolutePath()));
    q.addBindValue(fi.exists() ? fi.size() : 0);
    q.addBindValue(fi.exists() ? fi.lastModified().toSecsSinceEpoch() : 0);
    q.addBindValue(nextLiked ? 1 : 0);
    q.addBindValue(nextLiked ? now : 0);
    q.addBindValue(now);
    if (q.exec()) {
        ++m_statsRevision;
        reloadAllModels();
        emit statsRevisionChanged();
    }
    return nextLiked;
}

bool MediaLibrary::isLiked(const QString &path) const
{
    const QString key = normalizeMediaKey(path);
    if (key.isEmpty()) return false;
    auto it = m_mediaIndex.constFind(key);
    if (it != m_mediaIndex.constEnd()) {
        return it.value().value(QStringLiteral("liked")).toBool();
    }
    return false;
}

int MediaLibrary::playCountFor(const QString &path) const
{
    const QString key = normalizeMediaKey(path);
    if (key.isEmpty()) return 0;
    auto it = m_mediaIndex.constFind(key);
    if (it != m_mediaIndex.constEnd()) {
        return it.value().value(QStringLiteral("playCount")).toInt();
    }
    return 0;
}

void MediaLibrary::savePlaybackState(const QString &path, const QVariantMap &state)
{
    if (!m_db.isOpen() || state.isEmpty()) return;
    const QString key = normalizeMediaKey(path);
    if (key.isEmpty()) return;

    const QByteArray json = QJsonDocument::fromVariant(state).toJson(QJsonDocument::Compact);
    if (json.isEmpty()) return;

    m_persistSeq->fetch_add(1);
    QMutexLocker writeLock(m_writeMutex.get());
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral(
        "INSERT INTO playback_states(path, state_json, updated_at) VALUES(?, ?, ?) "
        "ON CONFLICT(path) DO UPDATE SET state_json = excluded.state_json, updated_at = excluded.updated_at"
    ));
    q.addBindValue(key);
    q.addBindValue(QString::fromUtf8(json));
    q.addBindValue(QDateTime::currentSecsSinceEpoch());
    q.exec();
}

QVariantMap MediaLibrary::playbackStateFor(const QString &path) const
{
    if (!m_db.isOpen()) return {};
    const QString key = normalizeMediaKey(path);
    if (key.isEmpty()) return {};

    QVariantMap state;
    {
        QSqlQuery q(m_db);
        q.prepare(QStringLiteral("SELECT state_json FROM playback_states WHERE path = ?"));
        q.addBindValue(key);
        if (q.exec() && q.next()) {
            const QJsonDocument doc = QJsonDocument::fromJson(q.value(0).toString().toUtf8());
            if (doc.isObject()) {
                state = doc.object().toVariantMap();
            }
        }
    }

    // Backfill position/duration from media_items for items watched before playback_states existed
    if (!state.contains(QStringLiteral("position")) || !state.contains(QStringLiteral("duration"))) {
        QSqlQuery q(m_db);
        q.prepare(QStringLiteral("SELECT last_position, duration, kind FROM media_items WHERE path = ?"));
        q.addBindValue(key);
        if (q.exec() && q.next()) {
            const double pos = q.value(0).toDouble();
            const double dur = q.value(1).toDouble();
            if (pos > 0.0 && dur > 0.0) {
                if (!state.contains(QStringLiteral("position"))) state.insert(QStringLiteral("position"), pos);
                if (!state.contains(QStringLiteral("duration"))) state.insert(QStringLiteral("duration"), dur);
                if (!state.contains(QStringLiteral("isVideo"))) {
                    state.insert(QStringLiteral("isVideo"), q.value(2).toString() == QStringLiteral("video"));
                }
            }
        }
    }

    return state;
}

void MediaLibrary::saveSessionQueue(const QStringList &paths, int currentIndex, bool shuffled, const QString &loopMode)
{
    if (!m_db.isOpen()) return;
    if (paths.isEmpty()) {
        QSqlQuery del(m_db);
        del.exec(QStringLiteral("DELETE FROM playback_states WHERE path = '__session_queue__'"));
        return;
    }

    QStringList normalized;
    normalized.reserve(paths.size());
    for (const QString &p : paths) {
        const QString k = normalizeMediaKey(p);
        if (!k.isEmpty()) normalized.append(k);
    }
    if (normalized.isEmpty()) return;

    const QVariantMap payload{
        {QStringLiteral("paths"), normalized},
        {QStringLiteral("currentIndex"), qBound(0, currentIndex, normalized.size() - 1)},
        {QStringLiteral("shuffled"), shuffled},
        {QStringLiteral("loopMode"), loopMode.isEmpty() ? QStringLiteral("off") : loopMode},
    };
    const QByteArray json = QJsonDocument::fromVariant(payload).toJson(QJsonDocument::Compact);

    QSqlQuery q(m_db);
    q.prepare(QStringLiteral(
        "INSERT INTO playback_states(path, state_json, updated_at) VALUES('__session_queue__', ?, ?) "
        "ON CONFLICT(path) DO UPDATE SET state_json = excluded.state_json, updated_at = excluded.updated_at"
    ));
    q.addBindValue(QString::fromUtf8(json));
    q.addBindValue(QDateTime::currentSecsSinceEpoch());
    q.exec();
}

QVariantMap MediaLibrary::savedSessionQueue() const
{
    if (!m_db.isOpen()) return {};
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral("SELECT state_json FROM playback_states WHERE path = '__session_queue__'"));
    if (q.exec() && q.next()) {
        const QJsonDocument doc = QJsonDocument::fromJson(q.value(0).toString().toUtf8());
        if (doc.isObject()) {
            return doc.object().toVariantMap();
        }
    }
    return {};
}

double MediaLibrary::savedPositionFor(const QString &path) const
{
    if (!m_db.isOpen()) return 0.0;
    const QString key = normalizeMediaKey(path);
    if (key.isEmpty()) return 0.0;

    // Check playback_states first (works for both local files and network streams)
    const QVariantMap state = playbackStateFor(key);
    if (state.contains(QStringLiteral("position")) && state.contains(QStringLiteral("duration"))) {
        const double pos = state.value(QStringLiteral("position")).toDouble();
        const double dur = state.value(QStringLiteral("duration")).toDouble();
        if (dur > 10.0 && pos > 3.0 && pos < dur * 0.96) {
            return pos;
        }
        return 0.0;
    }

    QSqlQuery q(m_db);
    q.prepare(QStringLiteral("SELECT last_position, duration FROM media_items WHERE path = ?"));
    q.addBindValue(key);
    if (q.exec() && q.next()) {
        double pos = q.value(0).toDouble();
        double dur = q.value(1).toDouble();
        if (dur > 10.0 && pos > 3.0 && pos < dur * 0.96) {
            return pos;
        }
    }
    return 0.0;
}

void MediaLibrary::removeFromRecent(const QString &path)
{
    const QString key = normalizeMediaKey(path);
    m_persistSeq->fetch_add(1);
    {
        QMutexLocker writeLock(m_writeMutex.get());
        QSqlQuery q(m_db);
        q.prepare(QStringLiteral("UPDATE media_items SET last_played = 0, last_position = 0 WHERE path = ?"));
        q.addBindValue(key);
        q.exec();

        QSqlQuery del(m_db);
        del.prepare(QStringLiteral("DELETE FROM playback_states WHERE path = ?"));
        del.addBindValue(key);
        del.exec();
    }

    reloadAllModels();
}

void MediaLibrary::resetProgress(const QString &path)
{
    removeFromRecent(path);
}

QVariantMap MediaLibrary::deleteMediaFile(const QString &path, bool permanent)
{
    const QString trimmed = path.trimmed();
    if (trimmed.isEmpty()) {
        return {
            {QStringLiteral("ok"), false},
            {QStringLiteral("trashed"), false},
            {QStringLiteral("canDeletePermanently"), false},
            {QStringLiteral("error"), QStringLiteral("Invalid file path.")},
        };
    }
    if (trimmed.contains(QStringLiteral("://")) && !trimmed.startsWith(QStringLiteral("file://"))) {
        return {
            {QStringLiteral("ok"), false},
            {QStringLiteral("trashed"), false},
            {QStringLiteral("canDeletePermanently"), false},
            {QStringLiteral("error"), QStringLiteral("Network streams cannot be deleted from disk.")},
        };
    }

    const QString clean = normalizeLocalPath(trimmed);
    const QFileInfo fi(clean);
    const bool existed = fi.exists();
    bool trashed = false;

    if (existed) {
        if (fi.isDir()) {
            return {
                {QStringLiteral("ok"), false},
                {QStringLiteral("trashed"), false},
                {QStringLiteral("canDeletePermanently"), false},
                {QStringLiteral("error"), QStringLiteral("Folders cannot be deleted from this menu.")},
            };
        }
        if (permanent) {
            QFile f(clean);
            if (!f.remove() && QFileInfo::exists(clean)) {
                const QString err = f.errorString().isEmpty()
                    ? QStringLiteral("Permission denied or file is locked.")
                    : f.errorString();
                return {
                    {QStringLiteral("ok"), false},
                    {QStringLiteral("trashed"), false},
                    {QStringLiteral("canDeletePermanently"), false},
                    {QStringLiteral("error"), err},
                };
            }
        } else {
            if (QFile::moveToTrash(clean)) {
                trashed = true;
            } else if (QFileInfo::exists(clean)) {
                return {
                    {QStringLiteral("ok"), false},
                    {QStringLiteral("trashed"), false},
                    {QStringLiteral("canDeletePermanently"), true},
                    {QStringLiteral("error"), QStringLiteral("Could not move file to Trash. Enable \"Delete permanently\" to remove it.")},
                };
            }
        }
    }

    if (m_db.isOpen()) {
        m_persistSeq->fetch_add(1);
        QMutexLocker writeLock(m_writeMutex.get());
        QSqlQuery delItem(m_db);
        delItem.prepare(QStringLiteral("DELETE FROM media_items WHERE path = ?"));
        delItem.addBindValue(clean);
        delItem.exec();

        QSqlQuery delState(m_db);
        delState.prepare(QStringLiteral("DELETE FROM playback_states WHERE path = ?"));
        delState.addBindValue(clean);
        delState.exec();

        QSqlQuery delPl(m_db);
        delPl.prepare(QStringLiteral("DELETE FROM playlist_entries WHERE path = ?"));
        delPl.addBindValue(clean);
        delPl.exec();

        // Scrub deleted path from saved session queue if present
        const QVariantMap sq = savedSessionQueue();
        const QStringList oldPaths = sq.value(QStringLiteral("paths")).toStringList();
        if (!oldPaths.isEmpty()) {
            QStringList kept;
            kept.reserve(oldPaths.size());
            const int oldIdx = sq.value(QStringLiteral("currentIndex"), 0).toInt();
            int newIdx = 0;
            bool changed = false;
            for (int i = 0; i < oldPaths.size(); ++i) {
                if (normalizeMediaKey(oldPaths[i]) == clean) {
                    changed = true;
                    continue;
                }
                if (i == oldIdx) newIdx = kept.size();
                kept.append(oldPaths[i]);
            }
            if (changed) {
                saveSessionQueue(kept,
                                 kept.isEmpty() ? 0 : qBound(0, newIdx, kept.size() - 1),
                                 sq.value(QStringLiteral("shuffled")).toBool(),
                                 sq.value(QStringLiteral("loopMode"), QStringLiteral("off")).toString());
            }
        }
    }

    ++m_statsRevision;
    reloadAllModels();
    reloadPlaylistsModel();
    emit statsRevisionChanged();

    return {
        {QStringLiteral("ok"), true},
        {QStringLiteral("trashed"), trashed},
        {QStringLiteral("fileMissing"), !existed},
        {QStringLiteral("error"), QString()},
    };
}

void MediaLibrary::revealInFileManager(const QString &path) const
{
    const QString clean = normalizeLocalPath(path);
    if (clean.isEmpty()) return;
    const QFileInfo fi(clean);
    if (!fi.exists()) return;

#ifdef Q_OS_WIN
    if (fi.isFile()) {
        QProcess::startDetached(QStringLiteral("explorer.exe"),
                                {QStringLiteral("/select,"), QDir::toNativeSeparators(fi.absoluteFilePath())});
        return;
    }
#elif defined(MPV_HAS_MPRIS)
    if (fi.isFile()) {
        QDBusConnection bus = QDBusConnection::sessionBus();
        if (bus.isConnected()) {
            QDBusMessage msg = QDBusMessage::createMethodCall(
                QStringLiteral("org.freedesktop.FileManager1"),
                QStringLiteral("/org/freedesktop/FileManager1"),
                QStringLiteral("org.freedesktop.FileManager1"),
                QStringLiteral("ShowItems"));
            const QStringList uris = { QUrl::fromLocalFile(fi.absoluteFilePath()).toString() };
            msg << uris << QString();
            if (bus.send(msg)) return;
        }
    }
#endif
    const QString dirToOpen = fi.isDir() ? fi.absoluteFilePath() : fi.absolutePath();
    QDesktopServices::openUrl(QUrl::fromLocalFile(dirToOpen));
}

void MediaLibrary::copyTextToClipboard(const QString &text) const
{
    if (auto *cb = QGuiApplication::clipboard()) {
        cb->setText(text);
    }
}

void MediaLibrary::clearHistory()
{
    QSqlQuery q(m_db);
    q.exec(QStringLiteral("UPDATE media_items SET last_played = 0, last_position = 0"));
    q.exec(QStringLiteral("DELETE FROM network_history"));
    q.exec(QStringLiteral("DELETE FROM playback_states"));
    reloadAllModels();
    reloadNetworkModel();
}

void MediaLibrary::recordNetworkStream(const QString &url, const QString &title)
{
    const QString trimmed = url.trimmed();
    if (trimmed.isEmpty()) return;
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral(
        "INSERT INTO network_history(url, title, last_played) VALUES(?, ?, ?) "
        "ON CONFLICT(url) DO UPDATE SET "
        "  title = CASE WHEN excluded.title != '' THEN excluded.title ELSE network_history.title END, "
        "  last_played = excluded.last_played"
    ));
    q.addBindValue(trimmed);
    q.addBindValue(title.isEmpty() ? trimmed : title);
    q.addBindValue(QDateTime::currentSecsSinceEpoch());
    q.exec();
    reloadNetworkModel();
}

void MediaLibrary::removeNetworkStream(const QString &url)
{
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral("DELETE FROM network_history WHERE url = ?"));
    q.addBindValue(url);
    q.exec();

    QSqlQuery del(m_db);
    del.prepare(QStringLiteral("DELETE FROM playback_states WHERE path = ?"));
    del.addBindValue(url.trimmed());
    del.exec();

    reloadNetworkModel();
}

int MediaLibrary::createPlaylist(const QString &name)
{
    const QString trimmed = name.trimmed();
    if (trimmed.isEmpty()) return -1;
    // "Liked Songs" is reserved for the automatic system playlist
    if (trimmed.compare(QStringLiteral("Liked Songs"), Qt::CaseInsensitive) == 0) {
        return -1;
    }
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral("INSERT OR IGNORE INTO playlists(name, created_at) VALUES(?, ?)"));
    q.addBindValue(trimmed);
    q.addBindValue(QDateTime::currentSecsSinceEpoch());
    q.exec();

    QSqlQuery idQ(m_db);
    idQ.prepare(QStringLiteral("SELECT id FROM playlists WHERE name = ?"));
    idQ.addBindValue(trimmed);
    int id = -1;
    if (idQ.exec() && idQ.next()) {
        id = idQ.value(0).toInt();
    }
    reloadPlaylistsModel();
    return id;
}

void MediaLibrary::deletePlaylist(int playlistId)
{
    // System playlists (such as Liked Songs) cannot be deleted
    if (playlistId <= 0 || playlistId == kLikedSongsPlaylistId) return;
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral("DELETE FROM playlists WHERE id = ?"));
    q.addBindValue(playlistId);
    q.exec();
    reloadPlaylistsModel();
}

void MediaLibrary::addToPlaylist(int playlistId, const QString &path, const QString &title)
{
    if (playlistId <= 0 || path.isEmpty()) return;
    QSqlQuery maxQ(m_db);
    maxQ.prepare(QStringLiteral("SELECT COALESCE(MAX(position), -1) + 1 FROM playlist_entries WHERE playlist_id = ?"));
    maxQ.addBindValue(playlistId);
    int nextPos = 0;
    if (maxQ.exec() && maxQ.next()) nextPos = maxQ.value(0).toInt();

    QSqlQuery q(m_db);
    q.prepare(QStringLiteral("INSERT INTO playlist_entries(playlist_id, path, title, position) VALUES(?, ?, ?, ?)"));
    q.addBindValue(playlistId);
    q.addBindValue(normalizeLocalPath(path));
    q.addBindValue(title.isEmpty() ? cleanTitleFromFilename(QFileInfo(path).fileName()) : title);
    q.addBindValue(nextPos);
    q.exec();
    reloadPlaylistsModel();
}

void MediaLibrary::removeFromPlaylist(int entryId)
{
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral("DELETE FROM playlist_entries WHERE id = ?"));
    q.addBindValue(entryId);
    q.exec();
    reloadPlaylistsModel();
}

QVariantList MediaLibrary::getPlaylistEntries(int playlistId) const
{
    QVariantList list;
    if (playlistId == kLikedSongsPlaylistId) {
        QSqlQuery q(m_db);
        q.exec(QStringLiteral(
            "SELECT path, title, COALESCE(artist, ''), COALESCE(album, ''), "
            "       COALESCE(duration, 0), COALESCE(play_count, 0) "
            "FROM media_items "
            "WHERE kind = 'music' AND COALESCE(liked, 0) = 1 "
            "ORDER BY COALESCE(liked_at, 0) DESC, title COLLATE NOCASE ASC"
        ));
        while (q.next()) {
            const QString path = q.value(0).toString();
            const double dur = q.value(4).toDouble();
            list.append(QVariantMap{
                {QStringLiteral("id"), 0},
                {QStringLiteral("path"), path},
                {QStringLiteral("title"), q.value(1).toString()},
                {QStringLiteral("artist"), q.value(2).toString()},
                {QStringLiteral("album"), q.value(3).toString()},
                {QStringLiteral("durationText"), dur > 0 ? MpvController::formatTime(dur) : QString()},
                {QStringLiteral("playCount"), q.value(5).toInt()},
                {QStringLiteral("liked"), true},
                {QStringLiteral("isLikedEntry"), true},
                {QStringLiteral("thumbUrl"), thumbUrl(path)},
            });
        }
        return list;
    }

    if (playlistId <= 0) return list;

    QSqlQuery q(m_db);
    q.prepare(QStringLiteral(
        "SELECT e.id, e.path, e.title, COALESCE(m.duration, 0), "
        "       COALESCE(m.artist, ''), COALESCE(m.album, '') "
        "FROM playlist_entries e LEFT JOIN media_items m ON e.path = m.path "
        "WHERE e.playlist_id = ? ORDER BY e.position ASC, e.id ASC"
    ));
    q.addBindValue(playlistId);
    if (q.exec()) {
        while (q.next()) {
            const QString path = q.value(1).toString();
            const double dur = q.value(3).toDouble();
            list.append(QVariantMap{
                {QStringLiteral("id"), q.value(0).toInt()},
                {QStringLiteral("path"), path},
                {QStringLiteral("title"), q.value(2).toString()},
                {QStringLiteral("artist"), q.value(4).toString()},
                {QStringLiteral("album"), q.value(5).toString()},
                {QStringLiteral("durationText"), dur > 0 ? MpvController::formatTime(dur) : QString()},
                {QStringLiteral("isLikedEntry"), false},
                {QStringLiteral("thumbUrl"), thumbUrl(path)},
            });
        }
    }
    return list;
}

int MediaLibrary::importM3uPlaylist(const QString &filePath)
{
    const QString clean = normalizeLocalPath(filePath);
    QFile file(clean);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) return -1;

    const QFileInfo fi(clean);
    int plId = createPlaylist(fi.completeBaseName());
    if (plId <= 0) return -1;

    QTextStream in(&file);
    QString pendingTitle;
    while (!in.atEnd()) {
        const QString line = in.readLine().trimmed();
        if (line.isEmpty()) continue;
        if (line.startsWith(QStringLiteral("#EXTINF:"))) {
            int comma = line.indexOf(QLatin1Char(','));
            if (comma >= 0) pendingTitle = line.mid(comma + 1).trimmed();
            continue;
        }
        if (line.startsWith(QLatin1Char('#'))) continue;

        QString entryPath = line;
        if (!entryPath.contains(QStringLiteral("://")) && QFileInfo(entryPath).isRelative()) {
            entryPath = QDir(fi.absolutePath()).filePath(entryPath);
        }
        addToPlaylist(plId, entryPath, pendingTitle);
        pendingTitle.clear();
    }
    return plId;
}

QVariantList MediaLibrary::getVideosInFolder(const QString &dirPath) const
{
    QVariantList list;
    const QString dir = m_videoSortAsc ? QStringLiteral("ASC") : QStringLiteral("DESC");
    QString order = QStringLiteral("title COLLATE NOCASE ") + dir;
    if (m_videoSort == QStringLiteral("recent")) {
        order = QStringLiteral("mtime ") + dir + QStringLiteral(", title COLLATE NOCASE ASC");
    } else if (m_videoSort == QStringLiteral("duration")) {
        order = QStringLiteral("duration ") + dir + QStringLiteral(", title COLLATE NOCASE ASC");
    } else if (m_videoSort == QStringLiteral("size")) {
        order = QStringLiteral("file_size ") + dir + QStringLiteral(", title COLLATE NOCASE ASC");
    } else if (m_videoSort == QStringLiteral("resolution")) {
        order = QStringLiteral("(width * height) ") + dir + QStringLiteral(", title COLLATE NOCASE ASC");
    }

    QSqlQuery q(m_db);
    q.prepare(QStringLiteral(
        "SELECT path, title, file_name, dir_path, kind, artist, album, genre, "
        "       duration, width, height, file_size, last_position, last_played, "
        "       COALESCE(play_count, 0), COALESCE(liked, 0) "
        "FROM media_items WHERE kind = 'video' AND dir_path = ? ORDER BY "
    ) + order);
    q.addBindValue(dirPath);
    if (q.exec()) {
        while (q.next()) list.append(rowToMediaMap(q));
    }
    return list;
}

QVariantList MediaLibrary::getTracksForAlbum(const QString &album) const
{
    QVariantList list;
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral(
        "SELECT path, title, file_name, dir_path, kind, artist, album, genre, "
        "       duration, width, height, file_size, last_position, last_played, "
        "       COALESCE(play_count, 0), COALESCE(liked, 0) "
        "FROM media_items WHERE kind = 'music' AND COALESCE(NULLIF(album,''), 'Unknown album') = ? "
        "ORDER BY file_name COLLATE NOCASE ASC"
    ));
    q.addBindValue(album);
    if (q.exec()) {
        while (q.next()) list.append(rowToMediaMap(q));
    }
    return list;
}

QVariantList MediaLibrary::getTracksForArtist(const QString &artist) const
{
    QVariantList list;
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral(
        "SELECT path, title, file_name, dir_path, kind, artist, album, genre, "
        "       duration, width, height, file_size, last_position, last_played, "
        "       COALESCE(play_count, 0), COALESCE(liked, 0) "
        "FROM media_items WHERE kind = 'music' AND COALESCE(NULLIF(artist,''), 'Unknown artist') = ? "
        "ORDER BY COALESCE(play_count, 0) DESC, album COLLATE NOCASE ASC, title COLLATE NOCASE ASC"
    ));
    q.addBindValue(artist);
    if (q.exec()) {
        while (q.next()) list.append(rowToMediaMap(q));
    }
    return list;
}

QStringList MediaLibrary::allMusicPaths() const
{
    QStringList paths;
    paths.reserve(m_musicTracks.size());
    for (const QVariant &v : m_musicTracks) {
        paths.append(v.toMap().value(QStringLiteral("path")).toString());
    }
    return paths;
}

QVariantMap MediaLibrary::mediaInfoFor(const QString &path) const
{
    const QString key = normalizeMediaKey(path);
    auto it = m_mediaIndex.constFind(key);
    if (it != m_mediaIndex.constEnd()) {
        return it.value();
    }
    const QFileInfo fi(key);
    return QVariantMap{
        {QStringLiteral("path"), key},
        {QStringLiteral("title"), cleanTitleFromFilename(fi.fileName())},
        {QStringLiteral("artist"), QString()},
        {QStringLiteral("album"), QString()},
        {QStringLiteral("duration"), 0.0},
        {QStringLiteral("durationText"), QString()},
        {QStringLiteral("thumbUrl"), thumbUrl(key)},
    };
}

QVariantList MediaLibrary::quickSearch(const QString &query, int limit) const
{
    QVariantList results;
    if (!m_db.isOpen() || limit <= 0) return results;

    const QString trimmed = query.trimmed();

    // Empty query -> return recently played items (like VS Code "recently opened")
    if (trimmed.isEmpty()) {
        QSqlQuery q(m_db);
        q.prepare(QStringLiteral(
            "SELECT path, title, file_name, dir_path, kind, artist, album, duration, last_position, last_played "
            "FROM media_items WHERE last_played > 0 "
            "ORDER BY last_played DESC LIMIT ?"));
        q.addBindValue(qMin(limit, 8));
        if (q.exec()) {
            while (q.next()) {
                const QString path = q.value(0).toString();
                const QString title = q.value(1).toString();
                const QString dirPath = q.value(3).toString();
                const QString kind = q.value(4).toString();
                const QString artist = q.value(5).toString();
                const QString album = q.value(6).toString();
                const double dur = q.value(7).toDouble();
                const double pos = q.value(8).toDouble();
                const QString folderName = QFileInfo(dirPath).fileName();

                QString subtitle;
                if (kind == QStringLiteral("music")) {
                    subtitle = artist;
                    if (!album.isEmpty()) subtitle = subtitle.isEmpty() ? album : (subtitle + QStringLiteral(" · ") + album);
                } else {
                    subtitle = folderName;
                }

                results.append(QVariantMap{
                    {QStringLiteral("type"), kind == QStringLiteral("music") ? QStringLiteral("music") : QStringLiteral("video")},
                    {QStringLiteral("title"), title},
                    {QStringLiteral("subtitle"), subtitle},
                    {QStringLiteral("badge"), QStringLiteral("recently played")},
                    {QStringLiteral("path"), path},
                    {QStringLiteral("thumbUrl"), thumbUrl(path)},
                    {QStringLiteral("durationText"), dur > 0.0 ? MpvController::formatTime(dur) : QString()},
                    {QStringLiteral("resumePos"), (dur > 10.0 && pos > 3.0 && pos < dur * 0.96) ? pos : 0.0},
                });
            }
        }
        return results;
    }

    const QString needle = trimmed.toLower();
    const QStringList tokens = needle.split(QRegularExpression(QStringLiteral("\\s+")), Qt::SkipEmptyParts);

    auto scoreField = [&](const QString &hayRaw, int baseWeight) -> int {
        if (hayRaw.isEmpty()) return 0;
        const QString hay = hayRaw.toLower();
        if (hay == needle) return baseWeight + 50;
        if (hay.startsWith(needle)) return baseWeight + 35;

        const int subIdx = hay.indexOf(needle);
        if (subIdx >= 0) {
            const bool wordBoundary = (subIdx == 0) || !hay[subIdx - 1].isLetterOrNumber();
            return baseWeight + (wordBoundary ? 25 : 15);
        }

        // All whitespace-separated tokens match as substrings
        if (tokens.size() > 1) {
            bool allFound = true;
            for (const QString &tok : tokens) {
                if (!hay.contains(tok)) {
                    allFound = false;
                    break;
                }
            }
            if (allFound) return baseWeight + 12;
        }

        // Fuzzy subsequence match (e.g. "br2049" -> "Blade Runner 2049")
        if (needle.size() >= 2 && needle.size() <= 24) {
            int qi = 0;
            int gaps = 0;
            int lastMatch = -1;
            for (int hi = 0; hi < hay.size() && qi < needle.size(); ++hi) {
                if (needle[qi] == QLatin1Char(' ')) {
                    ++qi;
                    --hi;
                    continue;
                }
                if (hay[hi] == needle[qi]) {
                    if (lastMatch >= 0 && hi - lastMatch > 1) ++gaps;
                    lastMatch = hi;
                    ++qi;
                }
            }
            while (qi < needle.size() && needle[qi] == QLatin1Char(' ')) ++qi;
            if (qi == needle.size()) {
                return qMax(10, baseWeight - 25 - qMin(gaps * 2, 20));
            }
        }
        return 0;
    };

    struct ScoredHit {
        int score = 0;
        qint64 lastPlayed = 0;
        QString sortTitle;
        QVariantMap map;
    };
    QVector<ScoredHit> hits;

    // 1. Videos & Music tracks
    {
        QSqlQuery q(m_db);
        q.exec(QStringLiteral(
            "SELECT path, title, file_name, dir_path, kind, artist, album, duration, last_position, last_played "
            "FROM media_items"));
        while (q.next()) {
            const QString path = q.value(0).toString();
            const QString title = q.value(1).toString();
            const QString fileName = q.value(2).toString();
            const QString dirPath = q.value(3).toString();
            const QString kind = q.value(4).toString();
            const QString artist = q.value(5).toString();
            const QString album = q.value(6).toString();
            const double dur = q.value(7).toDouble();
            const double pos = q.value(8).toDouble();
            const qint64 lp = q.value(9).toLongLong();
            const QString folderName = QFileInfo(dirPath).fileName();

            int sc = scoreField(title, 80);
            sc = qMax(sc, scoreField(fileName, 62));
            sc = qMax(sc, scoreField(artist, 58));
            sc = qMax(sc, scoreField(album, 52));
            sc = qMax(sc, scoreField(folderName, 44));
            if (sc <= 0) continue;
            if (lp > 0) sc += 8;

            QString subtitle;
            if (kind == QStringLiteral("music")) {
                subtitle = artist;
                if (!album.isEmpty()) subtitle = subtitle.isEmpty() ? album : (subtitle + QStringLiteral(" · ") + album);
            } else {
                subtitle = folderName;
            }

            hits.append({
                sc, lp, title,
                QVariantMap{
                    {QStringLiteral("type"), kind == QStringLiteral("music") ? QStringLiteral("music") : QStringLiteral("video")},
                    {QStringLiteral("title"), title},
                    {QStringLiteral("subtitle"), subtitle},
                    {QStringLiteral("badge"), kind == QStringLiteral("music") ? QStringLiteral("Music") : QStringLiteral("Video")},
                    {QStringLiteral("path"), path},
                    {QStringLiteral("thumbUrl"), thumbUrl(path)},
                    {QStringLiteral("durationText"), dur > 0.0 ? MpvController::formatTime(dur) : QString()},
                    {QStringLiteral("resumePos"), (dur > 10.0 && pos > 3.0 && pos < dur * 0.96) ? pos : 0.0},
                }
            });
        }
    }

    // 2. Music Albums
    {
        QSqlQuery q(m_db);
        q.exec(QStringLiteral(
            "SELECT album, MIN(artist), COUNT(*), MIN(path) FROM media_items "
            "WHERE kind = 'music' AND album != '' GROUP BY album"));
        while (q.next()) {
            const QString album = q.value(0).toString();
            const QString artist = q.value(1).toString();
            const int cnt = q.value(2).toInt();
            const QString sample = q.value(3).toString();
            const int sc = qMax(scoreField(album, 70), scoreField(artist, 42));
            if (sc <= 0) continue;
            hits.append({
                sc, 0, album,
                QVariantMap{
                    {QStringLiteral("type"), QStringLiteral("album")},
                    {QStringLiteral("title"), album},
                    {QStringLiteral("subtitle"), (artist.isEmpty() ? QString() : (artist + QStringLiteral(" · ")))
                                                 + QString::number(cnt) + (cnt == 1 ? QStringLiteral(" track") : QStringLiteral(" tracks"))},
                    {QStringLiteral("badge"), QStringLiteral("Album")},
                    {QStringLiteral("albumName"), album},
                    {QStringLiteral("thumbUrl"), thumbUrl(sample)},
                }
            });
        }
    }

    // 3. Music Artists
    {
        QSqlQuery q(m_db);
        q.exec(QStringLiteral(
            "SELECT artist, COUNT(*), MIN(path) FROM media_items "
            "WHERE kind = 'music' AND artist != '' GROUP BY artist"));
        while (q.next()) {
            const QString artist = q.value(0).toString();
            const int cnt = q.value(1).toInt();
            const QString sample = q.value(2).toString();
            const int sc = scoreField(artist, 72);
            if (sc <= 0) continue;
            hits.append({
                sc, 0, artist,
                QVariantMap{
                    {QStringLiteral("type"), QStringLiteral("artist")},
                    {QStringLiteral("title"), artist},
                    {QStringLiteral("subtitle"), QString::number(cnt) + (cnt == 1 ? QStringLiteral(" track") : QStringLiteral(" tracks"))},
                    {QStringLiteral("badge"), QStringLiteral("Artist")},
                    {QStringLiteral("artistName"), artist},
                    {QStringLiteral("thumbUrl"), thumbUrl(sample)},
                }
            });
        }
    }

    // 4. Saved Playlists (including automatic Liked Songs playlist when non-empty)
    {
        QSqlQuery likedQ(m_db);
        if (likedQ.exec(QStringLiteral("SELECT COUNT(*) FROM media_items WHERE kind = 'music' AND COALESCE(liked, 0) = 1"))
            && likedQ.next()) {
            const int likedCnt = likedQ.value(0).toInt();
            if (likedCnt > 0) {
                const QString likedName = QStringLiteral("Liked Songs");
                const int sc = scoreField(likedName, 78);
                if (sc > 0) {
                    hits.append({
                        sc, 0, likedName,
                        QVariantMap{
                            {QStringLiteral("type"), QStringLiteral("playlist")},
                            {QStringLiteral("title"), likedName},
                            {QStringLiteral("subtitle"), QString::number(likedCnt) + (likedCnt == 1 ? QStringLiteral(" song") : QStringLiteral(" songs"))},
                            {QStringLiteral("badge"), QStringLiteral("Playlist")},
                            {QStringLiteral("playlistId"), kLikedSongsPlaylistId},
                        }
                    });
                }
            }
        }

        QSqlQuery q(m_db);
        q.exec(QStringLiteral(
            "SELECT p.id, p.name, COUNT(pe.id) FROM playlists p "
            "LEFT JOIN playlist_entries pe ON pe.playlist_id = p.id GROUP BY p.id"));
        while (q.next()) {
            const int pid = q.value(0).toInt();
            const QString name = q.value(1).toString();
            const int cnt = q.value(2).toInt();
            const int sc = scoreField(name, 74);
            if (sc <= 0) continue;
            hits.append({
                sc, 0, name,
                QVariantMap{
                    {QStringLiteral("type"), QStringLiteral("playlist")},
                    {QStringLiteral("title"), name},
                    {QStringLiteral("subtitle"), QString::number(cnt) + (cnt == 1 ? QStringLiteral(" item") : QStringLiteral(" items"))},
                    {QStringLiteral("badge"), QStringLiteral("Playlist")},
                    {QStringLiteral("playlistId"), pid},
                }
            });
        }
    }

    // 5. Network Stream History
    {
        QSqlQuery q(m_db);
        q.exec(QStringLiteral("SELECT url, title, last_played FROM network_history"));
        while (q.next()) {
            const QString url = q.value(0).toString();
            const QString title = q.value(1).toString();
            const qint64 lp = q.value(2).toLongLong();
            const int sc = qMax(scoreField(title, 66), scoreField(url, 50));
            if (sc <= 0) continue;
            hits.append({
                sc, lp, title,
                QVariantMap{
                    {QStringLiteral("type"), QStringLiteral("stream")},
                    {QStringLiteral("title"), title.isEmpty() ? url : title},
                    {QStringLiteral("subtitle"), url},
                    {QStringLiteral("badge"), QStringLiteral("Stream")},
                    {QStringLiteral("path"), url},
                }
            });
        }
    }

    std::sort(hits.begin(), hits.end(), [](const ScoredHit &a, const ScoredHit &b) {
        if (a.score != b.score) return a.score > b.score;
        if (a.lastPlayed != b.lastPlayed) return a.lastPlayed > b.lastPlayed;
        return QString::compare(a.sortTitle, b.sortTitle, Qt::CaseInsensitive) < 0;
    });

    const int n = qMin(limit, static_cast<int>(hits.size()));
    results.reserve(n);
    for (int i = 0; i < n; ++i) {
        results.append(hits[i].map);
    }
    return results;
}

void MediaLibrary::updateAlbumPalette(const QString &path)
{
    const QString key = normalizeMediaKey(path);
    if (key == m_lastPalettePath) return;
    m_lastPalettePath = key;

    const uint64_t seq = ++m_paletteSeq;
    if (key.isEmpty() || (key.contains(QStringLiteral("://")) && !key.startsWith(QStringLiteral("file://")))) {
        const AdaptivePalette def;
        m_palettePrimary = def.primary;
        m_paletteSecondary = def.secondary;
        m_paletteDeep = def.deep;
        m_paletteAccent = def.accent;
        m_paletteWave2 = def.wave2;
        m_paletteWave3 = def.wave3;
        emit albumPaletteChanged();
        return;
    }

    // Instant O(1) hit from in-memory palette cache when switching between songs in a queue
    auto cachedIt = m_paletteCache.constFind(key);
    if (cachedIt != m_paletteCache.constEnd()) {
        const AdaptivePalette &pal = cachedIt.value();
        m_palettePrimary = pal.primary;
        m_paletteSecondary = pal.secondary;
        m_paletteDeep = pal.deep;
        m_paletteAccent = pal.accent;
        m_paletteWave2 = pal.wave2;
        m_paletteWave3 = pal.wave3;
        emit albumPaletteChanged();
        return;
    }

    auto future = QtConcurrent::run([this, key, seq]() {
        const QImage cover = ThumbnailProvider::loadOrExtractAudioCover(key);
        const AdaptivePalette pal = extractAdaptivePalette(cover);
        QMetaObject::invokeMethod(this, [this, key, pal, seq]() {
            if (m_paletteCache.size() > 256) {
                m_paletteCache.clear();
            }
            m_paletteCache.insert(key, pal);
            if (m_paletteSeq.load() != seq) return;
            m_palettePrimary = pal.primary;
            m_paletteSecondary = pal.secondary;
            m_paletteDeep = pal.deep;
            m_paletteAccent = pal.accent;
            m_paletteWave2 = pal.wave2;
            m_paletteWave3 = pal.wave3;
            emit albumPaletteChanged();
        }, Qt::QueuedConnection);
    });
    Q_UNUSED(future);
}

void MediaLibrary::reloadAllModels()
{
    if (!m_db.isOpen()) return;
    m_modelsDirty = false;

    const QString like = QStringLiteral("%") + m_searchQuery.trimmed() + QStringLiteral("%");
    const bool hasFilter = !m_searchQuery.trimmed().isEmpty();

    const QString baseSelect = QStringLiteral(
        "SELECT path, title, file_name, dir_path, kind, artist, album, genre, "
        "       duration, width, height, file_size, last_position, last_played, "
        "       COALESCE(play_count, 0), COALESCE(liked, 0) "
        "FROM media_items ");

    // 1. Continue Watching
    m_continueWatching.clear();
    {
        QSqlQuery q(m_db);
        q.prepare(baseSelect + QStringLiteral(
            "WHERE last_played > 0 AND last_position > 2 "
            "  AND (duration <= 0 OR last_position < duration * 0.96) "
            "  AND (? = 0 OR title LIKE ? OR file_name LIKE ?) "
            "ORDER BY last_played DESC LIMIT 12"));
        q.addBindValue(hasFilter ? 1 : 0);
        q.addBindValue(like);
        q.addBindValue(like);
        if (q.exec()) {
            while (q.next()) m_continueWatching.append(rowToMediaMap(q));
        }
    }

    // 2. Recent items
    m_recentItems.clear();
    {
        QSqlQuery q(m_db);
        q.prepare(baseSelect + QStringLiteral(
            "WHERE (? = 0 OR title LIKE ? OR file_name LIKE ? OR artist LIKE ? OR album LIKE ?) "
            "ORDER BY last_played DESC, added_at DESC LIMIT 20"));
        q.addBindValue(hasFilter ? 1 : 0);
        q.addBindValue(like);
        q.addBindValue(like);
        q.addBindValue(like);
        q.addBindValue(like);
        if (q.exec()) {
            while (q.next()) m_recentItems.append(rowToMediaMap(q));
        }
    }

    // 3. Videos
    m_videoItems.clear();
    {
        const QString dir = m_videoSortAsc ? QStringLiteral("ASC") : QStringLiteral("DESC");
        QString order = QStringLiteral("title COLLATE NOCASE ") + dir;
        if (m_videoSort == QStringLiteral("recent")) {
            order = QStringLiteral("mtime ") + dir + QStringLiteral(", title COLLATE NOCASE ASC");
        } else if (m_videoSort == QStringLiteral("duration")) {
            order = QStringLiteral("duration ") + dir + QStringLiteral(", title COLLATE NOCASE ASC");
        } else if (m_videoSort == QStringLiteral("size")) {
            order = QStringLiteral("file_size ") + dir + QStringLiteral(", title COLLATE NOCASE ASC");
        } else if (m_videoSort == QStringLiteral("resolution")) {
            order = QStringLiteral("(width * height) ") + dir + QStringLiteral(", title COLLATE NOCASE ASC");
        }

        QSqlQuery q(m_db);
        q.prepare(baseSelect + QStringLiteral(
            "WHERE kind = 'video' AND (? = 0 OR title LIKE ? OR file_name LIKE ?) "
            "ORDER BY ") + order);
        q.addBindValue(hasFilter ? 1 : 0);
        q.addBindValue(like);
        q.addBindValue(like);
        if (q.exec()) {
            while (q.next()) m_videoItems.append(rowToMediaMap(q));
        }
    }

    // 4. Video folders (grouped by directory)
    m_videoFolders.clear();
    {
        QSqlQuery q(m_db);
        q.prepare(QStringLiteral(
            "SELECT dir_path, COUNT(*), MIN(path) FROM media_items "
            "WHERE kind = 'video' AND (? = 0 OR dir_path LIKE ? OR title LIKE ?) "
            "GROUP BY dir_path ORDER BY dir_path COLLATE NOCASE ASC"));
        q.addBindValue(hasFilter ? 1 : 0);
        q.addBindValue(like);
        q.addBindValue(like);
        if (q.exec()) {
            while (q.next()) {
                const QString dir = q.value(0).toString();
                m_videoFolders.append(QVariantMap{
                    {QStringLiteral("dirPath"), dir},
                    {QStringLiteral("name"), QFileInfo(dir).fileName().isEmpty() ? dir : QFileInfo(dir).fileName()},
                    {QStringLiteral("count"), q.value(1).toInt()},
                    {QStringLiteral("samplePath"), q.value(2).toString()},
                    {QStringLiteral("thumbUrl"), thumbUrl(q.value(2).toString())},
                });
            }
        }
    }

    // 5. Music tracks
    m_musicTracks.clear();
    {
        const QString dir = m_musicSortAsc ? QStringLiteral("ASC") : QStringLiteral("DESC");
        QString order = QStringLiteral("title COLLATE NOCASE ") + dir;
        if (m_musicSort == QStringLiteral("artist")) {
            order = QStringLiteral("artist COLLATE NOCASE ") + dir + QStringLiteral(", title COLLATE NOCASE ASC");
        } else if (m_musicSort == QStringLiteral("album")) {
            order = QStringLiteral("album COLLATE NOCASE ") + dir + QStringLiteral(", title COLLATE NOCASE ASC");
        } else if (m_musicSort == QStringLiteral("plays")) {
            order = QStringLiteral("COALESCE(play_count, 0) ") + dir + QStringLiteral(", title COLLATE NOCASE ASC");
        } else if (m_musicSort == QStringLiteral("liked")) {
            order = QStringLiteral("COALESCE(liked, 0) ") + dir + QStringLiteral(", COALESCE(liked_at, 0) DESC, title COLLATE NOCASE ASC");
        } else if (m_musicSort == QStringLiteral("duration")) {
            order = QStringLiteral("duration ") + dir + QStringLiteral(", title COLLATE NOCASE ASC");
        }

        QSqlQuery q(m_db);
        q.prepare(baseSelect + QStringLiteral(
            "WHERE kind = 'music' AND (? = 0 OR title LIKE ? OR artist LIKE ? OR album LIKE ?) "
            "ORDER BY ") + order);
        q.addBindValue(hasFilter ? 1 : 0);
        q.addBindValue(like);
        q.addBindValue(like);
        q.addBindValue(like);
        if (q.exec()) {
            while (q.next()) m_musicTracks.append(rowToMediaMap(q));
        }
    }

    // 5b. Liked audio songs (most recently liked first)
    m_likedSongs.clear();
    {
        QSqlQuery q(m_db);
        q.prepare(baseSelect + QStringLiteral(
            "WHERE kind = 'music' AND COALESCE(liked, 0) = 1 "
            "  AND (? = 0 OR title LIKE ? OR artist LIKE ? OR album LIKE ?) "
            "ORDER BY COALESCE(liked_at, 0) DESC, title COLLATE NOCASE ASC"));
        q.addBindValue(hasFilter ? 1 : 0);
        q.addBindValue(like);
        q.addBindValue(like);
        q.addBindValue(like);
        if (q.exec()) {
            while (q.next()) m_likedSongs.append(rowToMediaMap(q));
        }
    }

    // 6. Music albums
    m_musicAlbums.clear();
    {
        QSqlQuery q(m_db);
        q.prepare(QStringLiteral(
            "SELECT COALESCE(NULLIF(album,''), 'Unknown album') AS alb, "
            "       COALESCE(NULLIF(artist,''), 'Unknown artist') AS art, "
            "       COUNT(*), MIN(path) "
            "FROM media_items "
            "WHERE kind = 'music' AND (? = 0 OR album LIKE ? OR artist LIKE ? OR title LIKE ?) "
            "GROUP BY alb ORDER BY alb COLLATE NOCASE ASC"));
        q.addBindValue(hasFilter ? 1 : 0);
        q.addBindValue(like);
        q.addBindValue(like);
        q.addBindValue(like);
        if (q.exec()) {
            while (q.next()) {
                const QString alb = q.value(0).toString();
                const QString sample = q.value(3).toString();
                m_musicAlbums.append(QVariantMap{
                    {QStringLiteral("album"), alb},
                    {QStringLiteral("artist"), q.value(1).toString()},
                    {QStringLiteral("trackCount"), q.value(2).toInt()},
                    {QStringLiteral("samplePath"), sample},
                    {QStringLiteral("thumbUrl"), thumbUrl(sample)},
                    {QStringLiteral("letter"), alb.isEmpty() ? QStringLiteral("#") : alb.left(1).toUpper()},
                });
            }
        }
    }

    // 7. Music artists
    m_musicArtists.clear();
    {
        QSqlQuery q(m_db);
        q.prepare(QStringLiteral(
            "SELECT COALESCE(NULLIF(artist,''), 'Unknown artist') AS art, "
            "       COUNT(*), COUNT(DISTINCT COALESCE(NULLIF(album,''), 'Unknown album')), MIN(path) "
            "FROM media_items "
            "WHERE kind = 'music' AND (? = 0 OR artist LIKE ? OR title LIKE ?) "
            "GROUP BY art ORDER BY art COLLATE NOCASE ASC"));
        q.addBindValue(hasFilter ? 1 : 0);
        q.addBindValue(like);
        q.addBindValue(like);
        if (q.exec()) {
            while (q.next()) {
                const QString sample = q.value(3).toString();
                m_musicArtists.append(QVariantMap{
                    {QStringLiteral("artist"), q.value(0).toString()},
                    {QStringLiteral("trackCount"), q.value(1).toInt()},
                    {QStringLiteral("albumCount"), q.value(2).toInt()},
                    {QStringLiteral("thumbUrl"), thumbUrl(sample)},
                });
            }
        }
    }

    // Rebuild O(1) lookup index for Audio Queue metadata (artist, album, duration)
    m_mediaIndex.clear();
    {
        QSqlQuery q(m_db);
        q.exec(baseSelect);
        while (q.next()) {
            const QVariantMap m = rowToMediaMap(q);
            m_mediaIndex.insert(normalizeMediaKey(m.value(QStringLiteral("path")).toString()), m);
        }
    }

    emit libraryChanged();
    reloadPlaylistsModel();
}

void MediaLibrary::reloadFoldersModel()
{
    m_libraryFolders.clear();
    QSqlQuery q(m_db);
    q.exec(QStringLiteral("SELECT id, path, kind FROM folders ORDER BY kind ASC, path ASC"));
    while (q.next()) {
        m_libraryFolders.append(QVariantMap{
            {QStringLiteral("id"), q.value(0).toInt()},
            {QStringLiteral("path"), q.value(1).toString()},
            {QStringLiteral("kind"), q.value(2).toString()},
        });
    }
    emit foldersChanged();
}

void MediaLibrary::reloadPlaylistsModel()
{
    m_savedPlaylists.clear();
    m_userPlaylists.clear();

    // Automatic non-deletable "Liked Songs" playlist (visible only when >= 1 song is liked)
    {
        QSqlQuery lq(m_db);
        if (lq.exec(QStringLiteral(
                "SELECT COUNT(*), "
                "       (SELECT path FROM media_items "
                "        WHERE kind = 'music' AND COALESCE(liked, 0) = 1 "
                "        ORDER BY COALESCE(liked_at, 0) DESC, title COLLATE NOCASE ASC LIMIT 1) "
                "FROM media_items "
                "WHERE kind = 'music' AND COALESCE(liked, 0) = 1"))
            && lq.next()) {
            const int likedCnt = lq.value(0).toInt();
            const QString sample = lq.value(1).toString();
            if (likedCnt > 0) {
                m_savedPlaylists.append(QVariantMap{
                    {QStringLiteral("id"), kLikedSongsPlaylistId},
                    {QStringLiteral("name"), QStringLiteral("Liked Songs")},
                    {QStringLiteral("count"), likedCnt},
                    {QStringLiteral("thumbUrl"), sample.isEmpty() ? QString() : thumbUrl(sample)},
                    {QStringLiteral("isSystem"), true},
                    {QStringLiteral("isLiked"), true},
                });
            }
        }
    }

    QSqlQuery q(m_db);
    q.exec(QStringLiteral(
        "SELECT p.id, p.name, COUNT(e.id), MIN(e.path) "
        "FROM playlists p LEFT JOIN playlist_entries e ON p.id = e.playlist_id "
        "GROUP BY p.id ORDER BY p.created_at DESC"));
    while (q.next()) {
        const QString sample = q.value(3).toString();
        const QVariantMap entry{
            {QStringLiteral("id"), q.value(0).toInt()},
            {QStringLiteral("name"), q.value(1).toString()},
            {QStringLiteral("count"), q.value(2).toInt()},
            {QStringLiteral("thumbUrl"), sample.isEmpty() ? QString() : thumbUrl(sample)},
            {QStringLiteral("isSystem"), false},
            {QStringLiteral("isLiked"), false},
        };
        m_savedPlaylists.append(entry);
        m_userPlaylists.append(entry);
    }
    emit playlistsChanged();
}

void MediaLibrary::reloadNetworkModel()
{
    m_networkHistory.clear();
    QSqlQuery q(m_db);
    q.exec(QStringLiteral("SELECT url, title, last_played FROM network_history ORDER BY last_played DESC LIMIT 30"));
    while (q.next()) {
        m_networkHistory.append(QVariantMap{
            {QStringLiteral("url"), q.value(0).toString()},
            {QStringLiteral("title"), q.value(1).toString()},
            {QStringLiteral("lastPlayed"), q.value(2).toLongLong()},
        });
    }
    emit networkHistoryChanged();
}

QString MediaLibrary::thumbUrl(const QString &path)
{
    if (path.isEmpty() || (path.contains(QStringLiteral("://")) && !path.startsWith(QStringLiteral("file://")))) {
        return {};
    }
    return QStringLiteral("image://thumb/") + QString::fromLatin1(QUrl::toPercentEncoding(normalizeLocalPath(path)));
}

QString MediaLibrary::previewUrl(const QString &path, int seconds)
{
    if (path.isEmpty() || (path.contains(QStringLiteral("://")) && !path.startsWith(QStringLiteral("file://")))) {
        return {};
    }
    return QStringLiteral("image://preview/%1/%2")
        .arg(qMax(0, seconds))
        .arg(QString::fromLatin1(QUrl::toPercentEncoding(normalizeLocalPath(path))));
}

bool MediaLibrary::isVideoFile(const QString &path)
{
    return kVideoExts.contains(QFileInfo(path).suffix().toLower());
}

bool MediaLibrary::isAudioFile(const QString &path)
{
    return kAudioExts.contains(QFileInfo(path).suffix().toLower());
}
