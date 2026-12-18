// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QByteArray>
#include <QString>
#include <QVariantMap>
#include <QVector>
#include <cstdint>
#include <optional>

namespace Rayhum::SignalPath {

struct TrackFact {
    int id = 0;
    QString type; // "audio" | "video" | "sub"
    bool selected = false;
    bool external = false;
    bool albumArt = false; // mpv track-list "albumart" (confirmed attached art only)
    bool image = false;    // mpv track-list "image" (NOT promoted to albumArt)
    QString codec;
    QString codecDesc;
    QString formatName;    // mpv track-list "format-name"
    int demuxSampleRate = 0;
    int demuxChannelCount = 0;
    QString demuxChannels;
    qint64 demuxBitrate = 0;
    int ffIndex = -1;

    bool operator==(const TrackFact &o) const = default;
};

struct AudioParamsFact {
    bool valid = false;
    int sampleRate = 0;
    int channelCount = 0;
    QString channels;
    QString hrChannels;
    QString format; // e.g., "s16", "s32", "floatp", "float", "doublep", "u8"

    bool operator==(const AudioParamsFact &o) const = default;
};

struct FilterFact {
    QString name;
    QString label;
    bool enabled = true;

    bool operator==(const FilterFact &o) const = default;
};

struct DeviceFact {
    QString name;
    QString description;

    bool operator==(const DeviceFact &o) const = default;
};

struct FlacStreamInfo {
    bool valid = false;
    int sampleRate = 0;
    int channels = 0;
    int bitsPerSample = 0;
};

struct SourcePrecision {
    int bits = 0; // 0 = unknown / omitted
    bool isFloat = false;
};

enum class EligibilityReason {
    Eligible,
    Idle,
    NotLoaded,
    LoadFailed,
    TracksUnknown,
    PathUnknown,
    NonLocalPath,
    NetworkStream,
    UnresolvedNetworkFlag,
    LiveOrUnseekable,
    PartiallySeekable,
    UnresolvedSeekableFlag,
    HasVideoOrImageStream,
    UnknownTrackType,
    NoAudioTrack,
    NoSelectedAudioTrack,
};

struct EligibilityResult {
    bool eligible = false;
    EligibilityReason reason = EligibilityReason::Idle;
    int selectedAudioIndex = -1; // index into ObservationSnapshot::tracks
};

struct ObservationSnapshot {
    uint64_t loadGeneration = 0;
    bool idleActive = true;
    bool fileLoaded = false;
    bool fileLoadFailed = false;
    bool tracksKnown = false;
    bool pathKnown = false;
    bool pathIsLocalFile = false;
    QString path;
    QString fileFormat;
    std::optional<bool> viaNetwork;
    std::optional<bool> seekable;
    std::optional<bool> partiallySeekable;
    double durationSec = 0.0;

    int selectedAudioId = 0;
    int selectedVideoId = 0;
    QVector<TrackFact> tracks;

    QString audioCodecName;
    int audioBitrateKbps = 0;

    // Async native FLAC STREAMINFO precision correlated with (loadGeneration, selectedAudioId, path).
    int verifiedSourceBitDepth = 0;
    bool verifiedSourceIsFloat = false;
    uint64_t verifiedSourceGen = 0;
    int verifiedSourceStreamId = 0;
    QString verifiedSourcePath;

    // Decoder output (mpv "audio-params").
    AudioParamsFact decoder;

    // Processing (read-only observations; preference != applied proof).
    double speed = 1.0;
    double volume = 100.0;
    bool muted = false;
    QString replayGainMode; // "no" | "track" | "album" | "" (unknown)
    bool pitchCorrectionKnown = false;
    bool pitchCorrection = false;
    bool filtersKnown = false;
    QVector<FilterFact> filters;

    // Player output (mpv "audio-out-params" and "current-ao").
    AudioParamsFact output;
    QString currentAo;

    // Hardware preference / inventory (neither proves active endpoint or rate).
    QString audioDevicePref;
    QVector<DeviceFact> deviceList;

    // True once the brief "Checking" window after load or audio-reconfig expires.
    bool outputCheckTimedOut = false;

    void resetForNewLoad(uint64_t nextGen);
    void clearOutputFields();
    void clearVerifiedSourcePrecision();
    bool applyVerifiedSourcePrecision(uint64_t gen, int streamId, const QString &itemPath,
                                      int bits, bool isFloat,
                                      int probedSampleRate = 0, int probedChannels = 0);
};

bool isLocalMediaPath(const QString &path);
bool isLossyCodec(const QString &codec);
QString prettyCodecShort(const QString &codec, const QString &fallbackPath = QString());
SourcePrecision explicitPcmCodecPrecision(const QString &codec);
SourcePrecision resolveSourcePrecision(const ObservationSnapshot &snapshot, const TrackFact &audioTrack);

// Pure RFC 9639 §8.2 native FLAC STREAMINFO reader (skips optional leading ID3v2 tags, capped).
FlacStreamInfo parseFlacStreamInfo(const QByteArray &data);
FlacStreamInfo readFlacStreamInfoFromFile(const QString &localPath);

QString formatSampleRateHz(int hz, bool withUnit = true);
QString formatChannelLayout(const QString &hrChannels, const QString &channels, int channelCount);
QString formatPcmSampleFormat(const QString &mpvFormat);
QString formatBackendName(const QString &currentAo);
QString formatSpeed(double speed);
QString eligibilityReasonKey(EligibilityReason reason);

EligibilityResult classifyEligibility(const ObservationSnapshot &snapshot);
QVariantMap buildViewModel(const ObservationSnapshot &snapshot);

// Helper to parse QVariant representations of mpv node properties into owned facts.
AudioParamsFact parseAudioParamsVariant(const QVariant &value);
QVector<FilterFact> parseFiltersVariant(const QVariant &value);
QVector<DeviceFact> parseDeviceListVariant(const QVariant &value);

} // namespace Rayhum::SignalPath
