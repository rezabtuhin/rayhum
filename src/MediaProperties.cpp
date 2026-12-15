#include "MediaLibrary.h"
#include "MpvController.h"
#include "ToolLocator.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QMetaObject>
#include <QMimeDatabase>
#include <QProcess>
#include <QRandomGenerator>
#include <QSet>
#include <QSqlQuery>
#include <QStandardPaths>
#include <QStorageInfo>
#include <QUrl>
#include <QtConcurrent>
#include <QtMath>

#include <algorithm>
#include <cstdio>
#ifdef Q_OS_WIN
#include <windows.h>
#else
#include <sys/stat.h>
#include <unistd.h>
#endif

namespace {

const QSet<QString> kLosslessTagExts = {
    QStringLiteral("mp3"), QStringLiteral("flac"), QStringLiteral("m4a"),
    QStringLiteral("ogg"), QStringLiteral("opus"), QStringLiteral("wav"),
    QStringLiteral("aiff"), QStringLiteral("mka"), QStringLiteral("wma"),
    QStringLiteral("alac"), QStringLiteral("mkv"), QStringLiteral("mp4"),
    QStringLiteral("m4v"), QStringLiteral("mov"), QStringLiteral("webm"),
    QStringLiteral("avi")
};

QString normalizeLocalPathProp(const QString &input)
{
    if (input.startsWith(QStringLiteral("file://"))) {
        return QDir::cleanPath(QUrl(input).toLocalFile());
    }
    return QDir::cleanPath(input);
}

QPair<QString, QString> splitBaseAndExt(const QString &fileName)
{
    const int dot = fileName.lastIndexOf(QLatin1Char('.'));
    if (dot <= 0 || dot == fileName.size() - 1) {
        return {fileName, QString()};
    }
    return {fileName.left(dot), fileName.mid(dot + 1)};
}

QString formatBytesHuman(qint64 bytes)
{
    if (bytes < 0) return QStringLiteral("—");
    if (bytes == 0) return QStringLiteral("0 B");
    const double kb = 1024.0;
    const double mb = kb * 1024.0;
    const double gb = mb * 1024.0;
    const double tb = gb * 1024.0;
    if (bytes >= tb) return QString::number(bytes / tb, 'f', 2) + QStringLiteral(" TB");
    if (bytes >= gb) return QString::number(bytes / gb, 'f', 2) + QStringLiteral(" GB");
    if (bytes >= mb) return QString::number(bytes / mb, 'f', 1) + QStringLiteral(" MB");
    if (bytes >= kb) return QString::number(bytes / kb, 'f', 1) + QStringLiteral(" KB");
    return QString::number(bytes) + QStringLiteral(" B");
}

QString formatExactBytes(qint64 bytes)
{
    if (bytes < 0) return QStringLiteral("—");
    return QLocale::c().toString(bytes) + (bytes == 1 ? QStringLiteral(" byte") : QStringLiteral(" bytes"));
}

QString formatRelativeAge(const QDateTime &dt)
{
    if (!dt.isValid()) return {};
    const qint64 secs = dt.secsTo(QDateTime::currentDateTime());
    if (secs < 0) return {};
    if (secs < 60) return QStringLiteral("just now");
    if (secs < 3600) {
        const qint64 m = secs / 60;
        return m == 1 ? QStringLiteral("1 min ago") : QStringLiteral("%1 mins ago").arg(m);
    }
    if (secs < 86400) {
        const qint64 h = secs / 3600;
        return h == 1 ? QStringLiteral("1 hour ago") : QStringLiteral("%1 hours ago").arg(h);
    }
    if (secs < 86400 * 30) {
        const qint64 d = secs / 86400;
        return d == 1 ? QStringLiteral("1 day ago") : QStringLiteral("%1 days ago").arg(d);
    }
    return {};
}

QString formatDateTimeRich(const QDateTime &dt)
{
    if (!dt.isValid()) return QStringLiteral("—");
    const QString abs = dt.toLocalTime().toString(QStringLiteral("MMM d, yyyy · HH:mm:ss"));
    const QString rel = formatRelativeAge(dt);
    return rel.isEmpty() ? abs : (abs + QStringLiteral(" (") + rel + QStringLiteral(")"));
}

QString formatExactDuration(double seconds)
{
    if (seconds <= 0.0 || !std::isfinite(seconds)) return QStringLiteral("—");
    const qint64 totalMs = qRound64(seconds * 1000.0);
    const qint64 hrs = totalMs / 3600000;
    const qint64 mins = (totalMs % 3600000) / 60000;
    const qint64 secs = (totalMs % 60000) / 1000;
    const qint64 cs = (totalMs % 1000) / 10;
    if (hrs > 0) {
        return QStringLiteral("%1:%2:%3.%4")
            .arg(hrs)
            .arg(mins, 2, 10, QLatin1Char('0'))
            .arg(secs, 2, 10, QLatin1Char('0'))
            .arg(cs, 2, 10, QLatin1Char('0'));
    }
    return QStringLiteral("%1:%2.%3")
        .arg(mins)
        .arg(secs, 2, 10, QLatin1Char('0'))
        .arg(cs, 2, 10, QLatin1Char('0'));
}

QString formatBitrateBps(qint64 bps)
{
    if (bps <= 0) return {};
    const double kbps = bps / 1000.0;
    if (kbps >= 1000.0) {
        return QString::number(kbps / 1000.0, 'f', 2) + QStringLiteral(" Mbps");
    }
    return QLocale::c().toString(qRound(kbps)) + QStringLiteral(" kbps");
}

QString formatSampleRateHz(int hz)
{
    if (hz <= 0) return {};
    if (hz % 1000 == 0) {
        return QString::number(hz / 1000) + QStringLiteral(" kHz");
    }
    return QString::number(hz / 1000.0, 'f', 1) + QStringLiteral(" kHz");
}

QString formatFpsRatio(const QString &ratio)
{
    const QStringList parts = ratio.split(QLatin1Char('/'));
    if (parts.size() != 2) return {};
    const double num = parts[0].toDouble();
    const double den = parts[1].toDouble();
    if (num <= 0.0 || den <= 0.0) return {};
    const double fps = num / den;
    if (fps > 1000.0) return {};
    if (std::fabs(fps - std::round(fps)) < 0.01) {
        return QString::number(qRound(fps)) + QStringLiteral(" fps");
    }
    return QString::number(fps, 'f', 3) + QStringLiteral(" fps");
}

QString formatResolutionBadge(int w, int h)
{
    const int longEdge = qMax(w, h);
    const int shortEdge = qMin(w, h);
    if (longEdge >= 7680 || shortEdge >= 4320) return QStringLiteral("8K UHD");
    if (longEdge >= 3840 || shortEdge >= 2160) return QStringLiteral("4K UHD");
    if (longEdge >= 2560 || shortEdge >= 1440) return QStringLiteral("1440p QHD");
    if (longEdge >= 1920 || shortEdge >= 1080) return QStringLiteral("1080p Full HD");
    if (longEdge >= 1280 || shortEdge >= 720) return QStringLiteral("720p HD");
    if (shortEdge >= 480) return QStringLiteral("480p SD");
    if (w > 0 && h > 0) return QStringLiteral("%1p").arg(shortEdge);
    return {};
}

QString formatChannelInfo(int channels, const QString &layout)
{
    if (channels <= 0 && layout.isEmpty()) return {};
    QString prettyLayout = layout.trimmed();
    if (prettyLayout == QStringLiteral("stereo")) prettyLayout = QStringLiteral("Stereo");
    else if (prettyLayout == QStringLiteral("mono")) prettyLayout = QStringLiteral("Mono");
    else if (prettyLayout == QStringLiteral("5.1(side)") || prettyLayout == QStringLiteral("5.1")) prettyLayout = QStringLiteral("5.1 Surround");
    else if (prettyLayout == QStringLiteral("7.1")) prettyLayout = QStringLiteral("7.1 Surround");
    else if (prettyLayout == QStringLiteral("2.1")) prettyLayout = QStringLiteral("2.1");
    else if (prettyLayout == QStringLiteral("quad")) prettyLayout = QStringLiteral("Quad");

    if (channels > 0 && !prettyLayout.isEmpty()) {
        return QStringLiteral("%1 ch (%2)").arg(channels).arg(prettyLayout);
    }
    if (channels > 0) {
        return channels == 1 ? QStringLiteral("1 ch (Mono)")
             : channels == 2 ? QStringLiteral("2 ch (Stereo)")
                             : QStringLiteral("%1 channels").arg(channels);
    }
    return prettyLayout;
}

QString formatLanguage(const QString &code)
{
    const QString c = code.trimmed().toLower();
    if (c.isEmpty() || c == QStringLiteral("und")) return {};
    static const QHash<QString, QString> kLangs = {
        {QStringLiteral("eng"), QStringLiteral("English")}, {QStringLiteral("en"), QStringLiteral("English")},
        {QStringLiteral("jpn"), QStringLiteral("Japanese")}, {QStringLiteral("ja"), QStringLiteral("Japanese")},
        {QStringLiteral("hin"), QStringLiteral("Hindi")}, {QStringLiteral("hi"), QStringLiteral("Hindi")},
        {QStringLiteral("ben"), QStringLiteral("Bengali")}, {QStringLiteral("bn"), QStringLiteral("Bengali")},
        {QStringLiteral("urd"), QStringLiteral("Urdu")}, {QStringLiteral("ur"), QStringLiteral("Urdu")},
        {QStringLiteral("spa"), QStringLiteral("Spanish")}, {QStringLiteral("es"), QStringLiteral("Spanish")},
        {QStringLiteral("fre"), QStringLiteral("French")}, {QStringLiteral("fra"), QStringLiteral("French")}, {QStringLiteral("fr"), QStringLiteral("French")},
        {QStringLiteral("ger"), QStringLiteral("German")}, {QStringLiteral("deu"), QStringLiteral("German")}, {QStringLiteral("de"), QStringLiteral("German")},
        {QStringLiteral("kor"), QStringLiteral("Korean")}, {QStringLiteral("ko"), QStringLiteral("Korean")},
        {QStringLiteral("chi"), QStringLiteral("Chinese")}, {QStringLiteral("zho"), QStringLiteral("Chinese")}, {QStringLiteral("zh"), QStringLiteral("Chinese")},
        {QStringLiteral("ara"), QStringLiteral("Arabic")}, {QStringLiteral("ar"), QStringLiteral("Arabic")},
        {QStringLiteral("rus"), QStringLiteral("Russian")}, {QStringLiteral("ru"), QStringLiteral("Russian")},
        {QStringLiteral("ita"), QStringLiteral("Italian")}, {QStringLiteral("it"), QStringLiteral("Italian")},
        {QStringLiteral("por"), QStringLiteral("Portuguese")}, {QStringLiteral("pt"), QStringLiteral("Portuguese")},
        {QStringLiteral("tur"), QStringLiteral("Turkish")}, {QStringLiteral("tr"), QStringLiteral("Turkish")},
        {QStringLiteral("tam"), QStringLiteral("Tamil")}, {QStringLiteral("tel"), QStringLiteral("Telugu")},
        {QStringLiteral("ind"), QStringLiteral("Indonesian")}, {QStringLiteral("vie"), QStringLiteral("Vietnamese")},
        {QStringLiteral("tha"), QStringLiteral("Thai")}, {QStringLiteral("pol"), QStringLiteral("Polish")},
        {QStringLiteral("dut"), QStringLiteral("Dutch")}, {QStringLiteral("nld"), QStringLiteral("Dutch")},
    };
    const auto it = kLangs.constFind(c);
    if (it != kLangs.constEnd()) return it.value();
    return c.toUpper();
}

QString prettyCodec(const QString &name, const QString &longName)
{
    const QString n = name.trimmed().toLower();
    if (n == QStringLiteral("hevc")) return QStringLiteral("HEVC / H.265");
    if (n == QStringLiteral("h264")) return QStringLiteral("AVC / H.264");
    if (n == QStringLiteral("av1")) return QStringLiteral("AV1");
    if (n == QStringLiteral("vp9")) return QStringLiteral("VP9");
    if (n == QStringLiteral("vp8")) return QStringLiteral("VP8");
    if (n == QStringLiteral("mpeg4")) return QStringLiteral("MPEG-4");
    if (n == QStringLiteral("mpeg2video")) return QStringLiteral("MPEG-2");
    if (n == QStringLiteral("flac")) return QStringLiteral("FLAC");
    if (n == QStringLiteral("opus")) return QStringLiteral("Opus");
    if (n == QStringLiteral("mp3")) return QStringLiteral("MP3");
    if (n == QStringLiteral("aac")) return QStringLiteral("AAC");
    if (n == QStringLiteral("alac")) return QStringLiteral("ALAC (Apple Lossless)");
    if (n == QStringLiteral("vorbis")) return QStringLiteral("Vorbis");
    if (n == QStringLiteral("eac3")) return QStringLiteral("E-AC-3 (Dolby Digital Plus)");
    if (n == QStringLiteral("ac3")) return QStringLiteral("AC-3 (Dolby Digital)");
    if (n == QStringLiteral("truehd")) return QStringLiteral("Dolby TrueHD");
    if (n == QStringLiteral("dts")) return QStringLiteral("DTS");
    if (n == QStringLiteral("subrip") || n == QStringLiteral("srt")) return QStringLiteral("SubRip (SRT)");
    if (n == QStringLiteral("ass") || n == QStringLiteral("ssa")) return QStringLiteral("ASS / SSA");
    if (n == QStringLiteral("hdmv_pgs_subtitle")) return QStringLiteral("PGS (Blu-ray)");
    if (n == QStringLiteral("dvd_subtitle")) return QStringLiteral("VobSub (DVD)");
    if (n == QStringLiteral("webvtt")) return QStringLiteral("WebVTT");
    if (n == QStringLiteral("mov_text")) return QStringLiteral("Timed Text");
    if (n == QStringLiteral("mjpeg")) return QStringLiteral("JPEG");
    if (n == QStringLiteral("png")) return QStringLiteral("PNG");
    if (n.startsWith(QStringLiteral("pcm_"))) return QStringLiteral("PCM (") + n.mid(4).toUpper() + QStringLiteral(")");
    if (!longName.isEmpty()) return longName;
    return n.toUpper();
}

QString inferBitDepth(int bitsPerRaw, int bitsPerSample, const QString &fmt)
{
    if (bitsPerRaw > 0) return QStringLiteral("%1-bit").arg(bitsPerRaw);
    if (bitsPerSample > 0) return QStringLiteral("%1-bit").arg(bitsPerSample);
    const QString f = fmt.toLower();
    if (f.contains(QStringLiteral("p16")) || f.contains(QStringLiteral("s16"))) return QStringLiteral("16-bit");
    if (f.contains(QStringLiteral("p12"))) return QStringLiteral("12-bit");
    if (f.contains(QStringLiteral("p10"))) return QStringLiteral("10-bit");
    if (f.contains(QStringLiteral("s24"))) return QStringLiteral("24-bit");
    if (f.contains(QStringLiteral("s32")) || f.contains(QStringLiteral("flt"))) return QStringLiteral("32-bit");
    if (f.contains(QStringLiteral("dbl"))) return QStringLiteral("64-bit");
    if (f.startsWith(QStringLiteral("yuv")) || f.startsWith(QStringLiteral("rgb")) || f == QStringLiteral("nv12")) {
        return QStringLiteral("8-bit");
    }
    return {};
}

#ifndef Q_OS_WIN
QString formatPermissionsSymbolic(mode_t mode, bool isSymlink)
{
    QString s;
    s.reserve(10);
    s.append(isSymlink ? QLatin1Char('l') : (S_ISDIR(mode) ? QLatin1Char('d') : QLatin1Char('-')));
    s.append((mode & S_IRUSR) ? QLatin1Char('r') : QLatin1Char('-'));
    s.append((mode & S_IWUSR) ? QLatin1Char('w') : QLatin1Char('-'));
    s.append((mode & S_IXUSR) ? QLatin1Char('x') : QLatin1Char('-'));
    s.append((mode & S_IRGRP) ? QLatin1Char('r') : QLatin1Char('-'));
    s.append((mode & S_IWGRP) ? QLatin1Char('w') : QLatin1Char('-'));
    s.append((mode & S_IXGRP) ? QLatin1Char('x') : QLatin1Char('-'));
    s.append((mode & S_IROTH) ? QLatin1Char('r') : QLatin1Char('-'));
    s.append((mode & S_IWOTH) ? QLatin1Char('w') : QLatin1Char('-'));
    s.append((mode & S_IXOTH) ? QLatin1Char('x') : QLatin1Char('-'));
    return s;
}
#endif

QVariantMap collectFilesystemBaseline(const QString &rawPath, const QVariantMap &dbInfo)
{
    const QString clean = normalizeLocalPathProp(rawPath);
    const QFileInfo fi(clean);
    const auto [baseName, ext] = splitBaseAndExt(fi.fileName());

    QVariantMap m;
    const bool exists = fi.exists();
    const bool isAudio = dbInfo.value(QStringLiteral("kind")).toString() == QStringLiteral("music")
        || MediaLibrary::isAudioFile(clean);
    const QString kind = isAudio ? QStringLiteral("music") : QStringLiteral("video");

    m.insert(QStringLiteral("path"), clean);
    m.insert(QStringLiteral("exists"), exists);
    m.insert(QStringLiteral("kind"), kind);
    m.insert(QStringLiteral("fileName"), fi.fileName());
    m.insert(QStringLiteral("baseName"), baseName);
    m.insert(QStringLiteral("extension"), ext);
    m.insert(QStringLiteral("fileExt"), ext.toUpper());
    m.insert(QStringLiteral("dirPath"), QDir::cleanPath(fi.absolutePath()));
    m.insert(QStringLiteral("folderName"), QFileInfo(fi.absolutePath()).fileName());
    m.insert(QStringLiteral("thumbUrl"), MediaLibrary::thumbUrl(clean));

    const bool isSym = fi.isSymLink();
    m.insert(QStringLiteral("isSymlink"), isSym);
    m.insert(QStringLiteral("symlinkTarget"), isSym ? fi.symLinkTarget() : QString());
    m.insert(QStringLiteral("canonicalPath"), exists ? fi.canonicalFilePath() : clean);

    // MIME info (just like Dolphin / Finder)
    const QMimeDatabase mimeDb;
    const QMimeType mime = mimeDb.mimeTypeForFile(fi);
    m.insert(QStringLiteral("mimeType"), mime.name());
    m.insert(QStringLiteral("mimeComment"), mime.comment().isEmpty() ? mime.name() : mime.comment());

    // Size & POSIX stat info
    const qint64 sz = exists ? fi.size() : dbInfo.value(QStringLiteral("fileSize")).toLongLong();
    m.insert(QStringLiteral("fileSize"), sz);
    m.insert(QStringLiteral("fileSizeText"), formatBytesHuman(sz));
    m.insert(QStringLiteral("exactBytesText"), formatExactBytes(sz));

#ifndef Q_OS_WIN
    struct stat st{};
    bool hasStat = false;
    if (exists) {
        const QByteArray pBytes = QFile::encodeName(clean);
        if (::stat(pBytes.constData(), &st) == 0) {
            hasStat = true;
        }
    }

    if (hasStat) {
        const qint64 diskBytes = static_cast<qint64>(st.st_blocks) * 512LL;
        m.insert(QStringLiteral("diskSizeBytes"), diskBytes);
        m.insert(QStringLiteral("diskSizeText"), formatBytesHuman(diskBytes));
        m.insert(QStringLiteral("inode"), static_cast<qulonglong>(st.st_ino));
        m.insert(QStringLiteral("hardLinks"), static_cast<int>(st.st_nlink));
        m.insert(QStringLiteral("isOwner"), st.st_uid == ::geteuid());
        m.insert(QStringLiteral("permissionsSymbolic"), formatPermissionsSymbolic(st.st_mode, isSym));
        m.insert(QStringLiteral("permissionsOctal"),
                 QStringLiteral("0%1").arg(static_cast<unsigned int>(st.st_mode & 07777), 3, 8, QLatin1Char('0')));
        m.insert(QStringLiteral("ownerRead"), (st.st_mode & S_IRUSR) != 0);
        m.insert(QStringLiteral("ownerWrite"), (st.st_mode & S_IWUSR) != 0);
        m.insert(QStringLiteral("ownerExec"), (st.st_mode & S_IXUSR) != 0);
        m.insert(QStringLiteral("groupRead"), (st.st_mode & S_IRGRP) != 0);
        m.insert(QStringLiteral("groupWrite"), (st.st_mode & S_IWGRP) != 0);
        m.insert(QStringLiteral("groupExec"), (st.st_mode & S_IXGRP) != 0);
        m.insert(QStringLiteral("otherRead"), (st.st_mode & S_IROTH) != 0);
        m.insert(QStringLiteral("otherWrite"), (st.st_mode & S_IWOTH) != 0);
        m.insert(QStringLiteral("otherExec"), (st.st_mode & S_IXOTH) != 0);
    } else
#endif
    {
        m.insert(QStringLiteral("diskSizeBytes"), 0);
        m.insert(QStringLiteral("diskSizeText"), QStringLiteral("—"));
        m.insert(QStringLiteral("inode"), 0);
        m.insert(QStringLiteral("hardLinks"), 0);
#ifdef Q_OS_WIN
        m.insert(QStringLiteral("isOwner"), false);
        m.insert(QStringLiteral("permissionsSymbolic"), fi.isWritable() ? QStringLiteral("Read / Write") : QStringLiteral("Read-only"));
#else
        m.insert(QStringLiteral("isOwner"), false);
        m.insert(QStringLiteral("permissionsSymbolic"), QStringLiteral("—"));
#endif
        m.insert(QStringLiteral("permissionsOctal"), QString());
        m.insert(QStringLiteral("ownerRead"), fi.isReadable());
        m.insert(QStringLiteral("ownerWrite"), fi.isWritable());
        m.insert(QStringLiteral("ownerExec"), fi.isExecutable());
        m.insert(QStringLiteral("groupRead"), false);
        m.insert(QStringLiteral("groupWrite"), false);
        m.insert(QStringLiteral("groupExec"), false);
        m.insert(QStringLiteral("otherRead"), false);
        m.insert(QStringLiteral("otherWrite"), false);
        m.insert(QStringLiteral("otherExec"), false);
    }

    const QString owner = fi.owner().isEmpty() ? QString::number(fi.ownerId()) : fi.owner();
    const QString group = fi.group().isEmpty() ? QString::number(fi.groupId()) : fi.group();
    m.insert(QStringLiteral("owner"), exists ? owner : QStringLiteral("—"));
    m.insert(QStringLiteral("group"), exists ? group : QStringLiteral("—"));
    m.insert(QStringLiteral("isReadable"), fi.isReadable());
    m.insert(QStringLiteral("isWritable"), fi.isWritable());
    m.insert(QStringLiteral("isExecutable"), fi.isExecutable());

    // Timestamps
    const QDateTime birth = fi.birthTime();
    const QDateTime mod = fi.lastModified();
    const QDateTime acc = fi.lastRead();
    m.insert(QStringLiteral("createdText"), exists && birth.isValid() ? formatDateTimeRich(birth) : QStringLiteral("—"));
    m.insert(QStringLiteral("modifiedText"), exists && mod.isValid() ? formatDateTimeRich(mod) : QStringLiteral("—"));
    m.insert(QStringLiteral("accessedText"), exists && acc.isValid() ? formatDateTimeRich(acc) : QStringLiteral("—"));

    // Storage / Volume
    const QStorageInfo vol(fi.absolutePath());
    if (vol.isValid()) {
        const QString fs = QString::fromUtf8(vol.fileSystemType());
        const QString freeTxt = formatBytesHuman(vol.bytesAvailable());
        const QString totalTxt = formatBytesHuman(vol.bytesTotal());
        QString summary = vol.rootPath();
        if (!vol.name().isEmpty()) summary += QStringLiteral(" [") + vol.name() + QStringLiteral("]");
        if (!fs.isEmpty()) summary += QStringLiteral(" (") + fs + QStringLiteral(")");
        summary += QStringLiteral(" · ") + freeTxt + QStringLiteral(" free of ") + totalTxt;
        m.insert(QStringLiteral("storageRoot"), vol.rootPath());
        m.insert(QStringLiteral("storageFsType"), fs);
        m.insert(QStringLiteral("storageSummary"), summary);
        m.insert(QStringLiteral("volumeBytesAvailable"), vol.bytesAvailable());
    } else {
        m.insert(QStringLiteral("storageRoot"), QString());
        m.insert(QStringLiteral("storageFsType"), QString());
        m.insert(QStringLiteral("storageSummary"), QStringLiteral("—"));
        m.insert(QStringLiteral("volumeBytesAvailable"), qint64(0));
    }

    // Rayhum Library Activity & Fallback Metadata
    const QString fallbackTitle = dbInfo.value(QStringLiteral("title")).toString();
    m.insert(QStringLiteral("title"), fallbackTitle.isEmpty() ? baseName : fallbackTitle);
    m.insert(QStringLiteral("artist"), dbInfo.value(QStringLiteral("artist")).toString());
    m.insert(QStringLiteral("album"), dbInfo.value(QStringLiteral("album")).toString());
    m.insert(QStringLiteral("genre"), dbInfo.value(QStringLiteral("genre")).toString());
    m.insert(QStringLiteral("duration"), dbInfo.value(QStringLiteral("duration")).toDouble());
    m.insert(QStringLiteral("durationText"), dbInfo.value(QStringLiteral("durationText")).toString());
    m.insert(QStringLiteral("width"), dbInfo.value(QStringLiteral("width")).toInt());
    m.insert(QStringLiteral("height"), dbInfo.value(QStringLiteral("height")).toInt());
    m.insert(QStringLiteral("resolutionText"), dbInfo.value(QStringLiteral("resolutionText")).toString());
    m.insert(QStringLiteral("playCount"), dbInfo.value(QStringLiteral("playCount")).toInt());
    m.insert(QStringLiteral("liked"), dbInfo.value(QStringLiteral("liked")).toBool());
    m.insert(QStringLiteral("lastPosition"), dbInfo.value(QStringLiteral("lastPosition")).toDouble());
    m.insert(QStringLiteral("lastPositionText"), dbInfo.value(QStringLiteral("lastPositionText")).toString());
    m.insert(QStringLiteral("progress"), dbInfo.value(QStringLiteral("progress")).toDouble());
    const qint64 lp = dbInfo.value(QStringLiteral("lastPlayed")).toLongLong();
    m.insert(QStringLiteral("lastPlayed"), lp);
    m.insert(QStringLiteral("lastPlayedText"),
             lp > 0 ? formatDateTimeRich(QDateTime::fromSecsSinceEpoch(lp)) : QStringLiteral("Never"));

    // Editable tags baseline (refined asynchronously by ffprobe)
    m.insert(QStringLiteral("tagTitle"), dbInfo.value(QStringLiteral("title")).toString());
    m.insert(QStringLiteral("tagArtist"), dbInfo.value(QStringLiteral("artist")).toString());
    m.insert(QStringLiteral("tagAlbum"), dbInfo.value(QStringLiteral("album")).toString());
    m.insert(QStringLiteral("tagAlbumArtist"), QString());
    m.insert(QStringLiteral("tagGenre"), dbInfo.value(QStringLiteral("genre")).toString());
    m.insert(QStringLiteral("tagDate"), QString());
    m.insert(QStringLiteral("tagTrack"), QString());
    m.insert(QStringLiteral("tagDisc"), QString());
    m.insert(QStringLiteral("tagComposer"), QString());
    m.insert(QStringLiteral("tagComment"), QString());

    const QString lowerExt = ext.toLower();
    const bool supportsTags = kLosslessTagExts.contains(lowerExt);
    m.insert(QStringLiteral("supportsTagEdit"), supportsTags);
    m.insert(QStringLiteral("canEditFile"), exists && fi.isWritable());
    m.insert(QStringLiteral("canEditTags"), exists && fi.isWritable() && supportsTags);
    m.insert(QStringLiteral("isLargeRemux"), kind == QStringLiteral("video") && sz >= 250LL * 1024 * 1024);

    if (!exists) {
        m.insert(QStringLiteral("tagEditNote"), QStringLiteral("File no longer exists on disk."));
    } else if (!fi.isWritable()) {
        m.insert(QStringLiteral("tagEditNote"), QStringLiteral("File is read-only. Enable owner write permission to edit."));
    } else if (!supportsTags) {
        m.insert(QStringLiteral("tagEditNote"),
                 QStringLiteral("Container format (%1) does not support lossless embedded tag editing. File name can still be renamed.").arg(ext.toUpper()));
    } else if (kind == QStringLiteral("video") && sz >= 250LL * 1024 * 1024) {
        m.insert(QStringLiteral("tagEditNote"),
                 QStringLiteral("Editing tags on large videos remuxes losslessly (no re-encoding) and may take a few seconds. File rename alone is instant."));
    } else {
        m.insert(QStringLiteral("tagEditNote"), QString());
    }

    m.insert(QStringLiteral("probedDetailed"), false);
    m.insert(QStringLiteral("videoStreams"), QVariantList());
    m.insert(QStringLiteral("audioStreams"), QVariantList());
    m.insert(QStringLiteral("subtitleStreams"), QVariantList());
    m.insert(QStringLiteral("chapters"), QVariantList());
    m.insert(QStringLiteral("extraTags"), QVariantList());
    m.insert(QStringLiteral("coverArt"), QVariantMap{{QStringLiteral("present"), false}});
    return m;
}

void enrichWithFfprobe(const QString &cleanPath, QVariantMap &out)
{
    QProcess proc;
    RayhumTools::configureSilentProcess(proc);
    proc.start(RayhumTools::findTool(QStringLiteral("ffprobe")), {
        QStringLiteral("-v"), QStringLiteral("quiet"),
        QStringLiteral("-print_format"), QStringLiteral("json"),
        QStringLiteral("-show_format"),
        QStringLiteral("-show_streams"),
        QStringLiteral("-show_chapters"),
        cleanPath
    });
    if (!proc.waitForFinished(8000) || proc.exitCode() != 0) {
        out.insert(QStringLiteral("probedDetailed"), true);
        return;
    }

    const QJsonDocument doc = QJsonDocument::fromJson(proc.readAllStandardOutput());
    if (!doc.isObject()) {
        out.insert(QStringLiteral("probedDetailed"), true);
        return;
    }

    const QJsonObject root = doc.object();
    const QJsonObject fmt = root.value(QStringLiteral("format")).toObject();
    const QJsonArray streams = root.value(QStringLiteral("streams")).toArray();
    const QJsonArray chapters = root.value(QStringLiteral("chapters")).toArray();

    // Container info
    const QString fmtName = fmt.value(QStringLiteral("format_name")).toString();
    const QString fmtLong = fmt.value(QStringLiteral("format_long_name")).toString();
    const double dur = fmt.value(QStringLiteral("duration")).toString().toDouble();
    const qint64 overallBps = fmt.value(QStringLiteral("bit_rate")).toString().toLongLong();

    out.insert(QStringLiteral("formatName"), fmtName);
    out.insert(QStringLiteral("formatLongName"), fmtLong.isEmpty() ? fmtName.toUpper() : fmtLong);
    if (dur > 0.0) {
        out.insert(QStringLiteral("duration"), dur);
        out.insert(QStringLiteral("durationText"), MpvController::formatTime(dur));
        out.insert(QStringLiteral("durationExactText"), formatExactDuration(dur));
    } else {
        out.insert(QStringLiteral("durationExactText"), out.value(QStringLiteral("durationText")).toString());
    }
    out.insert(QStringLiteral("overallBitrateBps"), overallBps);
    out.insert(QStringLiteral("overallBitrateText"), overallBps > 0 ? formatBitrateBps(overallBps) : QStringLiteral("—"));

    // Merge tags from container format.tags + primary audio stream tags (critical for Ogg/Opus!)
    QMap<QString, QString> mergedTags;       // lowercase key -> value
    QMap<QString, QString> originalKeyNames; // lowercase key -> display key
    auto ingestTags = [&](const QJsonObject &tagsObj, bool overwrite) {
        for (auto it = tagsObj.constBegin(); it != tagsObj.constEnd(); ++it) {
            const QString k = it.key().trimmed();
            const QString v = it.value().toString().trimmed();
            if (k.isEmpty() || v.isEmpty()) continue;
            const QString lk = k.toLower();
            if (overwrite || !mergedTags.contains(lk)) {
                mergedTags.insert(lk, v);
                originalKeyNames.insert(lk, k);
            }
        }
    };

    // First pull primary audio stream tags as fallback (Ogg/Opus stores Vorbis comments there)
    for (const QJsonValue &sv : streams) {
        const QJsonObject s = sv.toObject();
        if (s.value(QStringLiteral("codec_type")).toString() == QStringLiteral("audio")) {
            ingestTags(s.value(QStringLiteral("tags")).toObject(), false);
            break;
        }
    }
    // Container format tags take precedence
    ingestTags(fmt.value(QStringLiteral("tags")).toObject(), true);

    auto pickTag = [&](const QStringList &keys, QSet<QString> &consumed) -> QString {
        QString val;
        for (const QString &k : keys) {
            const QString lk = k.toLower();
            if (mergedTags.contains(lk)) {
                if (val.isEmpty()) val = mergedTags.value(lk);
                consumed.insert(lk);
            }
        }
        return val;
    };

    QSet<QString> consumedKeys;
    const QString tTitle = pickTag({QStringLiteral("title")}, consumedKeys);
    const QString tArtist = pickTag({QStringLiteral("artist"), QStringLiteral("performer")}, consumedKeys);
    const QString tAlbum = pickTag({QStringLiteral("album"), QStringLiteral("show")}, consumedKeys);
    const QString tAlbumArtist = pickTag({QStringLiteral("album_artist"), QStringLiteral("albumartist"), QStringLiteral("tpe2")}, consumedKeys);
    const QString tGenre = pickTag({QStringLiteral("genre")}, consumedKeys);
    const QString tDate = pickTag({QStringLiteral("date"), QStringLiteral("year"), QStringLiteral("tyer"), QStringLiteral("tdrc")}, consumedKeys);
    const QString tTrack = pickTag({QStringLiteral("track"), QStringLiteral("tracknumber"), QStringLiteral("trck")}, consumedKeys);
    const QString tDisc = pickTag({QStringLiteral("disc"), QStringLiteral("discnumber"), QStringLiteral("tpos")}, consumedKeys);
    const QString tComposer = pickTag({QStringLiteral("composer"), QStringLiteral("tcom")}, consumedKeys);
    const QString tComment = pickTag({QStringLiteral("comment"), QStringLiteral("description"), QStringLiteral("synopsis")}, consumedKeys);
    const QString encoder = pickTag({QStringLiteral("encoder"), QStringLiteral("writing_application"), QStringLiteral("encoded_by")}, consumedKeys);

    out.insert(QStringLiteral("tagTitle"), tTitle);
    out.insert(QStringLiteral("tagArtist"), tArtist);
    out.insert(QStringLiteral("tagAlbum"), tAlbum);
    out.insert(QStringLiteral("tagAlbumArtist"), tAlbumArtist);
    out.insert(QStringLiteral("tagGenre"), tGenre);
    out.insert(QStringLiteral("tagDate"), tDate);
    out.insert(QStringLiteral("tagTrack"), tTrack);
    out.insert(QStringLiteral("tagDisc"), tDisc);
    out.insert(QStringLiteral("tagComposer"), tComposer);
    out.insert(QStringLiteral("tagComment"), tComment);
    out.insert(QStringLiteral("encoder"), encoder);

    if (!tTitle.isEmpty()) out.insert(QStringLiteral("title"), tTitle);
    if (!tArtist.isEmpty()) out.insert(QStringLiteral("artist"), tArtist);
    if (!tAlbum.isEmpty()) out.insert(QStringLiteral("album"), tAlbum);
    if (!tGenre.isEmpty()) out.insert(QStringLiteral("genre"), tGenre);

    // Extra read-only embedded tags (everything else in the file)
    QVariantList extraTags;
    for (auto it = mergedTags.constBegin(); it != mergedTags.constEnd(); ++it) {
        if (consumedKeys.contains(it.key())) continue;
        // Skip purely stream-internal tags when redundant
        if (it.key() == QStringLiteral("language") || it.key() == QStringLiteral("handler_name")
            || it.key() == QStringLiteral("vendor_id")) {
            continue;
        }
        extraTags.append(QVariantMap{
            {QStringLiteral("key"), originalKeyNames.value(it.key(), it.key())},
            {QStringLiteral("value"), it.value()},
        });
    }
    out.insert(QStringLiteral("extraTags"), extraTags);

    // Parse streams
    QVariantList videoStreams;
    QVariantList audioStreams;
    QVariantList subtitleStreams;
    QVariantMap coverArt{{QStringLiteral("present"), false}};

    for (const QJsonValue &sv : streams) {
        const QJsonObject s = sv.toObject();
        const QString ctype = s.value(QStringLiteral("codec_type")).toString();
        const QString cname = s.value(QStringLiteral("codec_name")).toString();
        const QString clong = s.value(QStringLiteral("codec_long_name")).toString();
        const QJsonObject disp = s.value(QStringLiteral("disposition")).toObject();
        const QJsonObject stags = s.value(QStringLiteral("tags")).toObject();

        auto streamTag = [&](const QString &key) -> QString {
            for (auto it = stags.constBegin(); it != stags.constEnd(); ++it) {
                if (it.key().compare(key, Qt::CaseInsensitive) == 0) {
                    return it.value().toString().trimmed();
                }
            }
            return {};
        };

        const bool isDefault = disp.value(QStringLiteral("default")).toInt() != 0;
        const bool isForced = disp.value(QStringLiteral("forced")).toInt() != 0;
        const bool isAttachedPic = disp.value(QStringLiteral("attached_pic")).toInt() != 0;
        const QString lang = formatLanguage(streamTag(QStringLiteral("language")));
        const QString stitle = streamTag(QStringLiteral("title"));

        if (ctype == QStringLiteral("video")) {
            const int w = s.value(QStringLiteral("width")).toInt();
            const int h = s.value(QStringLiteral("height")).toInt();
            if (isAttachedPic) {
                const QString cdisp = prettyCodec(cname, clong);
                coverArt = QVariantMap{
                    {QStringLiteral("present"), true},
                    {QStringLiteral("codec"), cdisp},
                    {QStringLiteral("width"), w},
                    {QStringLiteral("height"), h},
                    {QStringLiteral("pixFmt"), s.value(QStringLiteral("pix_fmt")).toString()},
                    {QStringLiteral("summary"), (w > 0 && h > 0)
                        ? QStringLiteral("%1 × %2 · %3").arg(w).arg(h).arg(cdisp)
                        : cdisp},
                };
                continue;
            }

            const QString profile = s.value(QStringLiteral("profile")).toString();
            const int level = s.value(QStringLiteral("level")).toInt();
            const QString pixFmt = s.value(QStringLiteral("pix_fmt")).toString();
            const int bpr = s.value(QStringLiteral("bits_per_raw_sample")).toString().toInt();
            const QString bitDepth = inferBitDepth(bpr, 0, pixFmt);
            QString fpsText = formatFpsRatio(s.value(QStringLiteral("avg_frame_rate")).toString());
            if (fpsText.isEmpty()) fpsText = formatFpsRatio(s.value(QStringLiteral("r_frame_rate")).toString());
            const qint64 sbps = s.value(QStringLiteral("bit_rate")).toString().toLongLong();
            const QString dar = s.value(QStringLiteral("display_aspect_ratio")).toString();
            const QString sar = s.value(QStringLiteral("sample_aspect_ratio")).toString();

            // Color & HDR classification
            const QString cSpace = s.value(QStringLiteral("color_space")).toString();
            const QString cPrim = s.value(QStringLiteral("color_primaries")).toString();
            const QString cTransfer = s.value(QStringLiteral("color_transfer")).toString();
            const QString cRange = s.value(QStringLiteral("color_range")).toString();

            bool isDovi = false;
            int rotation = streamTag(QStringLiteral("rotate")).toInt();
            const QJsonArray sideData = s.value(QStringLiteral("side_data_list")).toArray();
            for (const QJsonValue &sdv : sideData) {
                const QJsonObject sd = sdv.toObject();
                const QString sdType = sd.value(QStringLiteral("side_data_type")).toString();
                if (sdType.contains(QStringLiteral("DOVI"), Qt::CaseInsensitive)) {
                    isDovi = true;
                }
                if (rotation == 0 && sd.contains(QStringLiteral("rotation"))) {
                    rotation = qRound(sd.value(QStringLiteral("rotation")).toDouble());
                }
            }

            QString hdrTag = QStringLiteral("SDR");
            if (isDovi) hdrTag = QStringLiteral("Dolby Vision");
            else if (cTransfer == QStringLiteral("smpte2084")) hdrTag = QStringLiteral("HDR10 (PQ)");
            else if (cTransfer == QStringLiteral("arib-std-b67")) hdrTag = QStringLiteral("HDR (HLG)");

            QStringList colorParts;
            if (!cPrim.isEmpty() && cPrim != QStringLiteral("unknown")) colorParts << cPrim.toUpper();
            else if (!cSpace.isEmpty() && cSpace != QStringLiteral("unknown")) colorParts << cSpace.toUpper();
            colorParts << hdrTag;
            if (cRange == QStringLiteral("tv")) colorParts << QStringLiteral("Limited range");
            else if (cRange == QStringLiteral("pc")) colorParts << QStringLiteral("Full range");

            QString codecSummary = prettyCodec(cname, clong);
            if (!profile.isEmpty()) codecSummary += QStringLiteral(" (") + profile + QStringLiteral(")");
            if (level > 0) codecSummary += QStringLiteral(" · L%1.%2").arg(level / 10).arg(level % 10);

            QString resSummary;
            if (w > 0 && h > 0) {
                resSummary = QStringLiteral("%1 × %2").arg(w).arg(h);
                const QString badge = formatResolutionBadge(w, h);
                if (!badge.isEmpty()) resSummary += QStringLiteral(" (") + badge + QStringLiteral(")");
                if (!dar.isEmpty() && dar != QStringLiteral("0:1")) {
                    resSummary += QStringLiteral(" · ") + dar;
                }
            }

            QString pixelSummary = pixFmt;
            if (!bitDepth.isEmpty()) {
                pixelSummary = pixelSummary.isEmpty()
                    ? bitDepth
                    : (bitDepth + QStringLiteral(" (") + pixFmt + QStringLiteral(")"));
            }

            videoStreams.append(QVariantMap{
                {QStringLiteral("index"), videoStreams.size() + 1},
                {QStringLiteral("codec"), codecSummary},
                {QStringLiteral("codecShort"), prettyCodec(cname, clong)},
                {QStringLiteral("resolution"), resSummary},
                {QStringLiteral("width"), w},
                {QStringLiteral("height"), h},
                {QStringLiteral("sar"), sar},
                {QStringLiteral("fps"), fpsText},
                {QStringLiteral("bitrate"), sbps > 0 ? formatBitrateBps(sbps) : QString()},
                {QStringLiteral("pixelFormat"), pixelSummary},
                {QStringLiteral("bitDepth"), bitDepth},
                {QStringLiteral("color"), colorParts.join(QStringLiteral(" · "))},
                {QStringLiteral("hdr"), hdrTag},
                {QStringLiteral("rotation"), rotation},
                {QStringLiteral("language"), lang},
                {QStringLiteral("title"), stitle},
                {QStringLiteral("isDefault"), isDefault},
            });

            if (videoStreams.size() == 1 && w > 0 && h > 0) {
                out.insert(QStringLiteral("width"), w);
                out.insert(QStringLiteral("height"), h);
                out.insert(QStringLiteral("resolutionText"), formatResolutionBadge(w, h));
            }
        } else if (ctype == QStringLiteral("audio")) {
            const QString profile = s.value(QStringLiteral("profile")).toString();
            const int sr = s.value(QStringLiteral("sample_rate")).toString().toInt();
            const int ch = s.value(QStringLiteral("channels")).toInt();
            const QString chLayout = s.value(QStringLiteral("channel_layout")).toString();
            const int bpr = s.value(QStringLiteral("bits_per_raw_sample")).toString().toInt();
            const int bpsSample = s.value(QStringLiteral("bits_per_sample")).toInt();
            const QString sampleFmt = s.value(QStringLiteral("sample_fmt")).toString();
            qint64 sbps = s.value(QStringLiteral("bit_rate")).toString().toLongLong();
            if (sbps <= 0 && out.value(QStringLiteral("kind")).toString() == QStringLiteral("music") && overallBps > 0) {
                sbps = overallBps;
            }

            QString codecSummary = prettyCodec(cname, clong);
            if (!profile.isEmpty() && !codecSummary.contains(profile, Qt::CaseInsensitive)) {
                codecSummary += QStringLiteral(" (") + profile + QStringLiteral(")");
            }

            audioStreams.append(QVariantMap{
                {QStringLiteral("index"), audioStreams.size() + 1},
                {QStringLiteral("codec"), codecSummary},
                {QStringLiteral("codecShort"), prettyCodec(cname, clong)},
                {QStringLiteral("bitrate"), sbps > 0 ? formatBitrateBps(sbps) : QString()},
                {QStringLiteral("sampleRate"), formatSampleRateHz(sr)},
                {QStringLiteral("bitDepth"), inferBitDepth(bpr, bpsSample, sampleFmt)},
                {QStringLiteral("channels"), formatChannelInfo(ch, chLayout)},
                {QStringLiteral("language"), lang},
                {QStringLiteral("title"), stitle},
                {QStringLiteral("isDefault"), isDefault},
            });
        } else if (ctype == QStringLiteral("subtitle")) {
            subtitleStreams.append(QVariantMap{
                {QStringLiteral("index"), subtitleStreams.size() + 1},
                {QStringLiteral("codec"), prettyCodec(cname, clong)},
                {QStringLiteral("language"), lang},
                {QStringLiteral("title"), stitle},
                {QStringLiteral("isDefault"), isDefault},
                {QStringLiteral("isForced"), isForced},
            });
        }
    }

    // Chapters
    QVariantList chapterList;
    for (int i = 0; i < chapters.size(); ++i) {
        const QJsonObject ch = chapters[i].toObject();
        const double st = ch.value(QStringLiteral("start_time")).toString().toDouble();
        const double en = ch.value(QStringLiteral("end_time")).toString().toDouble();
        const QJsonObject ctags = ch.value(QStringLiteral("tags")).toObject();
        QString ctitle = ctags.value(QStringLiteral("title")).toString().trimmed();
        if (ctitle.isEmpty()) ctitle = QStringLiteral("Chapter %1").arg(i + 1);
        chapterList.append(QVariantMap{
            {QStringLiteral("index"), i + 1},
            {QStringLiteral("startText"), MpvController::formatTime(st)},
            {QStringLiteral("endText"), MpvController::formatTime(en)},
            {QStringLiteral("title"), ctitle},
        });
    }

    QStringList streamParts;
    if (!videoStreams.isEmpty()) {
        streamParts << QStringLiteral("%1 video").arg(videoStreams.size());
    }
    if (!audioStreams.isEmpty()) {
        streamParts << QStringLiteral("%1 audio").arg(audioStreams.size());
    }
    if (!subtitleStreams.isEmpty()) {
        streamParts << (subtitleStreams.size() == 1
                            ? QStringLiteral("1 subtitle")
                            : QStringLiteral("%1 subtitles").arg(subtitleStreams.size()));
    }
    if (coverArt.value(QStringLiteral("present")).toBool()) {
        streamParts << QStringLiteral("1 cover image");
    }

    out.insert(QStringLiteral("videoStreams"), videoStreams);
    out.insert(QStringLiteral("audioStreams"), audioStreams);
    out.insert(QStringLiteral("subtitleStreams"), subtitleStreams);
    out.insert(QStringLiteral("chapters"), chapterList);
    out.insert(QStringLiteral("chapterCount"), chapterList.size());
    out.insert(QStringLiteral("coverArt"), coverArt);
    out.insert(QStringLiteral("streamSummary"), streamParts.isEmpty() ? QStringLiteral("—") : streamParts.join(QStringLiteral(" · ")));

    // Build clean plain-text technical summary for "Copy details"
    QStringList lines;
    lines << QStringLiteral("File: ") + out.value(QStringLiteral("fileName")).toString();
    lines << QStringLiteral("Path: ") + cleanPath;
    lines << QStringLiteral("Type: ") + out.value(QStringLiteral("mimeComment")).toString()
             + QStringLiteral(" (") + out.value(QStringLiteral("mimeType")).toString() + QStringLiteral(")");
    lines << QStringLiteral("Format: ") + out.value(QStringLiteral("formatLongName")).toString();
    lines << QStringLiteral("Size: ") + out.value(QStringLiteral("fileSizeText")).toString()
             + QStringLiteral(" (") + out.value(QStringLiteral("exactBytesText")).toString() + QStringLiteral(")");
    lines << QStringLiteral("Duration: ") + out.value(QStringLiteral("durationExactText")).toString();
    if (overallBps > 0) lines << QStringLiteral("Overall Bitrate: ") + formatBitrateBps(overallBps);
    lines << QStringLiteral("Permissions: ") + out.value(QStringLiteral("permissionsSymbolic")).toString()
             + QStringLiteral(" (") + out.value(QStringLiteral("permissionsOctal")).toString() + QStringLiteral(")  ")
             + out.value(QStringLiteral("owner")).toString() + QStringLiteral(":") + out.value(QStringLiteral("group")).toString();
    for (const QVariant &vv : videoStreams) {
        const QVariantMap vm = vv.toMap();
        lines << QStringLiteral("Video #%1: %2 · %3 · %4 · %5 · %6")
                     .arg(vm.value(QStringLiteral("index")).toInt())
                     .arg(vm.value(QStringLiteral("codec")).toString(),
                          vm.value(QStringLiteral("resolution")).toString(),
                          vm.value(QStringLiteral("fps")).toString(),
                          vm.value(QStringLiteral("pixelFormat")).toString(),
                          vm.value(QStringLiteral("color")).toString());
    }
    for (const QVariant &av : audioStreams) {
        const QVariantMap am = av.toMap();
        QStringList ap;
        ap << am.value(QStringLiteral("codec")).toString();
        if (!am.value(QStringLiteral("bitrate")).toString().isEmpty()) ap << am.value(QStringLiteral("bitrate")).toString();
        if (!am.value(QStringLiteral("sampleRate")).toString().isEmpty()) ap << am.value(QStringLiteral("sampleRate")).toString();
        if (!am.value(QStringLiteral("bitDepth")).toString().isEmpty()) ap << am.value(QStringLiteral("bitDepth")).toString();
        if (!am.value(QStringLiteral("channels")).toString().isEmpty()) ap << am.value(QStringLiteral("channels")).toString();
        if (!am.value(QStringLiteral("language")).toString().isEmpty()) ap << am.value(QStringLiteral("language")).toString();
        lines << QStringLiteral("Audio #%1: %2").arg(am.value(QStringLiteral("index")).toInt()).arg(ap.join(QStringLiteral(" · ")));
    }
    for (const QVariant &sv : subtitleStreams) {
        const QVariantMap sm = sv.toMap();
        QStringList sp;
        sp << sm.value(QStringLiteral("codec")).toString();
        if (!sm.value(QStringLiteral("language")).toString().isEmpty()) sp << sm.value(QStringLiteral("language")).toString();
        if (!sm.value(QStringLiteral("title")).toString().isEmpty()) sp << sm.value(QStringLiteral("title")).toString();
        lines << QStringLiteral("Subtitle #%1: %2").arg(sm.value(QStringLiteral("index")).toInt()).arg(sp.join(QStringLiteral(" · ")));
    }
    out.insert(QStringLiteral("technicalSummary"), lines.join(QLatin1Char('\n')));
    out.insert(QStringLiteral("probedDetailed"), true);
}

bool writeFlacTagsWithMetaflac(const QString &filePath, const QMap<QString, QString> &tags, QString &errorOut)
{
    if (!RayhumTools::hasTool(QStringLiteral("metaflac"))) return false;
    const QString metaflac = RayhumTools::findTool(QStringLiteral("metaflac"));

    struct FieldMap {
        QString canonKey;
        QString vorbisKey;
        QStringList aliasesToClear;
    };
    const QList<FieldMap> kFields = {
        {QStringLiteral("title"), QStringLiteral("TITLE"), {}},
        {QStringLiteral("artist"), QStringLiteral("ARTIST"), {QStringLiteral("PERFORMER")}},
        {QStringLiteral("album"), QStringLiteral("ALBUM"), {}},
        {QStringLiteral("album_artist"), QStringLiteral("ALBUMARTIST"), {QStringLiteral("ALBUM_ARTIST")}},
        {QStringLiteral("genre"), QStringLiteral("GENRE"), {}},
        {QStringLiteral("date"), QStringLiteral("DATE"), {QStringLiteral("YEAR")}},
        {QStringLiteral("track"), QStringLiteral("TRACKNUMBER"), {QStringLiteral("TRACK")}},
        {QStringLiteral("disc"), QStringLiteral("DISCNUMBER"), {QStringLiteral("DISC")}},
        {QStringLiteral("composer"), QStringLiteral("COMPOSER"), {}},
        {QStringLiteral("comment"), QStringLiteral("COMMENT"), {QStringLiteral("DESCRIPTION")}},
    };

    QStringList args;
    for (const FieldMap &fm : kFields) {
        if (!tags.contains(fm.canonKey)) continue;
        args << (QStringLiteral("--remove-tag=") + fm.vorbisKey);
        for (const QString &al : fm.aliasesToClear) {
            args << (QStringLiteral("--remove-tag=") + al);
        }
        const QString val = tags.value(fm.canonKey).trimmed();
        if (!val.isEmpty()) {
            args << (QStringLiteral("--set-tag=") + fm.vorbisKey + QLatin1Char('=') + val);
        }
    }
    if (args.isEmpty()) return true;
    args << filePath;

    QProcess proc;
    RayhumTools::configureSilentProcess(proc);
    proc.start(metaflac, args);
    if (!proc.waitForFinished(15000) || proc.exitCode() != 0) {
        errorOut = QString::fromUtf8(proc.readAllStandardError()).trimmed();
        if (errorOut.isEmpty()) errorOut = QStringLiteral("metaflac failed to update FLAC tags.");
        return false;
    }
    return true;
}

bool writeMkvTitleWithMkvpropedit(const QString &filePath, const QString &newTitle, QString &errorOut)
{
    if (!RayhumTools::hasTool(QStringLiteral("mkvpropedit"))) return false;
    const QString mkvpropedit = RayhumTools::findTool(QStringLiteral("mkvpropedit"));

    QStringList args = {filePath, QStringLiteral("--edit"), QStringLiteral("info")};
    if (newTitle.trimmed().isEmpty()) {
        args << QStringLiteral("--delete") << QStringLiteral("title");
    } else {
        args << QStringLiteral("--set") << (QStringLiteral("title=") + newTitle.trimmed());
    }

    QProcess proc;
    RayhumTools::configureSilentProcess(proc);
    proc.start(mkvpropedit, args);
    if (!proc.waitForFinished(15000) || proc.exitCode() != 0) {
        errorOut = QString::fromUtf8(proc.readAllStandardError()).trimmed();
        if (errorOut.isEmpty()) errorOut = QStringLiteral("mkvpropedit failed to update title.");
        return false;
    }
    return true;
}

bool writeTagsWithFfmpeg(const QString &filePath, const QString &extLower,
                         const QMap<QString, QString> &tags, QString &errorOut)
{
    if (!RayhumTools::hasTool(QStringLiteral("ffmpeg"))) {
        errorOut = QStringLiteral("ffmpeg was not found on this system.");
        return false;
    }
    const QString ffmpeg = RayhumTools::findTool(QStringLiteral("ffmpeg"));

    const QFileInfo fi(filePath);
    const QStorageInfo vol(fi.absolutePath());
    if (vol.isValid() && vol.bytesAvailable() > 0
        && vol.bytesAvailable() < fi.size() + 32LL * 1024 * 1024) {
        errorOut = QStringLiteral("Not enough free disk space on %1 to safely rewrite metadata (%2 needed).")
                       .arg(vol.rootPath(), formatBytesHuman(fi.size() + 32LL * 1024 * 1024));
        return false;
    }

    const quint32 rnd = QRandomGenerator::global()->generate();
    const QString tmpPath = QDir(fi.absolutePath()).filePath(
        QStringLiteral(".rayhum-meta-%1-%2.%3").arg(QCoreApplication::applicationPid()).arg(rnd).arg(extLower));

    const bool isOggOpus = (extLower == QStringLiteral("ogg") || extLower == QStringLiteral("opus"));
    const bool isMp3 = (extLower == QStringLiteral("mp3"));
    const bool isMp4Family = (extLower == QStringLiteral("mp4") || extLower == QStringLiteral("m4a")
                              || extLower == QStringLiteral("m4v") || extLower == QStringLiteral("mov"));

    auto runPass = [&](bool allStreams) -> bool {
        QFile::remove(tmpPath);
        QStringList args;
        args << QStringLiteral("-y") << QStringLiteral("-v") << QStringLiteral("error")
             << QStringLiteral("-i") << filePath;
        if (allStreams) {
            args << QStringLiteral("-map") << QStringLiteral("0");
        } else {
            args << QStringLiteral("-map") << QStringLiteral("0:v?")
                 << QStringLiteral("-map") << QStringLiteral("0:a?")
                 << QStringLiteral("-map") << QStringLiteral("0:s?");
        }
        args << QStringLiteral("-c") << QStringLiteral("copy")
             << QStringLiteral("-map_metadata") << QStringLiteral("0")
             << QStringLiteral("-map_chapters") << QStringLiteral("0");

        if (isMp3) {
            args << QStringLiteral("-id3v2_version") << QStringLiteral("3");
        } else if (isMp4Family) {
            args << QStringLiteral("-movflags") << QStringLiteral("+faststart");
        }

        for (auto it = tags.constBegin(); it != tags.constEnd(); ++it) {
            const QString kv = it.key() + QLatin1Char('=') + it.value().trimmed();
            args << QStringLiteral("-metadata") << kv;
            if (isOggOpus) {
                args << QStringLiteral("-metadata:s:a:0") << kv;
            }
        }
        args << tmpPath;

        QProcess proc;
        RayhumTools::configureSilentProcess(proc);
        proc.start(ffmpeg, args);
        // Scale timeout for large lossless video remuxes (up to 3 minutes)
        const int timeoutMs = fi.size() > 500LL * 1024 * 1024 ? 180000 : 45000;
        if (!proc.waitForFinished(timeoutMs)) {
            proc.kill();
            proc.waitForFinished(2000);
            errorOut = QStringLiteral("Timed out while writing metadata.");
            QFile::remove(tmpPath);
            return false;
        }
        if (proc.exitCode() != 0) {
            errorOut = QString::fromUtf8(proc.readAllStandardError()).trimmed();
            QFile::remove(tmpPath);
            return false;
        }
        const QFileInfo tmpInfo(tmpPath);
        if (!tmpInfo.exists() || tmpInfo.size() <= 0) {
            errorOut = QStringLiteral("Metadata writer produced an empty file.");
            QFile::remove(tmpPath);
            return false;
        }
        return true;
    };

    if (!runPass(true)) {
        // Fallback for containers with uncopyable data/timecode streams (e.g. MOV tmcd)
        if (!runPass(false)) {
            if (errorOut.isEmpty()) errorOut = QStringLiteral("ffmpeg failed to save metadata.");
            return false;
        }
    }

    // Preserve original file permissions before atomic swap
    const QFile::Permissions origPerms = fi.permissions();
    QFile::setPermissions(tmpPath, origPerms);

#ifdef Q_OS_WIN
    const std::wstring tmpW = QDir::toNativeSeparators(tmpPath).toStdWString();
    const std::wstring dstW = QDir::toNativeSeparators(filePath).toStdWString();
    if (!MoveFileExW(tmpW.c_str(), dstW.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) {
        QFile::remove(tmpPath);
        errorOut = QStringLiteral("Could not replace original file (file may be open in another app or locked).");
        return false;
    }
#else
    const QByteArray tmpBytes = QFile::encodeName(tmpPath);
    const QByteArray dstBytes = QFile::encodeName(filePath);
    if (::rename(tmpBytes.constData(), dstBytes.constData()) != 0) {
        QFile::remove(tmpPath);
        errorOut = QStringLiteral("Could not replace original file (permission denied or filesystem lock).");
        return false;
    }
#endif
    return true;
}

} // namespace

QVariantMap MediaLibrary::quickFileProperties(const QString &path) const
{
    const QString clean = normalizeLocalPathProp(path);
    const QVariantMap dbInfo = mediaInfoFor(clean);
    return collectFilesystemBaseline(clean, dbInfo);
}

void MediaLibrary::requestFullProperties(const QString &path)
{
    const QString clean = normalizeLocalPathProp(path);
    if (clean.isEmpty()) return;

    const QVariantMap dbInfo = mediaInfoFor(clean);
    const auto alive = m_alive;

    auto future = QtConcurrent::run([this, alive, clean, dbInfo]() {
        QVariantMap props = collectFilesystemBaseline(clean, dbInfo);
        if (props.value(QStringLiteral("exists")).toBool()) {
            enrichWithFfprobe(clean, props);
        } else {
            props.insert(QStringLiteral("probedDetailed"), true);
        }
        if (!alive->load()) return;
        QMetaObject::invokeMethod(this, [this, alive, clean, props]() {
            if (!alive->load()) return;
            emit fullPropertiesReady(clean, props);
        }, Qt::QueuedConnection);
    });
    Q_UNUSED(future);
}

void MediaLibrary::saveFileProperties(const QString &path, const QVariantMap &edits)
{
    const QString cleanOld = normalizeLocalPathProp(path);
    if (cleanOld.isEmpty()) {
        emit filePropertiesSaved({
            {QStringLiteral("ok"), false},
            {QStringLiteral("error"), QStringLiteral("Invalid file path.")},
        });
        return;
    }

    const QVariantMap dbInfo = mediaInfoFor(cleanOld);
    const auto alive = m_alive;

    auto future = QtConcurrent::run([this, alive, cleanOld, dbInfo, edits]() {
        auto fail = [&](const QString &msg) {
            if (!alive->load()) return;
            QMetaObject::invokeMethod(this, [this, alive, cleanOld, msg]() {
                if (!alive->load()) return;
                emit filePropertiesSaved({
                    {QStringLiteral("ok"), false},
                    {QStringLiteral("oldPath"), cleanOld},
                    {QStringLiteral("newPath"), cleanOld},
                    {QStringLiteral("error"), msg},
                });
            }, Qt::QueuedConnection);
        };

        const QFileInfo fi(cleanOld);
        if (!fi.exists() || !fi.isFile()) {
            fail(QStringLiteral("File no longer exists on disk."));
            return;
        }

        const auto [oldBase, oldExt] = splitBaseAndExt(fi.fileName());
        const QString extLower = oldExt.toLower();
        const QString dirPath = QDir::cleanPath(fi.absolutePath());

        // 1. Validate requested filename rename
        QString newBase = edits.contains(QStringLiteral("baseName"))
            ? edits.value(QStringLiteral("baseName")).toString().trimmed()
            : oldBase;
        if (newBase.isEmpty()) {
            fail(QStringLiteral("File name cannot be empty."));
            return;
        }
        if (newBase.contains(QLatin1Char('/')) || newBase.contains(QLatin1Char('\\'))
            || newBase.contains(QChar(0)) || newBase == QStringLiteral(".") || newBase == QStringLiteral("..")) {
            fail(QStringLiteral("File name contains invalid characters."));
            return;
        }
        const QString newFileName = oldExt.isEmpty() ? newBase : (newBase + QLatin1Char('.') + oldExt);
        const QString targetPath = QDir::cleanPath(QDir(dirPath).filePath(newFileName));
        const bool wantRename = (newFileName != fi.fileName());
        if (wantRename && QFileInfo::exists(targetPath)) {
            fail(QStringLiteral("A file named \"%1\" already exists in this folder.").arg(newFileName));
            return;
        }

        // 2. Determine permission changes (POSIX owner only)
#ifndef Q_OS_WIN
        struct stat st{};
        const bool hasStat = (::stat(QFile::encodeName(cleanOld).constData(), &st) == 0);
        const bool isOwner = hasStat && (st.st_uid == ::geteuid());
        const bool wantPermUpdate = isOwner && edits.value(QStringLiteral("permissionsChanged")).toBool();
        mode_t desiredMode = hasStat ? (st.st_mode & 07777) : 0644;
        if (wantPermUpdate) {
            auto setBit = [&](const QString &key, mode_t bit) {
                if (edits.contains(key)) {
                    if (edits.value(key).toBool()) desiredMode |= bit;
                    else desiredMode &= ~bit;
                }
            };
            setBit(QStringLiteral("ownerWrite"), S_IWUSR);
            setBit(QStringLiteral("groupRead"), S_IRGRP);
            setBit(QStringLiteral("groupWrite"), S_IWGRP);
            setBit(QStringLiteral("otherRead"), S_IROTH);
            setBit(QStringLiteral("otherWrite"), S_IWOTH);
        }
#endif

        // 3. Determine changed embedded tags
        const bool tagsChanged = edits.value(QStringLiteral("tagsChanged")).toBool();
        const QVariantMap editedTagsVar = edits.value(QStringLiteral("tags")).toMap();
        QMap<QString, QString> tagMap;
        if (tagsChanged) {
            for (auto it = editedTagsVar.constBegin(); it != editedTagsVar.constEnd(); ++it) {
                tagMap.insert(it.key(), it.value().toString().trimmed());
            }
        }

#ifndef Q_OS_WIN
        // If user enabled owner write permission on a read-only file, apply BEFORE writing tags/renaming
        if (wantPermUpdate && (desiredMode & S_IWUSR) && !(st.st_mode & S_IWUSR)) {
            if (::chmod(QFile::encodeName(cleanOld).constData(), desiredMode) != 0) {
                fail(QStringLiteral("Could not update file permissions."));
                return;
            }
        }
#endif

        QString workingPath = cleanOld;
        bool tagsWritten = false;

        // 4. Write embedded tags losslessly (only if actually changed)
        if (tagsChanged && !tagMap.isEmpty()) {
            if (!kLosslessTagExts.contains(extLower)) {
                fail(QStringLiteral("Embedded metadata editing is not supported for .%1 files.").arg(extLower));
                return;
            }
            if (!QFileInfo(workingPath).isWritable()) {
                fail(QStringLiteral("File is read-only. Enable owner write permission first."));
                return;
            }

            QString tagErr;
            bool ok = false;
            if (extLower == QStringLiteral("flac")
                && RayhumTools::hasTool(QStringLiteral("metaflac"))) {
                ok = writeFlacTagsWithMetaflac(workingPath, tagMap, tagErr);
            } else if ((extLower == QStringLiteral("mkv") || extLower == QStringLiteral("mka") || extLower == QStringLiteral("webm"))
                       && tagMap.size() == 1 && tagMap.contains(QStringLiteral("title"))
                       && RayhumTools::hasTool(QStringLiteral("mkvpropedit"))) {
                ok = writeMkvTitleWithMkvpropedit(workingPath, tagMap.value(QStringLiteral("title")), tagErr);
            } else {
                ok = writeTagsWithFfmpeg(workingPath, extLower, tagMap, tagErr);
            }

            if (!ok) {
                fail(tagErr.isEmpty() ? QStringLiteral("Failed to write metadata to file.") : tagErr);
                return;
            }
            tagsWritten = true;
        }

        // 5. Rename file on disk if requested
        bool renamed = false;
        if (wantRename) {
            if (!QFile::rename(workingPath, targetPath)) {
                fail(QStringLiteral("Could not rename file to \"%1\" (permission denied or file locked).").arg(newFileName));
                return;
            }
            workingPath = targetPath;
            renamed = true;
        }

        // 6. Apply final permissions (including setting read-only AFTER tag write/rename!)
        bool permissionsUpdated = false;
#ifndef Q_OS_WIN
        if (wantPermUpdate) {
            if (::chmod(QFile::encodeName(workingPath).constData(), desiredMode) != 0) {
                fail(QStringLiteral("File changes were saved, but updating permissions failed."));
                return;
            }
            permissionsUpdated = true;
        }
#endif

        // 7. Re-read fresh authoritative properties from disk + ffprobe
        QVariantMap refreshedDb = dbInfo;
        refreshedDb.insert(QStringLiteral("path"), workingPath);
        QVariantMap freshProps = collectFilesystemBaseline(workingPath, refreshedDb);
        enrichWithFfprobe(workingPath, freshProps);

        const QString finalTagTitle = freshProps.value(QStringLiteral("tagTitle")).toString().trimmed();
        const QString finalTitle = !finalTagTitle.isEmpty()
            ? finalTagTitle
            : cleanTitleFromFilename(QFileInfo(workingPath).fileName());
        const QString finalArtist = freshProps.value(QStringLiteral("tagArtist")).toString().trimmed();
        const QString finalAlbum = freshProps.value(QStringLiteral("tagAlbum")).toString().trimmed();
        const QString finalGenre = freshProps.value(QStringLiteral("tagGenre")).toString().trimmed();
        freshProps.insert(QStringLiteral("title"), finalTitle);

        if (!alive->load()) return;
        QMetaObject::invokeMethod(this, [this, alive, cleanOld, workingPath, renamed, tagsWritten,
                                         permissionsUpdated, finalTitle, finalArtist, finalAlbum,
                                         finalGenre, freshProps]() mutable {
            if (!alive->load()) return;

            const QFileInfo newFi(workingPath);
            if (m_db.isOpen()) {
                m_persistSeq->fetch_add(1);
                QMutexLocker writeLock(m_writeMutex.get());

                if (renamed) {
                    QSqlQuery upd(m_db);
                    upd.prepare(QStringLiteral(
                        "UPDATE media_items SET path = ?, file_name = ?, title = ?, artist = ?, album = ?, "
                        "genre = ?, file_size = ?, mtime = ?, probed = 1 WHERE path = ?"));
                    upd.addBindValue(workingPath);
                    upd.addBindValue(newFi.fileName());
                    upd.addBindValue(finalTitle);
                    upd.addBindValue(finalArtist);
                    upd.addBindValue(finalAlbum);
                    upd.addBindValue(finalGenre);
                    upd.addBindValue(newFi.size());
                    upd.addBindValue(newFi.lastModified().toSecsSinceEpoch());
                    upd.addBindValue(cleanOld);
                    upd.exec();

                    QSqlQuery updState(m_db);
                    updState.prepare(QStringLiteral("UPDATE OR REPLACE playback_states SET path = ? WHERE path = ?"));
                    updState.addBindValue(workingPath);
                    updState.addBindValue(cleanOld);
                    updState.exec();

                    QSqlQuery updPl(m_db);
                    updPl.prepare(QStringLiteral("UPDATE playlist_entries SET path = ?, title = ? WHERE path = ?"));
                    updPl.addBindValue(workingPath);
                    updPl.addBindValue(finalTitle);
                    updPl.addBindValue(cleanOld);
                    updPl.exec();

                    // Migrate saved session queue paths if present
                    const QVariantMap sq = savedSessionQueue();
                    QStringList qPaths = sq.value(QStringLiteral("paths")).toStringList();
                    bool qChanged = false;
                    for (QString &qp : qPaths) {
                        if (normalizeLocalPathProp(qp) == cleanOld) {
                            qp = workingPath;
                            qChanged = true;
                        }
                    }
                    if (qChanged) {
                        saveSessionQueue(qPaths,
                                         sq.value(QStringLiteral("currentIndex"), 0).toInt(),
                                         sq.value(QStringLiteral("shuffled")).toBool(),
                                         sq.value(QStringLiteral("loopMode"), QStringLiteral("off")).toString());
                    }
                } else {
                    QSqlQuery upd(m_db);
                    upd.prepare(QStringLiteral(
                        "UPDATE media_items SET title = ?, artist = ?, album = ?, genre = ?, "
                        "file_size = ?, mtime = ?, probed = 1 WHERE path = ?"));
                    upd.addBindValue(finalTitle);
                    upd.addBindValue(finalArtist);
                    upd.addBindValue(finalAlbum);
                    upd.addBindValue(finalGenre);
                    upd.addBindValue(newFi.size());
                    upd.addBindValue(newFi.lastModified().toSecsSinceEpoch());
                    upd.addBindValue(workingPath);
                    upd.exec();

                    QSqlQuery updPl(m_db);
                    updPl.prepare(QStringLiteral("UPDATE playlist_entries SET title = ? WHERE path = ?"));
                    updPl.addBindValue(finalTitle);
                    updPl.addBindValue(workingPath);
                    updPl.exec();
                }
            }

            m_paletteCache.remove(cleanOld);
            m_paletteCache.remove(workingPath);
            ++m_statsRevision;
            reloadAllModels();
            emit statsRevisionChanged();

            // Refresh library activity fields on returned map from updated index
            const QVariantMap latestDb = mediaInfoFor(workingPath);
            freshProps.insert(QStringLiteral("playCount"), latestDb.value(QStringLiteral("playCount")).toInt());
            freshProps.insert(QStringLiteral("liked"), latestDb.value(QStringLiteral("liked")).toBool());

            emit filePropertiesSaved({
                {QStringLiteral("ok"), true},
                {QStringLiteral("oldPath"), cleanOld},
                {QStringLiteral("newPath"), workingPath},
                {QStringLiteral("renamed"), renamed},
                {QStringLiteral("tagsWritten"), tagsWritten},
                {QStringLiteral("permissionsUpdated"), permissionsUpdated},
                {QStringLiteral("title"), finalTitle},
                {QStringLiteral("artist"), finalArtist},
                {QStringLiteral("album"), finalAlbum},
                {QStringLiteral("properties"), freshProps},
                {QStringLiteral("error"), QString()},
            });
        }, Qt::QueuedConnection);
    });
    Q_UNUSED(future);
}
