#pragma once

#include <QGuiApplication>
#include <QString>
#include <QVector>
#include <QVersionNumber>
#include <QtGlobal>
#include <QtGui/qguiapplication_platform.h>
#include <mpv/render_gl.h>

namespace Rayhum {

#if QT_CONFIG(wayland) || QT_CONFIG(xcb)
namespace detail {
// Public-ABI bridge to QGuiApplication::resolveInterface(const char*, int) const.
// That symbol is exported in Qt_6 (NOT Qt_*_PRIVATE_API), so one binary can resolve
// QNativeInterface revisions cleanly across Qt minor upgrades (e.g. Qt 6.10 rev 1 ->
// Qt 6.11 rev 2 for QWaylandApplication) without losing VAAPI/EGL hardware decoding.
struct GuiAppNativeAccessor : public QGuiApplication {
    static void *resolve(const QGuiApplication *app, const char *name, int revision)
    {
        if (!app) return nullptr;
        using ResolveFn = void *(QGuiApplication::*)(const char *, int) const;
        constexpr ResolveFn fn = &GuiAppNativeAccessor::resolveInterface;
        return (app->*fn)(name, revision);
    }
};

inline void appendUniqueRevision(QVector<int> &revs, int rev)
{
    if (rev > 0 && !revs.contains(rev)) {
        revs.append(rev);
    }
}
} // namespace detail
#endif

inline void appendMpvNativeDisplayParams(QVector<mpv_render_param> &params)
{
#if QT_CONFIG(wayland) || QT_CONFIG(xcb)
    if (!qGuiApp) return;

    const QString platform = QGuiApplication::platformName();
    const QVersionNumber rtQt = QVersionNumber::fromString(QString::fromLatin1(qVersion()));
    const bool sameQtMinor = !rtQt.isNull()
        && rtQt.majorVersion() == QT_VERSION_MAJOR
        && rtQt.minorVersion() == QT_VERSION_MINOR;

#if QT_CONFIG(wayland)
    if (platform.startsWith(QLatin1String("wayland"))) {
        if (sameQtMinor) {
            if (auto *wlApp = qGuiApp->nativeInterface<QNativeInterface::QWaylandApplication>()) {
                if (void *display = wlApp->display()) {
                    params.append({MPV_RENDER_PARAM_WL_DISPLAY, display});
                    return;
                }
            }
        }

        // Qt 6.11 bumped QWaylandApplication from revision 1 to 2 (appending xkbContext()),
        // while keeping display() at the exact same first vtable slot. Pick the runtime Qt
        // revision first so there are zero mismatch warnings, then fall back across revisions.
        QVector<int> revisions;
        if (!rtQt.isNull()) {
            const int runtimeRev = (rtQt.majorVersion() > 6
                || (rtQt.majorVersion() == 6 && rtQt.minorVersion() >= 11)) ? 2 : 1;
            detail::appendUniqueRevision(revisions, runtimeRev);
        }
        for (int fallback : {2, 1, 3, 4}) {
            detail::appendUniqueRevision(revisions, fallback);
        }

        for (int rev : revisions) {
            if (void *raw = detail::GuiAppNativeAccessor::resolve(qGuiApp, "QWaylandApplication", rev)) {
                auto *wlApp = static_cast<QNativeInterface::QWaylandApplication *>(raw);
                if (void *display = wlApp->display()) {
                    params.append({MPV_RENDER_PARAM_WL_DISPLAY, display});
                    return;
                }
            }
        }
    }
#endif

#if QT_CONFIG(xcb)
    if (platform == QLatin1String("xcb")) {
        if (sameQtMinor) {
            if (auto *x11App = qGuiApp->nativeInterface<QNativeInterface::QX11Application>()) {
                if (void *display = x11App->display()) {
                    params.append({MPV_RENDER_PARAM_X11_DISPLAY, display});
                    return;
                }
            }
        }

        for (int rev : {1, 2, 3}) {
            if (void *raw = detail::GuiAppNativeAccessor::resolve(qGuiApp, "QX11Application", rev)) {
                auto *x11App = static_cast<QNativeInterface::QX11Application *>(raw);
                if (void *display = x11App->display()) {
                    params.append({MPV_RENDER_PARAM_X11_DISPLAY, display});
                    return;
                }
            }
        }
    }
#endif
#else
    Q_UNUSED(params);
#endif
}

} // namespace Rayhum
