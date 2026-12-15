#pragma once

#include <QQuickFramebufferObject>
#include <QString>
#include <QtQml/qqmlregistration.h>

class HeroVideoPlayer : public QQuickFramebufferObject {
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(QString source READ source WRITE setSource NOTIFY sourceChanged)
    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
    Q_PROPERTY(bool hasFrame READ hasFrame NOTIFY hasFrameChanged)

public:
    explicit HeroVideoPlayer(QQuickItem *parent = nullptr);
    ~HeroVideoPlayer() override = default;

    QString source() const { return m_source; }
    void setSource(const QString &src);

    bool active() const { return m_active; }
    void setActive(bool a);

    bool hasFrame() const { return m_hasFrame; }

    Renderer *createRenderer() const override;

    void markHasFrame(bool ready);

signals:
    void sourceChanged();
    void activeChanged();
    void hasFrameChanged();
    void renderUpdateRequested();

private slots:
    void doUpdate();

private:
    QString m_source;
    bool m_active = false;
    bool m_hasFrame = false;
};
