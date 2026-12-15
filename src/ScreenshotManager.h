#pragma once

#include <QImage>
#include <QMutex>
#include <QObject>
#include <QQuickImageProvider>
#include <QString>
#include <QStringList>
#include <QVariant>
#include <cstdint>

class AppSettings;

class ScreenshotManager : public QObject {
    Q_OBJECT

    Q_PROPERTY(bool hasImage READ hasImage NOTIFY imageChanged)
    Q_PROPERTY(bool capturing READ capturing NOTIFY capturingChanged)
    Q_PROPERTY(QString imageUrl READ imageUrl NOTIFY imageChanged)
    Q_PROPERTY(int imageWidth READ imageWidth NOTIFY imageChanged)
    Q_PROPERTY(int imageHeight READ imageHeight NOTIFY imageChanged)
    Q_PROPERTY(QString resolutionText READ resolutionText NOTIFY imageChanged)
    Q_PROPERTY(QString timestampText READ timestampText NOTIFY metadataChanged)
    Q_PROPERTY(QString mediaTitle READ mediaTitle NOTIFY metadataChanged)
    Q_PROPERTY(QString suggestedBaseName READ suggestedBaseName NOTIFY metadataChanged)
    Q_PROPERTY(bool includeSubtitles READ includeSubtitles WRITE setIncludeSubtitles NOTIFY optionsChanged)
    Q_PROPERTY(QString format READ format WRITE setFormat NOTIFY optionsChanged)
    Q_PROPERTY(QStringList availableFormats READ availableFormats CONSTANT)
    Q_PROPERTY(QString saveDir READ saveDir WRITE setSaveDir NOTIFY optionsChanged)
    Q_PROPERTY(QString saveDirDisplay READ saveDirDisplay NOTIFY optionsChanged)
    Q_PROPERTY(QString savedPath READ savedPath NOTIFY savedChanged)
    Q_PROPERTY(QString errorText READ errorText NOTIFY errorChanged)

public:
    explicit ScreenshotManager(AppSettings *settings, QObject *parent = nullptr);

    bool hasImage() const;
    bool capturing() const { return m_capturing; }
    QString imageUrl() const;
    int imageWidth() const;
    int imageHeight() const;
    QString resolutionText() const;
    QString timestampText() const { return m_timestampText; }
    QString mediaTitle() const { return m_mediaTitle; }
    QString suggestedBaseName() const { return m_suggestedBaseName; }

    bool includeSubtitles() const { return m_includeSubtitles; }
    void setIncludeSubtitles(bool include);

    QString format() const { return m_format; }
    void setFormat(const QString &fmt);
    QStringList availableFormats() const { return m_availableFormats; }

    QString saveDir() const { return m_saveDir; }
    void setSaveDir(const QString &dir);
    QString saveDirDisplay() const;

    QString savedPath() const { return m_savedPath; }
    QString errorText() const { return m_errorText; }

    // Thread-safe getter used by ScreenshotImageProvider
    QImage currentImageCopy() const;

    // Lifecycle called by MpvController / Main.qml
    Q_INVOKABLE void beginCapture(const QString &mediaTitle, double positionSeconds, bool includeSubtitles);
    Q_INVOKABLE void setCapturedImage(const QImage &img);
    Q_INVOKABLE void setCapturedImageVariant(const QVariant &imgVar);
    Q_INVOKABLE void setCaptureError(const QString &message);

    // User actions inside ScreenshotModal
    Q_INVOKABLE bool copyToClipboard();
    Q_INVOKABLE QString saveToDevice(const QString &baseName = QString(),
                                     const QString &format = QString(),
                                     const QString &dirPath = QString());
    Q_INVOKABLE void clear();

signals:
    void imageChanged();
    void capturingChanged();
    void metadataChanged();
    void optionsChanged();
    void savedChanged();
    void errorChanged();
    void screenshotReady();

private:
    static QString sanitizeFilename(const QString &raw);
    static QString formatTimestampForFile(double seconds);
    static QString formatTimestampForDisplay(double seconds);
    static QString defaultPicturesShotDir();

    AppSettings *m_settings = nullptr;
    mutable QMutex m_mutex;
    QImage m_image;
    uint64_t m_generation = 0;

    bool m_capturing = false;
    QString m_mediaTitle;
    QString m_timestampText;
    QString m_suggestedBaseName;
    bool m_includeSubtitles = true;
    QString m_format = QStringLiteral("png");
    QStringList m_availableFormats;
    QString m_saveDir;
    QString m_savedPath;
    QString m_errorText;
};

class ScreenshotImageProvider : public QQuickImageProvider {
public:
    explicit ScreenshotImageProvider(ScreenshotManager *manager);

    QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override;

private:
    ScreenshotManager *m_manager = nullptr;
};
