#pragma once

#include <QImage>
#include <QMap>
#include <QMutex>
#include <QQuickItem>
#include <QString>
#include <QThread>
#include <QWaitCondition>
#include <atomic>
#include <cstdint>

class SeekPreviewItem : public QQuickItem {
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(QString source READ source WRITE setSource NOTIFY sourceChanged)
    Q_PROPERTY(double duration READ duration WRITE setDuration NOTIFY durationChanged)
    Q_PROPERTY(double targetTime READ targetTime WRITE setTargetTime NOTIFY targetTimeChanged)
    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
    Q_PROPERTY(bool hasFrame READ hasFrame NOTIFY hasFrameChanged)

public:
    explicit SeekPreviewItem(QQuickItem *parent = nullptr);
    ~SeekPreviewItem() override;

    QString source() const { return m_source; }
    void setSource(const QString &source);

    double duration() const { return m_duration; }
    void setDuration(double duration);

    double targetTime() const { return m_targetTime; }
    void setTargetTime(double seconds);

    bool active() const { return m_active; }
    void setActive(bool active);

    bool hasFrame() const { return m_hasFrame; }

signals:
    void sourceChanged();
    void durationChanged();
    void targetTimeChanged();
    void activeChanged();
    void hasFrameChanged();

protected:
    QSGNode *updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *data) override;
    void geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) override;

private:
    class WorkerThread;
    friend class WorkerThread;

    void ensureWorkerStarted();
    void stopWorker();
    int quantizeSecond(double seconds, double dur) const;
    void showBestCachedFrameLocked(int qSec);
    void deliverRenderedFrame(uint64_t sourceGen, int qSec, const QImage &img, bool fromPrewarm);

    QString m_source;
    double m_duration = 0.0;
    double m_targetTime = -1.0;
    bool m_active = false;
    bool m_hasFrame = false;

    mutable QMutex m_mutex;
    QWaitCondition m_cv;
    QString m_reqSource;
    double m_reqDuration = 0.0;
    int m_reqSec = -1;
    bool m_reqActive = false;
    uint64_t m_sourceGen = 0;
    bool m_quit = false;

    QMap<int, QImage> m_cache; // keyed by quantized second
    QImage m_displayImage;
    bool m_textureDirty = false;

    WorkerThread *m_worker = nullptr;
};
