#include "ThumbnailProvider.h"
#include "ToolLocator.h"

#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QProcess>
#include <QRunnable>
#include <QStandardPaths>
#include <QUrl>

namespace {
QString thumbCacheDir()
{
    const QString base = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
    const QString dir = QDir(base.isEmpty() ? QDir::tempPath() : base).filePath(QStringLiteral("thumbs"));
    QDir().mkpath(dir);
    return dir;
}

bool isAudioExt(const QString &ext)
{
    static const QStringList exts = {
        QStringLiteral("mp3"), QStringLiteral("flac"), QStringLiteral("m4a"),
        QStringLiteral("ogg"), QStringLiteral("opus"), QStringLiteral("wav"),
        QStringLiteral("aac"), QStringLiteral("wma"), QStringLiteral("aiff"),
        QStringLiteral("ape"), QStringLiteral("wv"), QStringLiteral("mka"),
        QStringLiteral("alac")
    };
    return exts.contains(ext.toLower());
}

QString findSiblingCover(const QString &filePath)
{
    const QDir dir = QFileInfo(filePath).absoluteDir();
    static const QStringList names = {
        QStringLiteral("cover.jpg"), QStringLiteral("cover.png"), QStringLiteral("cover.jpeg"),
        QStringLiteral("folder.jpg"), QStringLiteral("folder.png"),
        QStringLiteral("front.jpg"), QStringLiteral("front.png"),
        QStringLiteral("album.jpg"), QStringLiteral("album.png")
    };
    for (const QString &name : names) {
        const QString candidate = dir.filePath(name);
        if (QFileInfo::exists(candidate)) {
            return candidate;
        }
    }
    return {};
}

QImage scaleRequestedImage(const QImage &img, const QSize &requestedSize)
{
    if (img.isNull()) return img;
    const int rw = requestedSize.width();
    const int rh = requestedSize.height();
    if (rw > 0 && rh > 0) {
        return img.scaled(rw, rh, Qt::KeepAspectRatioByExpanding, Qt::SmoothTransformation);
    }
    if (rw > 0) {
        return img.scaledToWidth(rw, Qt::SmoothTransformation);
    }
    if (rh > 0) {
        return img.scaledToHeight(rh, Qt::SmoothTransformation);
    }
    return img;
}

class ThumbResponse : public QQuickImageResponse {
public:
    ThumbResponse(const QString &id, const QSize &requestedSize,
                  ThumbnailProvider::Mode mode, QThreadPool *pool)
    {
        auto *task = QRunnable::create([this, id, requestedSize, mode]() {
            generate(id, requestedSize, mode);
        });
        task->setAutoDelete(true);
        pool->start(task);
    }

    QQuickTextureFactory *textureFactory() const override
    {
        return m_image.isNull() ? nullptr : QQuickTextureFactory::textureFactoryForImage(m_image);
    }

private:
    void generate(const QString &rawId, const QSize &requestedSize, ThumbnailProvider::Mode mode)
    {
        QString filePath;
        int seekSeconds = -1;

        if (mode == ThumbnailProvider::SeekPreview) {
            const int slash = rawId.indexOf(QLatin1Char('/'));
            if (slash > 0) {
                seekSeconds = rawId.left(slash).toInt();
                filePath = QUrl::fromPercentEncoding(rawId.mid(slash + 1).toUtf8());
            }
        } else {
            filePath = QUrl::fromPercentEncoding(rawId.toUtf8());
        }

        if (filePath.isEmpty() || !QFileInfo::exists(filePath)) {
            emit finished();
            return;
        }

        const QFileInfo fi(filePath);
        const QString cacheKeySrc = QStringLiteral("%1|%2|%3|%4")
            .arg(fi.absoluteFilePath())
            .arg(fi.lastModified().toSecsSinceEpoch())
            .arg(static_cast<int>(mode))
            .arg(seekSeconds);
        const QString hash = QString::fromLatin1(
            QCryptographicHash::hash(cacheKeySrc.toUtf8(), QCryptographicHash::Sha1).toHex());
        const QString cachedFile = QDir(thumbCacheDir()).filePath(hash + QStringLiteral(".jpg"));

        if (QFileInfo::exists(cachedFile)) {
            m_image.load(cachedFile);
            m_image = scaleRequestedImage(m_image, requestedSize);
            emit finished();
            return;
        }

        const QString ext = fi.suffix().toLower();
        if (mode == ThumbnailProvider::CardThumb && isAudioExt(ext)) {
            m_image = scaleRequestedImage(ThumbnailProvider::loadOrExtractAudioCover(filePath), requestedSize);
            emit finished();
            return;
        }

        // Video frame extraction (fast keyframe seek)
        QStringList args = {
            QStringLiteral("-y"), QStringLiteral("-loglevel"), QStringLiteral("error")
        };

        if (mode == ThumbnailProvider::SeekPreview && seekSeconds >= 0) {
            args << QStringLiteral("-noaccurate_seek")
                 << QStringLiteral("-ss") << QString::number(seekSeconds)
                 << QStringLiteral("-i") << filePath
                 << QStringLiteral("-frames:v") << QStringLiteral("1")
                 << QStringLiteral("-vf") << QStringLiteral("scale=280:-2,format=yuvj420p")
                 << QStringLiteral("-q:v") << QStringLiteral("5")
                 << cachedFile;
        } else {
            // Seek ~12s in for typical movies/videos; fallback to 0s if shorter
            args << QStringLiteral("-noaccurate_seek")
                 << QStringLiteral("-ss") << QStringLiteral("12")
                 << QStringLiteral("-i") << filePath
                 << QStringLiteral("-frames:v") << QStringLiteral("1")
                 << QStringLiteral("-vf") << QStringLiteral("scale=480:-2,format=yuvj420p")
                 << QStringLiteral("-q:v") << QStringLiteral("4")
                 << cachedFile;
        }

        QProcess proc;
        RayhumTools::configureSilentProcess(proc);
        proc.start(RayhumTools::findTool(QStringLiteral("ffmpeg")), args);
        proc.waitForFinished(6000);

        if ((!QFileInfo::exists(cachedFile) || QFileInfo(cachedFile).size() == 0) &&
            mode == ThumbnailProvider::CardThumb) {
            QFile::remove(cachedFile);
            QProcess retry;
            RayhumTools::configureSilentProcess(retry);
            retry.start(RayhumTools::findTool(QStringLiteral("ffmpeg")), {
                QStringLiteral("-y"), QStringLiteral("-loglevel"), QStringLiteral("error"),
                QStringLiteral("-noaccurate_seek"),
                QStringLiteral("-ss"), QStringLiteral("0"),
                QStringLiteral("-i"), filePath,
                QStringLiteral("-frames:v"), QStringLiteral("1"),
                QStringLiteral("-vf"), QStringLiteral("scale=480:-2,format=yuvj420p"),
                QStringLiteral("-q:v"), QStringLiteral("4"),
                cachedFile
            });
            retry.waitForFinished(5000);
        }

        if (QFileInfo::exists(cachedFile) && QFileInfo(cachedFile).size() > 0) {
            m_image.load(cachedFile);
            m_image = scaleRequestedImage(m_image, requestedSize);
        } else {
            QFile::remove(cachedFile);
        }

        emit finished();
    }

    QImage m_image;
};
} // namespace

ThumbnailProvider::ThumbnailProvider(Mode mode)
    : m_mode(mode)
{
    m_pool.setMaxThreadCount(mode == SeekPreview ? 2 : 3);
}

ThumbnailProvider::~ThumbnailProvider()
{
    m_pool.clear();
    m_pool.waitForDone(1500);
}

QQuickImageResponse *ThumbnailProvider::requestImageResponse(const QString &id, const QSize &requestedSize)
{
    return new ThumbResponse(id, requestedSize, m_mode, &m_pool);
}

QImage ThumbnailProvider::loadOrExtractAudioCover(const QString &filePath)
{
    if (filePath.isEmpty() || !QFileInfo::exists(filePath)) {
        return {};
    }

    const QFileInfo fi(filePath);
    const QString cacheKeySrc = QStringLiteral("%1|%2|%3|%4")
        .arg(fi.absoluteFilePath())
        .arg(fi.lastModified().toSecsSinceEpoch())
        .arg(static_cast<int>(CardThumb))
        .arg(-1);
    const QString hash = QString::fromLatin1(
        QCryptographicHash::hash(cacheKeySrc.toUtf8(), QCryptographicHash::Sha1).toHex());
    const QString cachedFile = QDir(thumbCacheDir()).filePath(hash + QStringLiteral(".jpg"));

    QImage img;
    if (QFileInfo::exists(cachedFile) && QFileInfo(cachedFile).size() > 0) {
        if (img.load(cachedFile)) {
            return img;
        }
    }

    QProcess proc;
    RayhumTools::configureSilentProcess(proc);
    proc.start(RayhumTools::findTool(QStringLiteral("ffmpeg")), {
        QStringLiteral("-y"), QStringLiteral("-loglevel"), QStringLiteral("error"),
        QStringLiteral("-i"), filePath,
        QStringLiteral("-an"), QStringLiteral("-vframes"), QStringLiteral("1"),
        QStringLiteral("-vf"), QStringLiteral("scale='min(720,iw)':-2"),
        cachedFile
    });
    proc.waitForFinished(4000);
    if (QFileInfo::exists(cachedFile) && QFileInfo(cachedFile).size() > 0 && img.load(cachedFile)) {
        return img;
    }

    QFile::remove(cachedFile);
    const QString sibling = findSiblingCover(filePath);
    if (!sibling.isEmpty() && img.load(sibling)) {
        img = img.scaled(720, 720, Qt::KeepAspectRatio, Qt::SmoothTransformation);
        img.save(cachedFile, "JPG", 90);
        return img;
    }
    return {};
}

QString ThumbnailProvider::ensureArtworkFilePath(const QString &filePath)
{
    if (filePath.isEmpty() || filePath.contains(QStringLiteral("://")) || !QFileInfo::exists(filePath)) {
        return {};
    }

    const QFileInfo fi(filePath);
    const QString cacheKeySrc = QStringLiteral("%1|%2|%3|%4")
        .arg(fi.absoluteFilePath())
        .arg(fi.lastModified().toSecsSinceEpoch())
        .arg(static_cast<int>(CardThumb))
        .arg(-1);
    const QString hash = QString::fromLatin1(
        QCryptographicHash::hash(cacheKeySrc.toUtf8(), QCryptographicHash::Sha1).toHex());
    const QString cachedFile = QDir(thumbCacheDir()).filePath(hash + QStringLiteral(".jpg"));

    if (QFileInfo::exists(cachedFile) && QFileInfo(cachedFile).size() > 0) {
        return cachedFile;
    }

    if (isAudioExt(fi.suffix().toLower())) {
        loadOrExtractAudioCover(filePath);
        return (QFileInfo::exists(cachedFile) && QFileInfo(cachedFile).size() > 0) ? cachedFile : QString();
    }

    // Video poster frame extraction (matches CardThumb)
    QProcess proc;
    RayhumTools::configureSilentProcess(proc);
    proc.start(RayhumTools::findTool(QStringLiteral("ffmpeg")), {
        QStringLiteral("-y"), QStringLiteral("-loglevel"), QStringLiteral("error"),
        QStringLiteral("-noaccurate_seek"),
        QStringLiteral("-ss"), QStringLiteral("12"),
        QStringLiteral("-i"), filePath,
        QStringLiteral("-frames:v"), QStringLiteral("1"),
        QStringLiteral("-vf"), QStringLiteral("scale=480:-2,format=yuvj420p"),
        QStringLiteral("-q:v"), QStringLiteral("4"),
        cachedFile
    });
    proc.waitForFinished(6000);

    if (!QFileInfo::exists(cachedFile) || QFileInfo(cachedFile).size() == 0) {
        QFile::remove(cachedFile);
        QProcess retry;
        RayhumTools::configureSilentProcess(retry);
        retry.start(RayhumTools::findTool(QStringLiteral("ffmpeg")), {
            QStringLiteral("-y"), QStringLiteral("-loglevel"), QStringLiteral("error"),
            QStringLiteral("-noaccurate_seek"),
            QStringLiteral("-ss"), QStringLiteral("0"),
            QStringLiteral("-i"), filePath,
            QStringLiteral("-frames:v"), QStringLiteral("1"),
            QStringLiteral("-vf"), QStringLiteral("scale=480:-2,format=yuvj420p"),
            QStringLiteral("-q:v"), QStringLiteral("4"),
            cachedFile
        });
        retry.waitForFinished(5000);
    }

    if (QFileInfo::exists(cachedFile) && QFileInfo(cachedFile).size() > 0) {
        return cachedFile;
    }
    QFile::remove(cachedFile);
    return {};
}
