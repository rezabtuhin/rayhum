#include "ScreenshotManager.h"
#include "AppSettings.h"

#include <QBuffer>
#include <QClipboard>
#include <QDateTime>
#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>
#include <QImageWriter>
#include <QMimeData>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QtMath>

ScreenshotManager::ScreenshotManager(AppSettings *settings, QObject *parent)
    : QObject(parent)
    , m_settings(settings)
{
    m_availableFormats = {QStringLiteral("png"), QStringLiteral("jpg")};
    const auto supported = QImageWriter::supportedImageFormats();
    for (const QByteArray &fmt : supported) {
        if (fmt.toLower() == "webp") {
            m_availableFormats.append(QStringLiteral("webp"));
            break;
        }
    }

    if (m_settings) {
        const QString savedFmt = m_settings->screenshotFormat().toLower();
        if (m_availableFormats.contains(savedFmt)) {
            m_format = savedFmt;
        }
        const QString savedDir = m_settings->lastScreenshotDir().trimmed();
        if (!savedDir.isEmpty()) {
            m_saveDir = QDir::cleanPath(savedDir);
        }
    }
    if (m_saveDir.isEmpty()) {
        m_saveDir = defaultPicturesShotDir();
    }
}

QString ScreenshotManager::defaultPicturesShotDir()
{
    const QString picDir = QStandardPaths::writableLocation(QStandardPaths::PicturesLocation);
    if (!picDir.isEmpty()) {
        return QDir::cleanPath(QDir(picDir).filePath(QStringLiteral("Rayhum")));
    }
    return QDir::cleanPath(QDir::home().filePath(QStringLiteral("Pictures/Rayhum")));
}

QString ScreenshotManager::sanitizeFilename(const QString &raw)
{
    QString s = raw.trimmed();
    // Strip file extension if title came from raw filename
    static const QRegularExpression kMediaExtRe(
        QStringLiteral("\\.(mkv|mp4|webm|mov|avi|m4v|ts|m2ts|wmv|flv|mpg|mpeg|ogv)$"),
        QRegularExpression::CaseInsensitiveOption);
    s.remove(kMediaExtRe);
    // Replace filesystem-unsafe characters with space
    static const QRegularExpression kUnsafeRe(QStringLiteral("[/\\\\:*?\"<>|\\x00-\\x1F]"));
    s.replace(kUnsafeRe, QStringLiteral(" "));
    static const QRegularExpression kMultiSpaceRe(QStringLiteral("\\s+"));
    s.replace(kMultiSpaceRe, QStringLiteral(" "));
    s = s.trimmed();
    if (s.size() > 72) {
        s = s.left(72).trimmed();
    }
    while (s.endsWith(QLatin1Char('.'))) {
        s.chop(1);
    }
    return s;
}

QString ScreenshotManager::formatTimestampForDisplay(double seconds)
{
    if (seconds < 0.0 || !qIsFinite(seconds)) return QStringLiteral("0:00");
    const qint64 total = static_cast<qint64>(seconds);
    const qint64 h = total / 3600;
    const qint64 m = (total % 3600) / 60;
    const qint64 s = total % 60;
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

QString ScreenshotManager::formatTimestampForFile(double seconds)
{
    if (seconds < 0.0 || !qIsFinite(seconds)) return QStringLiteral("00m00s");
    const qint64 total = static_cast<qint64>(seconds);
    const qint64 h = total / 3600;
    const qint64 m = (total % 3600) / 60;
    const qint64 s = total % 60;
    if (h > 0) {
        return QStringLiteral("%1h%2m%3s")
            .arg(h)
            .arg(m, 2, 10, QLatin1Char('0'))
            .arg(s, 2, 10, QLatin1Char('0'));
    }
    return QStringLiteral("%1m%2s")
        .arg(m, 2, 10, QLatin1Char('0'))
        .arg(s, 2, 10, QLatin1Char('0'));
}

bool ScreenshotManager::hasImage() const
{
    QMutexLocker lock(&m_mutex);
    return !m_image.isNull();
}

QString ScreenshotManager::imageUrl() const
{
    QMutexLocker lock(&m_mutex);
    if (m_image.isNull()) return {};
    return QStringLiteral("image://screenshot/%1").arg(m_generation);
}

int ScreenshotManager::imageWidth() const
{
    QMutexLocker lock(&m_mutex);
    return m_image.width();
}

int ScreenshotManager::imageHeight() const
{
    QMutexLocker lock(&m_mutex);
    return m_image.height();
}

QString ScreenshotManager::resolutionText() const
{
    QMutexLocker lock(&m_mutex);
    if (m_image.isNull()) return {};
    return QStringLiteral("%1 × %2").arg(m_image.width()).arg(m_image.height());
}

void ScreenshotManager::setIncludeSubtitles(bool include)
{
    if (m_includeSubtitles == include) return;
    m_includeSubtitles = include;
    emit optionsChanged();
}

void ScreenshotManager::setFormat(const QString &fmt)
{
    const QString norm = fmt.trimmed().toLower();
    if (!m_availableFormats.contains(norm) || m_format == norm) return;
    m_format = norm;
    if (m_settings) {
        m_settings->setScreenshotFormat(m_format);
    }
    emit optionsChanged();
}

void ScreenshotManager::setSaveDir(const QString &dir)
{
    const QString clean = QDir::cleanPath(dir.trimmed());
    if (clean.isEmpty() || m_saveDir == clean) return;
    m_saveDir = clean;
    if (m_settings) {
        m_settings->setLastScreenshotDir(m_saveDir);
    }
    emit optionsChanged();
}

QString ScreenshotManager::saveDirDisplay() const
{
    const QString home = QDir::cleanPath(QDir::homePath());
    if (!home.isEmpty() && m_saveDir.startsWith(home + QLatin1Char('/'))) {
        return QStringLiteral("~/") + m_saveDir.mid(home.size() + 1);
    }
    return m_saveDir;
}

QImage ScreenshotManager::currentImageCopy() const
{
    QMutexLocker lock(&m_mutex);
    return m_image;
}

void ScreenshotManager::beginCapture(const QString &mediaTitle, double positionSeconds, bool includeSubtitles)
{
    m_capturing = true;
    m_mediaTitle = mediaTitle.trimmed();
    m_timestampText = formatTimestampForDisplay(positionSeconds);
    m_includeSubtitles = includeSubtitles;

    const QString cleanTitle = sanitizeFilename(m_mediaTitle);
    const QString tsPart = formatTimestampForFile(positionSeconds);
    m_suggestedBaseName = cleanTitle.isEmpty()
        ? QStringLiteral("Screenshot %1").arg(QDateTime::currentDateTime().toString(QStringLiteral("yyyy-MM-dd HH-mm-ss")))
        : QStringLiteral("%1 - %2").arg(cleanTitle, tsPart);

    const bool hadSaved = !m_savedPath.isEmpty();
    m_savedPath.clear();
    const bool hadErr = !m_errorText.isEmpty();
    m_errorText.clear();

    emit capturingChanged();
    emit metadataChanged();
    emit optionsChanged();
    if (hadSaved) emit savedChanged();
    if (hadErr) emit errorChanged();
}

void ScreenshotManager::setCapturedImage(const QImage &img)
{
    if (img.isNull()) {
        setCaptureError(QStringLiteral("Could not capture video frame"));
        return;
    }

    QImage normalized = img;
    if (normalized.format() != QImage::Format_RGBA8888 && normalized.format() != QImage::Format_RGB32) {
        normalized = normalized.convertToFormat(QImage::Format_RGBA8888);
    }
    if (normalized.format() == QImage::Format_RGBA8888) {
        normalized.detach();
        uchar *bits = normalized.bits();
        const qsizetype n = normalized.sizeInBytes();
        for (qsizetype i = 3; i < n; i += 4) {
            bits[i] = 0xFF;
        }
    }

    {
        QMutexLocker lock(&m_mutex);
        m_image = normalized;
        ++m_generation;
    }

    const bool wasCapturing = m_capturing;
    m_capturing = false;
    const bool hadErr = !m_errorText.isEmpty();
    m_errorText.clear();
    const bool hadSaved = !m_savedPath.isEmpty();
    m_savedPath.clear();

    emit imageChanged();
    if (wasCapturing) emit capturingChanged();
    if (hadErr) emit errorChanged();
    if (hadSaved) emit savedChanged();
    emit screenshotReady();
}

void ScreenshotManager::setCapturedImageVariant(const QVariant &imgVar)
{
    if (imgVar.canConvert<QImage>()) {
        setCapturedImage(imgVar.value<QImage>());
    } else {
        setCaptureError(QStringLiteral("Could not capture video frame"));
    }
}

void ScreenshotManager::setCaptureError(const QString &message)
{
    const bool wasCapturing = m_capturing;
    m_capturing = false;
    m_errorText = message.trimmed().isEmpty() ? QStringLiteral("Screenshot capture failed") : message.trimmed();
    if (wasCapturing) emit capturingChanged();
    emit errorChanged();
}

bool ScreenshotManager::copyToClipboard()
{
    QImage img;
    {
        QMutexLocker lock(&m_mutex);
        img = m_image;
    }
    if (img.isNull()) return false;

    QClipboard *clip = QGuiApplication::clipboard();
    if (!clip) return false;

    // Encode explicit PNG bytes AND attach QImage data so both Wayland/Klipper
    // and X11 apps (browsers, Discord, GIMP, LibreOffice) paste reliably.
    QByteArray pngBytes;
    {
        QBuffer buf(&pngBytes);
        buf.open(QIODevice::WriteOnly);
        img.save(&buf, "PNG");
    }

    auto *mime = new QMimeData();
    mime->setImageData(img);
    if (!pngBytes.isEmpty()) {
        mime->setData(QStringLiteral("image/png"), pngBytes);
    }
    clip->setMimeData(mime, QClipboard::Clipboard);
    return true;
}

QString ScreenshotManager::saveToDevice(const QString &baseName, const QString &format, const QString &dirPath)
{
    QImage img;
    {
        QMutexLocker lock(&m_mutex);
        img = m_image;
    }
    if (img.isNull()) {
        setCaptureError(QStringLiteral("No screenshot to save"));
        return {};
    }

    QString targetDir = dirPath.trimmed().isEmpty() ? m_saveDir : QDir::cleanPath(dirPath.trimmed());
    if (targetDir.isEmpty()) {
        targetDir = defaultPicturesShotDir();
    }

    if (!QDir().mkpath(targetDir)) {
        setCaptureError(QStringLiteral("Could not create folder: %1").arg(targetDir));
        return {};
    }

    QString fmt = format.trimmed().toLower();
    if (!m_availableFormats.contains(fmt)) {
        fmt = m_format;
    }
    const QString ext = (fmt == QStringLiteral("jpg")) ? QStringLiteral("jpg")
        : (fmt == QStringLiteral("webp")) ? QStringLiteral("webp")
        : QStringLiteral("png");

    QString cleanBase = sanitizeFilename(baseName.trimmed().isEmpty() ? m_suggestedBaseName : baseName);
    // Strip trailing image extension if user typed it manually
    static const QRegularExpression kImgExtRe(QStringLiteral("\\.(png|jpe?g|webp)$"),
                                              QRegularExpression::CaseInsensitiveOption);
    cleanBase.remove(kImgExtRe);
    cleanBase = cleanBase.trimmed();
    if (cleanBase.isEmpty()) {
        cleanBase = QStringLiteral("Screenshot %1").arg(
            QDateTime::currentDateTime().toString(QStringLiteral("yyyy-MM-dd HH-mm-ss")));
    }

    QDir dir(targetDir);
    QString finalPath = dir.filePath(cleanBase + QLatin1Char('.') + ext);
    int suffix = 2;
    while (QFileInfo::exists(finalPath) && suffix < 1000) {
        finalPath = dir.filePath(QStringLiteral("%1 (%2).%3").arg(cleanBase).arg(suffix).arg(ext));
        ++suffix;
    }

    QImageWriter writer(finalPath, fmt == QStringLiteral("jpg") ? QByteArray("jpeg") : fmt.toLatin1());
    if (fmt == QStringLiteral("jpg")) {
        writer.setQuality(95);
    } else if (fmt == QStringLiteral("webp")) {
        writer.setQuality(92);
    } else {
        writer.setCompression(6);
    }

    // JPEG has no alpha channel; convert cleanly to RGB888 to avoid black/corrupt alpha encoding
    const QImage toWrite = (fmt == QStringLiteral("jpg"))
        ? img.convertToFormat(QImage::Format_RGB888)
        : img;

    if (!writer.write(toWrite)) {
        setCaptureError(QStringLiteral("Save failed: %1").arg(writer.errorString()));
        return {};
    }

    if (m_saveDir != targetDir) {
        setSaveDir(targetDir);
    }
    if (m_format != fmt) {
        setFormat(fmt);
    }

    m_savedPath = finalPath;
    if (!m_errorText.isEmpty()) {
        m_errorText.clear();
        emit errorChanged();
    }
    emit savedChanged();
    return finalPath;
}

void ScreenshotManager::clear()
{
    bool had = false;
    {
        QMutexLocker lock(&m_mutex);
        had = !m_image.isNull();
        m_image = QImage();
    }
    const bool wasCapturing = m_capturing;
    m_capturing = false;
    const bool hadSaved = !m_savedPath.isEmpty();
    m_savedPath.clear();
    const bool hadErr = !m_errorText.isEmpty();
    m_errorText.clear();

    if (had) emit imageChanged();
    if (wasCapturing) emit capturingChanged();
    if (hadSaved) emit savedChanged();
    if (hadErr) emit errorChanged();
}

ScreenshotImageProvider::ScreenshotImageProvider(ScreenshotManager *manager)
    : QQuickImageProvider(QQuickImageProvider::Image)
    , m_manager(manager)
{
}

QImage ScreenshotImageProvider::requestImage(const QString & /*id*/, QSize *size, const QSize &requestedSize)
{
    QImage img = m_manager ? m_manager->currentImageCopy() : QImage();
    if (img.isNull()) {
        if (size) *size = QSize(0, 0);
        return {};
    }
    if (size) {
        *size = img.size();
    }
    if (requestedSize.isValid() && requestedSize.width() > 0 && requestedSize.height() > 0
        && (requestedSize.width() < img.width() || requestedSize.height() < img.height())) {
        return img.scaled(requestedSize, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    }
    return img;
}
