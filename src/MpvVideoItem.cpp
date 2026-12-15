#include "MpvVideoItem.h"
#include "MpvController.h"

#include <QGuiApplication>
#include <QMetaObject>
#include <QOpenGLBuffer>
#include <QOpenGLContext>
#include <QOpenGLFramebufferObject>
#include <QOpenGLFramebufferObjectFormat>
#include <QOpenGLFunctions>
#include <QOpenGLShaderProgram>
#include <QOpenGLVertexArrayObject>
#include <QPointer>
#include <QQuickWindow>
#include <QSurfaceFormat>
#include <QtGui/qguiapplication_platform.h>
#include <cmath>
#include <memory>

#include <mpv/render_gl.h>

namespace {
void *getProcAddress(void * /*ctx*/, const char *name)
{
    QOpenGLContext *glctx = QOpenGLContext::currentContext();
    if (!glctx) return nullptr;
    return reinterpret_cast<void *>(glctx->getProcAddress(QByteArray(name)));
}

class MpvRenderer : public QQuickFramebufferObject::Renderer {
public:
    explicit MpvRenderer(MpvVideoItem *item)
        : m_item(item)
    {
    }

    ~MpvRenderer() override
    {
        if (m_renderCtx) {
            mpv_render_context_set_update_callback(m_renderCtx, nullptr, nullptr);
            mpv_render_context_free(m_renderCtx);
            m_renderCtx = nullptr;
        }
        if (m_cornerVbo.isCreated()) m_cornerVbo.destroy();
        if (m_cornerVao.isCreated()) m_cornerVao.destroy();
        m_cornerProg.reset();
    }

    QOpenGLFramebufferObject *createFramebufferObject(const QSize &size) override
    {
        if (!m_renderCtx && m_mpv) {
            initRenderContext();
        }
        QOpenGLFramebufferObjectFormat format;
        format.setAttachment(QOpenGLFramebufferObject::NoAttachment);
        return new QOpenGLFramebufferObject(size, format);
    }

    void synchronize(QQuickFramebufferObject *item) override
    {
        auto *videoItem = static_cast<MpvVideoItem *>(item);
        m_window = videoItem->window();
        if (!m_mpv && videoItem->controller()) {
            m_mpv = videoItem->controller()->handle();
        }
        if (!m_renderCtx && m_mpv) {
            initRenderContext();
        }
        const QSize reqSz = videoItem->takePendingCaptureSize();
        if (reqSz.isValid() && reqSz.width() > 0 && reqSz.height() > 0) {
            m_pendingCaptureSize = reqSz;
        }
        const qreal dpr = m_window ? m_window->effectiveDevicePixelRatio() : 1.0;
        m_cornerRadiusPx = static_cast<float>(qMax<qreal>(0.0, videoItem->cornerRadius()) * dpr);
    }

    void render() override
    {
        if (!m_renderCtx || !m_window) return;

        auto *fbo = framebufferObject();
        if (!fbo) return;

        mpv_render_context_update(m_renderCtx);

        m_window->beginExternalCommands();

        // One-shot native-resolution GPU frame capture (exact native video width x height,
        // zero letterbox bars, zero window scaling, full GPU HDR/VAAPI/color quality).
        if (m_pendingCaptureSize.isValid()) {
            QSize targetSz = m_pendingCaptureSize;
            m_pendingCaptureSize = QSize();

            if (auto *glCtx = QOpenGLContext::currentContext()) {
                if (auto *gl = glCtx->functions()) {
                    GLint maxTex = 0;
                    gl->glGetIntegerv(GL_MAX_TEXTURE_SIZE, &maxTex);
                    if (maxTex >= 256 && (targetSz.width() > maxTex || targetSz.height() > maxTex)) {
                        targetSz.scale(maxTex, maxTex, Qt::KeepAspectRatio);
                    }
                }
            }

            QOpenGLFramebufferObjectFormat shotFmt;
            shotFmt.setAttachment(QOpenGLFramebufferObject::NoAttachment);
            QOpenGLFramebufferObject shotFbo(targetSz, shotFmt);
            QImage captured;
            if (shotFbo.isValid()) {
                mpv_opengl_fbo shotMpfbo{
                    static_cast<int>(shotFbo.handle()),
                    shotFbo.width(),
                    shotFbo.height(),
                    0
                };
                int flipY = 0;
                int blockForTargetTime = 0;
                mpv_render_param shotParams[] = {
                    {MPV_RENDER_PARAM_OPENGL_FBO, &shotMpfbo},
                    {MPV_RENDER_PARAM_FLIP_Y, &flipY},
                    {MPV_RENDER_PARAM_BLOCK_FOR_TARGET_TIME, &blockForTargetTime},
                    {MPV_RENDER_PARAM_INVALID, nullptr}
                };
                if (mpv_render_context_render(m_renderCtx, shotParams) >= 0) {
                    if (auto *glCtx = QOpenGLContext::currentContext()) {
                        if (auto *gl = glCtx->functions()) {
                            gl->glPixelStorei(GL_PACK_ALIGNMENT, 4);
                            gl->glFinish();
                        }
                    }
                    // With flipY=0, video row 0 is at GL row 0 (matching QQuickFramebufferObject's
                    // upright display), so toImage(false) yields an exact upright 1:1 QImage.
                    captured = shotFbo.toImage(false);
                }
                shotFbo.release();
            }

            // Re-bind Qt's display FBO so normal viewport rendering right below is seamless
            fbo->bind();

            QPointer<MpvVideoItem> self(m_item);
            QMetaObject::invokeMethod(m_item, [self, captured]() {
                if (!self) return;
                if (!captured.isNull()) {
                    emit self->nativeFrameCaptured(captured);
                } else {
                    emit self->nativeFrameCaptureFailed();
                }
            }, Qt::QueuedConnection);
        }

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

        if (m_cornerRadiusPx > 0.5f) {
            applyRoundedCorners(fbo);
        }

        m_window->endExternalCommands();
    }

private:
    bool ensureCornerShader()
    {
        if (m_cornerInitTried) return m_cornerProg != nullptr;
        m_cornerInitTried = true;

        auto *ctx = QOpenGLContext::currentContext();
        if (!ctx) return false;
        const bool isCore = !ctx->isOpenGLES() && (ctx->format().profile() == QSurfaceFormat::CoreProfile);

        auto prog = std::make_unique<QOpenGLShaderProgram>();
        const char *vsrc = isCore
            ? "#version 330 core\n"
              "layout(location = 0) in vec2 aPos;\n"
              "void main() { gl_Position = vec4(aPos, 0.0, 1.0); }\n"
            : "attribute vec2 aPos;\n"
              "void main() { gl_Position = vec4(aPos, 0.0, 1.0); }\n";
        const char *fsrc = isCore
            ? "#version 330 core\n"
              "uniform vec2 uSize;\n"
              "uniform float uRadius;\n"
              "out vec4 fragColor;\n"
              "void main() {\n"
              "  vec2 p = min(gl_FragCoord.xy, uSize - gl_FragCoord.xy);\n"
              "  if (p.x >= uRadius || p.y >= uRadius) discard;\n"
              "  float d = length(vec2(uRadius) - p);\n"
              "  float cov = clamp((uRadius + 0.5) - d, 0.0, 1.0);\n"
              "  fragColor = vec4(0.0, 0.0, 0.0, cov);\n"
              "}\n"
            : "#ifdef GL_ES\nprecision mediump float;\n#endif\n"
              "uniform vec2 uSize;\n"
              "uniform float uRadius;\n"
              "void main() {\n"
              "  vec2 p = min(gl_FragCoord.xy, uSize - gl_FragCoord.xy);\n"
              "  if (p.x >= uRadius || p.y >= uRadius) discard;\n"
              "  float d = length(vec2(uRadius) - p);\n"
              "  float cov = clamp((uRadius + 0.5) - d, 0.0, 1.0);\n"
              "  gl_FragColor = vec4(0.0, 0.0, 0.0, cov);\n"
              "}\n";

        if (!prog->addShaderFromSourceCode(QOpenGLShader::Vertex, vsrc)
            || !prog->addShaderFromSourceCode(QOpenGLShader::Fragment, fsrc)) {
            return false;
        }
        prog->bindAttributeLocation("aPos", 0);
        if (!prog->link()) {
            return false;
        }

        static const float kQuad[8] = {
            -1.0f, -1.0f,
             1.0f, -1.0f,
            -1.0f,  1.0f,
             1.0f,  1.0f
        };
        if (m_cornerVao.create()) {
            m_cornerVao.bind();
        }
        if (!m_cornerVbo.create()) {
            if (m_cornerVao.isCreated()) m_cornerVao.release();
            return false;
        }
        m_cornerVbo.bind();
        m_cornerVbo.setUsagePattern(QOpenGLBuffer::StaticDraw);
        m_cornerVbo.allocate(kQuad, sizeof(kQuad));
        if (m_cornerVao.isCreated()) {
            auto *gl = ctx->functions();
            gl->glEnableVertexAttribArray(0);
            gl->glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 2 * sizeof(float), nullptr);
            m_cornerVao.release();
        }
        m_cornerVbo.release();

        m_uSizeLoc = prog->uniformLocation("uSize");
        m_uRadiusLoc = prog->uniformLocation("uRadius");
        m_cornerProg = std::move(prog);
        return true;
    }

    void applyRoundedCorners(QOpenGLFramebufferObject *fbo)
    {
        if (!fbo || fbo->width() <= 4 || fbo->height() <= 4) return;
        auto *ctx = QOpenGLContext::currentContext();
        if (!ctx || !ensureCornerShader()) return;
        auto *gl = ctx->functions();
        if (!gl) return;

        const int w = fbo->width();
        const int h = fbo->height();
        const float r = qMin(m_cornerRadiusPx, static_cast<float>(qMin(w, h)) * 0.5f);
        const int s = qMin(qMin(w, h), static_cast<int>(std::ceil(r)) + 2);
        if (s <= 0) return;

        // Re-bind display FBO and multiply ONLY the 4 tiny (r+2)x(r+2) corner squares by smooth coverage:
        // zero extra FBOs, zero MultiEffect passes, exact premultiplied anti-aliased rounded corners.
        fbo->bind();
        gl->glViewport(0, 0, w, h);
        gl->glDisable(GL_DEPTH_TEST);
        gl->glDisable(GL_CULL_FACE);
        gl->glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);
        gl->glEnable(GL_BLEND);
        gl->glBlendEquation(GL_FUNC_ADD);
        gl->glBlendFunc(GL_ZERO, GL_SRC_ALPHA);
        gl->glEnable(GL_SCISSOR_TEST);

        m_cornerProg->bind();
        m_cornerProg->setUniformValue(m_uSizeLoc, QVector2D(static_cast<float>(w), static_cast<float>(h)));
        m_cornerProg->setUniformValue(m_uRadiusLoc, r);

        if (m_cornerVao.isCreated()) {
            m_cornerVao.bind();
        } else {
            m_cornerVbo.bind();
            gl->glEnableVertexAttribArray(0);
            gl->glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 2 * sizeof(float), nullptr);
        }

        const int boxes[4][2] = {
            {0, 0},
            {w - s, 0},
            {0, h - s},
            {w - s, h - s}
        };
        for (int i = 0; i < 4; ++i) {
            gl->glScissor(boxes[i][0], boxes[i][1], s, s);
            gl->glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
        }

        if (m_cornerVao.isCreated()) {
            m_cornerVao.release();
        } else {
            gl->glDisableVertexAttribArray(0);
            m_cornerVbo.release();
        }
        m_cornerProg->release();
        gl->glDisable(GL_SCISSOR_TEST);
        gl->glDisable(GL_BLEND);
    }

    static void onMpvRenderUpdate(void *ctx)
    {
        auto *item = static_cast<MpvVideoItem *>(ctx);
        item->requestRenderUpdate();
    }

    void initRenderContext()
    {
        if (!m_mpv || m_renderCtx) return;

        mpv_opengl_init_params glParams{
            &getProcAddress,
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
            qWarning("MpvVideoItem: Failed to create libmpv OpenGL render context");
            m_renderCtx = nullptr;
            return;
        }

        mpv_render_context_set_update_callback(m_renderCtx, &MpvRenderer::onMpvRenderUpdate, m_item);
        QMetaObject::invokeMethod(m_item, &MpvVideoItem::markRenderReady, Qt::QueuedConnection);
    }

    MpvVideoItem *m_item = nullptr;
    QQuickWindow *m_window = nullptr;
    mpv_handle *m_mpv = nullptr;
    mpv_render_context *m_renderCtx = nullptr;
    QSize m_pendingCaptureSize;
    float m_cornerRadiusPx = 0.0f;
    bool m_cornerInitTried = false;
    std::unique_ptr<QOpenGLShaderProgram> m_cornerProg;
    QOpenGLBuffer m_cornerVbo{QOpenGLBuffer::VertexBuffer};
    QOpenGLVertexArrayObject m_cornerVao;
    int m_uSizeLoc = -1;
    int m_uRadiusLoc = -1;
};
} // namespace

MpvVideoItem::MpvVideoItem(QQuickItem *parent)
    : QQuickFramebufferObject(parent)
{
    connect(this, &MpvVideoItem::renderUpdateRequested,
            this, &MpvVideoItem::doUpdate,
            Qt::QueuedConnection);
}

void MpvVideoItem::setController(MpvController *controller)
{
    if (m_controller == controller) return;
    m_controller = controller;
    emit controllerChanged();
    update();
}

void MpvVideoItem::setCornerRadius(qreal radius)
{
    const qreal clamped = qMax<qreal>(0.0, radius);
    if (qFuzzyCompare(m_cornerRadius + 1.0, clamped + 1.0)) return;
    m_cornerRadius = clamped;
    emit cornerRadiusChanged();
    update();
}

QQuickFramebufferObject::Renderer *MpvVideoItem::createRenderer() const
{
    return new MpvRenderer(const_cast<MpvVideoItem *>(this));
}

void MpvVideoItem::markRenderReady()
{
    if (!m_renderReady) {
        m_renderReady = true;
        emit renderReadyChanged();
    }
}

void MpvVideoItem::requestRenderUpdate()
{
    if (!m_updatePending.exchange(true, std::memory_order_acq_rel)) {
        emit renderUpdateRequested();
    }
}

bool MpvVideoItem::captureNativeFrame(int width, int height)
{
    if (!m_renderReady || width <= 0 || height <= 0) {
        return false;
    }
    {
        QMutexLocker lock(&m_captureMutex);
        m_pendingCaptureSize = QSize(width, height);
    }
    update();
    return true;
}

QSize MpvVideoItem::takePendingCaptureSize()
{
    QMutexLocker lock(&m_captureMutex);
    const QSize sz = m_pendingCaptureSize;
    m_pendingCaptureSize = QSize();
    return sz;
}

void MpvVideoItem::doUpdate()
{
    m_updatePending.store(false, std::memory_order_release);
    update();
}
