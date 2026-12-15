#include "FileBrowser.h"

#include <QCollator>
#include <QDateTime>
#include <QDir>
#include <QFileInfo>
#include <QLocale>
#include <QSet>
#include <QStandardPaths>
#include <QStorageInfo>
#include <QUrl>
#include <algorithm>

namespace {
const QSet<QString> kVideoExts = {
    QStringLiteral("mkv"), QStringLiteral("mp4"), QStringLiteral("webm"),
    QStringLiteral("avi"), QStringLiteral("mov"), QStringLiteral("m4v"),
    QStringLiteral("ts"), QStringLiteral("m2ts"), QStringLiteral("flv"),
    QStringLiteral("wmv"), QStringLiteral("mpg"), QStringLiteral("mpeg"),
    QStringLiteral("ogv"), QStringLiteral("3gp"), QStringLiteral("iso")
};

const QSet<QString> kAudioExts = {
    QStringLiteral("mp3"), QStringLiteral("flac"), QStringLiteral("m4a"),
    QStringLiteral("ogg"), QStringLiteral("opus"), QStringLiteral("wav"),
    QStringLiteral("aac"), QStringLiteral("wma"), QStringLiteral("aiff"),
    QStringLiteral("ape"), QStringLiteral("wv"), QStringLiteral("mka"),
    QStringLiteral("alac")
};

const QSet<QString> kSubtitleExts = {
    QStringLiteral("srt"), QStringLiteral("ass"), QStringLiteral("ssa"),
    QStringLiteral("vtt"), QStringLiteral("sub"), QStringLiteral("srv3"),
    QStringLiteral("idx"), QStringLiteral("sup"), QStringLiteral("lrc"),
    QStringLiteral("ttml")
};

const QSet<QString> kPlaylistExts = {
    QStringLiteral("m3u"), QStringLiteral("m3u8"), QStringLiteral("pls"),
    QStringLiteral("xspf")
};

QString expandUserPath(const QString &input)
{
    QString p = input.trimmed();
    if (p.startsWith(QStringLiteral("file://"))) {
        p = QUrl(p).toLocalFile();
    }
    if (p == QStringLiteral("~")) {
        return QDir::homePath();
    }
    if (p.startsWith(QStringLiteral("~/"))) {
        return QDir::homePath() + p.mid(1);
    }
    return p;
}

bool isPseudoFilesystem(const QStorageInfo &s)
{
    const QString root = s.rootPath();
    const QByteArray fs = s.fileSystemType().toLower();
    if (root.isEmpty()) return true;
    if (root.startsWith(QStringLiteral("/proc"))
        || root.startsWith(QStringLiteral("/sys"))
        || root.startsWith(QStringLiteral("/dev"))
        || root.startsWith(QStringLiteral("/boot"))
        || root.startsWith(QStringLiteral("/snap"))
        || root.startsWith(QStringLiteral("/var/lib/docker"))
        || root.startsWith(QStringLiteral("/run/user"))
        || root.startsWith(QStringLiteral("/run/credentials"))) {
        return true;
    }
    if (fs == "tmpfs" || fs == "devtmpfs" || fs == "proc" || fs == "sysfs"
        || fs == "squashfs" || fs == "overlay" || fs == "cgroup2"
        || fs == "autofs" || fs == "efivarfs" || fs == "debugfs"
        || fs == "tracefs" || fs == "fuse.portal") {
        return true;
    }
    return false;
}
} // namespace

FileBrowser::FileBrowser(QObject *parent)
    : QObject(parent)
{
    rebuildPlacesAndDrives();
    navigateInternal(QDir::homePath(), true);
}

QString FileBrowser::currentDirName() const
{
    if (m_currentPath.isEmpty()) return QStringLiteral("Files");
    const QDir d(m_currentPath);
    if (d.isRoot()) return m_currentPath;
    const QString name = QFileInfo(m_currentPath).fileName();
    return name.isEmpty() ? m_currentPath : name;
}

bool FileBrowser::canGoUp() const
{
    if (m_currentPath.isEmpty()) return false;
    QDir d(m_currentPath);
    return !d.isRoot() && d.cdUp();
}

void FileBrowser::setShowHidden(bool show)
{
    if (m_showHidden == show) return;
    m_showHidden = show;
    emit optionsChanged();
    reloadEntries();
}

void FileBrowser::setFilterMode(const QString &mode)
{
    const QString norm = mode.trimmed().toLower();
    const QString clean = (norm == QStringLiteral("media")
                           || norm == QStringLiteral("subtitles")
                           || norm == QStringLiteral("playlists")
                           || norm == QStringLiteral("folders"))
        ? norm : QStringLiteral("all");
    if (m_filterMode == clean) return;
    m_filterMode = clean;
    emit optionsChanged();
    reloadEntries();
}

void FileBrowser::setOnlyMatchingFiles(bool only)
{
    if (m_onlyMatchingFiles == only) return;
    m_onlyMatchingFiles = only;
    emit optionsChanged();
    reloadEntries();
}

void FileBrowser::setSearchText(const QString &text)
{
    if (m_searchText == text) return;
    m_searchText = text;
    emit optionsChanged();
    reloadEntries();
}

void FileBrowser::setSortBy(const QString &col)
{
    const QString norm = col.trimmed().toLower();
    const QString clean = (norm == QStringLiteral("size") || norm == QStringLiteral("modified"))
        ? norm : QStringLiteral("name");
    if (m_sortBy == clean) return;
    m_sortBy = clean;
    emit optionsChanged();
    reloadEntries();
}

void FileBrowser::setSortAsc(bool asc)
{
    if (m_sortAsc == asc) return;
    m_sortAsc = asc;
    emit optionsChanged();
    reloadEntries();
}

void FileBrowser::toggleSort(const QString &column)
{
    const QString norm = column.trimmed().toLower();
    const QString clean = (norm == QStringLiteral("size") || norm == QStringLiteral("modified"))
        ? norm : QStringLiteral("name");
    if (m_sortBy == clean) {
        m_sortAsc = !m_sortAsc;
    } else {
        m_sortBy = clean;
        m_sortAsc = (clean == QStringLiteral("name"));
    }
    emit optionsChanged();
    reloadEntries();
}

QString FileBrowser::defaultDirFor(const QString &purpose) const
{
    const QString p = purpose.trimmed().toLower();
    auto existing = [](QStandardPaths::StandardLocation loc) -> QString {
        const QString d = QStandardPaths::writableLocation(loc);
        return (!d.isEmpty() && QDir(d).exists()) ? QDir::cleanPath(d) : QString();
    };
    if (p == QStringLiteral("video")) {
        const QString d = existing(QStandardPaths::MoviesLocation);
        if (!d.isEmpty()) return d;
    } else if (p == QStringLiteral("music")) {
        const QString d = existing(QStandardPaths::MusicLocation);
        if (!d.isEmpty()) return d;
    } else if (p == QStringLiteral("downloads")) {
        const QString d = existing(QStandardPaths::DownloadLocation);
        if (!d.isEmpty()) return d;
    }
    return QDir::cleanPath(QDir::homePath());
}

void FileBrowser::openIn(const QString &initialPath, const QString &filterMode)
{
    rebuildPlacesAndDrives();

    const QString normMode = filterMode.trimmed().toLower();
    m_filterMode = (normMode == QStringLiteral("media")
                    || normMode == QStringLiteral("subtitles")
                    || normMode == QStringLiteral("playlists")
                    || normMode == QStringLiteral("folders"))
        ? normMode : QStringLiteral("all");
    m_onlyMatchingFiles = true;
    m_searchText.clear();
    m_history.clear();
    m_historyIndex = -1;
    emit optionsChanged();

    QString target = expandUserPath(initialPath);
    if (!target.isEmpty()) {
        QFileInfo fi(target);
        if (fi.isFile()) target = fi.absolutePath();
    }
    if (target.isEmpty() || !QDir(target).exists()) {
        target = QDir::homePath();
    }
    navigateInternal(target, true);
}

bool FileBrowser::navigate(const QString &path)
{
    return navigateInternal(path, true);
}

void FileBrowser::goBack()
{
    if (!canGoBack()) return;
    --m_historyIndex;
    navigateInternal(m_history[m_historyIndex], false);
    emit historyChanged();
}

void FileBrowser::goForward()
{
    if (!canGoForward()) return;
    ++m_historyIndex;
    navigateInternal(m_history[m_historyIndex], false);
    emit historyChanged();
}

void FileBrowser::goUp()
{
    if (m_currentPath.isEmpty()) return;
    QDir d(m_currentPath);
    if (!d.isRoot() && d.cdUp()) {
        navigateInternal(d.absolutePath(), true);
    }
}

void FileBrowser::refresh()
{
    rebuildPlacesAndDrives();
    reloadEntries();
}

bool FileBrowser::navigateInternal(const QString &rawPath, bool recordHistory)
{
    const QString expanded = expandUserPath(rawPath);
    if (expanded.isEmpty()) return false;

    const QFileInfo fi(expanded);
    QString dirPath = fi.isDir() ? fi.absoluteFilePath() : fi.absolutePath();
    dirPath = QDir::cleanPath(dirPath);

    QDir dir(dirPath);
    if (!dir.exists() || !dir.isReadable()) {
        m_errorText = QStringLiteral("Cannot open \"%1\"").arg(expanded);
        emit entriesChanged();
        return false;
    }

    m_errorText.clear();
    const bool pathChanged = (m_currentPath != dirPath);
    m_currentPath = dirPath;
    if (!m_searchText.isEmpty()) {
        m_searchText.clear();
        emit optionsChanged();
    }

    if (recordHistory) {
        if (m_historyIndex < 0 || m_history[m_historyIndex] != dirPath) {
            while (m_history.size() > m_historyIndex + 1) {
                m_history.removeLast();
            }
            m_history.append(dirPath);
            m_historyIndex = m_history.size() - 1;
            emit historyChanged();
        }
    }

    rebuildBreadcrumbs();
    if (pathChanged) {
        emit currentPathChanged();
    } else {
        emit currentPathChanged();
    }
    reloadEntries();
    return true;
}

void FileBrowser::rebuildPlacesAndDrives()
{
    m_places.clear();
    QSet<QString> seen;

    auto addPlace = [&](const QString &label, const QString &path, const QString &icon) {
        if (path.isEmpty()) return;
        const QString clean = QDir::cleanPath(path);
        if (seen.contains(clean) || !QDir(clean).exists()) return;
        seen.insert(clean);
        m_places.append(QVariantMap{
            {QStringLiteral("name"), label},
            {QStringLiteral("path"), clean},
            {QStringLiteral("icon"), icon},
        });
    };

    addPlace(QStringLiteral("Home"), QDir::homePath(), QStringLiteral("home"));
    addPlace(QStringLiteral("Videos"), QStandardPaths::writableLocation(QStandardPaths::MoviesLocation), QStringLiteral("videos"));
    addPlace(QStringLiteral("Music"), QStandardPaths::writableLocation(QStandardPaths::MusicLocation), QStringLiteral("music"));
    addPlace(QStringLiteral("Downloads"), QStandardPaths::writableLocation(QStandardPaths::DownloadLocation), QStringLiteral("download"));
    addPlace(QStringLiteral("Documents"), QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation), QStringLiteral("folder"));
    addPlace(QStringLiteral("Desktop"), QStandardPaths::writableLocation(QStandardPaths::DesktopLocation), QStringLiteral("monitor"));

    m_drives.clear();
    QSet<QString> seenRoots;
    const QList<QStorageInfo> vols = QStorageInfo::mountedVolumes();
    for (const QStorageInfo &s : vols) {
        if (!s.isValid() || !s.isReady()) continue;
        if (isPseudoFilesystem(s)) continue;
        const QString root = QDir::cleanPath(s.rootPath());
        if (seenRoots.contains(root)) continue;
        seenRoots.insert(root);

        QString label = s.displayName().trimmed();
        if (root == QStringLiteral("/")) {
            label = QStringLiteral("File System");
        } else if (label.isEmpty() || label == root) {
            label = QFileInfo(root).fileName();
            if (label.isEmpty()) label = root;
        }

        QString space;
        if (s.bytesTotal() > 0) {
            space = formatFileSize(s.bytesAvailable()) + QStringLiteral(" free");
        }

        m_drives.append(QVariantMap{
            {QStringLiteral("name"), label},
            {QStringLiteral("path"), root},
            {QStringLiteral("icon"), QStringLiteral("drive")},
            {QStringLiteral("spaceText"), space},
        });
    }

    if (m_drives.isEmpty()) {
        m_drives.append(QVariantMap{
            {QStringLiteral("name"), QStringLiteral("File System")},
            {QStringLiteral("path"), QDir::rootPath()},
            {QStringLiteral("icon"), QStringLiteral("drive")},
            {QStringLiteral("spaceText"), QString()},
        });
    }

    emit placesChanged();
}

void FileBrowser::rebuildBreadcrumbs()
{
    m_breadcrumbs.clear();
    if (m_currentPath.isEmpty()) return;

    const QString home = QDir::cleanPath(QDir::homePath());
    QString work = QDir::cleanPath(m_currentPath);

    // Compact Home prefix nicely ("Home > Videos > Movies") when inside home directory
    if (work == home || work.startsWith(home + QLatin1Char('/'))) {
        m_breadcrumbs.append(QVariantMap{
            {QStringLiteral("name"), QStringLiteral("Home")},
            {QStringLiteral("path"), home},
        });
        QString rel = work.mid(home.size());
        if (rel.startsWith(QLatin1Char('/'))) rel = rel.mid(1);
        if (!rel.isEmpty()) {
            const QStringList parts = rel.split(QLatin1Char('/'), Qt::SkipEmptyParts);
            QString acc = home;
            for (const QString &part : parts) {
                acc += QLatin1Char('/') + part;
                m_breadcrumbs.append(QVariantMap{
                    {QStringLiteral("name"), part},
                    {QStringLiteral("path"), acc},
                });
            }
        }
        return;
    }

    // Standard filesystem root breadcrumbs
#ifdef Q_OS_WIN
    const QStringList parts = work.split(QLatin1Char('/'), Qt::SkipEmptyParts);
    if (!parts.isEmpty()) {
        QString acc = parts[0] + QLatin1Char('/');
        m_breadcrumbs.append(QVariantMap{
            {QStringLiteral("name"), parts[0]},
            {QStringLiteral("path"), acc},
        });
        for (int i = 1; i < parts.size(); ++i) {
            acc += (acc.endsWith(QLatin1Char('/')) ? QString() : QStringLiteral("/")) + parts[i];
            m_breadcrumbs.append(QVariantMap{
                {QStringLiteral("name"), parts[i]},
                {QStringLiteral("path"), acc},
            });
        }
    }
#else
    m_breadcrumbs.append(QVariantMap{
        {QStringLiteral("name"), QStringLiteral("/")},
        {QStringLiteral("path"), QStringLiteral("/")},
    });
    const QStringList parts = work.split(QLatin1Char('/'), Qt::SkipEmptyParts);
    QString acc;
    for (const QString &part : parts) {
        acc += QLatin1Char('/') + part;
        m_breadcrumbs.append(QVariantMap{
            {QStringLiteral("name"), part},
            {QStringLiteral("path"), acc},
        });
    }
#endif
}

bool FileBrowser::matchesFilter(const QString &extLower) const
{
    if (!m_onlyMatchingFiles || m_filterMode == QStringLiteral("all")) {
        return true;
    }
    if (m_filterMode == QStringLiteral("folders")) {
        return false;
    }
    if (m_filterMode == QStringLiteral("media")) {
        return kVideoExts.contains(extLower) || kAudioExts.contains(extLower);
    }
    if (m_filterMode == QStringLiteral("subtitles")) {
        return kSubtitleExts.contains(extLower);
    }
    if (m_filterMode == QStringLiteral("playlists")) {
        return kPlaylistExts.contains(extLower);
    }
    return true;
}

QString FileBrowser::classifyFile(const QString &extLower)
{
    if (kVideoExts.contains(extLower)) return QStringLiteral("video");
    if (kAudioExts.contains(extLower)) return QStringLiteral("audio");
    if (kSubtitleExts.contains(extLower)) return QStringLiteral("subtitle");
    if (kPlaylistExts.contains(extLower)) return QStringLiteral("playlist");
    return QStringLiteral("file");
}

QString FileBrowser::formatFileSize(qint64 bytes)
{
    if (bytes < 0) return QStringLiteral("—");
    const double kb = 1024.0;
    const double mb = kb * 1024.0;
    const double gb = mb * 1024.0;
    const double tb = gb * 1024.0;
    if (bytes >= tb) return QString::number(bytes / tb, 'f', 2) + QStringLiteral(" TB");
    if (bytes >= gb) return QString::number(bytes / gb, 'f', 2) + QStringLiteral(" GB");
    if (bytes >= mb) return QString::number(bytes / mb, 'f', 1) + QStringLiteral(" MB");
    if (bytes >= kb) return QString::number(bytes / kb, 'f', 0) + QStringLiteral(" KB");
    return QString::number(bytes) + QStringLiteral(" B");
}

QString FileBrowser::formatModifiedTime(qint64 msecsSinceEpoch)
{
    if (msecsSinceEpoch <= 0) return QStringLiteral("—");
    const QDateTime dt = QDateTime::fromMSecsSinceEpoch(msecsSinceEpoch);
    const QDate today = QDate::currentDate();
    if (dt.date() == today) {
        return QStringLiteral("Today, ") + dt.toString(QStringLiteral("hh:mm"));
    }
    if (dt.date() == today.addDays(-1)) {
        return QStringLiteral("Yesterday");
    }
    if (dt.date().year() == today.year()) {
        return dt.toString(QStringLiteral("MMM d"));
    }
    return dt.toString(QStringLiteral("MMM d, yyyy"));
}

void FileBrowser::reloadEntries()
{
    m_entries.clear();
    if (m_currentPath.isEmpty()) {
        emit entriesChanged();
        return;
    }

    QDir dir(m_currentPath);
    if (!dir.exists() || !dir.isReadable()) {
        m_errorText = QStringLiteral("Folder is not accessible.");
        emit entriesChanged();
        return;
    }
    m_errorText.clear();

    QDir::Filters filters = QDir::AllDirs | QDir::NoDotAndDotDot;
    if (m_filterMode != QStringLiteral("folders")) {
        filters |= QDir::Files;
    }
    if (m_showHidden) {
        filters |= QDir::Hidden;
    }

    const QFileInfoList rawList = dir.entryInfoList(filters, QDir::NoSort);
    const QString needle = m_searchText.trimmed().toLower();

    struct Row {
        QString name;
        QString path;
        bool isDir = false;
        QString fileKind;
        QString ext;
        qint64 size = 0;
        qint64 modifiedMs = 0;
    };

    QVector<Row> rows;
    rows.reserve(rawList.size());

    for (const QFileInfo &fi : rawList) {
        const QString name = fi.fileName();
        if (!needle.isEmpty() && !name.toLower().contains(needle)) {
            continue;
        }
        const bool isDir = fi.isDir();
        const QString extLower = isDir ? QString() : fi.suffix().toLower();
        if (!isDir && !matchesFilter(extLower)) {
            continue;
        }

        Row r;
        r.name = name;
        r.path = QDir::cleanPath(fi.absoluteFilePath());
        r.isDir = isDir;
        r.fileKind = isDir ? QStringLiteral("folder") : classifyFile(extLower);
        r.ext = extLower.toUpper();
        r.size = isDir ? -1 : fi.size();
        r.modifiedMs = fi.lastModified().toMSecsSinceEpoch();
        rows.append(std::move(r));
    }

    QCollator collator;
    collator.setNumericMode(true);
    collator.setCaseSensitivity(Qt::CaseInsensitive);

    std::sort(rows.begin(), rows.end(), [&](const Row &a, const Row &b) {
        // Always keep folders grouped before files
        if (a.isDir != b.isDir) return a.isDir;
        int cmp = 0;
        if (m_sortBy == QStringLiteral("size")) {
            if (a.size != b.size) cmp = (a.size < b.size) ? -1 : 1;
            else cmp = collator.compare(a.name, b.name);
        } else if (m_sortBy == QStringLiteral("modified")) {
            if (a.modifiedMs != b.modifiedMs) cmp = (a.modifiedMs < b.modifiedMs) ? -1 : 1;
            else cmp = collator.compare(a.name, b.name);
        } else {
            cmp = collator.compare(a.name, b.name);
        }
        return m_sortAsc ? (cmp < 0) : (cmp > 0);
    });

    m_entries.reserve(rows.size());
    for (const Row &r : rows) {
        m_entries.append(QVariantMap{
            {QStringLiteral("name"), r.name},
            {QStringLiteral("path"), r.path},
            {QStringLiteral("isDir"), r.isDir},
            {QStringLiteral("fileKind"), r.fileKind},
            {QStringLiteral("ext"), r.ext},
            {QStringLiteral("size"), r.size},
            {QStringLiteral("sizeText"), r.isDir ? QStringLiteral("—") : formatFileSize(r.size)},
            {QStringLiteral("modifiedMs"), r.modifiedMs},
            {QStringLiteral("modifiedText"), formatModifiedTime(r.modifiedMs)},
        });
    }

    emit entriesChanged();
}
