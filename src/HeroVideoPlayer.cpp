#include "HeroVideoPlayer.h"

#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>
#include <QMetaObject>
#include <QOpenGLContext>
#include <QOpenGLFramebufferObject>
#include <QOpenGLFramebufferObjectFormat>
#include <QPointer>
#include <QQuickWindow>
#include <QUrl>
#include <QtGui/qguiapplication_platform.h>

#include <mpv/client.h>
#include <mpv/render_gl.h>
#ifdef __GLIBC__
#include <malloc.h>
#endif

namespace {
void *heroGetProcAddress(void * /*ctx*/, const char *name)
{
    QOpenGLContext *glctx = QOpenGLContext::currentContext();
    if (!glctx) return nullptr;
    return reinterpret_cast<void *>(glctx->getProcAddress(QByteArray(name)));
}

QString normalizeSourcePath(const QString &raw)
{
    const QString trimmed = raw.trimmed();
    if (trimmed.isEmpty()) return {};
    if (trimmed.startsWith(QStringLiteral("file://"))) {
        return QDir::cleanPath(QUrl(trimmed).toLocalFile());
    }
    return QDir::cleanPath(trimmed);
}

class HeroVideoRenderer : public QQuickFramebufferObject::Renderer {
public:
    explicit HeroVideoRenderer(HeroVideoPlayer *item)
        : m_item(item)
    {
    }

    ~HeroVideoRenderer() override
    {
        destroyMpv();
    }

    QOpenGLFramebufferObject *createFramebufferObject(const QSize &size) override
    {
        QOpenGLFramebufferObjectFormat format;
        format.setAttachment(QOpenGLFramebufferObject::NoAttachment);
        return new QOpenGLFramebufferObject(size, format);
    }

    void synchronize(QQuickFramebufferObject *item) override
    {
        auto *player = static_cast<HeroVideoPlayer *>(item);
        m_window = player->window();
        const QString desiredSrc = normalizeSourcePath(player->source());
        const bool desiredActive = player->active();

        // Completely release libmpv + GPU render context whenever Home Hero is hidden
        // (e.g. during Theater Mode or on Videos/Music tabs) so zero RAM/VRAM is held idle.
        if (!desiredActive || desiredSrc.isEmpty() || !QFileInfo::exists(desiredSrc)) {
            const bool hadMedia = !m_loadedSource.isEmpty() || m_mpv != nullptr;
            m_loadedSource.clear();
            m_lastActive = false;
            m_reportedFrame = false;
            m_videoStarted = false;
            if (m_mpv || m_renderCtx) {
                destroyMpv();
            }
            if (hadMedia && m_item) {
                QPointer<HeroVideoPlayer> safeItem = m_item;
                QMetaObject::invokeMethod(player, [safeItem]() {
                    if (safeItem) safeItem->markHasFrame(false);
                }, Qt::QueuedConnection);
            }
            return;
        }

        if (desiredSrc != m_loadedSource || !m_mpv) {
            m_loadedSource = desiredSrc;
            m_reportedFrame = false;
            m_videoStarted = false;
            if (m_item) {
                QPointer<HeroVideoPlayer> safeItem = m_item;
                QMetaObject::invokeMethod(player, [safeItem]() {
                    if (safeItem) safeItem->markHasFrame(false);
                }, Qt::QueuedConnection);
            }

            if (!m_mpv && !initMpv()) {
                return;
            }

            const QByteArray utf8 = desiredSrc.toUtf8();
            const char *loadCmd[] = {"loadfile", utf8.constData(), "replace", nullptr};
            mpv_command_async(m_mpv, 0, loadCmd);

            int pauseFlag = 0;
            mpv_set_property_async(m_mpv, 0, "pause", MPV_FORMAT_FLAG, &pauseFlag);
            m_lastActive = true;
            return;
        }

        if (m_mpv && !m_lastActive) {
            int pauseFlag = 0;
            mpv_set_property_async(m_mpv, 0, "pause", MPV_FORMAT_FLAG, &pauseFlag);
            m_lastActive = true;
        }
    }

    void render() override
    {
        if (!m_mpv || !m_renderCtx || !m_window) return;

        // Drain mpv events non-blockingly so the internal queue never backs up
        while (true) {
            mpv_event *ev = mpv_wait_event(m_mpv, 0);
            if (!ev || ev->event_id == MPV_EVENT_NONE) break;
            if (ev->event_id == MPV_EVENT_VIDEO_RECONFIG || ev->event_id == MPV_EVENT_PLAYBACK_RESTART) {
                m_videoStarted = true;
            }
        }

        auto *fbo = framebufferObject();
        if (!fbo) return;

        mpv_render_context_update(m_renderCtx);

        m_window->beginExternalCommands();

        mpv_opengl_fbo mpfbo{
            static_cast<int>(fbo->handle()),
            fbo->width(),
            fbo->height(),
            0
        };
        int flipY = 0;
        int blockForTargetTime = 0;

        mpv_render_param params[] = {
            {MPV_RENDER_PARAM_OPENGL_FBO, &mpfbo},
            {MPV_RENDER_PARAM_FLIP_Y, &flipY},
            {MPV_RENDER_PARAM_BLOCK_FOR_TARGET_TIME, &blockForTargetTime},
            {MPV_RENDER_PARAM_INVALID, nullptr}
        };

        mpv_render_context_render(m_renderCtx, params);

        m_window->endExternalCommands();

        if (m_videoStarted && !m_reportedFrame && !m_loadedSource.isEmpty() && m_item) {
            m_reportedFrame = true;
            QPointer<HeroVideoPlayer> safeItem = m_item;
            QMetaObject::invokeMethod(m_item, [safeItem]() {
                if (safeItem) safeItem->markHasFrame(true);
            }, Qt::QueuedConnection);
        }
    }

private:
    void destroyMpv()
    {
        if (m_renderCtx) {
            mpv_render_context_set_update_callback(m_renderCtx, nullptr, nullptr);
            mpv_render_context_free(m_renderCtx);
            m_renderCtx = nullptr;
        }
        if (m_mpv) {
            mpv_terminate_destroy(m_mpv);
            m_mpv = nullptr;
#ifdef __GLIBC__
            malloc_trim(0);
#endif
        }
    }

    static void onRenderUpdate(void *ctx)
    {
        auto *self = static_cast<HeroVideoRenderer *>(ctx);
        if (self->m_item) {
            emit self->m_item->renderUpdateRequested();
        }
    }

    bool initMpv()
    {
        if (!QOpenGLContext::currentContext()) return false;

        m_mpv = mpv_create();
        if (!m_mpv) return false;

        // Ultra-lightweight silent preview configuration (zero audio/PulseAudio/MPRIS footprint!)
        mpv_set_option_string(m_mpv, "vo", "libmpv");
        mpv_set_option_string(m_mpv, "video-timing-offset", "0");
        mpv_set_option_string(m_mpv, "ao", "null");
        mpv_set_option_string(m_mpv, "audio", "no");
        mpv_set_option_string(m_mpv, "aid", "no");
        mpv_set_option_string(m_mpv, "sid", "no");
        mpv_set_option_string(m_mpv, "mute", "yes");
        mpv_set_option_string(m_mpv, "loop-file", "inf");
        mpv_set_option_string(m_mpv, "panscan", "1.0");
        mpv_set_option_string(m_mpv, "hwdec", "auto-safe");
        mpv_set_option_string(m_mpv, "osd-level", "0");
        mpv_set_option_string(m_mpv, "keep-open", "no");
        mpv_set_option_string(m_mpv, "input-default-bindings", "no");
        mpv_set_option_string(m_mpv, "input-vo-keyboard", "no");
        mpv_set_option_string(m_mpv, "terminal", "no");
        mpv_set_option_string(m_mpv, "config", "no");
        mpv_set_option_string(m_mpv, "ytdl", "no");
        mpv_set_option_string(m_mpv, "cache", "no");
        mpv_set_option_string(m_mpv, "demuxer-max-bytes", "4MiB");
        mpv_set_option_string(m_mpv, "demuxer-max-back-bytes", "1MiB");
        mpv_set_option_string(m_mpv, "vd-lavc-threads", "2");

        if (mpv_initialize(m_mpv) < 0) {
            mpv_terminate_destroy(m_mpv);
            m_mpv = nullptr;
            return false;
        }

        mpv_opengl_init_params glParams{
            &heroGetProcAddress,
            nullptr
        };

        QVector<mpv_render_param> params;
        params.append({MPV_RENDER_PARAM_API_TYPE, const_cast<char *>(MPV_RENDER_API_TYPE_OPENGL)});
        params.append({MPV_RENDER_PARAM_OPENGL_INIT_PARAMS, &glParams});

#if QT_CONFIG(wayland)
        if (auto *wlApp = qGuiApp->nativeInterface<QNativeInterface::QWaylandApplication>()) {
            if (auto *display = wlApp->display()) {
                params.append({MPV_RENDER_PARAM_WL_DISPLAY, display});
            }
        }
#endif
#if QT_CONFIG(xcb)
        if (auto *x11App = qGuiApp->nativeInterface<QNativeInterface::QX11Application>()) {
            if (auto *display = x11App->display()) {
                params.append({MPV_RENDER_PARAM_X11_DISPLAY, display});
            }
        }
#endif
        params.append({MPV_RENDER_PARAM_INVALID, nullptr});

        if (mpv_render_context_create(&m_renderCtx, m_mpv, params.data()) < 0) {
            mpv_terminate_destroy(m_mpv);
            m_mpv = nullptr;
            m_renderCtx = nullptr;
            return false;
        }

        mpv_render_context_set_update_callback(m_renderCtx, &HeroVideoRenderer::onRenderUpdate, this);
        return true;
    }

    QPointer<HeroVideoPlayer> m_item;
    QQuickWindow *m_window = nullptr;
    mpv_handle *m_mpv = nullptr;
    mpv_render_context *m_renderCtx = nullptr;
    QString m_loadedSource;
    bool m_lastActive = false;
    bool m_videoStarted = false;
    bool m_reportedFrame = false;
};
} // namespace

HeroVideoPlayer::HeroVideoPlayer(QQuickItem *parent)
    : QQuickFramebufferObject(parent)
{
    connect(this, &HeroVideoPlayer::renderUpdateRequested,
            this, &HeroVideoPlayer::doUpdate,
            Qt::QueuedConnection);
}

void HeroVideoPlayer::setSource(const QString &src)
{
    if (m_source == src) return;
    m_source = src;
    if (m_source.isEmpty()) {
        markHasFrame(false);
    }
    emit sourceChanged();
    update();
}

void HeroVideoPlayer::setActive(bool a)
{
    if (m_active == a) return;
    m_active = a;
    emit activeChanged();
    update();
}

void HeroVideoPlayer::markHasFrame(bool ready)
{
    if (m_hasFrame == ready) return;
    m_hasFrame = ready;
    emit hasFrameChanged();
}

QQuickFramebufferObject::Renderer *HeroVideoPlayer::createRenderer() const
{
    return new HeroVideoRenderer(const_cast<HeroVideoPlayer *>(this));
}

void HeroVideoPlayer::doUpdate()
{
    update();
}
