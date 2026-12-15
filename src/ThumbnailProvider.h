#pragma once

#include <QImage>
#include <QQuickAsyncImageProvider>
#include <QString>
#include <QThreadPool>

class ThumbnailProvider : public QQuickAsyncImageProvider {
public:
    enum Mode {
        CardThumb,
        SeekPreview
    };

    explicit ThumbnailProvider(Mode mode = CardThumb);
    ~ThumbnailProvider() override;

    QQuickImageResponse *requestImageResponse(const QString &id, const QSize &requestedSize) override;

    static QImage loadOrExtractAudioCover(const QString &filePath);
    static QString ensureArtworkFilePath(const QString &filePath);

private:
    Mode m_mode;
    QThreadPool m_pool;
};
