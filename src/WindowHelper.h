#pragma once

#include <QElapsedTimer>
#include <QEvent>
#include <QGuiApplication>
#include <QKeyEvent>
#include <QObject>
#include <QOperatingSystemVersion>
#include <QPainterPath>
#include <QPointer>
#include <QQmlEngine>
#include <QQuickItem>
#include <QQuickWindow>
#include <QRegion>
#include <QTimer>
#include <QWindow>

#ifdef __GLIBC__
#include <malloc.h>
#endif

#ifdef MPV_HAS_KWINDOWEFFECTS
#include <KWindowEffects>
#endif
#ifdef Q_OS_WIN
#include <windows.h>
#include <dwmapi.h>
#endif

#include "MpvController.h"

class WindowHelper : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool nativeBlurAvailable READ nativeBlurAvailable CONSTANT)

public:
    explicit WindowHelper(QObject *parent = nullptr)
        : QObject(parent)
    {
        // Match mpv's built-in snappy hold-to-seek auto-repeat (input-ar-delay=200ms, input-ar-rate=40Hz)
        // instead of waiting on slower OS key-repeat (~600ms / 25Hz).
        m_seekRepeatDelay.setSingleShot(true);
        m_seekRepeatDelay.setInterval(200);
        m_seekRepeatTick.setInterval(25);
        connect(&m_seekRepeatDelay, &QTimer::timeout, this, [this]() {
            if (m_holdSeekKey == 0) return;
            fireHoldSeekTick();
            m_seekRepeatTick.start();
        });
        connect(&m_seekRepeatTick, &QTimer::timeout, this, &WindowHelper::fireHoldSeekTick);
    }

    bool nativeBlurAvailable() const
    {
#ifdef MPV_HAS_KWINDOWEFFECTS
        const QString platform = QGuiApplication::platformName();
        if (platform == QStringLiteral("offscreen") || platform == QStringLiteral("minimal")) {
            return false;
        }
        return KWindowEffects::isEffectAvailable(KWindowEffects::BlurBehind);
#elif defined(Q_OS_WIN)
        // Native DWMWA_SYSTEMBACKDROP_TYPE Acrylic requires Windows 11 22H2 (build 22621+);
        // Windows 10 falls back cleanly to Rayhum's opaque smoked glass palette.
        return QOperatingSystemVersion::current() >= QOperatingSystemVersion(QOperatingSystemVersion::Windows, 10, 0, 22621);
#else
        return false;
#endif
    }

    Q_INVOKABLE void updateWindowBlur(QWindow *win, bool enabled, int cornerRadius = 16, bool isDark = true)
    {
        if (!win) return;
        m_blurEnabled = enabled;
        m_blurRadius = cornerRadius;
        m_blurDark = isDark;
        applyBlur(win);
    }

    void attachEngine(QQmlEngine *engine)
    {
        m_engine = engine;
    }

    Q_INVOKABLE void trimMemory()
    {
        if (m_engine) {
            m_engine->collectGarbage();
            m_engine->trimComponentCache();
        }
#ifdef __GLIBC__
        malloc_trim(0);
#endif
    }

    void attachWindow(QQuickWindow *win, MpvController *mpv)
    {
        m_window = win;
        m_mpv = mpv;
        if (m_window) {
            m_window->installEventFilter(this);
        }
    }

    Q_INVOKABLE bool isFullscreen(QWindow *win) const
    {
        return win && (win->windowStates() & Qt::WindowFullScreen);
    }

    Q_INVOKABLE bool isMaximized(QWindow *win) const
    {
        return win && (win->windowStates() & Qt::WindowMaximized);
    }

    Q_INVOKABLE void enterFullscreen(QWindow *win)
    {
        if (!win) return;
        // Preserve Qt::WindowMaximized bit so Wayland/X11 compositors natively
        // restore maximized state (or exact floating geometry) on exit.
        win->setWindowStates(win->windowStates() | Qt::WindowFullScreen);
    }

    Q_INVOKABLE void exitFullscreen(QWindow *win)
    {
        if (!win) return;
        win->setWindowStates(win->windowStates() & ~Qt::WindowFullScreen);
    }

    Q_INVOKABLE void toggleFullscreen(QWindow *win)
    {
        if (!win) return;
        if (win->windowStates() & Qt::WindowFullScreen) {
            exitFullscreen(win);
        } else {
            enterFullscreen(win);
        }
    }

    Q_INVOKABLE void toggleMaximize(QWindow *win)
    {
        if (!win || (win->windowStates() & Qt::WindowFullScreen)) return;
        if (win->windowStates() & Qt::WindowMaximized) {
            win->setWindowStates(win->windowStates() & ~Qt::WindowMaximized);
        } else {
            win->setWindowStates(win->windowStates() | Qt::WindowMaximized);
        }
    }

    Q_INVOKABLE void clearTextFocus()
    {
        if (!m_window) return;
        if (QQuickItem *focused = m_window->activeFocusItem()) {
            if (focused->inherits("QQuickTextInput") || focused->inherits("QQuickTextEdit")) {
                focused->setFocus(false);
            }
        }
    }

signals:
    void wakeHudRequested();
    void toggleFullscreenRequested();
    void escapeRequested();
    void openFileRequested();
    void openUrlRequested();
    void openSettingsRequested();
    void openTracksDrawerRequested();
    void openCommandPaletteRequested(const QString &initialText);

protected:
    bool eventFilter(QObject *watched, QEvent *event) override
    {
        if (watched == m_window) {
            const QEvent::Type t = event->type();
            if (t == QEvent::Show || t == QEvent::Expose || t == QEvent::Resize) {
                applyBlur(m_window);
            } else if (t == QEvent::FocusOut || t == QEvent::WindowDeactivate || t == QEvent::Hide) {
                stopHoldSeek();
            } else if (t == QEvent::KeyRelease && m_holdSeekKey != 0) {
                auto *kre = static_cast<QKeyEvent *>(event);
                if (!kre->isAutoRepeat() && kre->key() == m_holdSeekKey) {
                    stopHoldSeek();
                }
            }
        }
        if (watched != m_window || event->type() != QEvent::KeyPress || !m_mpv) {
            return QObject::eventFilter(watched, event);
        }

        auto *ke = static_cast<QKeyEvent *>(event);
        const int key = ke->key();
        const Qt::KeyboardModifiers mods = ke->modifiers();

        // Command Palette & Settings shortcuts (Ctrl+K, Ctrl+P, Ctrl+Shift+P, Ctrl+,) work from anywhere
        if (mods == Qt::ControlModifier && (key == Qt::Key_K || key == Qt::Key_P)) {
            emit openCommandPaletteRequested(QString());
            return true;
        }
        if (mods == (Qt::ControlModifier | Qt::ShiftModifier) && key == Qt::Key_P) {
            emit openCommandPaletteRequested(QStringLiteral(">"));
            return true;
        }
        if (mods == Qt::ControlModifier && key == Qt::Key_Comma) {
            emit openSettingsRequested();
            return true;
        }

        // Check if a visible text input currently owns keyboard focus
        QQuickItem *focused = m_window->activeFocusItem();
        const bool typingInText = focused && focused->isVisible()
            && (focused->inherits("QQuickTextInput") || focused->inherits("QQuickTextEdit"));

        if (typingInText) {
            if (key == Qt::Key_Escape) {
                if (m_window->property("modalDialogOpen").toBool()) {
                    return false;
                }
                focused->setFocus(false);
                return false;
            }
            return false;
        }

        if (key == Qt::Key_Escape) {
            // Let native Qt Popup dialogs (e.g., OpenUrlDialog) handle Escape natively
            if (m_window->property("popupDialogOpen").toBool()) {
                return false;
            }
            emit escapeRequested();
            return true;
        }

        // While a modal overlay (Properties, Delete confirm, New Playlist, SettingsModal, CommandPalette, OpenUrlDialog) is open,
        // do not leak stray playback/app/window hotkeys underneath it.
        if (m_window->property("modalDialogOpen").toBool()) {
            return false;
        }

        // Global app shortcuts (work regardless of whether media is loaded)
        if (mods == Qt::ControlModifier) {
            if (key == Qt::Key_O) {
                emit openFileRequested();
                return true;
            }
            if (key == Qt::Key_U) {
                emit openUrlRequested();
                return true;
            }
        }

        if (key == Qt::Key_F11 || (key == Qt::Key_Return && (mods & Qt::AltModifier))) {
            emit toggleFullscreenRequested();
            return true;
        }

        if (!m_mpv->hasMedia()) {
            return QObject::eventFilter(watched, event);
        }

        const bool noCtrlAlt = !(mods & (Qt::ControlModifier | Qt::AltModifier | Qt::MetaModifier));
        const bool shift = (mods & Qt::ShiftModifier) != 0;
        const bool ctrl = (mods & Qt::ControlModifier) != 0;

        switch (key) {
        // Play / Pause
        case Qt::Key_Space:
        case Qt::Key_K:
        case Qt::Key_MediaTogglePlayPause:
            if (noCtrlAlt && !ke->isAutoRepeat()) {
                m_mpv->togglePause();
                emit wakeHudRequested();
                return true;
            }
            if (noCtrlAlt && ke->isAutoRepeat()) {
                return true;
            }
            break;
        case Qt::Key_MediaPlay:
            m_mpv->setPaused(false);
            emit wakeHudRequested();
            return true;
        case Qt::Key_MediaPause:
            m_mpv->setPaused(true);
            emit wakeHudRequested();
            return true;
        case Qt::Key_MediaStop:
            m_mpv->stop();
            return true;

        // Fullscreen
        case Qt::Key_F:
            if (noCtrlAlt && !shift) {
                emit toggleFullscreenRequested();
                return true;
            }
            if (noCtrlAlt && shift) {
                m_mpv->setSubScale(m_mpv->subScale() - 0.1);
                emit wakeHudRequested();
                return true;
            }
            break;

        // Seeking (mpv-matched 200ms delay / 40Hz continuous hold-to-seek with keyframe snapping)
        case Qt::Key_Left:
        case Qt::Key_Right: {
            const double dir = (key == Qt::Key_Right) ? 1.0 : -1.0;
            const double step = ctrl ? (30.0 * dir) : (shift ? (1.0 * dir) : (5.0 * dir));
            const bool exact = shift && !ctrl;
            if (ke->isAutoRepeat()) {
                // Swallow slow OS auto-repeat events while our 40Hz mpv-style repeat timer drives seeking
                if (m_holdSeekKey == key) return true;
            }
            startHoldSeek(key, step, exact);
            return true;
        }
        case Qt::Key_J:
            if (noCtrlAlt) {
                if (ke->isAutoRepeat() && m_holdSeekKey == key) return true;
                startHoldSeek(key, -10.0, false);
                return true;
            }
            break;
        case Qt::Key_L:
            if (noCtrlAlt) {
                if (ke->isAutoRepeat() && m_holdSeekKey == key) return true;
                startHoldSeek(key, 10.0, false);
                return true;
            }
            break;
        case Qt::Key_Home:
            if (noCtrlAlt) {
                m_mpv->seekAbsolute(0.0);
                emit wakeHudRequested();
                return true;
            }
            break;

        // Volume & Mute
        case Qt::Key_Up:
        case Qt::Key_0:
        case Qt::Key_VolumeUp:
            if (noCtrlAlt) {
                m_mpv->adjustVolume(5);
                emit wakeHudRequested();
                return true;
            }
            break;
        case Qt::Key_Down:
        case Qt::Key_9:
        case Qt::Key_VolumeDown:
            if (noCtrlAlt) {
                m_mpv->adjustVolume(-5);
                emit wakeHudRequested();
                return true;
            }
            break;
        case Qt::Key_M:
        case Qt::Key_VolumeMute:
            if (noCtrlAlt) {
                m_mpv->toggleMute();
                emit wakeHudRequested();
                return true;
            }
            break;

        // Chapters & Playlist navigation
        case Qt::Key_PageUp:
            if (noCtrlAlt) {
                m_mpv->nextChapter();
                emit wakeHudRequested();
                return true;
            }
            break;
        case Qt::Key_PageDown:
            if (noCtrlAlt) {
                m_mpv->prevChapter();
                emit wakeHudRequested();
                return true;
            }
            break;
        case Qt::Key_N:
        case Qt::Key_Greater:
        case Qt::Key_MediaNext:
            if (noCtrlAlt) {
                m_mpv->next();
                emit wakeHudRequested();
                return true;
            }
            break;
        case Qt::Key_P:
        case Qt::Key_Less:
        case Qt::Key_MediaPrevious:
            if (noCtrlAlt) {
                m_mpv->previous();
                emit wakeHudRequested();
                return true;
            }
            break;

        // Playback speed
        case Qt::Key_BracketLeft:
            if (noCtrlAlt) {
                m_mpv->setSpeed(m_mpv->speed() - 0.1);
                emit wakeHudRequested();
                return true;
            }
            break;
        case Qt::Key_BracketRight:
            if (noCtrlAlt) {
                m_mpv->setSpeed(m_mpv->speed() + 0.1);
                emit wakeHudRequested();
                return true;
            }
            break;
        case Qt::Key_BraceLeft:
            if (noCtrlAlt) {
                m_mpv->setSpeed(m_mpv->speed() * 0.5);
                emit wakeHudRequested();
                return true;
            }
            break;
        case Qt::Key_BraceRight:
            if (noCtrlAlt) {
                m_mpv->setSpeed(m_mpv->speed() * 2.0);
                emit wakeHudRequested();
                return true;
            }
            break;
        case Qt::Key_Backspace:
            if (noCtrlAlt) {
                m_mpv->setSpeed(1.0);
                emit wakeHudRequested();
                return true;
            }
            break;

        // Frame stepping
        case Qt::Key_Period:
            if (noCtrlAlt && !shift) {
                m_mpv->frameStep();
                emit wakeHudRequested();
                return true;
            }
            break;
        case Qt::Key_Comma:
            if (noCtrlAlt && !shift) {
                m_mpv->frameBackStep();
                emit wakeHudRequested();
                return true;
            }
            break;

        // Subtitles
        case Qt::Key_V:
            if (noCtrlAlt) {
                m_mpv->setSubVisible(!m_mpv->subVisible());
                emit wakeHudRequested();
                return true;
            }
            break;
        case Qt::Key_Z:
            if (noCtrlAlt) {
                m_mpv->setSubDelay(m_mpv->subDelay() - 0.1);
                emit wakeHudRequested();
                return true;
            }
            break;
        case Qt::Key_X:
            if (noCtrlAlt) {
                m_mpv->setSubDelay(m_mpv->subDelay() + 0.1);
                emit wakeHudRequested();
                return true;
            }
            break;
        case Qt::Key_G:
            if (noCtrlAlt && shift) {
                m_mpv->setSubScale(m_mpv->subScale() + 0.1);
                emit wakeHudRequested();
                return true;
            }
            break;
        case Qt::Key_C:
            if (noCtrlAlt && !shift) {
                emit openTracksDrawerRequested();
                return true;
            }
            break;

        // Video & Screenshots
        case Qt::Key_S:
            if (noCtrlAlt) {
                m_mpv->takeScreenshot(!shift);
                emit wakeHudRequested();
                return true;
            }
            break;
        case Qt::Key_A:
            if (noCtrlAlt) {
                m_mpv->toggleAbLoop();
                emit wakeHudRequested();
                return true;
            }
            break;
        case Qt::Key_D:
            if (noCtrlAlt) {
                m_mpv->setDeinterlace(!m_mpv->deinterlace());
                emit wakeHudRequested();
                return true;
            }
            break;
        case Qt::Key_B:
            if (noCtrlAlt) {
                m_mpv->setDeband(!m_mpv->deband());
                emit wakeHudRequested();
                return true;
            }
            break;
        case Qt::Key_R:
            if (noCtrlAlt) {
                m_mpv->rotateClockwise();
                emit wakeHudRequested();
                return true;
            }
            break;
        default:
            break;
        }

        return QObject::eventFilter(watched, event);
    }

private:
    void startHoldSeek(int key, double step, bool exact)
    {
        stopHoldSeek();
        if (!m_mpv || !m_mpv->hasMedia()) return;
        m_holdSeekKey = key;
        m_holdSeekStep = step;
        m_holdSeekExact = exact;
        m_holdSeekAccum = step;
        m_holdToastTimer.restart();
        m_mpv->seekRelativeAdvanced(step, exact, !exact, true);
        emit wakeHudRequested();
        m_seekRepeatDelay.start();
    }

    void fireHoldSeekTick()
    {
        if (m_holdSeekKey == 0 || !m_mpv || !m_mpv->hasMedia() || !m_window || !m_window->isActive()) {
            stopHoldSeek();
            return;
        }
        m_holdSeekAccum += m_holdSeekStep;
        const bool updateUi = m_holdToastTimer.elapsed() >= 110;
        if (updateUi) {
            m_holdToastTimer.restart();
            const qint64 total = qRound64(m_holdSeekAccum);
            const QString sign = total >= 0 ? QStringLiteral("+") : QStringLiteral("");
            m_mpv->seekRelativeAdvanced(m_holdSeekStep, m_holdSeekExact, !m_holdSeekExact,
                                        true, QStringLiteral("%1%2s").arg(sign).arg(total));
            emit wakeHudRequested();
        } else {
            m_mpv->seekRelativeAdvanced(m_holdSeekStep, m_holdSeekExact, !m_holdSeekExact, false);
        }
    }

    void stopHoldSeek()
    {
        m_seekRepeatDelay.stop();
        m_seekRepeatTick.stop();
        m_holdSeekKey = 0;
        m_holdSeekStep = 0.0;
        m_holdSeekAccum = 0.0;
        m_holdSeekExact = false;
    }

    void applyBlur(QWindow *win)
    {
#ifdef MPV_HAS_KWINDOWEFFECTS
        if (!win) return;
        const QString platform = QGuiApplication::platformName();
        if (platform == QStringLiteral("offscreen") || platform == QStringLiteral("minimal")) {
            return;
        }
        if (!m_blurEnabled) {
            KWindowEffects::enableBlurBehind(win, false);
            KWindowEffects::enableBackgroundContrast(win, false);
            return;
        }
        QRegion region;
        if (m_blurRadius > 0 && win->width() > 0 && win->height() > 0) {
            QPainterPath path;
            path.addRoundedRect(QRectF(0.0, 0.0, win->width(), win->height()),
                                static_cast<qreal>(m_blurRadius),
                                static_cast<qreal>(m_blurRadius));
            region = QRegion(path.toFillPolygon().toPolygon());
        }
        KWindowEffects::enableBlurBehind(win, true, region);
        KWindowEffects::enableBackgroundContrast(
            win,
            true,
            m_blurDark ? 1.06 : 1.04,
            m_blurDark ? 0.94 : 1.06,
            m_blurDark ? 1.18 : 1.14,
            region);
#elif defined(Q_OS_WIN)
        if (!win) return;
        HWND hwnd = reinterpret_cast<HWND>(win->winId());
        if (!hwnd) return;
        // Enable WS_MINIMIZEBOX on the frameless window so clicking the Windows taskbar icon
        // minimizes/restores Rayhum natively without adding a native titlebar frame.
        if (!m_winStylePatched) {
            const LONG_PTR style = GetWindowLongPtrW(hwnd, GWL_STYLE);
            if ((style & WS_MINIMIZEBOX) == 0) {
                SetWindowLongPtrW(hwnd, GWL_STYLE, style | WS_MINIMIZEBOX);
            }
            m_winStylePatched = true;
        }
        // Windows 11 DWM rounded corners & dark-mode hint
        const DWORD cornerPref = (m_blurRadius > 0) ? 2u /* DWMWCP_ROUND */ : 1u /* DWMWCP_DONOTROUND */;
        DwmSetWindowAttribute(hwnd, 33 /* DWMWA_WINDOW_CORNER_PREFERENCE */, &cornerPref, sizeof(cornerPref));
        const BOOL darkMode = m_blurDark ? TRUE : FALSE;
        DwmSetWindowAttribute(hwnd, 20 /* DWMWA_USE_IMMERSIVE_DARK_MODE */, &darkMode, sizeof(darkMode));
        // Windows 11 22H2+ native Acrylic backdrop behind the frameless glass window
        if (nativeBlurAvailable()) {
            const MARGINS margins = m_blurEnabled ? MARGINS{-1, -1, -1, -1} : MARGINS{0, 0, 0, 0};
            DwmExtendFrameIntoClientArea(hwnd, &margins);
            const DWORD backdrop = m_blurEnabled ? 3u /* DWMSBT_TRANSIENTWINDOW (Acrylic) */ : 1u /* DWMSBT_NONE */;
            DwmSetWindowAttribute(hwnd, 38 /* DWMWA_SYSTEMBACKDROP_TYPE */, &backdrop, sizeof(backdrop));
        }
#else
        Q_UNUSED(win);
#endif
    }

    QQuickWindow *m_window = nullptr;
    QPointer<QQmlEngine> m_engine;
    MpvController *m_mpv = nullptr;
    bool m_blurEnabled = true;
    int m_blurRadius = 16;
    bool m_blurDark = true;
    QTimer m_seekRepeatDelay;
    QTimer m_seekRepeatTick;
    QElapsedTimer m_holdToastTimer;
    int m_holdSeekKey = 0;
    double m_holdSeekStep = 0.0;
    double m_holdSeekAccum = 0.0;
    bool m_holdSeekExact = false;
#ifdef Q_OS_WIN
    bool m_winStylePatched = false;
#endif
};
