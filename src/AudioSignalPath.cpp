// SPDX-License-Identifier: GPL-3.0-or-later
#include "AudioSignalPath.h"

#include <QFile>
#include <QFileInfo>
#include <QLocale>
#include <QStringList>
#include <QVariantList>
#include <QtMath>

namespace Rayhum::SignalPath {

namespace {
constexpr qint64 kMaxId3SkipBytes = 16LL * 1024LL * 1024LL; // 16 MiB cap for malformed/huge tags
constexpr int kFlacHeaderBytes = 4 + 4 + 34;                // "fLaC" + block header + STREAMINFO

bool isFlacContainerFormat(const QString &fileFormat)
{
    const QStringList parts = fileFormat.toLower().split(QLatin1Char(','), Qt::SkipEmptyParts);
    for (const QString &p : parts) {
        if (p.trimmed() == QLatin1String("flac")) {
            return true;
        }
    }
    return false;
}

bool isKnownLosslessCodec(const QString &codec)
{
    const QString c = codec.trimmed().toLower();
    if (c.isEmpty() || isLossyCodec(c)) return false;
    if (c.startsWith(QLatin1String("pcm"))) return true;
    return c == QLatin1String("flac")
        || c == QLatin1String("alac")
        || c == QLatin1String("wavpack")
        || c == QLatin1String("ape")
        || c == QLatin1String("tta")
        || c == QLatin1String("mlp")
        || c == QLatin1String("truehd")
        || c == QLatin1String("tak")
        || c == QLatin1String("shorten")
        || c == QLatin1String("als")
        || c == QLatin1String("mp4als");
}

QString formatPrecisionLabel(const SourcePrecision &prec)
{
    if (prec.bits <= 0) return {};
    if (prec.isFloat) {
        return QStringLiteral("%1-bit float").arg(prec.bits);
    }
    return QStringLiteral("%1-bit").arg(prec.bits);
}

QString compactPrecisionNumber(const SourcePrecision &prec)
{
    if (prec.bits <= 0) return {};
    return QString::number(prec.bits);
}

QVariantMap makeStage(const QString &key, const QString &title, const QString &icon,
                      const QString &primary, const QString &secondary = QString(),
                      const QString &plainTitle = QString(), const QString &plainLine = QString(),
                      const QString &plainNote = QString(), const QString &rightValue = QString(),
                      bool verified = true, const QString &state = QStringLiteral("ok"))
{
    return QVariantMap{
        {QStringLiteral("key"), key},
        {QStringLiteral("title"), title},
        {QStringLiteral("icon"), icon},
        {QStringLiteral("primary"), primary},
        {QStringLiteral("secondary"), secondary},
        {QStringLiteral("plainTitle"), plainTitle.isEmpty() ? title : plainTitle},
        {QStringLiteral("plainLine"), plainLine.isEmpty() ? primary : plainLine},
        {QStringLiteral("plainNote"), plainNote},
        {QStringLiteral("rightValue"), rightValue},
        {QStringLiteral("verified"), verified},
        {QStringLiteral("state"), state},
    };
}

QString joinComma(const QStringList &parts)
{
    QStringList nonEmpty;
    nonEmpty.reserve(parts.size());
    for (const QString &p : parts) {
        const QString trimmed = p.trimmed();
        if (!trimmed.isEmpty()) nonEmpty.append(trimmed);
    }
    return nonEmpty.join(QStringLiteral(", "));
}

QString joinDot(const QStringList &parts)
{
    QStringList nonEmpty;
    nonEmpty.reserve(parts.size());
    for (const QString &p : parts) {
        const QString trimmed = p.trimmed();
        if (!trimmed.isEmpty()) nonEmpty.append(trimmed);
    }
    return nonEmpty.join(QStringLiteral(" \u00B7 "));
}

bool isContainer32OrFloatFormat(const QString &fmt)
{
    const QString f = fmt.trimmed().toLower();
    return f == QLatin1String("s32") || f == QLatin1String("s32p")
        || f == QLatin1String("float") || f == QLatin1String("floatp")
        || f == QLatin1String("flt") || f == QLatin1String("fltp")
        || f == QLatin1String("double") || f == QLatin1String("doublep")
        || f == QLatin1String("dbl") || f == QLatin1String("dblp");
}

bool is32BitIntContainer(const QString &fmt)
{
    const QString f = fmt.trimmed().toLower();
    return f == QLatin1String("s32") || f == QLatin1String("s32p");
}
} // namespace

void ObservationSnapshot::resetForNewLoad(uint64_t nextGen)
{
    loadGeneration = nextGen;
    fileLoaded = false;
    fileLoadFailed = false;
    tracksKnown = false;
    fileFormat.clear();
    viaNetwork.reset();
    seekable.reset();
    partiallySeekable.reset();
    durationSec = 0.0;
    selectedAudioId = 0;
    selectedVideoId = 0;
    tracks.clear();
    audioCodecName.clear();
    audioBitrateKbps = 0;
    clearVerifiedSourcePrecision();
    decoder = AudioParamsFact{};
    clearOutputFields();
}

void ObservationSnapshot::clearOutputFields()
{
    output = AudioParamsFact{};
    currentAo.clear();
    outputCheckTimedOut = false;
}

void ObservationSnapshot::clearVerifiedSourcePrecision()
{
    verifiedSourceBitDepth = 0;
    verifiedSourceIsFloat = false;
    verifiedSourceGen = 0;
    verifiedSourceStreamId = 0;
    verifiedSourcePath.clear();
}

bool ObservationSnapshot::applyVerifiedSourcePrecision(uint64_t gen, int streamId, const QString &itemPath,
                                                       int bits, bool isFloat,
                                                       int probedSampleRate, int probedChannels)
{
    if (bits < 4 || bits > 64) return false;
    if (idleActive || !fileLoaded || fileLoadFailed) return false;
    if (gen == 0 || gen != loadGeneration) return false;
    if (streamId <= 0 || streamId != selectedAudioId) return false;
    if (itemPath.isEmpty() || itemPath != path) return false;
    if (!isFlacContainerFormat(fileFormat)) return false;

    const EligibilityResult elig = classifyEligibility(*this);
    if (!elig.eligible || elig.selectedAudioIndex < 0 || elig.selectedAudioIndex >= tracks.size()) {
        return false;
    }
    const TrackFact &track = tracks[elig.selectedAudioIndex];
    if (track.external || track.id != streamId) return false;
    if (track.codec.trimmed().toLower() != QLatin1String("flac")) return false;
    if (probedSampleRate > 0 && track.demuxSampleRate > 0 && probedSampleRate != track.demuxSampleRate) {
        return false;
    }
    if (probedChannels > 0 && track.demuxChannelCount > 0 && probedChannels != track.demuxChannelCount) {
        return false;
    }

    verifiedSourceBitDepth = bits;
    verifiedSourceIsFloat = isFloat;
    verifiedSourceGen = gen;
    verifiedSourceStreamId = streamId;
    verifiedSourcePath = itemPath;
    return true;
}

bool isLocalMediaPath(const QString &path)
{
    const QString trimmed = path.trimmed();
    if (trimmed.isEmpty()) return false;
    if (trimmed == QLatin1String("-")) return false; // stdin pipe
    // Any explicit URI scheme (http://, https://, rtsp://, rtmp://, ytdl://, fd://, dvd://, etc.)
    // is rejected here; callers normalize local file:// URLs to filesystem paths first.
    if (trimmed.contains(QStringLiteral("://"))) return false;
    if (trimmed.startsWith(QStringLiteral("memory://"), Qt::CaseInsensitive)
        || trimmed.startsWith(QStringLiteral("data:"), Qt::CaseInsensitive)) {
        return false;
    }
    // Reject mpv virtual pseudo-paths like /dev/stdin, /dev/fd/0, /proc/self/fd/0
    if (trimmed == QLatin1String("/dev/stdin")
        || trimmed.startsWith(QStringLiteral("/dev/fd/"))
        || trimmed.startsWith(QStringLiteral("/proc/self/fd/"))) {
        return false;
    }
    return true;
}

bool isLossyCodec(const QString &codec)
{
    const QString c = codec.trimmed().toLower();
    if (c.isEmpty()) return false;
    if (c.startsWith(QLatin1String("wma"))
        || c.startsWith(QLatin1String("adpcm"))
        || c.startsWith(QLatin1String("amr"))
        || c.startsWith(QLatin1String("atrac"))
        || c.startsWith(QLatin1String("g72"))
        || c.startsWith(QLatin1String("mpc"))
        || c.startsWith(QLatin1String("musepack"))
        || c.startsWith(QLatin1String("aac"))
        || c.startsWith(QLatin1String("mp3"))
        || c.startsWith(QLatin1String("mp2"))
        || c.startsWith(QLatin1String("mp1"))
        || c.startsWith(QLatin1String("ac3"))
        || c.startsWith(QLatin1String("eac3"))
        || c.startsWith(QLatin1String("dts"))) {
        return true;
    }
    return c == QLatin1String("opus")
        || c == QLatin1String("vorbis")
        || c == QLatin1String("dca")
        || c == QLatin1String("speex")
        || c == QLatin1String("sbc")
        || c == QLatin1String("ldac")
        || c == QLatin1String("aptx")
        || c == QLatin1String("aptx_hd")
        || c == QLatin1String("cook")
        || c == QLatin1String("ra_144")
        || c == QLatin1String("ra_288")
        || c == QLatin1String("sipr")
        || c == QLatin1String("qcelp")
        || c == QLatin1String("ilbc")
        || c == QLatin1String("gsm")
        || c == QLatin1String("gsm_ms")
        || c == QLatin1String("pcm_mulaw")
        || c == QLatin1String("pcm_alaw")
        || c == QLatin1String("ac4")
        || c == QLatin1String("lc3");
}

QString prettyCodecShort(const QString &codec, const QString &fallbackPath)
{
    const QString c = codec.trimmed().toLower();
    if (!c.isEmpty()) {
        if (c.startsWith(QLatin1String("pcm"))) return QStringLiteral("PCM");
        if (c == QLatin1String("vorbis")) return QStringLiteral("OGG");
        if (c.startsWith(QLatin1String("wma"))) return QStringLiteral("WMA");
        if (c == QLatin1String("wavpack")) return QStringLiteral("WV");
        if (c == QLatin1String("mp3float") || c == QLatin1String("mp3")) return QStringLiteral("MP3");
        if (c.startsWith(QLatin1String("aac"))) return QStringLiteral("AAC");
        if (c == QLatin1String("flac")) return QStringLiteral("FLAC");
        if (c == QLatin1String("opus")) return QStringLiteral("OPUS");
        if (c == QLatin1String("alac")) return QStringLiteral("ALAC");
        if (c == QLatin1String("ape")) return QStringLiteral("APE");
        if (c == QLatin1String("eac3")) return QStringLiteral("EAC3");
        if (c == QLatin1String("ac3")) return QStringLiteral("AC3");
        if (c == QLatin1String("dts") || c == QLatin1String("dca")) return QStringLiteral("DTS");
        if (c == QLatin1String("tta")) return QStringLiteral("TTA");
        return c.toUpper();
    }
    if (!fallbackPath.isEmpty() && !fallbackPath.contains(QStringLiteral("://"))) {
        const QString ext = QFileInfo(fallbackPath).suffix().trimmed().toUpper();
        if (!ext.isEmpty()) return ext;
    }
    return {};
}

SourcePrecision explicitPcmCodecPrecision(const QString &codec)
{
    const QString c = codec.trimmed().toLower();
    if (c == QLatin1String("pcm_u8") || c == QLatin1String("pcm_s8") || c == QLatin1String("pcm_s8_planar")) {
        return {8, false};
    }
    if (c == QLatin1String("pcm_s16le") || c == QLatin1String("pcm_s16be")
        || c == QLatin1String("pcm_u16le") || c == QLatin1String("pcm_u16be")
        || c == QLatin1String("pcm_s16le_planar") || c == QLatin1String("pcm_s16be_planar")) {
        return {16, false};
    }
    if (c == QLatin1String("pcm_s24le") || c == QLatin1String("pcm_s24be")
        || c == QLatin1String("pcm_u24le") || c == QLatin1String("pcm_u24be")
        || c == QLatin1String("pcm_s24le_planar") || c == QLatin1String("pcm_s24daud")) {
        return {24, false};
    }
    if (c == QLatin1String("pcm_s32le") || c == QLatin1String("pcm_s32be")
        || c == QLatin1String("pcm_u32le") || c == QLatin1String("pcm_u32be")
        || c == QLatin1String("pcm_s32le_planar")) {
        return {32, false};
    }
    if (c == QLatin1String("pcm_f32le") || c == QLatin1String("pcm_f32be")) {
        return {32, true};
    }
    if (c == QLatin1String("pcm_f64le") || c == QLatin1String("pcm_f64be")) {
        return {64, true};
    }
    // pcm_bluray / pcm_dvd / pcm_zork etc. can wrap multiple bit depths: do not guess.
    return {0, false};
}

SourcePrecision resolveSourcePrecision(const ObservationSnapshot &snapshot, const TrackFact &audioTrack)
{
    const QString codec = !audioTrack.codec.trimmed().isEmpty() ? audioTrack.codec : snapshot.audioCodecName;
    // Never report PCM bit depth for lossy encodings.
    if (isLossyCodec(codec)) {
        return {0, false};
    }
    // Accept verified native FLAC STREAMINFO only when strictly bound to this load, stream, and path.
    if (snapshot.verifiedSourceBitDepth > 0
        && snapshot.verifiedSourceGen == snapshot.loadGeneration
        && snapshot.verifiedSourceStreamId == audioTrack.id
        && snapshot.verifiedSourcePath == snapshot.path
        && isFlacContainerFormat(snapshot.fileFormat)
        && !audioTrack.external
        && codec.trimmed().toLower() == QLatin1String("flac")) {
        return {snapshot.verifiedSourceBitDepth, snapshot.verifiedSourceIsFloat};
    }
    // Explicit uncompressed PCM codec names directly declare encoded sample precision.
    const SourcePrecision pcm = explicitPcmCodecPrecision(codec);
    if (pcm.bits > 0) {
        return pcm;
    }
    // Never infer source precision from bitrate, float decoder, or s16/s32 unpacked container.
    return {0, false};
}

FlacStreamInfo parseFlacStreamInfo(const QByteArray &data)
{
    const qint64 len = data.size();
    qint64 pos = 0;

    // Skip optional leading ID3v2 tag(s).
    while (pos + 10 <= len && data[pos] == 'I' && data[pos + 1] == 'D' && data[pos + 2] == '3') {
        const unsigned char vMajor = static_cast<unsigned char>(data[pos + 3]);
        const unsigned char vMinor = static_cast<unsigned char>(data[pos + 4]);
        const unsigned char flags = static_cast<unsigned char>(data[pos + 5]);
        const unsigned char s0 = static_cast<unsigned char>(data[pos + 6]);
        const unsigned char s1 = static_cast<unsigned char>(data[pos + 7]);
        const unsigned char s2 = static_cast<unsigned char>(data[pos + 8]);
        const unsigned char s3 = static_cast<unsigned char>(data[pos + 9]);
        if (vMajor == 0xFF || vMinor == 0xFF || (s0 & 0x80) || (s1 & 0x80) || (s2 & 0x80) || (s3 & 0x80)) {
            return {};
        }
        const qint64 tagSize = (static_cast<qint64>(s0) << 21)
            | (static_cast<qint64>(s1) << 14)
            | (static_cast<qint64>(s2) << 7)
            | static_cast<qint64>(s3);
        const qint64 footer = (flags & 0x10) ? 10 : 0;
        pos += 10 + tagSize + footer;
        if (pos > kMaxId3SkipBytes || pos > len) {
            return {};
        }
    }

    if (pos + kFlacHeaderBytes > len) return {};
    if (data[pos] != 'f' || data[pos + 1] != 'L' || data[pos + 2] != 'a' || data[pos + 3] != 'C') {
        return {};
    }

    const unsigned char *hdr = reinterpret_cast<const unsigned char *>(data.constData() + pos + 4);
    const int blockType = hdr[0] & 0x7F;
    const int blockLen = (static_cast<int>(hdr[1]) << 16)
        | (static_cast<int>(hdr[2]) << 8)
        | static_cast<int>(hdr[3]);
    if (blockType != 0 || blockLen != 34) {
        return {};
    }

    const unsigned char *si = hdr + 4;
    const int sampleRate = (static_cast<int>(si[10]) << 12)
        | (static_cast<int>(si[11]) << 4)
        | ((static_cast<int>(si[12]) >> 4) & 0x0F);
    const int channels = ((static_cast<int>(si[12]) >> 1) & 0x07) + 1;
    const int bps = (((static_cast<int>(si[12]) & 0x01) << 4)
        | ((static_cast<int>(si[13]) >> 4) & 0x0F)) + 1;

    if (sampleRate <= 0 || channels < 1 || channels > 8 || bps < 4 || bps > 32) {
        return {};
    }
    return {true, sampleRate, channels, bps};
}

FlacStreamInfo readFlacStreamInfoFromFile(const QString &localPath)
{
    if (!isLocalMediaPath(localPath)) return {};
    const QFileInfo fi(localPath);
    if (!fi.exists() || !fi.isFile()) return {};
    QFile f(localPath);
    if (!f.open(QIODevice::ReadOnly)) return {};

    qint64 offset = 0;
    while (offset <= kMaxId3SkipBytes) {
        if (!f.seek(offset)) return {};
        const QByteArray peek = f.read(10);
        if (peek.size() < 4) return {};
        if (peek.size() == 10 && peek[0] == 'I' && peek[1] == 'D' && peek[2] == '3') {
            const unsigned char vMajor = static_cast<unsigned char>(peek[3]);
            const unsigned char vMinor = static_cast<unsigned char>(peek[4]);
            const unsigned char flags = static_cast<unsigned char>(peek[5]);
            const unsigned char s0 = static_cast<unsigned char>(peek[6]);
            const unsigned char s1 = static_cast<unsigned char>(peek[7]);
            const unsigned char s2 = static_cast<unsigned char>(peek[8]);
            const unsigned char s3 = static_cast<unsigned char>(peek[9]);
            if (vMajor == 0xFF || vMinor == 0xFF || (s0 & 0x80) || (s1 & 0x80) || (s2 & 0x80) || (s3 & 0x80)) {
                return {};
            }
            const qint64 tagSize = (static_cast<qint64>(s0) << 21)
                | (static_cast<qint64>(s1) << 14)
                | (static_cast<qint64>(s2) << 7)
                | static_cast<qint64>(s3);
            offset += 10 + tagSize + ((flags & 0x10) ? 10 : 0);
            if (offset > kMaxId3SkipBytes) return {};
            continue;
        }
        break;
    }

    if (!f.seek(offset)) return {};
    const QByteArray header = f.read(kFlacHeaderBytes);
    return parseFlacStreamInfo(header);
}

QString formatSampleRateHz(int hz, bool withUnit)
{
    if (hz <= 0) return {};
    if (hz < 1000) {
        return withUnit ? QStringLiteral("%1 Hz").arg(hz) : QString::number(hz);
    }
    const double khz = static_cast<double>(hz) / 1000.0;
    QString num;
    if (hz % 1000 == 0) {
        num = QLocale::c().toString(hz / 1000);
    } else if (hz % 100 == 0) {
        num = QLocale::c().toString(khz, 'f', 1);
    } else if (hz % 10 == 0) {
        num = QLocale::c().toString(khz, 'f', 2);
    } else {
        num = QLocale::c().toString(khz, 'f', 3);
    }
    return withUnit ? (num + QStringLiteral(" kHz")) : num;
}

QString formatChannelLayout(const QString &hrChannels, const QString &channels, int channelCount)
{
    const QString raw = !hrChannels.trimmed().isEmpty() ? hrChannels.trimmed() : channels.trimmed();
    if (!raw.isEmpty()) {
        const QString lower = raw.toLower();
        if (lower == QLatin1String("mono")) return QStringLiteral("Mono");
        if (lower == QLatin1String("stereo")) return QStringLiteral("Stereo");
        if (lower == QLatin1String("quad")) return QStringLiteral("Quad");
        return raw;
    }
    if (channelCount == 1) return QStringLiteral("Mono");
    if (channelCount == 2) return QStringLiteral("Stereo");
    if (channelCount > 0) return QStringLiteral("%1 ch").arg(channelCount);
    return {};
}

QString formatPcmSampleFormat(const QString &mpvFormat)
{
    const QString f = mpvFormat.trimmed().toLower();
    if (f.isEmpty()) return {};
    if (f == QLatin1String("u8") || f == QLatin1String("u8p")) return QStringLiteral("8-bit PCM");
    if (f == QLatin1String("s16") || f == QLatin1String("s16p")) return QStringLiteral("16-bit int PCM");
    if (f == QLatin1String("s32") || f == QLatin1String("s32p")) return QStringLiteral("32-bit int PCM");
    if (f == QLatin1String("float") || f == QLatin1String("floatp")
        || f == QLatin1String("flt") || f == QLatin1String("fltp")) {
        return QStringLiteral("32-bit float PCM");
    }
    if (f == QLatin1String("double") || f == QLatin1String("doublep")
        || f == QLatin1String("dbl") || f == QLatin1String("dblp")) {
        return QStringLiteral("64-bit float PCM");
    }
    return f.toUpper();
}

QString formatBackendName(const QString &currentAo)
{
    const QString ao = currentAo.trimmed().toLower();
    if (ao.isEmpty()) return {};
    if (ao == QLatin1String("pipewire")) return QStringLiteral("PipeWire");
    if (ao == QLatin1String("pulse")) return QStringLiteral("PulseAudio");
    if (ao == QLatin1String("alsa")) return QStringLiteral("ALSA");
    if (ao == QLatin1String("wasapi")) return QStringLiteral("WASAPI");
    if (ao == QLatin1String("jack")) return QStringLiteral("JACK");
    if (ao == QLatin1String("coreaudio") || ao == QLatin1String("coreaudio_exclusive")) {
        return QStringLiteral("CoreAudio");
    }
    if (ao == QLatin1String("sndio")) return QStringLiteral("sndio");
    if (ao == QLatin1String("oss")) return QStringLiteral("OSS");
    if (ao == QLatin1String("sdl")) return QStringLiteral("SDL");
    if (ao == QLatin1String("openal")) return QStringLiteral("OpenAL");
    if (ao == QLatin1String("opensles")) return QStringLiteral("OpenSL ES");
    if (ao == QLatin1String("audiotrack")) return QStringLiteral("AudioTrack");
    if (ao == QLatin1String("null")) return QStringLiteral("Null output");
    if (ao == QLatin1String("pcm")) return QStringLiteral("PCM file");
    return currentAo.trimmed();
}

QString formatSpeed(double speed)
{
    if (speed <= 0.0) return QStringLiteral("Unknown speed");
    if (qAbs(speed - 1.0) < 0.005) {
        return QStringLiteral("1\u00D7 speed");
    }
    QString s = QLocale::c().toString(speed, 'f', 2);
    while (s.endsWith(QLatin1Char('0'))) s.chop(1);
    if (s.endsWith(QLatin1Char('.'))) s.chop(1);
    return s + QStringLiteral("\u00D7 speed");
}

QString eligibilityReasonKey(EligibilityReason reason)
{
    switch (reason) {
    case EligibilityReason::Eligible: return QStringLiteral("eligible");
    case EligibilityReason::Idle: return QStringLiteral("idle");
    case EligibilityReason::NotLoaded: return QStringLiteral("not-loaded");
    case EligibilityReason::LoadFailed: return QStringLiteral("load-failed");
    case EligibilityReason::TracksUnknown: return QStringLiteral("tracks-unknown");
    case EligibilityReason::PathUnknown: return QStringLiteral("path-unknown");
    case EligibilityReason::NonLocalPath: return QStringLiteral("non-local");
    case EligibilityReason::NetworkStream: return QStringLiteral("network");
    case EligibilityReason::UnresolvedNetworkFlag: return QStringLiteral("unresolved-network");
    case EligibilityReason::LiveOrUnseekable: return QStringLiteral("live-or-unseekable");
    case EligibilityReason::PartiallySeekable: return QStringLiteral("partially-seekable");
    case EligibilityReason::UnresolvedSeekableFlag: return QStringLiteral("unresolved-seekable");
    case EligibilityReason::HasVideoOrImageStream: return QStringLiteral("has-video-or-image");
    case EligibilityReason::UnknownTrackType: return QStringLiteral("unknown-track-type");
    case EligibilityReason::NoAudioTrack: return QStringLiteral("no-audio");
    case EligibilityReason::NoSelectedAudioTrack: return QStringLiteral("no-selected-audio");
    }
    return QStringLiteral("unknown");
}

EligibilityResult classifyEligibility(const ObservationSnapshot &snapshot)
{
    if (snapshot.idleActive) return {false, EligibilityReason::Idle, -1};
    if (snapshot.fileLoadFailed) return {false, EligibilityReason::LoadFailed, -1};
    if (!snapshot.fileLoaded) return {false, EligibilityReason::NotLoaded, -1};
    if (!snapshot.pathKnown || snapshot.path.trimmed().isEmpty()) {
        return {false, EligibilityReason::PathUnknown, -1};
    }
    if (!snapshot.pathIsLocalFile || !isLocalMediaPath(snapshot.path)) {
        return {false, EligibilityReason::NonLocalPath, -1};
    }
    if (!snapshot.viaNetwork.has_value()) {
        return {false, EligibilityReason::UnresolvedNetworkFlag, -1};
    }
    if (*snapshot.viaNetwork) {
        return {false, EligibilityReason::NetworkStream, -1};
    }
    if (!snapshot.seekable.has_value()) {
        return {false, EligibilityReason::UnresolvedSeekableFlag, -1};
    }
    if (!*snapshot.seekable) {
        return {false, EligibilityReason::LiveOrUnseekable, -1};
    }
    if (snapshot.partiallySeekable.has_value() && *snapshot.partiallySeekable) {
        return {false, EligibilityReason::PartiallySeekable, -1};
    }
    if (!snapshot.tracksKnown) {
        return {false, EligibilityReason::TracksUnknown, -1};
    }

    int audioCount = 0;
    int selectedIdx = -1;
    int idMatchedIdx = -1;

    for (int i = 0; i < snapshot.tracks.size(); ++i) {
        const TrackFact &t = snapshot.tracks[i];
        if (t.type == QLatin1String("video")) {
            // Only confirmed attached album art is ignored. Any timed video (even when
            // deselected via vid=no) or arbitrary image stream (image=true, albumart=false)
            // disqualifies the item.
            if (!t.albumArt) {
                return {false, EligibilityReason::HasVideoOrImageStream, -1};
            }
        } else if (t.type == QLatin1String("audio")) {
            ++audioCount;
            if (t.selected && selectedIdx < 0) {
                selectedIdx = i;
            }
            if (snapshot.selectedAudioId > 0 && t.id == snapshot.selectedAudioId && idMatchedIdx < 0) {
                idMatchedIdx = i;
            }
        } else if (t.type == QLatin1String("sub")) {
            // Embedded subtitles / lyric text tracks do not make an audio file video.
        } else {
            return {false, EligibilityReason::UnknownTrackType, -1};
        }
    }

    if (audioCount == 0) {
        return {false, EligibilityReason::NoAudioTrack, -1};
    }
    if (snapshot.selectedAudioId <= 0 && selectedIdx < 0) {
        return {false, EligibilityReason::NoSelectedAudioTrack, -1};
    }
    // Prefer explicit selectedAudioId match when present; require it when aid is explicitly 0 (audio disabled).
    if (snapshot.selectedAudioId <= 0) {
        return {false, EligibilityReason::NoSelectedAudioTrack, -1};
    }
    const int chosen = (idMatchedIdx >= 0) ? idMatchedIdx : selectedIdx;
    if (chosen < 0) {
        return {false, EligibilityReason::NoSelectedAudioTrack, -1};
    }
    return {true, EligibilityReason::Eligible, chosen};
}

QVariantMap buildViewModel(const ObservationSnapshot &snapshot)
{
    const EligibilityResult elig = classifyEligibility(snapshot);
    QVariantMap out;
    out.insert(QStringLiteral("eligible"), elig.eligible);
    out.insert(QStringLiteral("reason"), eligibilityReasonKey(elig.reason));
    out.insert(QStringLiteral("loadGeneration"), static_cast<qulonglong>(snapshot.loadGeneration));
    out.insert(QStringLiteral("streamId"), elig.eligible ? snapshot.tracks[elig.selectedAudioIndex].id : 0);

    if (!elig.eligible) {
        out.insert(QStringLiteral("statusCode"), QStringLiteral("unknown"));
        out.insert(QStringLiteral("statusLabel"), QStringLiteral("Unknown"));
        out.insert(QStringLiteral("statusDetail"), QString());
        out.insert(QStringLiteral("badgeFormat"), QString());
        out.insert(QStringLiteral("badgeSpec"), QString());
        out.insert(QStringLiteral("badgeBitrate"), QString());
        out.insert(QStringLiteral("badgeAccessibleName"), QString());
        out.insert(QStringLiteral("summaryText"), QString());
        out.insert(QStringLiteral("qualityTag"), QString());
        out.insert(QStringLiteral("headline"), QString());
        out.insert(QStringLiteral("headlineSub"), QString());
        out.insert(QStringLiteral("footerHint"), QString());
        out.insert(QStringLiteral("stages"), QVariantList{});
        return out;
    }

    const TrackFact &audioTrack = snapshot.tracks[elig.selectedAudioIndex];
    const QString rawCodec = !audioTrack.codec.trimmed().isEmpty() ? audioTrack.codec : snapshot.audioCodecName;
    const QString codecLabel = prettyCodecShort(rawCodec, snapshot.path);
    const bool lossy = isLossyCodec(rawCodec);
    const SourcePrecision srcPrec = resolveSourcePrecision(snapshot, audioTrack);

    const int srcRateHz = audioTrack.demuxSampleRate;
    const QString srcChannels = formatChannelLayout(QString(), audioTrack.demuxChannels, audioTrack.demuxChannelCount);

    // 1. Source stage
    QStringList srcParts;
    if (!codecLabel.isEmpty()) srcParts << codecLabel;
    if (!lossy && srcPrec.bits > 0) srcParts << formatPrecisionLabel(srcPrec);
    if (srcRateHz > 0) srcParts << formatSampleRateHz(srcRateHz, true);
    if (!srcChannels.isEmpty()) srcParts << srcChannels;
    const QString srcPrimary = srcParts.isEmpty() ? QStringLiteral("Unknown") : joinDot(srcParts);

    QStringList srcSecondaryParts;
    QString bitrateText;
    if (snapshot.audioBitrateKbps > 0) {
        bitrateText = QStringLiteral("%1 kbps").arg(snapshot.audioBitrateKbps);
        srcSecondaryParts << bitrateText;
    } else if (audioTrack.demuxBitrate > 500) {
        const int kbps = static_cast<int>(qRound(static_cast<double>(audioTrack.demuxBitrate) / 1000.0));
        if (kbps > 0) {
            bitrateText = QStringLiteral("%1 kbps").arg(kbps);
            srcSecondaryParts << bitrateText;
        }
    }
    if (lossy) {
        srcSecondaryParts << QStringLiteral("Lossy encoding");
    }
    const QString srcSecondary = joinDot(srcSecondaryParts);

    // 2. Decoder stage (audio-params)
    QString decPrimary;
    QString decSecondary;
    if (snapshot.decoder.valid) {
        QStringList decParts;
        const QString fmtText = formatPcmSampleFormat(snapshot.decoder.format);
        if (!fmtText.isEmpty()) decParts << fmtText;
        if (snapshot.decoder.sampleRate > 0) decParts << formatSampleRateHz(snapshot.decoder.sampleRate, true);
        const QString decCh = formatChannelLayout(snapshot.decoder.hrChannels,
                                                  snapshot.decoder.channels,
                                                  snapshot.decoder.channelCount);
        if (!decCh.isEmpty()) decParts << decCh;
        decPrimary = decParts.isEmpty() ? QStringLiteral("Unknown") : joinDot(decParts);

        if (is32BitIntContainer(snapshot.decoder.format)) {
            if (!lossy && srcPrec.bits > 0 && srcPrec.bits < 32 && !srcPrec.isFloat) {
                decSecondary = QStringLiteral("%1-bit source unpacked into 32-bit container").arg(srcPrec.bits);
            } else if (!lossy && srcPrec.bits == 0) {
                decSecondary = QStringLiteral("32-bit decoded container (original bit depth unknown)");
            }
        } else if (isContainer32OrFloatFormat(snapshot.decoder.format) && !lossy && srcPrec.bits == 0) {
            decSecondary = QStringLiteral("Decoded PCM format (original bit depth unknown)");
        }
    } else {
        decPrimary = snapshot.outputCheckTimedOut ? QStringLiteral("Unknown") : QStringLiteral("Checking");
    }

    // 3. Processing stage
    QStringList procParts;
    if (snapshot.filtersKnown) {
        QStringList activeFilters;
        for (const FilterFact &f : snapshot.filters) {
            if (!f.enabled) continue;
            const QString label = !f.label.trimmed().isEmpty() ? f.label.trimmed() : f.name.trimmed();
            if (!label.isEmpty()) activeFilters << label;
        }
        if (activeFilters.isEmpty()) {
            procParts << QStringLiteral("No filters");
        } else {
            procParts << (QStringLiteral("Filters: ") + activeFilters.join(QStringLiteral(", ")));
        }
    } else {
        procParts << QStringLiteral("Filters unknown");
    }

    const QString rg = snapshot.replayGainMode.trimmed().toLower();
    bool rgConfigured = false;
    if (rg == QLatin1String("no") || rg == QLatin1String("off") || rg == QLatin1String("false")) {
        procParts << QStringLiteral("ReplayGain off");
    } else if (rg == QLatin1String("track")) {
        procParts << QStringLiteral("ReplayGain: track (configured)");
        rgConfigured = true;
    } else if (rg == QLatin1String("album")) {
        procParts << QStringLiteral("ReplayGain: album (configured)");
        rgConfigured = true;
    } else if (!rg.isEmpty()) {
        procParts << QStringLiteral("ReplayGain: %1 (configured)").arg(rg);
        rgConfigured = true;
    } else {
        procParts << QStringLiteral("ReplayGain unknown");
    }

    procParts << formatSpeed(snapshot.speed);
    if (snapshot.muted) {
        procParts << QStringLiteral("Muted");
    } else {
        procParts << QStringLiteral("Volume %1%").arg(qRound(snapshot.volume));
    }

    QStringList procSecondaryParts;
    if (qAbs(snapshot.speed - 1.0) >= 0.005 && snapshot.pitchCorrectionKnown && snapshot.pitchCorrection) {
        procSecondaryParts << QStringLiteral("Pitch correction on");
    }
    if (rgConfigured) {
        procSecondaryParts << QStringLiteral("ReplayGain preference does not prove gain was applied");
    }
    const QString procPrimary = joinDot(procParts);
    const QString procSecondary = joinDot(procSecondaryParts);

    // 4. Player output stage (audio-out-params & current-ao)
    const QString backend = formatBackendName(snapshot.currentAo);
    QString outPrimary;
    QString outSecondary;
    QStringList outParts;
    if (!backend.isEmpty()) outParts << backend;
    if (snapshot.output.valid) {
        if (snapshot.output.sampleRate > 0) outParts << formatSampleRateHz(snapshot.output.sampleRate, true);
        const QString outFmt = formatPcmSampleFormat(snapshot.output.format);
        if (!outFmt.isEmpty()) outParts << outFmt;
        const QString outCh = formatChannelLayout(snapshot.output.hrChannels,
                                                  snapshot.output.channels,
                                                  snapshot.output.channelCount);
        if (!outCh.isEmpty()) outParts << outCh;
    }
    if (!outParts.isEmpty()) {
        outPrimary = joinDot(outParts);
        if (snapshot.output.valid && snapshot.output.sampleRate > 0) {
            outSecondary = QStringLiteral("Format delivered to audio API");
        } else {
            outSecondary = snapshot.outputCheckTimedOut
                ? QStringLiteral("Output format unknown")
                : QStringLiteral("Checking output format");
        }
    } else {
        outPrimary = snapshot.outputCheckTimedOut ? QStringLiteral("Unknown") : QStringLiteral("Checking");
        outSecondary = QStringLiteral("Format delivered to audio API");
    }

    // 5. Hardware stage (audio-device is a preference; audio-device-list is an inventory)
    const QString hwPrimary = QStringLiteral("Device rate unknown");
    QString hwSecondary;
    const QString devPref = snapshot.audioDevicePref.trimmed();
    if (!devPref.isEmpty()) {
        if (devPref.compare(QLatin1String("auto"), Qt::CaseInsensitive) == 0) {
            hwSecondary = QStringLiteral("Preference: Auto (active endpoint unknown)");
        } else {
            QString matchedDesc;
            for (const DeviceFact &d : snapshot.deviceList) {
                if (d.name == devPref && !d.description.trimmed().isEmpty()) {
                    matchedDesc = d.description.trimmed();
                    break;
                }
            }
            const QString prefLabel = !matchedDesc.isEmpty() ? matchedDesc : devPref;
            hwSecondary = QStringLiteral("Preference: %1 (not verified as active endpoint)").arg(prefLabel);
        }
    } else {
        hwSecondary = QStringLiteral("Active physical endpoint unknown");
    }

    // Rate comparison status (never claim "Bit-Perfect")
    QString statusCode;
    QString statusLabel;
    QString statusDetail;
    const int decHz = snapshot.decoder.valid ? snapshot.decoder.sampleRate : 0;
    const int outHz = snapshot.output.valid ? snapshot.output.sampleRate : 0;
    if (decHz > 0 && outHz > 0) {
        if (decHz == outHz) {
            statusCode = QStringLiteral("same-rate");
            statusLabel = QStringLiteral("Same rate");
        } else {
            statusCode = QStringLiteral("rate-changed");
            statusLabel = QStringLiteral("Rate changed");
            statusDetail = QStringLiteral("%1 decoded \u2192 %2 output")
                .arg(formatSampleRateHz(decHz, true), formatSampleRateHz(outHz, true));
        }
    } else if (!snapshot.outputCheckTimedOut) {
        statusCode = QStringLiteral("checking");
        statusLabel = QStringLiteral("Checking");
    } else {
        statusCode = QStringLiteral("unknown");
        statusLabel = QStringLiteral("Unknown");
    }

    // Footer summary sentence
    QString summaryText;
    if (outHz > 0 && !backend.isEmpty()) {
        summaryText = QStringLiteral("Rayhum sends %1 audio to %2.")
            .arg(formatSampleRateHz(outHz, true), backend);
    } else if (outHz > 0) {
        summaryText = QStringLiteral("Rayhum sends %1 audio to the output backend.")
            .arg(formatSampleRateHz(outHz, true));
    } else if (!backend.isEmpty()) {
        summaryText = QStringLiteral("Rayhum sends audio to %1.").arg(backend);
    } else if (!snapshot.outputCheckTimedOut) {
        summaryText = QStringLiteral("Checking player output details\u2026");
    }

    // Compact HUD badge (falls back cleanly to existing format + bitrate when spec unavailable)
    const int badgeRateHz = (srcRateHz > 0) ? srcRateHz : decHz;
    QString badgeSpec;
    if (!lossy && srcPrec.bits > 0 && badgeRateHz > 0) {
        badgeSpec = QStringLiteral("%1 / %2")
            .arg(compactPrecisionNumber(srcPrec), formatSampleRateHz(badgeRateHz, false));
    } else if (badgeRateHz > 0) {
        badgeSpec = formatSampleRateHz(badgeRateHz, true);
    }

    QStringList accParts;
    accParts << QStringLiteral("Signal Path");
    if (!codecLabel.isEmpty()) accParts << codecLabel;
    if (!lossy && srcPrec.bits > 0) accParts << formatPrecisionLabel(srcPrec);
    if (badgeRateHz > 0) accParts << formatSampleRateHz(badgeRateHz, true);
    if (!bitrateText.isEmpty() && badgeSpec.isEmpty()) accParts << bitrateText;
    accParts << statusLabel;
    const QString accessibleName = accParts.join(QStringLiteral(", ")) + QStringLiteral(". Press Enter to toggle.");

    // Plain-English, everyday descriptions built strictly from the same verified facts above.
    const bool lossless = isKnownLosslessCodec(rawCodec);
    const QString rateText = (badgeRateHz > 0) ? formatSampleRateHz(badgeRateHz, true) : QString();
    const QString outRateText = (outHz > 0) ? formatSampleRateHz(outHz, true) : QString();
    const QString decRateText = (decHz > 0) ? formatSampleRateHz(decHz, true) : QString();

    QString qualityTag;
    if (!codecLabel.isEmpty()) {
        if (lossless) qualityTag = codecLabel + QStringLiteral(" lossless");
        else if (lossy) qualityTag = codecLabel + QStringLiteral(" compressed");
        else qualityTag = codecLabel;
    }

    QString headline;
    if (!lossy && srcPrec.bits > 0 && !rateText.isEmpty()) {
        headline = QStringLiteral("%1 / %2").arg(formatPrecisionLabel(srcPrec), rateText);
    } else if (!rateText.isEmpty()) {
        headline = rateText;
    } else if (!codecLabel.isEmpty()) {
        headline = codecLabel;
    } else {
        headline = QStringLiteral("Audio quality");
    }

    QString headlineSub;
    if (statusCode == QLatin1String("same-rate")) {
        headlineSub = !backend.isEmpty()
            ? QStringLiteral("Sent to %1 at its original %2 rate without resampling here.").arg(backend, outRateText)
            : QStringLiteral("Playing at its original %1 rate without resampling in Rayhum.").arg(outRateText);
    } else if (statusCode == QLatin1String("rate-changed")) {
        headlineSub = !backend.isEmpty()
            ? QStringLiteral("Read from the song at %1, then sent to %2 at %3.").arg(decRateText, backend, outRateText)
            : QStringLiteral("Read from the song at %1, then output at %2.").arg(decRateText, outRateText);
    } else if (statusCode == QLatin1String("checking")) {
        headlineSub = QStringLiteral("Checking the active audio rate with your system\u2026");
    } else {
        headlineSub = QStringLiteral("Rayhum can\u2019t confirm whether the sample rate changed.");
    }

    // Plain-English source row
    QStringList srcPlainParts;
    if (!codecLabel.isEmpty()) srcPlainParts << codecLabel;
    if (!lossy && srcPrec.bits > 0 && srcRateHz > 0) {
        srcPlainParts << QStringLiteral("%1 / %2").arg(formatPrecisionLabel(srcPrec), formatSampleRateHz(srcRateHz, true));
    } else if (srcRateHz > 0) {
        srcPlainParts << formatSampleRateHz(srcRateHz, true);
    } else if (!lossy && srcPrec.bits > 0) {
        srcPlainParts << formatPrecisionLabel(srcPrec);
    }
    if (!srcChannels.isEmpty()) srcPlainParts << srcChannels.toLower();
    const QString srcPlainLine = srcPlainParts.isEmpty() ? QStringLiteral("File details unavailable") : joinComma(srcPlainParts);
    QString srcPlainNote;
    if (lossless && srcPrec.bits > 0) {
        srcPlainNote = QStringLiteral("Full audio detail preserved when this file was saved.");
    } else if (lossless) {
        srcPlainNote = QStringLiteral("Lossless file; original bit depth isn\u2019t reported by mpv.");
    } else if (lossy) {
        srcPlainNote = QStringLiteral("Compressed format to keep file size smaller; no fixed PCM bit depth.");
    }
    const QString srcRight = !bitrateText.isEmpty() ? bitrateText : codecLabel;

    // Plain-English decoder row
    QString decPlainLine;
    QString decPlainNote;
    if (snapshot.decoder.valid) {
        const QString fmtText = formatPcmSampleFormat(snapshot.decoder.format);
        const QString decCh = formatChannelLayout(snapshot.decoder.hrChannels, snapshot.decoder.channels, snapshot.decoder.channelCount).toLower();
        const QString joined = joinComma({fmtText, decRateText, decCh});
        decPlainLine = joined.isEmpty() ? QStringLiteral("Decoded for playback") : QStringLiteral("Decoded to %1").arg(joined);
        if (is32BitIntContainer(snapshot.decoder.format) && !lossy && srcPrec.bits > 0 && srcPrec.bits < 32 && !srcPrec.isFloat) {
            decPlainNote = QStringLiteral("Your %1-bit audio is padded into a 32-bit slot during playback \u2014 no detail is added or lost.").arg(srcPrec.bits);
        } else if (is32BitIntContainer(snapshot.decoder.format) && !lossy && srcPrec.bits == 0) {
            decPlainNote = QStringLiteral("Uses a 32-bit playback container; original bit depth is unknown.");
        }
    } else {
        decPlainLine = snapshot.outputCheckTimedOut ? QStringLiteral("Decoded format unknown") : QStringLiteral("Checking decoded format\u2026");
    }
    const QString decRight = !decRateText.isEmpty() ? decRateText : (snapshot.outputCheckTimedOut ? QStringLiteral("Unknown") : QStringLiteral("Checking"));

    // Plain-English processing row
    QStringList procPlainParts;
    if (qAbs(snapshot.speed - 1.0) < 0.005) {
        procPlainParts << QStringLiteral("Normal speed");
    } else {
        procPlainParts << formatSpeed(snapshot.speed);
    }
    if (snapshot.filtersKnown) {
        QStringList activeFilters;
        for (const FilterFact &f : snapshot.filters) {
            if (!f.enabled) continue;
            const QString lbl = !f.label.trimmed().isEmpty() ? f.label.trimmed() : f.name.trimmed();
            if (!lbl.isEmpty()) activeFilters << lbl;
        }
        procPlainParts << (activeFilters.isEmpty()
            ? QStringLiteral("no filters")
            : QStringLiteral("filters: %1").arg(activeFilters.join(QStringLiteral(", "))));
    } else {
        procPlainParts << QStringLiteral("filters unknown");
    }
    if (rg == QLatin1String("no") || rg == QLatin1String("off") || rg == QLatin1String("false")) {
        procPlainParts << QStringLiteral("ReplayGain off");
    } else if (rg == QLatin1String("track")) {
        procPlainParts << QStringLiteral("ReplayGain set to track");
    } else if (rg == QLatin1String("album")) {
        procPlainParts << QStringLiteral("ReplayGain set to album");
    } else if (!rg.isEmpty()) {
        procPlainParts << QStringLiteral("ReplayGain set to %1").arg(rg);
    } else {
        procPlainParts << QStringLiteral("ReplayGain unknown");
    }
    const QString procPlainLine = joinComma(procPlainParts);
    QString procPlainNote;
    if (rgConfigured) {
        procPlainNote = QStringLiteral("A ReplayGain preference is set, which doesn\u2019t prove gain was applied to this track.");
    } else if (qAbs(snapshot.speed - 1.0) >= 0.005 && snapshot.pitchCorrectionKnown && snapshot.pitchCorrection) {
        procPlainNote = QStringLiteral("Pitch correction is on so voices stay in tune.");
    }
    const QString procRight = snapshot.muted
        ? QStringLiteral("Muted")
        : QStringLiteral("%1% volume").arg(qRound(snapshot.volume));

    // Plain-English player output row
    QString outPlainLine;
    QString outPlainNote;
    if (snapshot.output.valid) {
        const QString outFmt = formatPcmSampleFormat(snapshot.output.format);
        const QString outCh = formatChannelLayout(snapshot.output.hrChannels, snapshot.output.channels, snapshot.output.channelCount).toLower();
        const QString joined = joinComma({outRateText, outFmt, outCh});
        if (!joined.isEmpty() && !backend.isEmpty()) {
            outPlainLine = QStringLiteral("%1 handed to %2").arg(joined, backend);
        } else if (!joined.isEmpty()) {
            outPlainLine = QStringLiteral("%1 handed to system audio").arg(joined);
        } else if (!backend.isEmpty()) {
            outPlainLine = QStringLiteral("Audio handed to %1").arg(backend);
        }
    } else if (!backend.isEmpty()) {
        outPlainLine = QStringLiteral("Audio handed to %1").arg(backend);
    } else {
        outPlainLine = snapshot.outputCheckTimedOut ? QStringLiteral("Output format unknown") : QStringLiteral("Checking output format\u2026");
    }
    if (statusCode == QLatin1String("rate-changed")) {
        outPlainNote = QStringLiteral("Sample rate changed from %1 to %2 before leaving Rayhum.").arg(decRateText, outRateText);
    }
    const QString outRight = !backend.isEmpty()
        ? backend
        : (!outRateText.isEmpty() ? outRateText : (snapshot.outputCheckTimedOut ? QStringLiteral("Unknown") : QStringLiteral("Checking")));
    const QString outState = (statusCode == QLatin1String("rate-changed"))
        ? QStringLiteral("changed")
        : (snapshot.output.valid ? QStringLiteral("ok") : QStringLiteral("unknown"));

    // Plain-English hardware row
    const QString hwPlainLine = QStringLiteral("Rayhum can\u2019t see your physical device\u2019s rate or Bluetooth codec.");
    QString hwPlainNote;
    if (!devPref.isEmpty()) {
        if (devPref.compare(QLatin1String("auto"), Qt::CaseInsensitive) == 0) {
            hwPlainNote = QStringLiteral("Output preference: Automatic (active device isn\u2019t reported).");
        } else {
            QString matchedDesc;
            for (const DeviceFact &d : snapshot.deviceList) {
                if (d.name == devPref && !d.description.trimmed().isEmpty()) {
                    matchedDesc = d.description.trimmed();
                    break;
                }
            }
            hwPlainNote = QStringLiteral("Output preference: %1 (preference only, not verified as active).")
                .arg(!matchedDesc.isEmpty() ? matchedDesc : devPref);
        }
    } else {
        hwPlainNote = QStringLiteral("Controlled by your operating system after audio leaves Rayhum.");
    }

    QString footerHint;
    if (!backend.isEmpty() && !outRateText.isEmpty()) {
        footerHint = QStringLiteral("Rayhum sends %1 audio to %2. Your OS audio settings, DAC, or Bluetooth headphones may still resample or compress it.")
            .arg(outRateText, backend);
    } else {
        footerHint = summaryText;
    }

    QVariantList stages;
    stages.reserve(5);
    stages.append(makeStage(QStringLiteral("source"), QStringLiteral("Source"), QStringLiteral("file-audio"),
                            srcPrimary, srcSecondary,
                            QStringLiteral("Song file"), srcPlainLine, srcPlainNote, srcRight,
                            true, QStringLiteral("ok")));
    stages.append(makeStage(QStringLiteral("decoder"), QStringLiteral("Decoder"), QStringLiteral("cpu"),
                            decPrimary, decSecondary,
                            QStringLiteral("Decoding"), decPlainLine, decPlainNote, decRight,
                            snapshot.decoder.valid, snapshot.decoder.valid ? QStringLiteral("ok") : QStringLiteral("unknown")));
    stages.append(makeStage(QStringLiteral("processing"), QStringLiteral("Processing"), QStringLiteral("waveform"),
                            procPrimary, procSecondary,
                            QStringLiteral("Adjustments"), procPlainLine, procPlainNote, procRight,
                            true, QStringLiteral("ok")));
    stages.append(makeStage(QStringLiteral("output"), QStringLiteral("Player output"), QStringLiteral("audio-plug"),
                            outPrimary, outSecondary,
                            QStringLiteral("Sent to system"), outPlainLine, outPlainNote, outRight,
                            snapshot.output.valid && !backend.isEmpty(), outState));
    stages.append(makeStage(QStringLiteral("hardware"), QStringLiteral("Hardware"), QStringLiteral("audio-track"),
                            hwPrimary, hwSecondary,
                            QStringLiteral("Your headphones & speakers"), hwPlainLine, hwPlainNote, QStringLiteral("Unknown"),
                            false, QStringLiteral("unknown")));

    out.insert(QStringLiteral("statusCode"), statusCode);
    out.insert(QStringLiteral("statusLabel"), statusLabel);
    out.insert(QStringLiteral("statusDetail"), statusDetail);
    out.insert(QStringLiteral("badgeFormat"), codecLabel);
    out.insert(QStringLiteral("badgeSpec"), badgeSpec);
    out.insert(QStringLiteral("badgeBitrate"), bitrateText);
    out.insert(QStringLiteral("badgeAccessibleName"), accessibleName);
    out.insert(QStringLiteral("summaryText"), summaryText);
    out.insert(QStringLiteral("qualityTag"), qualityTag);
    out.insert(QStringLiteral("headline"), headline);
    out.insert(QStringLiteral("headlineSub"), headlineSub);
    out.insert(QStringLiteral("footerHint"), footerHint);
    out.insert(QStringLiteral("stages"), stages);
    return out;
}

AudioParamsFact parseAudioParamsVariant(const QVariant &value)
{
    if (!value.isValid() || value.isNull()) return {};
    const QVariantMap map = value.toMap();
    if (map.isEmpty()) return {};
    AudioParamsFact f;
    f.valid = true;
    f.sampleRate = map.value(QStringLiteral("samplerate")).toInt();
    f.channelCount = map.value(QStringLiteral("channel-count")).toInt();
    f.channels = map.value(QStringLiteral("channels")).toString().trimmed();
    f.hrChannels = map.value(QStringLiteral("hr-channels")).toString().trimmed();
    f.format = map.value(QStringLiteral("format")).toString().trimmed();
    return f;
}

QVector<FilterFact> parseFiltersVariant(const QVariant &value)
{
    QVector<FilterFact> list;
    const QVariantList arr = value.toList();
    list.reserve(arr.size());
    for (const QVariant &item : arr) {
        const QVariantMap m = item.toMap();
        if (m.isEmpty()) continue;
        FilterFact f;
        f.name = m.value(QStringLiteral("name")).toString().trimmed();
        f.label = m.value(QStringLiteral("label")).toString().trimmed();
        f.enabled = m.contains(QStringLiteral("enabled")) ? m.value(QStringLiteral("enabled")).toBool() : true;
        if (!f.name.isEmpty() || !f.label.isEmpty()) {
            list.append(f);
        }
    }
    return list;
}

QVector<DeviceFact> parseDeviceListVariant(const QVariant &value)
{
    QVector<DeviceFact> list;
    const QVariantList arr = value.toList();
    list.reserve(arr.size());
    for (const QVariant &item : arr) {
        const QVariantMap m = item.toMap();
        if (m.isEmpty()) continue;
        DeviceFact d;
        d.name = m.value(QStringLiteral("name")).toString().trimmed();
        d.description = m.value(QStringLiteral("description")).toString().trimmed();
        if (!d.name.isEmpty()) {
            list.append(d);
        }
    }
    return list;
}

} // namespace Rayhum::SignalPath
