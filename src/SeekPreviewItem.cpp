#include "SeekPreviewItem.h"

#include <QDir>
#include <QElapsedTimer>
#include <QFileInfo>
#include <QMetaObject>
#include <QPointer>
#include <QQuickWindow>
#include <QSGSimpleTextureNode>
#include <QUrl>
#include <QVector>
#include <QtMath>
#include <cmath>
#include <cstring>

#include <mpv/client.h>
#include <mpv/render.h>

namespace {
// 320x180 RGBX8888 => stride = 1280 bytes (exact multiple of 64 bytes for fast SIMD in libmpv SW renderer)
constexpr int kPreviewW = 320;
constexpr int kPreviewH = 180;
constexpr int kMaxCachedFrames = 240;
constexpr int kPrewarmCount = 36;

QString normalizeLocalVideoPath(const QString &raw)
{
    const QString trimmed = raw.trimmed();
    if (trimmed.isEmpty()) return {};
    if (trimmed.startsWith(QStringLiteral("file://"))) {
        const QString local = QUrl(trimmed).toLocalFile();
        return local.isEmpty() ? QString() : QDir::cleanPath(local);
    }
    if (trimmed.contains(QStringLiteral("://"))) {
        // Skip network streams so hover preview never opens a second network connection
        return {};
    }
    return QDir::cleanPath(trimmed);
}
} // namespace

class SeekPreviewItem::WorkerThread : public QThread {
public:
    explicit WorkerThread(SeekPreviewItem *owner)
        : QThread(nullptr)
        , m_owner(owner)
    {
    }

protected:
    void run() override
    {
        mpv_handle *mpv = mpv_create();
        if (!mpv) return;

        // Ultra-fast software thumbnail extraction configuration (inspired by thumbfast):
        // zero GPU/CUDA probing, zero audio, zero subtitles, fast keyframe seeking & bilinear scaling.
        mpv_set_option_string(mpv, "vo", "libmpv");
        mpv_set_option_string(mpv, "ao", "null");
        mpv_set_option_string(mpv, "audio", "no");
        mpv_set_option_string(mpv, "aid", "no");
        mpv_set_option_string(mpv, "sid", "no");
        mpv_set_option_string(mpv, "mute", "yes");
        mpv_set_option_string(mpv, "hwdec", "no");
        mpv_set_option_string(mpv, "pause", "yes");
        mpv_set_option_string(mpv, "idle", "yes");
        mpv_set_option_string(mpv, "keep-open", "yes");
        mpv_set_option_string(mpv, "hr-seek", "no");
        mpv_set_option_string(mpv, "vd-lavc-fast", "yes");
        mpv_set_option_string(mpv, "vd-lavc-skiploopfilter", "all");
        mpv_set_option_string(mpv, "vd-lavc-threads", "2");
        mpv_set_option_string(mpv, "sws-scaler", "fast-bilinear");
        mpv_set_option_string(mpv, "sws-fast", "yes");
        mpv_set_option_string(mpv, "sws-allow-zimg", "no");
        mpv_set_option_string(mpv, "demuxer-readahead-secs", "0");
        mpv_set_option_string(mpv, "cache", "no");
        mpv_set_option_string(mpv, "ytdl", "no");
        mpv_set_option_string(mpv, "config", "no");
        mpv_set_option_string(mpv, "load-scripts", "no");
        mpv_set_option_string(mpv, "osd-level", "0");
        mpv_set_option_string(mpv, "input-default-bindings", "no");
        mpv_set_option_string(mpv, "input-vo-keyboard", "no");
        mpv_set_option_string(mpv, "terminal", "no");
        mpv_set_option_string(mpv, "msg-level", "all=no");
        mpv_set_option_string(mpv, "background-color", "#090A0D");
        mpv_set_option_string(mpv, "keepaspect", "yes");

        if (mpv_initialize(mpv) < 0) {
            mpv_terminate_destroy(mpv);
            return;
        }

        mpv_render_context *rctx = nullptr;
        mpv_render_param initParams[] = {
            {MPV_RENDER_PARAM_API_TYPE, const_cast<char *>(MPV_RENDER_API_TYPE_SW)},
            {MPV_RENDER_PARAM_INVALID, nullptr}
        };
        if (mpv_render_context_create(&rctx, mpv, initParams) < 0 || !rctx) {
            mpv_terminate_destroy(mpv);
            return;
        }

        // Precompute anti-aliased rounded-corner alpha LUT matching PlayerHud's 224x126 @ radius 7px
        // (scaled to 320x180 => r = 10.0px). Baking rounded alpha directly into premultiplied RGBA
        // avoids MultiEffect / offscreen FBO overhead and guarantees 100% consistent compositing!
        QVector<uint8_t> cornerAlpha(kPreviewW * kPreviewH, 255);
        constexpr float kCornerR = 10.0f;
        const int rCeil = static_cast<int>(std::ceil(kCornerR)) + 1;
        for (int y = 0; y < kPreviewH; ++y) {
            if (y >= rCeil && y < kPreviewH - rCeil) continue;
            const float cy = (y < rCeil) ? kCornerR : (static_cast<float>(kPreviewH) - kCornerR);
            const float dy = (static_cast<float>(y) + 0.5f) - cy;
            for (int x = 0; x < kPreviewW; ++x) {
                if (x >= rCeil && x < kPreviewW - rCeil) continue;
                const float cx = (x < rCeil) ? kCornerR : (static_cast<float>(kPreviewW) - kCornerR);
                const float dx = (static_cast<float>(x) + 0.5f) - cx;
                const float dist = std::sqrt(dx * dx + dy * dy);
                const float cov = qBound(0.0f, (kCornerR + 0.5f) - dist, 1.0f);
                cornerAlpha[y * kPreviewW + x] = static_cast<uint8_t>(std::lround(cov * 255.0f));
            }
        }

        auto renderCurrentFrame = [&]() -> QImage {
            QImage img(kPreviewW, kPreviewH, QImage::Format_RGBA8888_Premultiplied);
            img.fill(QColor(9, 10, 13, 255));
            int size[2] = {kPreviewW, kPreviewH};
            char fmt[] = "rgb0";
            size_t stride = static_cast<size_t>(img.bytesPerLine());
            int blockTargetTime = 0;
            mpv_render_param params[] = {
                {MPV_RENDER_PARAM_SW_SIZE, size},
                {MPV_RENDER_PARAM_SW_FORMAT, fmt},
                {MPV_RENDER_PARAM_SW_STRIDE, &stride},
                {MPV_RENDER_PARAM_SW_POINTER, img.bits()},
                {MPV_RENDER_PARAM_BLOCK_FOR_TARGET_TIME, &blockTargetTime},
                {MPV_RENDER_PARAM_INVALID, nullptr}
            };
            if (mpv_render_context_render(rctx, params) < 0) {
                return {};
            }
            // libmpv "rgb0" leaves byte 3 uninitialized (often 0x00); stamp opaque 0xFF across
            // the interior and premultiplied anti-aliased alpha across the 4 rounded corners.
            uchar *bits = img.bits();
            const uint8_t *mask = cornerAlpha.constData();
            constexpr int kTotalPixels = kPreviewW * kPreviewH;
            for (int p = 0; p < kTotalPixels; ++p) {
                const uint8_t a = mask[p];
                uchar *px = bits + (p * 4);
                if (a == 255) {
                    px[3] = 255;
                } else if (a == 0) {
                    px[0] = 0;
                    px[1] = 0;
                    px[2] = 0;
                    px[3] = 0;
                } else {
                    px[0] = static_cast<uchar>((static_cast<unsigned>(px[0]) * a + 127u) / 255u);
                    px[1] = static_cast<uchar>((static_cast<unsigned>(px[1]) * a + 127u) / 255u);
                    px[2] = static_cast<uchar>((static_cast<unsigned>(px[2]) * a + 127u) / 255u);
                    px[3] = a;
                }
            }
            return img;
        };

        auto skipPendingFrame = [&]() -> bool {
            if (mpv_render_context_update(rctx) & MPV_RENDER_UPDATE_FRAME) {
                int skip = 1;
                int blockTargetTime = 0;
                mpv_render_param skipParams[] = {
                    {MPV_RENDER_PARAM_SKIP_RENDERING, &skip},
                    {MPV_RENDER_PARAM_BLOCK_FOR_TARGET_TIME, &blockTargetTime},
                    {MPV_RENDER_PARAM_INVALID, nullptr}
                };
                mpv_render_context_render(rctx, skipParams);
                return true;
            }
            return false;
        };

        auto drainEvents = [&]() {
            while (true) {
                mpv_event *ev = mpv_wait_event(mpv, 0);
                if (!ev || ev->event_id == MPV_EVENT_NONE) break;
            }
            skipPendingFrame();
        };

        auto waitForSeekFrame = [&](uint64_t expectedSourceGen,
                                    bool isLiveHover, int timeoutMs) -> bool {
            QElapsedTimer timer;
            timer.start();
            bool seenSeek = false;
            bool seenRestart = false;
            bool consumedAfterSeek = false;
            qint64 restartElapsed = -1;
            while (timer.elapsed() < timeoutMs) {
                {
                    QMutexLocker lock(&m_owner->m_mutex);
                    if (m_owner->m_quit || m_owner->m_sourceGen != expectedSourceGen) {
                        return false;
                    }
                    if (isLiveHover && !m_owner->m_reqActive) {
                        return false;
                    }
                    if (!isLiveHover && m_owner->m_reqActive) {
                        // Pre-warming yields immediately to live user hover!
                        return false;
                    }
                }
                mpv_event *ev = mpv_wait_event(mpv, 0.002);
                if (ev) {
                    if (ev->event_id == MPV_EVENT_SEEK) {
                        seenSeek = true;
                    } else if (ev->event_id == MPV_EVENT_PLAYBACK_RESTART || ev->event_id == MPV_EVENT_VIDEO_RECONFIG) {
                        seenRestart = true;
                        if (restartElapsed < 0) restartElapsed = timer.elapsed();
                    } else if (ev->event_id == MPV_EVENT_END_FILE) {
                        return false;
                    }
                }
                const bool hasUpdate = (mpv_render_context_update(rctx) & MPV_RENDER_UPDATE_FRAME) != 0;
                if (hasUpdate) {
                    if (seenRestart) {
                        return true;
                    }
                    // Consume frame into cur_frame immediately so vo_libmpv::flip_page never stalls 200ms!
                    // Note: vo_libmpv stores next_frame into cur_frame even with SKIP_RENDERING=1.
                    skipPendingFrame();
                    if (seenSeek) {
                        consumedAfterSeek = true;
                    }
                } else if (seenRestart && (consumedAfterSeek || (timer.elapsed() - restartElapsed) >= 60)) {
                    // Frame already moved into cur_frame (or same-keyframe seek finished)
                    return true;
                }
            }
            return seenRestart || consumedAfterSeek || ((mpv_render_context_update(rctx) & MPV_RENDER_UPDATE_FRAME) != 0);
        };

        QString loadedSource;
        uint64_t loadedSourceGen = 0;
        bool fileReady = false;
        QVector<int> prewarmQueue;
        int prewarmPos = 0;
        QElapsedTimer loadTimer;
        int lastRenderedSec = -1;

        while (true) {
            QString reqSource;
            double reqDuration = 0.0;
            int reqSec = -1;
            bool reqActive = false;
            uint64_t sourceGen = 0;
            bool alreadyCached = false;

            {
                QMutexLocker lock(&m_owner->m_mutex);
                while (true) {
                    if (m_owner->m_quit) {
                        mpv_render_context_free(rctx);
                        mpv_terminate_destroy(mpv);
                        return;
                    }

                    const bool needLoad = (m_owner->m_sourceGen != loadedSourceGen);
                    const bool needHoverSeek = !needLoad && fileReady && m_owner->m_reqActive
                        && m_owner->m_reqSec >= 0 && !m_owner->m_cache.contains(m_owner->m_reqSec);
                    const bool canPrewarm = !needLoad && fileReady && !m_owner->m_reqActive
                        && prewarmPos < prewarmQueue.size();

                    if (needLoad || needHoverSeek) {
                        break;
                    }

                    if (canPrewarm) {
                        const qint64 sinceLoad = loadTimer.elapsed();
                        if (sinceLoad >= 650) {
                            break;
                        }
                        m_owner->m_cv.wait(&m_owner->m_mutex, static_cast<unsigned long>(650 - sinceLoad));
                        continue;
                    }

                    m_owner->m_cv.wait(&m_owner->m_mutex);
                }

                reqSource = m_owner->m_reqSource;
                reqDuration = m_owner->m_reqDuration;
                reqSec = m_owner->m_reqSec;
                reqActive = m_owner->m_reqActive;
                sourceGen = m_owner->m_sourceGen;
                alreadyCached = (reqSec >= 0 && m_owner->m_cache.contains(reqSec));
            }

            // 1. Handle source change (open new video or unload on audio/stop)
            if (sourceGen != loadedSourceGen) {
                loadedSourceGen = sourceGen;
                loadedSource = reqSource;
                fileReady = false;
                prewarmQueue.clear();
                prewarmPos = 0;
                lastRenderedSec = -1;

                drainEvents();

                if (loadedSource.isEmpty() || !QFileInfo::exists(loadedSource)) {
                    const char *stopCmd[] = {"stop", nullptr};
                    mpv_command(mpv, stopCmd);
                    continue;
                }

                const QByteArray pathUtf8 = loadedSource.toUtf8();
                const char *loadCmd[] = {"loadfile", pathUtf8.constData(), "replace", nullptr};
                if (mpv_command(mpv, loadCmd) < 0) {
                    continue;
                }

                // Wait for initial file load + CONSUME the first frame so vo_libmpv never stalls seeks!
                QElapsedTimer openTimer;
                openTimer.start();
                bool loadedOk = false;
                bool seenRestart = false;
                qint64 restartElapsed = -1;
                bool capturedInitial = false;
                while (openTimer.elapsed() < 5000) {
                    {
                        QMutexLocker lock(&m_owner->m_mutex);
                        if (m_owner->m_quit || m_owner->m_sourceGen != loadedSourceGen) {
                            loadedOk = false;
                            break;
                        }
                    }
                    mpv_event *ev = mpv_wait_event(mpv, 0.004);
                    if (ev) {
                        if (ev->event_id == MPV_EVENT_FILE_LOADED) {
                            loadedOk = true;
                        } else if (ev->event_id == MPV_EVENT_PLAYBACK_RESTART) {
                            loadedOk = true;
                            seenRestart = true;
                            if (restartElapsed < 0) restartElapsed = openTimer.elapsed();
                        } else if (ev->event_id == MPV_EVENT_END_FILE) {
                            loadedOk = false;
                            break;
                        }
                    }
                    if (mpv_render_context_update(rctx) & MPV_RENDER_UPDATE_FRAME) {
                        const QImage initialFrame = renderCurrentFrame();
                        if (!initialFrame.isNull() && !capturedInitial) {
                            capturedInitial = true;
                            m_owner->deliverRenderedFrame(loadedSourceGen, 0, initialFrame, true);
                        }
                    }
                    if (seenRestart && (capturedInitial || (openTimer.elapsed() - restartElapsed) >= 80)) {
                        break;
                    }
                }

                if (!loadedOk) {
                    continue;
                }

                // Query exact duration from mpv if QML didn't know it yet
                double mpvDur = reqDuration;
                if (mpvDur <= 0.0) {
                    mpv_get_property(mpv, "duration", MPV_FORMAT_DOUBLE, &mpvDur);
                }

                fileReady = true;
                loadTimer.restart();

                // Build smart evenly-spaced background storyboard schedule (center-out / coarse-to-fine order
                // so even after 150ms of pre-warming the whole timeline has anchor coverage!)
                if (mpvDur > 3.0) {
                    const int count = qBound(8, static_cast<int>(mpvDur / 4.0), kPrewarmCount);
                    QVector<int> linear;
                    linear.reserve(count);
                    for (int i = 0; i < count; ++i) {
                        const double frac = 0.02 + 0.95 * (static_cast<double>(i) / qMax(1, count - 1));
                        const int qSec = m_owner->quantizeSecond(frac * mpvDur, mpvDur);
                        if (linear.isEmpty() || linear.last() != qSec) {
                            linear.append(qSec);
                        }
                    }
                    // Order coarse-to-fine (stride 4, then stride 2, then fill gaps) for instant full-bar coverage
                    QVector<bool> used(linear.size(), false);
                    for (int stride : {4, 2, 1}) {
                        for (int i = 0; i < linear.size(); i += stride) {
                            if (!used[i]) {
                                used[i] = true;
                                prewarmQueue.append(linear[i]);
                            }
                        }
                    }
                }
                continue;
            }

            // 2. High-priority live user hover seek
            if (fileReady && reqActive && reqSec >= 0 && !alreadyCached) {
                drainEvents();
                const QByteArray secStr = QByteArray::number(reqSec);
                const char *seekCmd[] = {"seek", secStr.constData(), "absolute+keyframes", nullptr};
                if (mpv_command(mpv, seekCmd) >= 0) {
                    if (waitForSeekFrame(loadedSourceGen, true, 1200)) {
                        const QImage frame = renderCurrentFrame();
                        if (!frame.isNull()) {
                            lastRenderedSec = reqSec;
                            m_owner->deliverRenderedFrame(loadedSourceGen, reqSec, frame, false);
                        }
                    }
                }
                continue;
            }

            // 3. Silent low-priority background storyboard pre-warming (yields immediately to hover)
            if (fileReady && !reqActive && prewarmPos < prewarmQueue.size()) {
                const int targetSec = prewarmQueue[prewarmPos++];
                bool skip = false;
                {
                    QMutexLocker lock(&m_owner->m_mutex);
                    skip = m_owner->m_quit || m_owner->m_sourceGen != loadedSourceGen
                        || m_owner->m_reqActive || m_owner->m_cache.contains(targetSec);
                }
                if (skip) continue;

                drainEvents();
                const QByteArray secStr = QByteArray::number(targetSec);
                const char *seekCmd[] = {"seek", secStr.constData(), "absolute+keyframes", nullptr};
                if (mpv_command(mpv, seekCmd) >= 0) {
                    if (waitForSeekFrame(loadedSourceGen, false, 1200)) {
                        const QImage frame = renderCurrentFrame();
                        if (!frame.isNull()) {
                            m_owner->deliverRenderedFrame(loadedSourceGen, targetSec, frame, true);
                        }
                    }
                }
                // Gentle 12ms breath between pre-warm frames so CPU stays completely invisible to main playback
                QMutexLocker lock(&m_owner->m_mutex);
                if (!m_owner->m_quit && !m_owner->m_reqActive && m_owner->m_sourceGen == loadedSourceGen) {
                    m_owner->m_cv.wait(&m_owner->m_mutex, 12);
                }
            }
        }

        mpv_render_context_free(rctx);
        mpv_terminate_destroy(mpv);
    }

private:
    SeekPreviewItem *m_owner = nullptr;
};

SeekPreviewItem::SeekPreviewItem(QQuickItem *parent)
    : QQuickItem(parent)
{
    setFlag(ItemHasContents, true);
}

SeekPreviewItem::~SeekPreviewItem()
{
    stopWorker();
}

void SeekPreviewItem::ensureWorkerStarted()
{
    if (m_worker) return;
    m_worker = new WorkerThread(this);
    m_worker->start(QThread::LowPriority);
}

void SeekPreviewItem::stopWorker()
{
    if (!m_worker) return;
    {
        QMutexLocker lock(&m_mutex);
        m_quit = true;
        ++m_sourceGen;
        m_cv.wakeAll();
    }
    m_worker->wait(3000);
    delete m_worker;
    m_worker = nullptr;
}

int SeekPreviewItem::quantizeSecond(double seconds, double dur) const
{
    const double clamped = qMax(0.0, dur > 0.5 ? qMin(seconds, dur - 0.25) : seconds);
    int step = 1;
    if (dur > 3600.0) step = 5;
    else if (dur > 900.0) step = 3;
    else if (dur > 180.0) step = 2;
    return (static_cast<int>(std::floor(clamped)) / step) * step;
}

void SeekPreviewItem::setSource(const QString &source)
{
    const QString clean = normalizeLocalVideoPath(source);
    if (m_source == clean) return;
    m_source = clean;
    emit sourceChanged();

    bool hadFrame = false;
    {
        QMutexLocker lock(&m_mutex);
        m_reqSource = clean;
        m_reqSec = -1;
        ++m_sourceGen;
        m_cache.clear();
        m_displayImage = QImage();
        m_textureDirty = true;
        hadFrame = m_hasFrame;
        m_hasFrame = false;
    }

    if (hadFrame) emit hasFrameChanged();
    update();

    if (!clean.isEmpty()) {
        ensureWorkerStarted();
    }
    m_cv.wakeAll();
}

void SeekPreviewItem::setDuration(double duration)
{
    const double clean = qMax(0.0, duration);
    if (qAbs(m_duration - clean) < 0.25) return;
    m_duration = clean;
    emit durationChanged();

    QMutexLocker lock(&m_mutex);
    m_reqDuration = clean;
}

void SeekPreviewItem::setActive(bool active)
{
    if (m_active == active) return;
    m_active = active;
    emit activeChanged();

    {
        QMutexLocker lock(&m_mutex);
        m_reqActive = active;
        if (active && m_reqSec >= 0) {
            showBestCachedFrameLocked(m_reqSec);
        }
    }
    if (active && !m_source.isEmpty()) {
        ensureWorkerStarted();
    }
    m_cv.wakeAll();
}

void SeekPreviewItem::setTargetTime(double seconds)
{
    if (qAbs(m_targetTime - seconds) < 0.05) return;
    m_targetTime = seconds;
    emit targetTimeChanged();

    if (m_source.isEmpty() || seconds < 0.0) return;

    const int qSec = quantizeSecond(seconds, m_duration);
    bool needsRender = false;
    bool displayChanged = false;
    bool becameReady = false;

    {
        QMutexLocker lock(&m_mutex);
        if (m_reqSec != qSec) {
            m_reqSec = qSec;
        }

        auto exact = m_cache.constFind(qSec);
        if (exact != m_cache.constEnd()) {
            m_displayImage = exact.value();
            m_textureDirty = true;
            displayChanged = true;
            if (!m_hasFrame) {
                m_hasFrame = true;
                becameReady = true;
            }
        } else {
            // Immediately display nearest cached storyboard/neighbor frame so there is ZERO black flash!
            if (!m_cache.isEmpty()) {
                auto it = m_cache.lowerBound(qSec);
                auto best = it;
                if (it == m_cache.constEnd()) {
                    best = std::prev(it);
                } else if (it != m_cache.constBegin()) {
                    auto prevIt = std::prev(it);
                    if ((qSec - prevIt.key()) <= (it.key() - qSec)) {
                        best = prevIt;
                    }
                }
                m_displayImage = best.value();
                m_textureDirty = true;
                displayChanged = true;
                if (!m_hasFrame) {
                    m_hasFrame = true;
                    becameReady = true;
                }
            }
            needsRender = true;
        }
    }

    if (becameReady) emit hasFrameChanged();
    if (displayChanged) update();
    if (needsRender) {
        ensureWorkerStarted();
        m_cv.wakeAll();
    }
}

void SeekPreviewItem::showBestCachedFrameLocked(int qSec)
{
    if (m_cache.isEmpty()) return;
    auto it = m_cache.lowerBound(qSec);
    auto best = it;
    if (it == m_cache.constEnd()) {
        best = std::prev(it);
    } else if (it != m_cache.constBegin()) {
        auto prevIt = std::prev(it);
        if ((qSec - prevIt.key()) <= (it.key() - qSec)) {
            best = prevIt;
        }
    }
    m_displayImage = best.value();
    m_textureDirty = true;
    const bool becameReady = !m_hasFrame;
    m_hasFrame = true;
    QPointer<SeekPreviewItem> self(this);
    QMetaObject::invokeMethod(this, [self, becameReady]() {
        if (!self) return;
        if (becameReady) emit self->hasFrameChanged();
        self->update();
    }, Qt::QueuedConnection);
}

void SeekPreviewItem::deliverRenderedFrame(uint64_t sourceGen, int qSec, const QImage &img, bool fromPrewarm)
{
    bool shouldUpdate = false;
    bool becameReady = false;

    {
        QMutexLocker lock(&m_mutex);
        if (m_quit || m_sourceGen != sourceGen) return;

        // Evict farthest cached frame if over RAM cap (keeps frames near current hover intact)
        if (m_cache.size() >= kMaxCachedFrames && !m_cache.contains(qSec)) {
            const int pivot = m_reqSec >= 0 ? m_reqSec : qSec;
            auto firstIt = m_cache.begin();
            auto lastIt = std::prev(m_cache.end());
            if (qAbs(firstIt.key() - pivot) >= qAbs(lastIt.key() - pivot)) {
                m_cache.erase(firstIt);
            } else {
                m_cache.erase(lastIt);
            }
        }
        m_cache.insert(qSec, img);

        // Display newly decoded frame immediately if it matches target, or if scrubbing fast and target isn't cached yet
        if (!fromPrewarm && m_reqActive && (m_reqSec == qSec || !m_cache.contains(m_reqSec) || !m_hasFrame)) {
            m_displayImage = img;
            m_textureDirty = true;
            shouldUpdate = true;
            if (!m_hasFrame) {
                m_hasFrame = true;
                becameReady = true;
            }
        } else if (fromPrewarm && m_reqActive && !m_hasFrame) {
            m_displayImage = img;
            m_textureDirty = true;
            shouldUpdate = true;
            m_hasFrame = true;
            becameReady = true;
        }
    }

    if (shouldUpdate) {
        QPointer<SeekPreviewItem> self(this);
        QMetaObject::invokeMethod(this, [self, becameReady]() {
            if (!self) return;
            if (becameReady) emit self->hasFrameChanged();
            self->update();
        }, Qt::QueuedConnection);
    }
}

void SeekPreviewItem::geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry)
{
    QQuickItem::geometryChange(newGeometry, oldGeometry);
    if (newGeometry.size() != oldGeometry.size()) {
        update();
    }
}

QSGNode *SeekPreviewItem::updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *)
{
    QImage frameToUpload;
    bool dirty = false;
    {
        QMutexLocker lock(&m_mutex);
        if (m_textureDirty) {
            frameToUpload = m_displayImage;
            m_textureDirty = false;
            dirty = true;
        } else if (!oldNode && !m_displayImage.isNull()) {
            frameToUpload = m_displayImage;
            dirty = true;
        }
    }

    auto *node = static_cast<QSGSimpleTextureNode *>(oldNode);

    if (dirty && frameToUpload.isNull()) {
        delete node;
        return nullptr;
    }

    if (dirty && !frameToUpload.isNull() && window()) {
        if (!node) {
            node = new QSGSimpleTextureNode();
            node->setOwnsTexture(true);
            node->setFiltering(QSGTexture::Linear);
        }
        QSGTexture *tex = window()->createTextureFromImage(frameToUpload, QQuickWindow::TextureHasAlphaChannel);
        node->setTexture(tex);
        node->markDirty(QSGNode::DirtyMaterial);
    }

    if (node) {
        node->setRect(boundingRect());
        node->markDirty(QSGNode::DirtyGeometry);
    }
    return node;
}
