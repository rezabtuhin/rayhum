#pragma once

#include <QObject>
#include <QPointer>
#include <QString>
#include <cstdint>

class MpvController;
class QWindow;

// Prevents OS screen dimming, screensaver activation, and system suspend
// while a video is actively playing in a visible window. Releases the
// inhibitor automatically when paused, stopped, playing audio-only,
// minimized, or exiting.
class ScreenInhibitor : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool active READ isActive NOTIFY activeChanged)

public:
    explicit ScreenInhibitor(MpvController *mpv, QObject *parent = nullptr);
    ~ScreenInhibitor() override;

    void attachWindow(QWindow *window);
    bool isActive() const { return m_desired; }

public slots:
    void releaseNow();

signals:
    void activeChanged();

private slots:
    void evaluateState();

private:
    void acquireInhibit();
    void releaseInhibit(bool synchronous = false);

    QPointer<MpvController> m_mpv;
    QPointer<QWindow> m_window;
    bool m_desired = false;

#ifdef MPV_HAS_DBUS_INHIBIT
    bool m_ssPending = false;
    bool m_ssActive = false;
    quint32 m_ssCookie = 0;

    bool m_pmPending = false;
    bool m_pmActive = false;
    quint32 m_pmCookie = 0;

    bool m_portalPending = false;
    QString m_portalRequestPath;
#endif
};
