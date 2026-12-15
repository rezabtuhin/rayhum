#include "ScreenInhibitor.h"
#include "MpvController.h"

#include <QGuiApplication>
#include <QWindow>

#ifdef MPV_HAS_DBUS_INHIBIT
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QVariantMap>
#endif

#ifdef Q_OS_WIN
#include <windows.h>
#endif

namespace {
constexpr auto kAppName = "Rayhum";
constexpr auto kReason  = "Playing video";
}

ScreenInhibitor::ScreenInhibitor(MpvController *mpv, QObject *parent)
    : QObject(parent)
    , m_mpv(mpv)
{
    if (m_mpv) {
        connect(m_mpv, &MpvController::hasMediaChanged,   this, &ScreenInhibitor::evaluateState);
        connect(m_mpv, &MpvController::hasVideoChanged,   this, &ScreenInhibitor::evaluateState);
        connect(m_mpv, &MpvController::pausedChanged,     this, &ScreenInhibitor::evaluateState, Qt::QueuedConnection);
        connect(m_mpv, &MpvController::idleActiveChanged, this, &ScreenInhibitor::evaluateState);
    }
    evaluateState();
}

ScreenInhibitor::~ScreenInhibitor()
{
    releaseNow();
}

void ScreenInhibitor::attachWindow(QWindow *window)
{
    if (m_window == window) return;
    if (m_window) {
        disconnect(m_window, nullptr, this, nullptr);
    }
    m_window = window;
    if (m_window) {
        connect(m_window, &QWindow::visibilityChanged, this, &ScreenInhibitor::evaluateState);
    }
    evaluateState();
}

void ScreenInhibitor::releaseNow()
{
    if (m_desired) {
        m_desired = false;
        emit activeChanged();
    }
    releaseInhibit(true);
}

void ScreenInhibitor::evaluateState()
{
    bool want = false;
    if (m_mpv && m_mpv->hasMedia() && m_mpv->hasVideo()
        && !m_mpv->paused() && !m_mpv->idleActive()) {
        want = true;
        if (m_window) {
            const auto vis = m_window->visibility();
            if (vis == QWindow::Minimized || vis == QWindow::Hidden) {
                want = false;
            }
        }
    }

    if (want == m_desired) return;
    m_desired = want;
    emit activeChanged();

    if (m_desired) {
        acquireInhibit();
    } else {
        releaseInhibit(false);
    }
}

void ScreenInhibitor::acquireInhibit()
{
#ifdef MPV_HAS_DBUS_INHIBIT
    const QString platform = QGuiApplication::platformName();
    if (platform == QStringLiteral("offscreen") || platform == QStringLiteral("minimal")) {
        return;
    }

    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) return;

    const QString appName = QString::fromLatin1(kAppName);
    const QString reason  = QString::fromLatin1(kReason);

    // 1. org.freedesktop.ScreenSaver — inhibits screen dimming, DPMS sleep, and screen lock
    //    (supported natively by KDE Plasma PowerDevil/KWin on Wayland & X11, GNOME, XFCE, Cinnamon, MATE)
    if (!m_ssActive && !m_ssPending) {
        m_ssPending = true;
        QDBusMessage msg = QDBusMessage::createMethodCall(
            QStringLiteral("org.freedesktop.ScreenSaver"),
            QStringLiteral("/ScreenSaver"),
            QStringLiteral("org.freedesktop.ScreenSaver"),
            QStringLiteral("Inhibit"));
        msg << appName << reason;

        auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(msg), this);
        connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher]() {
            watcher->deleteLater();
            m_ssPending = false;
            QDBusPendingReply<quint32> reply = *watcher;
            if (!reply.isValid()) {
                // Fallback to XDG Desktop Portal Inhibit (Wayland compositors without ScreenSaver service)
                if (m_desired && !m_ssActive && !m_portalPending && m_portalRequestPath.isEmpty()) {
                    m_portalPending = true;
                    QDBusConnection b = QDBusConnection::sessionBus();
                    QDBusMessage pmsg = QDBusMessage::createMethodCall(
                        QStringLiteral("org.freedesktop.portal.Desktop"),
                        QStringLiteral("/org/freedesktop/portal/desktop"),
                        QStringLiteral("org.freedesktop.portal.Inhibit"),
                        QStringLiteral("Inhibit"));
                    QVariantMap opts;
                    opts.insert(QStringLiteral("reason"), QString::fromLatin1(kReason));
                    // Flags: 4 (Suspend) | 8 (Idle / Screen dim)
                    pmsg << QString() << quint32(12) << opts;

                    auto *pw = new QDBusPendingCallWatcher(b.asyncCall(pmsg), this);
                    connect(pw, &QDBusPendingCallWatcher::finished, this, [this, pw]() {
                        pw->deleteLater();
                        m_portalPending = false;
                        QDBusPendingReply<QDBusObjectPath> preply = *pw;
                        if (!preply.isValid()) return;
                        const QString reqPath = preply.value().path();
                        if (!m_desired) {
                            QDBusMessage closeMsg = QDBusMessage::createMethodCall(
                                QStringLiteral("org.freedesktop.portal.Desktop"),
                                reqPath,
                                QStringLiteral("org.freedesktop.portal.Request"),
                                QStringLiteral("Close"));
                            QDBusConnection::sessionBus().send(closeMsg);
                        } else {
                            m_portalRequestPath = reqPath;
                        }
                    });
                }
                return;
            }
            const quint32 cookie = reply.value();
            if (!m_desired) {
                QDBusMessage unMsg = QDBusMessage::createMethodCall(
                    QStringLiteral("org.freedesktop.ScreenSaver"),
                    QStringLiteral("/ScreenSaver"),
                    QStringLiteral("org.freedesktop.ScreenSaver"),
                    QStringLiteral("UnInhibit"));
                unMsg << cookie;
                QDBusConnection::sessionBus().send(unMsg);
            } else {
                m_ssActive = true;
                m_ssCookie = cookie;
            }
        });
    }

    // 2. org.freedesktop.PowerManagement.Inhibit — inhibits automatic system suspend during long videos
    //    (supported natively by KDE Plasma PowerDevil, XFCE, MATE)
    if (!m_pmActive && !m_pmPending) {
        m_pmPending = true;
        QDBusMessage msg = QDBusMessage::createMethodCall(
            QStringLiteral("org.freedesktop.PowerManagement.Inhibit"),
            QStringLiteral("/org/freedesktop/PowerManagement/Inhibit"),
            QStringLiteral("org.freedesktop.PowerManagement.Inhibit"),
            QStringLiteral("Inhibit"));
        msg << appName << reason;

        auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(msg), this);
        connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher]() {
            watcher->deleteLater();
            m_pmPending = false;
            QDBusPendingReply<quint32> reply = *watcher;
            if (!reply.isValid()) return;
            const quint32 cookie = reply.value();
            if (!m_desired) {
                QDBusMessage unMsg = QDBusMessage::createMethodCall(
                    QStringLiteral("org.freedesktop.PowerManagement.Inhibit"),
                    QStringLiteral("/org/freedesktop/PowerManagement/Inhibit"),
                    QStringLiteral("org.freedesktop.PowerManagement.Inhibit"),
                    QStringLiteral("UnInhibit"));
                unMsg << cookie;
                QDBusConnection::sessionBus().send(unMsg);
            } else {
                m_pmActive = true;
                m_pmCookie = cookie;
            }
        });
    }
#elif defined(Q_OS_WIN)
    SetThreadExecutionState(ES_CONTINUOUS | ES_DISPLAY_REQUIRED | ES_SYSTEM_REQUIRED);
#endif
}

void ScreenInhibitor::releaseInhibit(bool synchronous)
{
    Q_UNUSED(synchronous)
#ifdef MPV_HAS_DBUS_INHIBIT
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        m_ssActive = false;
        m_ssCookie = 0;
        m_pmActive = false;
        m_pmCookie = 0;
        m_portalRequestPath.clear();
        return;
    }

    if (m_ssActive) {
        QDBusMessage msg = QDBusMessage::createMethodCall(
            QStringLiteral("org.freedesktop.ScreenSaver"),
            QStringLiteral("/ScreenSaver"),
            QStringLiteral("org.freedesktop.ScreenSaver"),
            QStringLiteral("UnInhibit"));
        msg << m_ssCookie;
        bus.send(msg);
        m_ssActive = false;
        m_ssCookie = 0;
    }

    if (m_pmActive) {
        QDBusMessage msg = QDBusMessage::createMethodCall(
            QStringLiteral("org.freedesktop.PowerManagement.Inhibit"),
            QStringLiteral("/org/freedesktop/PowerManagement/Inhibit"),
            QStringLiteral("org.freedesktop.PowerManagement.Inhibit"),
            QStringLiteral("UnInhibit"));
        msg << m_pmCookie;
        bus.send(msg);
        m_pmActive = false;
        m_pmCookie = 0;
    }

    if (!m_portalRequestPath.isEmpty()) {
        QDBusMessage msg = QDBusMessage::createMethodCall(
            QStringLiteral("org.freedesktop.portal.Desktop"),
            m_portalRequestPath,
            QStringLiteral("org.freedesktop.portal.Request"),
            QStringLiteral("Close"));
        bus.send(msg);
        m_portalRequestPath.clear();
    }
#elif defined(Q_OS_WIN)
    SetThreadExecutionState(ES_CONTINUOUS);
#endif
}
