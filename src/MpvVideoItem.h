#pragma once

#include <QImage>
#include <QMutex>
#include <QQuickFramebufferObject>
#include <QSize>
#include <atomic>

class MpvController;

class MpvVideoItem : public QQuickFramebufferObject {
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(MpvController *controller READ controller WRITE setController NOTIFY controllerChanged)
    Q_PROPERTY(bool renderReady READ renderReady NOTIFY renderReadyChanged)
    Q_PROPERTY(qreal cornerRadius READ cornerRadius WRITE setCornerRadius NOTIFY cornerRadiusChanged)

public:
    explicit MpvVideoItem(QQuickItem *parent = nullptr);
    ~MpvVideoItem() override = default;

    MpvController *controller() const { return m_controller; }
    void setController(MpvController *controller);
    bool renderReady() const { return m_renderReady; }
    qreal cornerRadius() const { return m_cornerRadius; }
    void setCornerRadius(qreal radius);

    Renderer *createRenderer() const override;
    void markRenderReady();
    void requestRenderUpdate();

    // Captures the exact current video frame directly on the GPU at its true native dimensions
    // (width x height, zero black bars, zero window scaling, full HDR/color quality).
    Q_INVOKABLE bool captureNativeFrame(int width, int height);
    QSize takePendingCaptureSize();

signals:
    void controllerChanged();
    void renderReadyChanged();
    void cornerRadiusChanged();
    void renderUpdateRequested();
    void nativeFrameCaptured(const QImage &image);
    void nativeFrameCaptureFailed();

private slots:
    void doUpdate();

private:
    MpvController *m_controller = nullptr;
    bool m_renderReady = false;
    qreal m_cornerRadius = 0.0;
    std::atomic<bool> m_updatePending{false};
    QMutex m_captureMutex;
    QSize m_pendingCaptureSize;
};
