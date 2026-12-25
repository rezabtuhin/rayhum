// SPDX-License-Identifier: GPL-3.0-or-later
#include <QFile>
#include <QTemporaryDir>
#include <QTest>
#include <QVariantList>
#include <QVariantMap>

#include "AudioSignalPath.h"

using namespace Rayhum::SignalPath;

namespace {

ObservationSnapshot makeLocalFlacSnapshot(const QString &path = QStringLiteral("/music/song.flac"),
                                          int rate = 44100, int channels = 2,
                                          const QString &fmtName = QStringLiteral("s16"),
                                          uint64_t gen = 1)
{
    ObservationSnapshot s;
    s.loadGeneration = gen;
    s.idleActive = false;
    s.fileLoaded = true;
    s.tracksKnown = true;
    s.pathKnown = true;
    s.pathIsLocalFile = true;
    s.path = path;
    s.fileFormat = QStringLiteral("flac");
    s.viaNetwork = false;
    s.seekable = true;
    s.partiallySeekable = false;
    s.durationSec = 212.0;
    s.selectedAudioId = 1;
    s.audioCodecName = QStringLiteral("flac");
    s.audioBitrateKbps = 787;

    TrackFact audio;
    audio.id = 1;
    audio.type = QStringLiteral("audio");
    audio.selected = true;
    audio.codec = QStringLiteral("flac");
    audio.formatName = fmtName;
    audio.demuxSampleRate = rate;
    audio.demuxChannelCount = channels;
    audio.demuxChannels = (channels == 2) ? QStringLiteral("stereo") : QStringLiteral("mono");
    s.tracks.append(audio);

    s.decoder.valid = true;
    s.decoder.sampleRate = rate;
    s.decoder.channelCount = channels;
    s.decoder.channels = audio.demuxChannels;
    s.decoder.hrChannels = audio.demuxChannels;
    s.decoder.format = fmtName;

    s.output.valid = true;
    s.output.sampleRate = rate;
    s.output.channelCount = channels;
    s.output.channels = audio.demuxChannels;
    s.output.hrChannels = audio.demuxChannels;
    s.output.format = QStringLiteral("floatp");
    s.currentAo = QStringLiteral("pipewire");

    s.speed = 1.0;
    s.volume = 100.0;
    s.muted = false;
    s.replayGainMode = QStringLiteral("no");
    s.filtersKnown = true;
    s.audioDevicePref = QStringLiteral("auto");
    return s;
}

QByteArray makeSyntheticFlacHeader(int sampleRate, int channels, int bitsPerSample, int id3PaddingBytes = -1)
{
    QByteArray out;
    if (id3PaddingBytes >= 0) {
        out.append("ID3", 3);
        out.append(char(3)); // v2.3
        out.append(char(0));
        out.append(char(0)); // flags
        // Synchsafe 28-bit size
        out.append(char((id3PaddingBytes >> 21) & 0x7F));
        out.append(char((id3PaddingBytes >> 14) & 0x7F));
        out.append(char((id3PaddingBytes >> 7) & 0x7F));
        out.append(char(id3PaddingBytes & 0x7F));
        out.append(QByteArray(id3PaddingBytes, '\0'));
    }

    out.append("fLaC", 4);
    out.append(char(0x80)); // last-metadata-block=1, type=0 (STREAMINFO)
    out.append(char(0));
    out.append(char(0));
    out.append(char(34)); // length=34

    QByteArray si(34, '\0');
    const int chMinus1 = channels - 1;
    const int bpsMinus1 = bitsPerSample - 1;
    si[10] = static_cast<char>((sampleRate >> 12) & 0xFF);
    si[11] = static_cast<char>((sampleRate >> 4) & 0xFF);
    si[12] = static_cast<char>(((sampleRate & 0x0F) << 4) | ((chMinus1 & 0x07) << 1) | ((bpsMinus1 >> 4) & 0x01));
    si[13] = static_cast<char>((bpsMinus1 & 0x0F) << 4);
    out.append(si);
    return out;
}

QVariantMap findStage(const QVariantMap &vm, const QString &key)
{
    for (const QVariant &v : vm.value(QStringLiteral("stages")).toList()) {
        const QVariantMap m = v.toMap();
        if (m.value(QStringLiteral("key")).toString() == key) return m;
    }
    return {};
}

} // namespace

class TestAudioSignalPath : public QObject {
    Q_OBJECT

private slots:
    void eligibilityLocalFlacWithAndWithoutCover()
    {
        ObservationSnapshot s = makeLocalFlacSnapshot();
        auto r = classifyEligibility(s);
        QVERIFY(r.eligible);
        QCOMPARE(r.reason, EligibilityReason::Eligible);
        QCOMPARE(r.selectedAudioIndex, 0);

        // Confirmed embedded attached album art is ignored as video.
        TrackFact cover;
        cover.id = 1;
        cover.type = QStringLiteral("video");
        cover.image = true;
        cover.albumArt = true;
        cover.selected = true;
        cover.codec = QStringLiteral("png");
        s.tracks.append(cover);
        QVERIFY(classifyEligibility(s).eligible);

        // External confirmed cover art auto-loaded by mpv is also ignored as video.
        TrackFact extCover = cover;
        extCover.id = 2;
        extCover.external = true;
        extCover.selected = false;
        s.tracks.append(extCover);
        QVERIFY(classifyEligibility(s).eligible);

        // Audio-only MKA (file-format "mkv", zero video tracks) qualifies.
        ObservationSnapshot mka = makeLocalFlacSnapshot(QStringLiteral("/music/track.mka"));
        mka.fileFormat = QStringLiteral("mkv");
        QVERIFY(classifyEligibility(mka).eligible);
    }

    void eligibilityRejectsVideoDisabledVideoAndArbitraryImage()
    {
        // MKV with FLAC audio and real video selected
        ObservationSnapshot mkv = makeLocalFlacSnapshot(QStringLiteral("/videos/film.mkv"));
        mkv.fileFormat = QStringLiteral("mkv");
        TrackFact vid;
        vid.id = 1;
        vid.type = QStringLiteral("video");
        vid.codec = QStringLiteral("hevc");
        vid.selected = true;
        mkv.tracks.append(vid);
        auto r = classifyEligibility(mkv);
        QVERIFY(!r.eligible);
        QCOMPARE(r.reason, EligibilityReason::HasVideoOrImageStream);

        // MP4 music video with video track explicitly disabled (vid=no, selected=false)
        mkv.tracks.last().selected = false;
        mkv.selectedVideoId = 0;
        mkv.fileFormat = QStringLiteral("mov,mp4,m4a");
        r = classifyEligibility(mkv);
        QVERIFY(!r.eligible);
        QCOMPARE(r.reason, EligibilityReason::HasVideoOrImageStream);

        // Arbitrary image stream (image=true, albumart=false) must NOT be promoted to album art
        ObservationSnapshot imgTrack = makeLocalFlacSnapshot(QStringLiteral("/music/slide.mkv"));
        TrackFact img;
        img.id = 1;
        img.type = QStringLiteral("video");
        img.image = true;
        img.albumArt = false;
        img.codec = QStringLiteral("mjpeg");
        imgTrack.tracks.append(img);
        r = classifyEligibility(imgTrack);
        QVERIFY(!r.eligible);
        QCOMPARE(r.reason, EligibilityReason::HasVideoOrImageStream);

        // Standalone PNG/JPG image (album-art-only, no audio)
        ObservationSnapshot onlyImg = makeLocalFlacSnapshot(QStringLiteral("/music/cover.png"));
        onlyImg.fileFormat = QStringLiteral("png_pipe");
        onlyImg.tracks.clear();
        onlyImg.tracks.append(img);
        onlyImg.selectedAudioId = 0;
        QVERIFY(!classifyEligibility(onlyImg).eligible);

        // Unknown track type is ambiguous -> reject
        ObservationSnapshot unk = makeLocalFlacSnapshot();
        TrackFact dataTrack;
        dataTrack.id = 9;
        dataTrack.type = QStringLiteral("data");
        unk.tracks.append(dataTrack);
        QCOMPARE(classifyEligibility(unk).reason, EligibilityReason::UnknownTrackType);
    }

    void eligibilityRejectsNetworkLiveAndUnresolved()
    {
        ObservationSnapshot net = makeLocalFlacSnapshot(QStringLiteral("https://example.com/song.flac"));
        net.pathIsLocalFile = false;
        QCOMPARE(classifyEligibility(net).reason, EligibilityReason::NonLocalPath);

        ObservationSnapshot viaNet = makeLocalFlacSnapshot();
        viaNet.viaNetwork = true;
        QCOMPARE(classifyEligibility(viaNet).reason, EligibilityReason::NetworkStream);

        ObservationSnapshot unkNet = makeLocalFlacSnapshot();
        unkNet.viaNetwork.reset();
        QCOMPARE(classifyEligibility(unkNet).reason, EligibilityReason::UnresolvedNetworkFlag);

        ObservationSnapshot live = makeLocalFlacSnapshot();
        live.seekable = false;
        QCOMPARE(classifyEligibility(live).reason, EligibilityReason::LiveOrUnseekable);

        ObservationSnapshot partial = makeLocalFlacSnapshot();
        partial.partiallySeekable = true;
        QCOMPARE(classifyEligibility(partial).reason, EligibilityReason::PartiallySeekable);

        ObservationSnapshot unkSeek = makeLocalFlacSnapshot();
        unkSeek.seekable.reset();
        QCOMPARE(classifyEligibility(unkSeek).reason, EligibilityReason::UnresolvedSeekableFlag);

        ObservationSnapshot loading = makeLocalFlacSnapshot();
        loading.fileLoaded = false;
        QCOMPARE(classifyEligibility(loading).reason, EligibilityReason::NotLoaded);

        ObservationSnapshot idle = makeLocalFlacSnapshot();
        idle.idleActive = true;
        QCOMPARE(classifyEligibility(idle).reason, EligibilityReason::Idle);

        ObservationSnapshot failed = makeLocalFlacSnapshot();
        failed.fileLoadFailed = true;
        QCOMPARE(classifyEligibility(failed).reason, EligibilityReason::LoadFailed);

        ObservationSnapshot noAid = makeLocalFlacSnapshot();
        noAid.selectedAudioId = 0;
        QCOMPARE(classifyEligibility(noAid).reason, EligibilityReason::NoSelectedAudioTrack);

        ObservationSnapshot stdinPipe = makeLocalFlacSnapshot(QStringLiteral("-"));
        QVERIFY(!isLocalMediaPath(stdinPipe.path));
        QVERIFY(!isLocalMediaPath(QStringLiteral("/dev/fd/0")));
        QVERIFY(!isLocalMediaPath(QStringLiteral("ytdl://abc")));
    }

    void flacStreamInfoParsing()
    {
        auto h16 = parseFlacStreamInfo(makeSyntheticFlacHeader(44100, 2, 16));
        QVERIFY(h16.valid);
        QCOMPARE(h16.sampleRate, 44100);
        QCOMPARE(h16.channels, 2);
        QCOMPARE(h16.bitsPerSample, 16);

        auto h20 = parseFlacStreamInfo(makeSyntheticFlacHeader(48000, 6, 20));
        QVERIFY(h20.valid);
        QCOMPARE(h20.bitsPerSample, 20);
        QCOMPARE(h20.channels, 6);

        auto h24Id3 = parseFlacStreamInfo(makeSyntheticFlacHeader(96000, 2, 24, 128));
        QVERIFY(h24Id3.valid);
        QCOMPARE(h24Id3.sampleRate, 96000);
        QCOMPARE(h24Id3.bitsPerSample, 24);

        auto h32 = parseFlacStreamInfo(makeSyntheticFlacHeader(192000, 2, 32));
        QVERIFY(h32.valid);
        QCOMPARE(h32.bitsPerSample, 32);

        // Corrupt / truncated headers rejected
        QVERIFY(!parseFlacStreamInfo(QByteArray("RIFF0000WAVE")).valid);
        QVERIFY(!parseFlacStreamInfo(QByteArray("fLaC")).valid);
        QByteArray wrongType = makeSyntheticFlacHeader(44100, 2, 16);
        wrongType[4] = char(0x04); // VORBIS_COMMENT instead of STREAMINFO
        QVERIFY(!parseFlacStreamInfo(wrongType).valid);

        // File reader test with ID3v2 prefix
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const QString flacPath = dir.filePath(QStringLiteral("test24.flac"));
        QFile f(flacPath);
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write(makeSyntheticFlacHeader(96000, 2, 24, 64));
        f.close();
        auto fromFile = readFlacStreamInfoFromFile(flacPath);
        QVERIFY(fromFile.valid);
        QCOMPARE(fromFile.bitsPerSample, 24);
        QCOMPARE(fromFile.sampleRate, 96000);
    }

    void precisionRulesNeverInferFromContainerFloatOrLossy()
    {
        // 24-bit FLAC unpacked by mpv into s32 WITHOUT verified STREAMINFO -> omit source bit depth!
        ObservationSnapshot s = makeLocalFlacSnapshot(QStringLiteral("/music/hi.flac"), 96000, 2, QStringLiteral("s32"), 2);
        auto vmUnverified = buildViewModel(s);
        const QString srcUnverified = findStage(vmUnverified, QStringLiteral("source")).value(QStringLiteral("primary")).toString();
        QVERIFY(srcUnverified.contains(QStringLiteral("FLAC")));
        QVERIFY(srcUnverified.contains(QStringLiteral("96 kHz")));
        QVERIFY(!srcUnverified.contains(QStringLiteral("bit")));
        const QVariantMap decUnverified = findStage(vmUnverified, QStringLiteral("decoder"));
        QVERIFY(decUnverified.value(QStringLiteral("primary")).toString().contains(QStringLiteral("32-bit int PCM")));
        QVERIFY(decUnverified.value(QStringLiteral("secondary")).toString().contains(QStringLiteral("unknown"), Qt::CaseInsensitive));

        // Now apply matching verified STREAMINFO 24-bit -> source shows 24-bit, decoder notes unpacking
        QVERIFY(s.applyVerifiedSourcePrecision(2, 1, QStringLiteral("/music/hi.flac"), 24, false, 96000, 2));
        auto vmVerified = buildViewModel(s);
        QVERIFY(findStage(vmVerified, QStringLiteral("source")).value(QStringLiteral("primary")).toString().contains(QStringLiteral("24-bit")));
        QCOMPARE(vmVerified.value(QStringLiteral("badgeSpec")).toString(), QStringLiteral("24 / 96"));
        QVERIFY(findStage(vmVerified, QStringLiteral("decoder")).value(QStringLiteral("secondary")).toString().contains(QStringLiteral("24-bit source")));

        // Lossy Opus -> NEVER reports source bit depth; bitrate kept distinct
        ObservationSnapshot opus = makeLocalFlacSnapshot(QStringLiteral("/music/track.opus"), 48000, 2, QStringLiteral("floatp"), 3);
        opus.fileFormat = QStringLiteral("ogg");
        opus.audioCodecName = QStringLiteral("opus");
        opus.audioBitrateKbps = 128;
        opus.tracks[0].codec = QStringLiteral("opus");
        opus.verifiedSourceBitDepth = 16; // must still be ignored for lossy!
        opus.verifiedSourceGen = 3;
        opus.verifiedSourceStreamId = 1;
        opus.verifiedSourcePath = opus.path;
        auto vmOpus = buildViewModel(opus);
        const QVariantMap srcOpus = findStage(vmOpus, QStringLiteral("source"));
        QVERIFY(!srcOpus.value(QStringLiteral("primary")).toString().contains(QStringLiteral("bit")));
        QVERIFY(srcOpus.value(QStringLiteral("secondary")).toString().contains(QStringLiteral("128 kbps")));
        QCOMPARE(vmOpus.value(QStringLiteral("badgeSpec")).toString(), QStringLiteral("48 kHz"));

        // Explicit PCM codec names report exact precision; pcm_bluray does not
        QCOMPARE(explicitPcmCodecPrecision(QStringLiteral("pcm_s24le")).bits, 24);
        QCOMPARE(explicitPcmCodecPrecision(QStringLiteral("pcm_s24le")).isFloat, false);
        QCOMPARE(explicitPcmCodecPrecision(QStringLiteral("pcm_f32le")).bits, 32);
        QCOMPARE(explicitPcmCodecPrecision(QStringLiteral("pcm_f32le")).isFloat, true);
        QCOMPARE(explicitPcmCodecPrecision(QStringLiteral("pcm_bluray")).bits, 0);
        QCOMPARE(explicitPcmCodecPrecision(QStringLiteral("pcm_dvd")).bits, 0);
    }

    void staleCallbackRejectionIncludingSamePath()
    {
        const QString samePath = QStringLiteral("/music/repeat.flac");
        ObservationSnapshot s = makeLocalFlacSnapshot(samePath, 44100, 2, QStringLiteral("s16"), 10);

        // Stale generation with identical path -> rejected
        QVERIFY(!s.applyVerifiedSourcePrecision(9, 1, samePath, 24, false, 44100, 2));
        QCOMPARE(s.verifiedSourceBitDepth, 0);

        // Wrong stream ID with identical generation & path -> rejected
        QVERIFY(!s.applyVerifiedSourcePrecision(10, 2, samePath, 24, false, 44100, 2));
        QCOMPARE(s.verifiedSourceBitDepth, 0);

        // Wrong path -> rejected
        QVERIFY(!s.applyVerifiedSourcePrecision(10, 1, QStringLiteral("/music/other.flac"), 24, false, 44100, 2));

        // Sample rate mismatch against demux -> rejected
        QVERIFY(!s.applyVerifiedSourcePrecision(10, 1, samePath, 24, false, 96000, 2));

        // Matching generation, stream, path, rate -> accepted
        QVERIFY(s.applyVerifiedSourcePrecision(10, 1, samePath, 16, false, 44100, 2));
        QCOMPARE(s.verifiedSourceBitDepth, 16);

        // Reset for next load (same path, gen 11) clears verified precision and output fields
        s.resetForNewLoad(11);
        QCOMPARE(s.verifiedSourceBitDepth, 0);
        QVERIFY(!s.output.valid);
        QVERIFY(s.currentAo.isEmpty());
        QVERIFY(!s.fileLoaded);
        QVERIFY(!classifyEligibility(s).eligible);

        // Stale fields manually present with old gen are ignored by resolveSourcePrecision
        ObservationSnapshot s2 = makeLocalFlacSnapshot(samePath, 44100, 2, QStringLiteral("s16"), 12);
        s2.verifiedSourceBitDepth = 24;
        s2.verifiedSourceGen = 11; // stale!
        s2.verifiedSourceStreamId = 1;
        s2.verifiedSourcePath = samePath;
        QCOMPARE(resolveSourcePrecision(s2, s2.tracks[0]).bits, 0);
    }

    void statusMappingAndDisplayContract()
    {
        // Fixture from spec: 44.1 kHz decoded -> 48 kHz PipeWire output
        ObservationSnapshot s = makeLocalFlacSnapshot(QStringLiteral("/music/alag.flac"), 44100, 2, QStringLiteral("s16"), 5);
        s.output.sampleRate = 48000;
        s.currentAo = QStringLiteral("pipewire");
        s.applyVerifiedSourcePrecision(5, 1, s.path, 16, false, 44100, 2);

        QVariantMap vm = buildViewModel(s);
        QCOMPARE(vm.value(QStringLiteral("statusCode")).toString(), QStringLiteral("rate-changed"));
        QCOMPARE(vm.value(QStringLiteral("statusLabel")).toString(), QStringLiteral("Rate changed"));
        QVERIFY(vm.value(QStringLiteral("statusDetail")).toString().contains(QStringLiteral("44.1 kHz")));
        QVERIFY(vm.value(QStringLiteral("statusDetail")).toString().contains(QStringLiteral("48 kHz")));
        QCOMPARE(vm.value(QStringLiteral("summaryText")).toString(),
                 QStringLiteral("Rayhum sends 48 kHz audio to PipeWire."));
        QVERIFY(findStage(vm, QStringLiteral("source")).value(QStringLiteral("secondary")).toString().contains(QStringLiteral("787 kbps")));
        QCOMPARE(vm.value(QStringLiteral("badgeFormat")).toString(), QStringLiteral("FLAC"));
        QCOMPARE(vm.value(QStringLiteral("badgeSpec")).toString(), QStringLiteral("16 / 44.1"));

        // Same rate: must say "Same rate", NEVER "Bit-Perfect"
        s.output.sampleRate = 44100;
        vm = buildViewModel(s);
        QCOMPARE(vm.value(QStringLiteral("statusCode")).toString(), QStringLiteral("same-rate"));
        QCOMPARE(vm.value(QStringLiteral("statusLabel")).toString(), QStringLiteral("Same rate"));
        QVERIFY(!vm.value(QStringLiteral("statusLabel")).toString().contains(QStringLiteral("Bit-Perfect"), Qt::CaseInsensitive));

        // Audio reconfig clears output -> "Checking", then "Unknown" on timeout
        s.clearOutputFields();
        vm = buildViewModel(s);
        QCOMPARE(vm.value(QStringLiteral("statusCode")).toString(), QStringLiteral("checking"));
        QCOMPARE(vm.value(QStringLiteral("statusLabel")).toString(), QStringLiteral("Checking"));

        s.outputCheckTimedOut = true;
        vm = buildViewModel(s);
        QCOMPARE(vm.value(QStringLiteral("statusCode")).toString(), QStringLiteral("unknown"));
        QCOMPARE(vm.value(QStringLiteral("statusLabel")).toString(), QStringLiteral("Unknown"));

        // Processing & Hardware honesty checks
        s.replayGainMode = QStringLiteral("track");
        s.speed = 1.25;
        s.pitchCorrectionKnown = true;
        s.pitchCorrection = true;
        s.volume = 72.0;
        s.filters = {{QStringLiteral("lavfi"), QStringLiteral("eq"), true},
                     {QStringLiteral("lavfi"), QStringLiteral("bypassed"), false}};
        s.audioDevicePref = QStringLiteral("pipewire/alsa_out");
        s.deviceList = {{QStringLiteral("pipewire/alsa_out"), QStringLiteral("USB DAC Pro")}};
        vm = buildViewModel(s);

        const QVariantMap proc = findStage(vm, QStringLiteral("processing"));
        QVERIFY(proc.value(QStringLiteral("primary")).toString().contains(QStringLiteral("configured")));
        QVERIFY(proc.value(QStringLiteral("primary")).toString().contains(QStringLiteral("eq")));
        QVERIFY(!proc.value(QStringLiteral("primary")).toString().contains(QStringLiteral("bypassed")));
        QVERIFY(proc.value(QStringLiteral("primary")).toString().contains(QStringLiteral("1.25")));
        QVERIFY(proc.value(QStringLiteral("primary")).toString().contains(QStringLiteral("72%")));
        QVERIFY(proc.value(QStringLiteral("secondary")).toString().contains(QStringLiteral("does not prove")));

        const QVariantMap hw = findStage(vm, QStringLiteral("hardware"));
        QVERIFY(hw.value(QStringLiteral("primary")).toString().contains(QStringLiteral("unknown"), Qt::CaseInsensitive));
        QVERIFY(hw.value(QStringLiteral("secondary")).toString().contains(QStringLiteral("Preference: USB DAC Pro")));

        // Missing sample rate falls back to empty badgeSpec so compact existing badge is preserved
        ObservationSnapshot minimal = makeLocalFlacSnapshot();
        minimal.tracks[0].demuxSampleRate = 0;
        minimal.decoder.valid = false;
        minimal.clearOutputFields();
        minimal.outputCheckTimedOut = true;
        QCOMPARE(buildViewModel(minimal).value(QStringLiteral("badgeSpec")).toString(), QString());
        QCOMPARE(buildViewModel(minimal).value(QStringLiteral("badgeBitrate")).toString(), QStringLiteral("787 kbps"));
    }

    void plainEnglishModalFieldsStayHonest()
    {
        // 24-bit / 96 kHz FLAC unpacked into s32, sent to PipeWire at 96 kHz, volume 41%
        ObservationSnapshot hi = makeLocalFlacSnapshot(QStringLiteral("/music/djo.flac"), 96000, 2, QStringLiteral("s32"), 20);
        hi.audioBitrateKbps = 2526;
        hi.volume = 41.0;
        QVERIFY(hi.applyVerifiedSourcePrecision(20, 1, hi.path, 24, false, 96000, 2));

        const QVariantMap vmHi = buildViewModel(hi);
        QCOMPARE(vmHi.value(QStringLiteral("qualityTag")).toString(), QStringLiteral("FLAC lossless"));
        QCOMPARE(vmHi.value(QStringLiteral("headline")).toString(), QStringLiteral("24-bit / 96 kHz"));
        QVERIFY(vmHi.value(QStringLiteral("headlineSub")).toString().contains(QStringLiteral("PipeWire")));
        QVERIFY(vmHi.value(QStringLiteral("headlineSub")).toString().contains(QStringLiteral("96 kHz")));
        QVERIFY(vmHi.value(QStringLiteral("footerHint")).toString().contains(QStringLiteral("96 kHz")));
        QVERIFY(vmHi.value(QStringLiteral("footerHint")).toString().contains(QStringLiteral("PipeWire")));
        QVERIFY(!vmHi.value(QStringLiteral("footerHint")).toString().contains(QStringLiteral("Bit-Perfect"), Qt::CaseInsensitive));

        const QVariantMap src = findStage(vmHi, QStringLiteral("source"));
        QCOMPARE(src.value(QStringLiteral("plainTitle")).toString(), QStringLiteral("Song file"));
        QCOMPARE(src.value(QStringLiteral("rightValue")).toString(), QStringLiteral("2526 kbps"));
        QCOMPARE(src.value(QStringLiteral("verified")).toBool(), true);
        QCOMPARE(src.value(QStringLiteral("state")).toString(), QStringLiteral("ok"));
        QVERIFY(src.value(QStringLiteral("plainLine")).toString().contains(QStringLiteral("24-bit / 96 kHz")));
        QVERIFY(src.value(QStringLiteral("plainNote")).toString().contains(QStringLiteral("intact")));
        QVERIFY(!src.value(QStringLiteral("plainNote")).toString().contains(QChar(0x2014)));

        const QVariantMap dec = findStage(vmHi, QStringLiteral("decoder"));
        QCOMPARE(dec.value(QStringLiteral("plainTitle")).toString(), QStringLiteral("Decoding"));
        QCOMPARE(dec.value(QStringLiteral("rightValue")).toString(), QStringLiteral("96 kHz"));
        QCOMPARE(dec.value(QStringLiteral("verified")).toBool(), true);
        QVERIFY(dec.value(QStringLiteral("plainNote")).toString().contains(QStringLiteral("24-bit")));
        QVERIFY(dec.value(QStringLiteral("plainNote")).toString().contains(QStringLiteral("32-bit container")));
        QVERIFY(!dec.value(QStringLiteral("plainNote")).toString().contains(QChar(0x2014)));

        const QVariantMap proc = findStage(vmHi, QStringLiteral("processing"));
        QCOMPARE(proc.value(QStringLiteral("plainTitle")).toString(), QStringLiteral("Adjustments"));
        QCOMPARE(proc.value(QStringLiteral("rightValue")).toString(), QStringLiteral("41% volume"));
        QVERIFY(proc.value(QStringLiteral("plainLine")).toString().contains(QStringLiteral("Normal speed")));
        QVERIFY(proc.value(QStringLiteral("plainLine")).toString().contains(QStringLiteral("ReplayGain off")));

        const QVariantMap out = findStage(vmHi, QStringLiteral("output"));
        QCOMPARE(out.value(QStringLiteral("plainTitle")).toString(), QStringLiteral("Sent to system"));
        QCOMPARE(out.value(QStringLiteral("rightValue")).toString(), QStringLiteral("PipeWire"));
        QCOMPARE(out.value(QStringLiteral("verified")).toBool(), true);
        QCOMPARE(out.value(QStringLiteral("state")).toString(), QStringLiteral("ok"));

        const QVariantMap hw = findStage(vmHi, QStringLiteral("hardware"));
        QCOMPARE(hw.value(QStringLiteral("plainTitle")).toString(), QStringLiteral("Your headphones & speakers"));
        QCOMPARE(hw.value(QStringLiteral("rightValue")).toString(), QStringLiteral("Unknown"));
        QCOMPARE(hw.value(QStringLiteral("verified")).toBool(), false);
        QCOMPARE(hw.value(QStringLiteral("state")).toString(), QStringLiteral("unknown"));

        // Lossy Opus with ReplayGain configured and sample-rate change
        ObservationSnapshot opus = makeLocalFlacSnapshot(QStringLiteral("/music/mix.opus"), 48000, 2, QStringLiteral("floatp"), 21);
        opus.fileFormat = QStringLiteral("ogg");
        opus.audioCodecName = QStringLiteral("opus");
        opus.audioBitrateKbps = 160;
        opus.tracks[0].codec = QStringLiteral("opus");
        opus.output.sampleRate = 44100;
        opus.replayGainMode = QStringLiteral("album");
        opus.muted = true;
        const QVariantMap vmOpus = buildViewModel(opus);

        QCOMPARE(vmOpus.value(QStringLiteral("qualityTag")).toString(), QStringLiteral("OPUS compressed"));
        QCOMPARE(vmOpus.value(QStringLiteral("headline")).toString(), QStringLiteral("48 kHz"));
        QVERIFY(!vmOpus.value(QStringLiteral("headline")).toString().contains(QStringLiteral("bit")));
        QVERIFY(findStage(vmOpus, QStringLiteral("source")).value(QStringLiteral("plainNote")).toString().contains(QStringLiteral("Compressed")));
        QCOMPARE(findStage(vmOpus, QStringLiteral("processing")).value(QStringLiteral("rightValue")).toString(), QStringLiteral("Muted"));
        QVERIFY(findStage(vmOpus, QStringLiteral("processing")).value(QStringLiteral("plainNote")).toString().contains(QStringLiteral("does not confirm")));
        QCOMPARE(findStage(vmOpus, QStringLiteral("output")).value(QStringLiteral("state")).toString(), QStringLiteral("changed"));
        QVERIFY(findStage(vmOpus, QStringLiteral("output")).value(QStringLiteral("plainNote")).toString().contains(QStringLiteral("48 kHz")));
        QVERIFY(findStage(vmOpus, QStringLiteral("output")).value(QStringLiteral("plainNote")).toString().contains(QStringLiteral("44.1 kHz")));
    }
};

QTEST_GUILESS_MAIN(TestAudioSignalPath)
#include "test_audio_signal_path.moc"
