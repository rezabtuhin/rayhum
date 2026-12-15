#include "AudioWaveformItem.h"
#include "ToolLocator.h"

#include <QFileInfo>
#include <QLinearGradient>
#include <QMetaObject>
#include <QPainter>
#include <QPainterPath>
#include <QProcess>
#include <QUrl>
#include <QtConcurrent>
#include <QtMath>
#include <algorithm>
#include <array>
#include <cmath>

namespace {
constexpr int kSampleRate = 8000;
constexpr int kSamplesPerFrame = 400; // 50 ms per frame = 20 Hz envelope
constexpr double kFramesPerSecond = static_cast<double>(kSampleRate) / kSamplesPerFrame;
constexpr int kCurveSamples = 96;

QString normalizeAudioPath(const QString &path)
{
    const QString trimmed = path.trimmed();
    if (trimmed.startsWith(QStringLiteral("file://"))) {
        const QString local = QUrl(trimmed).toLocalFile();
        if (!local.isEmpty()) return QFileInfo(local).absoluteFilePath();
    }
    if (trimmed.contains(QStringLiteral("://"))) {
        return {};
    }
    if (trimmed.isEmpty()) return {};
    return QFileInfo(trimmed).absoluteFilePath();
}

inline float smoothstep(float edge0, float edge1, float x)
{
    if (qFuzzyCompare(edge0, edge1)) return x < edge0 ? 0.0f : 1.0f;
    float t = qBound(0.0f, (x - edge0) / (edge1 - edge0), 1.0f);
    return t * t * (3.0f - 2.0f * t);
}

inline float gaussian(float x, float center, float sigma)
{
    const float d = (x - center) / sigma;
    return std::exp(-d * d);
}
} // namespace

AudioWaveformItem::AudioWaveformItem(QQuickItem *parent)
    : QQuickPaintedItem(parent)
    , m_alive(std::make_shared<std::atomic<bool>>(true))
{
    setRenderTarget(QQuickPaintedItem::Image);
    setAntialiasing(true);
    setOpaquePainting(false);

    m_frameTimer.setTimerType(Qt::PreciseTimer);
    m_frameTimer.setInterval(16); // ~60 FPS smooth animation
    connect(&m_frameTimer, &QTimer::timeout, this, &AudioWaveformItem::onFrameTick);
    m_clock.start();
}

AudioWaveformItem::~AudioWaveformItem()
{
    m_alive->store(false);
    ++m_decodeSeq;
    m_frameTimer.stop();
}

void AudioWaveformItem::setMediaPath(const QString &path)
{
    if (m_mediaPath == path) return;
    m_mediaPath = path;
    emit mediaPathChanged();
    startAnalysisForPath(path);
    update();
}

void AudioWaveformItem::setPosition(double pos)
{
    if (qFuzzyCompare(m_position, pos)) return;
    m_position = pos;
    emit positionChanged();
}

void AudioWaveformItem::setDuration(double dur)
{
    if (qFuzzyCompare(m_duration, dur)) return;
    m_duration = dur;
    emit durationChanged();
}

void AudioWaveformItem::setProgress(qreal p)
{
    const qreal clamped = qBound<qreal>(0.0, p, 1.0);
    if (qFuzzyCompare(m_progress, clamped)) return;
    m_progress = clamped;
    emit progressChanged();
    update();
}

void AudioWaveformItem::setPlaying(bool playing)
{
    if (m_playing == playing) return;
    m_playing = playing;
    emit playingChanged();
    updateTimerState();
    update();
}

void AudioWaveformItem::setColor1(const QColor &c)
{
    if (m_color1 == c) return;
    m_color1 = c;
    emit colorsChanged();
    update();
}

void AudioWaveformItem::setColor2(const QColor &c)
{
    if (m_color2 == c) return;
    m_color2 = c;
    emit colorsChanged();
    update();
}

void AudioWaveformItem::setColor3(const QColor &c)
{
    if (m_color3 == c) return;
    m_color3 = c;
    emit colorsChanged();
    update();
}

void AudioWaveformItem::setBaselineY(qreal y)
{
    if (qFuzzyCompare(m_baselineY, y)) return;
    m_baselineY = y;
    emit layoutChanged();
    update();
}

void AudioWaveformItem::setMaxWaveHeight(qreal h)
{
    if (qFuzzyCompare(m_maxWaveHeight, h)) return;
    m_maxWaveHeight = h;
    emit layoutChanged();
    update();
}

void AudioWaveformItem::itemChange(ItemChange change, const ItemChangeData &value)
{
    QQuickPaintedItem::itemChange(change, value);
    if (change == ItemVisibleHasChanged) {
        updateTimerState();
        if (isVisible()) update();
    }
}

void AudioWaveformItem::updateTimerState()
{
    const bool needTick = isVisible() && (m_playing || m_playGain > 0.004f);
    if (needTick) {
        if (!m_frameTimer.isActive()) {
            m_clock.restart();
            m_frameTimer.start();
        }
    } else {
        m_frameTimer.stop();
    }
}

void AudioWaveformItem::startAnalysisForPath(const QString &path)
{
    const uint64_t seq = ++m_decodeSeq;
    const QString localPath = normalizeAudioPath(path);

    {
        QMutexLocker lock(&m_energyMutex);
        m_currentEnergy.clear();
        m_hasEnergy = false;
    }

    if (localPath.isEmpty() || !QFileInfo::exists(localPath)) {
        return;
    }

    // Instant cache hit when returning to a previously played track
    auto cached = m_energyCache.constFind(localPath);
    if (cached != m_energyCache.constEnd()) {
        QMutexLocker lock(&m_energyMutex);
        m_currentEnergy = cached.value();
        m_hasEnergy = !m_currentEnergy.isEmpty();
        return;
    }

    auto alive = m_alive;
    auto *seqPtr = &m_decodeSeq;
    auto future = QtConcurrent::run([this, localPath, alive, seqPtr, seq]() {
        QVector<EnergyFrame> frames = analyzeTrackEnergy(localPath, alive, seqPtr, seq);
        if (!alive->load() || seqPtr->load() != seq || frames.isEmpty()) {
            return;
        }
        QMetaObject::invokeMethod(this, [this, localPath, frames = std::move(frames), seq]() mutable {
            if (m_decodeSeq.load() != seq) return;
            if (m_energyCache.size() > 48) {
                m_energyCache.clear();
            }
            m_energyCache.insert(localPath, frames);
            {
                QMutexLocker lock(&m_energyMutex);
                m_currentEnergy = std::move(frames);
                m_hasEnergy = !m_currentEnergy.isEmpty();
            }
        }, Qt::QueuedConnection);
    });
    Q_UNUSED(future);
}

QVector<AudioWaveformItem::EnergyFrame> AudioWaveformItem::analyzeTrackEnergy(
    const QString &filePath,
    const std::shared_ptr<std::atomic<bool>> &alive,
    std::atomic<uint64_t> *seqPtr,
    uint64_t mySeq)
{
    QProcess proc;
    RayhumTools::configureSilentProcess(proc);
    proc.setProcessChannelMode(QProcess::SeparateChannels);
    proc.start(RayhumTools::findTool(QStringLiteral("ffmpeg")), {
        QStringLiteral("-v"), QStringLiteral("error"),
        QStringLiteral("-nostdin"),
        QStringLiteral("-i"), filePath,
        QStringLiteral("-vn"),
        QStringLiteral("-ac"), QStringLiteral("1"),
        QStringLiteral("-ar"), QString::number(kSampleRate),
        QStringLiteral("-f"), QStringLiteral("s16le"),
        QStringLiteral("pipe:1")
    });

    if (!proc.waitForStarted(2500)) {
        return {};
    }

    QVector<EnergyFrame> frames;
    frames.reserve(4800);

    float lp1 = 0.0f; // Bass cutoff (~240 Hz at 8 kHz)
    float lp2 = 0.0f; // Mid cutoff (~1700 Hz at 8 kHz)
    constexpr float a1 = 0.16f;
    constexpr float a2 = 0.62f;

    double sumB = 0.0, sumM = 0.0, sumH = 0.0;
    int sampleCount = 0;
    QByteArray leftover;

    auto feedBytes = [&](const QByteArray &chunk) {
        QByteArray buf;
        if (!leftover.isEmpty()) {
            buf = leftover;
            buf.append(chunk);
            leftover.clear();
        } else {
            buf = chunk;
        }
        const int usable = buf.size() & ~1;
        if (usable < buf.size()) {
            leftover = buf.mid(usable);
        }
        const auto *samples = reinterpret_cast<const int16_t *>(buf.constData());
        const int n = usable / 2;
        for (int i = 0; i < n; ++i) {
            const float x = static_cast<float>(samples[i]) * (1.0f / 32768.0f);
            lp1 += a1 * (x - lp1);
            lp2 += a2 * (x - lp2);
            const float bass = lp1;
            const float mid = lp2 - lp1;
            const float high = x - lp2;

            sumB += static_cast<double>(bass * bass);
            sumM += static_cast<double>(mid * mid);
            sumH += static_cast<double>(high * high);
            ++sampleCount;

            if (sampleCount >= kSamplesPerFrame) {
                EnergyFrame f;
                f.bass = static_cast<float>(std::sqrt(sumB / sampleCount));
                f.mid = static_cast<float>(std::sqrt(sumM / sampleCount));
                f.high = static_cast<float>(std::sqrt(sumH / sampleCount));
                frames.append(f);
                sumB = sumM = sumH = 0.0;
                sampleCount = 0;
                if (frames.size() >= 288000) return;
            }
        }
    };

    while (proc.state() != QProcess::NotRunning || proc.bytesAvailable() > 0) {
        if (!alive->load() || seqPtr->load() != mySeq) {
            proc.kill();
            proc.waitForFinished(200);
            return {};
        }
        if (proc.bytesAvailable() > 0 || proc.waitForReadyRead(80)) {
            const QByteArray data = proc.readAllStandardOutput();
            if (!data.isEmpty()) {
                feedBytes(data);
            }
        }
    }

    if (sampleCount > 0) {
        EnergyFrame f;
        f.bass = static_cast<float>(std::sqrt(sumB / sampleCount));
        f.mid = static_cast<float>(std::sqrt(sumM / sampleCount));
        f.high = static_cast<float>(std::sqrt(sumH / sampleCount));
        frames.append(f);
    }

    if (frames.isEmpty()) return {};

    auto percentile92 = [&](auto getter) -> float {
        QVector<float> vals;
        vals.reserve(frames.size());
        for (const EnergyFrame &f : frames) {
            const float v = getter(f);
            if (v > 0.0008f) vals.append(v);
        }
        if (vals.isEmpty()) return 0.1f;
        const int k = qBound(0, static_cast<int>(vals.size() * 0.92), vals.size() - 1);
        std::nth_element(vals.begin(), vals.begin() + k, vals.end());
        return qMax(0.005f, vals[k]);
    };

    const float normB = percentile92([](const EnergyFrame &f) { return f.bass; });
    const float normM = percentile92([](const EnergyFrame &f) { return f.mid; });
    const float normH = percentile92([](const EnergyFrame &f) { return f.high; });

    for (EnergyFrame &f : frames) {
        f.bass = std::pow(qBound(0.0f, f.bass / normB, 1.0f), 0.75f);
        f.mid  = std::pow(qBound(0.0f, f.mid  / normM, 1.0f), 0.75f);
        f.high = std::pow(qBound(0.0f, f.high / normH, 1.0f), 0.78f);
    }

    return frames;
}

void AudioWaveformItem::sampleAudioBands(double posSec, float &bass, float &mid, float &high) const
{
    QMutexLocker lock(&m_energyMutex);
    if (m_hasEnergy && !m_currentEnergy.isEmpty()) {
        const double fIdx = qMax(0.0, posSec) * kFramesPerSecond;
        const int i0 = qBound(0, static_cast<int>(std::floor(fIdx)), m_currentEnergy.size() - 1);
        const int i1 = qBound(0, i0 + 1, m_currentEnergy.size() - 1);
        const float frac = static_cast<float>(fIdx - std::floor(fIdx));
        const EnergyFrame &a = m_currentEnergy[i0];
        const EnergyFrame &b = m_currentEnergy[i1];
        bass = a.bass + (b.bass - a.bass) * frac;
        mid  = a.mid  + (b.mid  - a.mid)  * frac;
        high = a.high + (b.high - a.high) * frac;
        return;
    }

    // Smooth musical fallback while decoding first ~80ms or on network streams
    const double t = m_phaseTime;
    bass = 0.50f + 0.24f * static_cast<float>(std::sin(t * 2.15) * 0.65 + std::sin(t * 3.70) * 0.35);
    mid  = 0.46f + 0.26f * static_cast<float>(std::sin(t * 2.85 + 1.1) * 0.60 + std::cos(t * 4.20) * 0.40);
    high = 0.40f + 0.24f * static_cast<float>(std::cos(t * 3.40 + 2.3) * 0.55 + std::sin(t * 5.10) * 0.45);
}

void AudioWaveformItem::onFrameTick()
{
    const qint64 elapsedMs = m_clock.restart();
    const float dt = qBound(0.004f, static_cast<float>(elapsedMs) / 1000.0f, 0.05f);

    const float targetGain = m_playing ? 1.0f : 0.0f;
    const float gainRate = m_playing ? 6.5f : 5.5f;
    m_playGain += (targetGain - m_playGain) * qMin(1.0f, dt * gainRate);
    if (!m_playing && m_playGain < 0.003f) {
        m_playGain = 0.0f;
    }

    if (m_playing) {
        m_phaseTime += dt;
    }

    float targetB = 0.0f, targetM = 0.0f, targetH = 0.0f;
    if (m_playing) {
        sampleAudioBands(m_position, targetB, targetM, targetH);
    }

    // Asymmetric silky spring smoothing (responsive rise, liquid One UI glide down)
    auto smoothBand = [&](float &cur, float tgt, float attack, float release) {
        const float rate = (tgt > cur) ? attack : release;
        cur += (tgt - cur) * qMin(1.0f, dt * rate);
    };
    smoothBand(m_smoothBass, targetB, 11.5f, 4.8f);
    smoothBand(m_smoothMid,  targetM, 13.0f, 5.4f);
    smoothBand(m_smoothHigh, targetH, 14.5f, 6.0f);

    const qreal newEnergy = qBound<qreal>(0.0, (0.45 * m_smoothBass + 0.35 * m_smoothMid + 0.20 * m_smoothHigh) * m_playGain, 1.0);
    if (std::abs(newEnergy - m_liveEnergy) > 0.008) {
        m_liveEnergy = newEnergy;
        emit liveEnergyChanged();
    }

    updateTimerState();
    update();
}

void AudioWaveformItem::paint(QPainter *painter)
{
    const qreal w = width();
    const qreal baseY = m_baselineY;
    const qreal maxH = m_maxWaveHeight;
    const qreal playedX = m_progress * w;
    // Taper smoothly right before the hollow bullseye thumb ring
    const qreal spanX = qMax<qreal>(0.0, playedX - 8.0);

    if (w < 8.0 || spanX < 10.0 || m_playGain < 0.004f) {
        return;
    }

    painter->save();
    painter->setRenderHint(QPainter::Antialiasing, true);
    painter->setPen(Qt::NoPen);

    const float spanScale = smoothstep(8.0f, 95.0f, static_cast<float>(spanX));
    const float gain = m_playGain * spanScale;
    const float t = static_cast<float>(m_phaseTime);

    const float midSpan = smoothstep(230.0f, 460.0f, static_cast<float>(spanX));
    const float wideSpan = smoothstep(520.0f, 860.0f, static_cast<float>(spanX));

    const float eBass = (0.24f + 0.76f * m_smoothBass) * gain;
    const float eMid  = (0.22f + 0.78f * m_smoothMid)  * gain;
    const float eHigh = (0.20f + 0.80f * (0.45f * m_smoothMid + 0.55f * m_smoothHigh)) * gain;

    auto evalHeight = [&](int layer, float u) -> qreal {
        // Smooth bell taper at both left tip (u=0) and right thumb junction (u=1)
        const float edgeEnv = smoothstep(0.0f, 0.22f, u) * smoothstep(1.0f, 0.78f, u);
        if (edgeEnv <= 0.0005f) return 0.0;

        const float drift = 0.055f * std::sin(u * 8.5f - t * (1.7f + layer * 0.42f));
        float h = 0.0f;

        auto softCap = [](float x) -> float {
            return std::tanh(x * 0.92f) / 0.92f;
        };

        if (layer == 0) {
            // Back wave (color2): distinct secondary hue peeking beside the hero hill
            const float c1 = 0.33f + 0.13f * std::sin(t * 0.72f + 0.5f);
            const float c2 = 0.69f + 0.09f * std::cos(t * 0.60f + 1.8f);
            const float c3 = 0.16f + 0.07f * std::sin(t * 0.83f + 2.5f);
            const float s1 = 0.17f - 0.03f * wideSpan;
            const float s2 = 0.14f - 0.02f * wideSpan;
            h = 0.92f * gaussian(u, c1, s1)
              + (0.48f + 0.34f * midSpan) * gaussian(u, c2, s2)
              + 0.48f * wideSpan * gaussian(u, c3, 0.11f);
            h = softCap(h * (0.95f + drift)) * eMid;
            return (1.0f * gain + h * static_cast<float>(maxH) * 0.92f) * edgeEnv;
        }
        if (layer == 1) {
            // Hero wave (color1 / seekAccent): iconic tallest One UI silk crest
            const float c1 = 0.58f + 0.14f * std::sin(t * 0.86f + 1.9f);
            const float c2 = 0.24f + 0.10f * std::cos(t * 0.66f + 0.2f);
            const float c3 = 0.81f + 0.06f * std::sin(t * 0.76f + 3.1f);
            const float s1 = 0.16f - 0.03f * wideSpan;
            const float s2 = 0.13f - 0.02f * wideSpan;
            h = 1.02f * gaussian(u, c1, s1)
              + (0.36f + 0.38f * midSpan) * gaussian(u, c2, s2)
              + 0.56f * wideSpan * gaussian(u, c3, 0.11f);
            h = softCap(h * (0.95f + drift)) * eBass;
            return (1.2f * gain + h * static_cast<float>(maxH) * 1.04f) * edgeEnv;
        }
        if (layer == 2) {
            // Companion wave (color3): counter-flowing silk ribbon creating luminous intersections
            const float c1 = 0.45f + 0.16f * std::cos(t * 1.04f + 0.8f);
            const float c2 = 0.74f + 0.09f * std::sin(t * 0.90f + 2.3f);
            const float c3 = 0.21f + 0.07f * std::cos(t * 1.10f + 1.4f);
            const float s1 = 0.14f - 0.02f * wideSpan;
            h = 0.84f * gaussian(u, c1, s1)
              + (0.40f + 0.30f * midSpan) * gaussian(u, c2, 0.12f)
              + 0.46f * wideSpan * gaussian(u, c3, 0.10f);
            h = softCap(h * (0.95f - drift)) * eHigh;
            return (0.9f * gain + h * static_cast<float>(maxH) * 0.78f) * edgeEnv;
        }
        // Layer 3: Luminous milky-white inner silk core hugging the played baseline
        const float c1 = 0.47f + 0.13f * std::sin(t * 0.80f + 1.2f);
        const float c2 = 0.71f + 0.10f * std::cos(t * 0.72f + 2.2f);
        const float c3 = 0.24f + 0.08f * std::sin(t * 0.94f + 0.5f);
        const float coreEnergy = 0.45f * eBass + 0.35f * eMid + 0.20f * eHigh;
        h = 0.16f + 0.68f * gaussian(u, c1, 0.20f)
          + 0.40f * gaussian(u, c2, 0.15f)
          + 0.34f * midSpan * gaussian(u, c3, 0.13f);
        h = softCap(h) * coreEnergy;
        return (1.6f * gain + h * static_cast<float>(maxH) * 0.39f) * edgeEnv;
    };

    auto buildSilkPath = [&](int layer, qreal bottomOffset) -> QPainterPath {
        QPainterPath path;
        path.moveTo(0.0, baseY + bottomOffset);
        QPointF prev(0.0, baseY - evalHeight(layer, 0.0f));
        path.lineTo(prev);
        for (int i = 1; i <= kCurveSamples; ++i) {
            const float u = static_cast<float>(i) / static_cast<float>(kCurveSamples);
            const QPointF cur(u * spanX, baseY - evalHeight(layer, u));
            const QPointF mid((prev.x() + cur.x()) * 0.5, (prev.y() + cur.y()) * 0.5);
            path.quadTo(prev, mid);
            prev = cur;
        }
        path.lineTo(prev);
        path.lineTo(spanX, baseY + bottomOffset);
        path.closeSubpath();
        return path;
    };

    auto drawColoredWave = [&](int layer, const QColor &col, qreal topAlpha, qreal midAlpha, qreal botAlpha,
                               QPainter::CompositionMode mode) {
        painter->setCompositionMode(mode);
        QLinearGradient grad(0.0, baseY - maxH, 0.0, baseY + 2.0);
        QColor cTop = col;
        cTop.setAlphaF(qBound(0.0, topAlpha * gain, 1.0));
        QColor cMid = col.lighter(118);
        cMid.setAlphaF(qBound(0.0, midAlpha * gain, 1.0));
        QColor cBot = col.lighter(145);
        cBot.setAlphaF(qBound(0.0, botAlpha * gain, 1.0));
        grad.setColorAt(0.0, cTop);
        grad.setColorAt(0.62, cMid);
        grad.setColorAt(1.0, cBot);
        painter->setBrush(grad);
        painter->drawPath(buildSilkPath(layer, 1.5));
    };

    // 1. Back secondary adaptive silk hill (SourceOver base)
    drawColoredWave(0, m_color2, 0.90, 0.80, 0.48, QPainter::CompositionMode_SourceOver);
    // 2. Hero adaptive accent silk hill (Screen blend creates luminous One UI color mixing!)
    drawColoredWave(1, m_color1, 0.94, 0.84, 0.52, QPainter::CompositionMode_Screen);
    // 3. Companion luminous silk ribbon (Screen blend for pastel aurora intersections!)
    drawColoredWave(2, m_color3, 0.78, 0.68, 0.38, QPainter::CompositionMode_Screen);

    // 4. Milky-white glowing inner silk core along the played bar (signature One UI glow!)
    painter->setCompositionMode(QPainter::CompositionMode_Screen);
    {
        QLinearGradient coreGrad(0.0, baseY - maxH * 0.44, 0.0, baseY + 2.0);
        coreGrad.setColorAt(0.0, QColor(255, 255, 255, static_cast<int>(185 * gain)));
        coreGrad.setColorAt(0.55, QColor(255, 255, 255, static_cast<int>(225 * gain)));
        coreGrad.setColorAt(1.0, QColor(255, 255, 255, static_cast<int>(175 * gain)));
        painter->setBrush(coreGrad);
        painter->drawPath(buildSilkPath(3, 1.5));
    }

    // 5. Soft luminous horizontal sheen hugging the played rail into the glowing thumb
    {
        QLinearGradient railGrad(0.0, baseY, playedX, baseY);
        railGrad.setColorAt(0.0, QColor(255, 255, 255, 0));
        railGrad.setColorAt(0.18, QColor(255, 255, 255, static_cast<int>(165 * gain)));
        railGrad.setColorAt(0.85, QColor(255, 255, 255, static_cast<int>(220 * gain)));
        railGrad.setColorAt(1.0, QColor(255, 255, 255, static_cast<int>(120 * gain)));
        painter->setBrush(railGrad);
        painter->drawRoundedRect(QRectF(0.0, baseY - 2.0, playedX, 4.0), 2.0, 2.0);
    }

    painter->restore();
}
