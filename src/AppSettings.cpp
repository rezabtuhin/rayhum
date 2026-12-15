#include "AppSettings.h"

#include <QColor>
#include <QGuiApplication>
#include <QPalette>
#include <QStyleHints>

AppSettings::AppSettings(QObject *parent)
    : QObject(parent)
    , m_settings(QStringLiteral("Rayhum"), QStringLiteral("Rayhum"))
    , m_systemIsDark(detectSystemDark())
{
    if (auto *hints = QGuiApplication::styleHints()) {
        connect(hints, &QStyleHints::colorSchemeChanged, this, [this](Qt::ColorScheme) {
            const bool nowDark = detectSystemDark();
            if (m_systemIsDark != nowDark) {
                m_systemIsDark = nowDark;
                emit themeChanged();
            }
        });
    }
}

bool AppSettings::detectSystemDark()
{
    if (auto *hints = QGuiApplication::styleHints()) {
        const Qt::ColorScheme scheme = hints->colorScheme();
        if (scheme == Qt::ColorScheme::Dark) return true;
        if (scheme == Qt::ColorScheme::Light) return false;
    }
    if (qGuiApp) {
        const QColor winBg = qGuiApp->palette().color(QPalette::Window);
        return winBg.lightness() < 128;
    }
    return true;
}

QString AppSettings::qualityProfile() const { return m_settings.value(QStringLiteral("video/qualityProfile"), QStringLiteral("high-quality")).toString(); }
void AppSettings::setQualityProfile(const QString &v) { if (qualityProfile() != v) { m_settings.setValue(QStringLiteral("video/qualityProfile"), v); emit settingsChanged(); } }

QString AppSettings::hwdec() const { return m_settings.value(QStringLiteral("video/hwdec"), QStringLiteral("auto-safe")).toString(); }
void AppSettings::setHwdec(const QString &v) { if (hwdec() != v) { m_settings.setValue(QStringLiteral("video/hwdec"), v); emit settingsChanged(); } }

QString AppSettings::toneMapping() const { return m_settings.value(QStringLiteral("video/toneMapping"), QStringLiteral("auto")).toString(); }
void AppSettings::setToneMapping(const QString &v) { if (toneMapping() != v) { m_settings.setValue(QStringLiteral("video/toneMapping"), v); emit settingsChanged(); } }

bool AppSettings::deband() const { return m_settings.value(QStringLiteral("video/deband"), false).toBool(); }
void AppSettings::setDeband(bool v) { if (deband() != v) { m_settings.setValue(QStringLiteral("video/deband"), v); emit settingsChanged(); } }

bool AppSettings::pitchCorrection() const { return m_settings.value(QStringLiteral("audio/pitchCorrection"), true).toBool(); }
void AppSettings::setPitchCorrection(bool v) { if (pitchCorrection() != v) { m_settings.setValue(QStringLiteral("audio/pitchCorrection"), v); emit settingsChanged(); } }

QString AppSettings::replayGain() const { return m_settings.value(QStringLiteral("audio/replayGain"), QStringLiteral("no")).toString(); }
void AppSettings::setReplayGain(const QString &v) { if (replayGain() != v) { m_settings.setValue(QStringLiteral("audio/replayGain"), v); emit settingsChanged(); } }

QString AppSettings::preferredAudioLang() const { return m_settings.value(QStringLiteral("audio/lang"), QStringLiteral("en,eng")).toString(); }
void AppSettings::setPreferredAudioLang(const QString &v) { if (preferredAudioLang() != v) { m_settings.setValue(QStringLiteral("audio/lang"), v); emit settingsChanged(); } }

QString AppSettings::preferredSubLang() const { return m_settings.value(QStringLiteral("sub/lang"), QStringLiteral("en,eng")).toString(); }
void AppSettings::setPreferredSubLang(const QString &v) { if (preferredSubLang() != v) { m_settings.setValue(QStringLiteral("sub/lang"), v); emit settingsChanged(); } }

QString AppSettings::subFont() const { return m_settings.value(QStringLiteral("sub/font"), QStringLiteral("Inter")).toString(); }
void AppSettings::setSubFont(const QString &v) { if (subFont() != v) { m_settings.setValue(QStringLiteral("sub/font"), v); emit settingsChanged(); } }

double AppSettings::subFontSize() const { return m_settings.value(QStringLiteral("sub/fontSize"), 42.0).toDouble(); }
void AppSettings::setSubFontSize(double v) { if (!qFuzzyCompare(subFontSize(), v)) { m_settings.setValue(QStringLiteral("sub/fontSize"), v); emit settingsChanged(); } }

bool AppSettings::filterSdh() const { return m_settings.value(QStringLiteral("sub/filterSdh"), false).toBool(); }
void AppSettings::setFilterSdh(bool v) { if (filterSdh() != v) { m_settings.setValue(QStringLiteral("sub/filterSdh"), v); emit settingsChanged(); } }

bool AppSettings::resumePlayback() const { return m_settings.value(QStringLiteral("general/resumePlayback"), true).toBool(); }
void AppSettings::setResumePlayback(bool v) { if (resumePlayback() != v) { m_settings.setValue(QStringLiteral("general/resumePlayback"), v); emit settingsChanged(); } }

QString AppSettings::ytdlMaxRes() const { return m_settings.value(QStringLiteral("network/ytdlMaxRes"), QStringLiteral("best")).toString(); }
void AppSettings::setYtdlMaxRes(const QString &v) { if (ytdlMaxRes() != v) { m_settings.setValue(QStringLiteral("network/ytdlMaxRes"), v); emit settingsChanged(); } }

bool AppSettings::autoOpenTheater() const { return m_settings.value(QStringLiteral("general/autoOpenTheater"), true).toBool(); }
void AppSettings::setAutoOpenTheater(bool v) { if (autoOpenTheater() != v) { m_settings.setValue(QStringLiteral("general/autoOpenTheater"), v); emit settingsChanged(); } }

bool AppSettings::mediaControls() const { return m_settings.value(QStringLiteral("general/mediaControls"), true).toBool(); }
void AppSettings::setMediaControls(bool v) { if (mediaControls() != v) { m_settings.setValue(QStringLiteral("general/mediaControls"), v); emit settingsChanged(); } }

QString AppSettings::themeMode() const
{
    const QString v = m_settings.value(QStringLiteral("appearance/themeMode"), QStringLiteral("system")).toString().trimmed().toLower();
    if (v == QStringLiteral("dark") || v == QStringLiteral("light") || v == QStringLiteral("system")) {
        return v;
    }
    return QStringLiteral("system");
}

void AppSettings::setThemeMode(const QString &v)
{
    const QString norm = v.trimmed().toLower();
    const QString clean = (norm == QStringLiteral("dark") || norm == QStringLiteral("light"))
        ? norm : QStringLiteral("system");
    if (themeMode() != clean) {
        m_settings.setValue(QStringLiteral("appearance/themeMode"), clean);
        m_settings.sync();
        emit themeChanged();
    }
}

bool AppSettings::systemIsDark() const
{
    return m_systemIsDark;
}

bool AppSettings::darkTheme() const
{
    const QString mode = themeMode();
    if (mode == QStringLiteral("dark")) return true;
    if (mode == QStringLiteral("light")) return false;
    return m_systemIsDark;
}

QString AppSettings::accentColor() const
{
    const QString raw = m_settings.value(QStringLiteral("appearance/accentColor"), QString()).toString().trimmed();
    if (raw.isEmpty()) return {};
    const QColor c(raw);
    return c.isValid() ? c.name(QColor::HexRgb).toUpper() : QString();
}

void AppSettings::setAccentColor(const QString &hex)
{
    const QString trimmed = hex.trimmed();
    QString clean;
    if (!trimmed.isEmpty()) {
        const QString withHash = trimmed.startsWith(QLatin1Char('#')) ? trimmed : (QStringLiteral("#") + trimmed);
        const QColor c(withHash);
        if (!c.isValid()) return;
        clean = c.name(QColor::HexRgb).toUpper();
    }
    if (accentColor() != clean) {
        m_settings.setValue(QStringLiteral("appearance/accentColor"), clean);
        m_settings.sync();
        emit themeChanged();
    }
}

QString AppSettings::videoViewMode() const
{
    const QString v = m_settings.value(QStringLiteral("ui/videoViewMode"), QStringLiteral("grid")).toString().trimmed().toLower();
    if (v == QStringLiteral("grid") || v == QStringLiteral("list")
        || v == QStringLiteral("compact") || v == QStringLiteral("details")) {
        return v;
    }
    return QStringLiteral("grid");
}

void AppSettings::setVideoViewMode(const QString &mode)
{
    const QString v = mode.trimmed().toLower();
    const QString clean = (v == QStringLiteral("list") || v == QStringLiteral("compact") || v == QStringLiteral("details"))
        ? v : QStringLiteral("grid");
    if (videoViewMode() != clean) {
        m_settings.setValue(QStringLiteral("ui/videoViewMode"), clean);
        m_settings.sync();
        emit viewModeChanged();
    }
}

QString AppSettings::musicViewMode() const
{
    const QString v = m_settings.value(QStringLiteral("ui/musicViewMode"), QStringLiteral("details")).toString().trimmed().toLower();
    if (v == QStringLiteral("grid") || v == QStringLiteral("list")
        || v == QStringLiteral("compact") || v == QStringLiteral("details")) {
        return v;
    }
    return QStringLiteral("details");
}

void AppSettings::setMusicViewMode(const QString &mode)
{
    const QString v = mode.trimmed().toLower();
    const QString clean = (v == QStringLiteral("grid") || v == QStringLiteral("list") || v == QStringLiteral("compact"))
        ? v : QStringLiteral("details");
    if (musicViewMode() != clean) {
        m_settings.setValue(QStringLiteral("ui/musicViewMode"), clean);
        m_settings.sync();
        emit viewModeChanged();
    }
}

QString AppSettings::videosTab() const
{
    const QString v = m_settings.value(QStringLiteral("ui/videosTab"), QStringLiteral("folders")).toString().trimmed().toLower();
    return (v == QStringLiteral("all")) ? v : QStringLiteral("folders");
}

void AppSettings::setVideosTab(const QString &tab)
{
    const QString v = tab.trimmed().toLower();
    const QString clean = (v == QStringLiteral("all")) ? v : QStringLiteral("folders");
    if (videosTab() != clean) {
        m_settings.setValue(QStringLiteral("ui/videosTab"), clean);
        m_settings.sync();
        emit viewModeChanged();
    }
}

QString AppSettings::musicTab() const
{
    const QString v = m_settings.value(QStringLiteral("ui/musicTab"), QStringLiteral("songs")).toString().trimmed().toLower();
    if (v == QStringLiteral("albums") || v == QStringLiteral("artists")) {
        return v;
    }
    return QStringLiteral("songs");
}

void AppSettings::setMusicTab(const QString &tab)
{
    const QString v = tab.trimmed().toLower();
    const QString clean = (v == QStringLiteral("albums") || v == QStringLiteral("artists"))
        ? v : QStringLiteral("songs");
    if (musicTab() != clean) {
        m_settings.setValue(QStringLiteral("ui/musicTab"), clean);
        m_settings.sync();
        emit viewModeChanged();
    }
}

QString AppSettings::videoSort() const
{
    const QString v = m_settings.value(QStringLiteral("ui/videoSort"), QStringLiteral("title")).toString().trimmed().toLower();
    if (v == QStringLiteral("recent") || v == QStringLiteral("duration")
        || v == QStringLiteral("size") || v == QStringLiteral("resolution")) {
        return v;
    }
    return QStringLiteral("title");
}

void AppSettings::setVideoSort(const QString &sort)
{
    const QString v = sort.trimmed().toLower();
    const QString clean = (v == QStringLiteral("recent") || v == QStringLiteral("duration")
        || v == QStringLiteral("size") || v == QStringLiteral("resolution"))
        ? v : QStringLiteral("title");
    if (videoSort() != clean) {
        m_settings.setValue(QStringLiteral("ui/videoSort"), clean);
        m_settings.sync();
        emit viewModeChanged();
    }
}

bool AppSettings::videoSortAsc() const
{
    return m_settings.value(QStringLiteral("ui/videoSortAsc"), true).toBool();
}

void AppSettings::setVideoSortAsc(bool asc)
{
    if (videoSortAsc() != asc) {
        m_settings.setValue(QStringLiteral("ui/videoSortAsc"), asc);
        m_settings.sync();
        emit viewModeChanged();
    }
}

QString AppSettings::musicSort() const
{
    const QString v = m_settings.value(QStringLiteral("ui/musicSort"), QStringLiteral("title")).toString().trimmed().toLower();
    if (v == QStringLiteral("artist") || v == QStringLiteral("album")
        || v == QStringLiteral("plays") || v == QStringLiteral("duration") || v == QStringLiteral("recent")) {
        return v;
    }
    return QStringLiteral("title");
}

void AppSettings::setMusicSort(const QString &sort)
{
    const QString v = sort.trimmed().toLower();
    const QString clean = (v == QStringLiteral("artist") || v == QStringLiteral("album")
        || v == QStringLiteral("plays") || v == QStringLiteral("duration") || v == QStringLiteral("recent"))
        ? v : QStringLiteral("title");
    if (musicSort() != clean) {
        m_settings.setValue(QStringLiteral("ui/musicSort"), clean);
        m_settings.sync();
        emit viewModeChanged();
    }
}

bool AppSettings::musicSortAsc() const
{
    return m_settings.value(QStringLiteral("ui/musicSortAsc"), true).toBool();
}

void AppSettings::setMusicSortAsc(bool asc)
{
    if (musicSortAsc() != asc) {
        m_settings.setValue(QStringLiteral("ui/musicSortAsc"), asc);
        m_settings.sync();
        emit viewModeChanged();
    }
}

QString AppSettings::lastFileBrowseDir() const
{
    return m_settings.value(QStringLiteral("ui/lastFileBrowseDir"), QString()).toString().trimmed();
}

void AppSettings::setLastFileBrowseDir(const QString &dir)
{
    const QString clean = dir.trimmed();
    if (lastFileBrowseDir() != clean) {
        m_settings.setValue(QStringLiteral("ui/lastFileBrowseDir"), clean);
        m_settings.sync();
        emit viewModeChanged();
    }
}

QString AppSettings::lastFolderBrowseDir() const
{
    return m_settings.value(QStringLiteral("ui/lastFolderBrowseDir"), QString()).toString().trimmed();
}

void AppSettings::setLastFolderBrowseDir(const QString &dir)
{
    const QString clean = dir.trimmed();
    if (lastFolderBrowseDir() != clean) {
        m_settings.setValue(QStringLiteral("ui/lastFolderBrowseDir"), clean);
        m_settings.sync();
        emit viewModeChanged();
    }
}

QString AppSettings::lastScreenshotDir() const
{
    return m_settings.value(QStringLiteral("ui/lastScreenshotDir"), QString()).toString().trimmed();
}

void AppSettings::setLastScreenshotDir(const QString &dir)
{
    const QString clean = dir.trimmed();
    if (lastScreenshotDir() != clean) {
        m_settings.setValue(QStringLiteral("ui/lastScreenshotDir"), clean);
        m_settings.sync();
        emit viewModeChanged();
    }
}

QString AppSettings::screenshotFormat() const
{
    const QString v = m_settings.value(QStringLiteral("ui/screenshotFormat"), QStringLiteral("png")).toString().trimmed().toLower();
    if (v == QStringLiteral("jpg") || v == QStringLiteral("webp")) {
        return v;
    }
    return QStringLiteral("png");
}

void AppSettings::setScreenshotFormat(const QString &fmt)
{
    const QString v = fmt.trimmed().toLower();
    const QString clean = (v == QStringLiteral("jpg") || v == QStringLiteral("webp")) ? v : QStringLiteral("png");
    if (screenshotFormat() != clean) {
        m_settings.setValue(QStringLiteral("ui/screenshotFormat"), clean);
        m_settings.sync();
        emit viewModeChanged();
    }
}

int AppSettings::windowWidth() const { return qBound(820, m_settings.value(QStringLiteral("session/windowWidth"), 1280).toInt(), 7680); }
int AppSettings::windowHeight() const { return qBound(540, m_settings.value(QStringLiteral("session/windowHeight"), 780).toInt(), 4320); }
bool AppSettings::windowMaximized() const { return m_settings.value(QStringLiteral("session/windowMaximized"), false).toBool(); }
bool AppSettings::sidebarCollapsed() const { return m_settings.value(QStringLiteral("session/sidebarCollapsed"), false).toBool(); }
double AppSettings::savedVolume() const { return qBound(0.0, m_settings.value(QStringLiteral("session/volume"), 100.0).toDouble(), 150.0); }
bool AppSettings::savedMuted() const { return m_settings.value(QStringLiteral("session/muted"), false).toBool(); }

void AppSettings::saveWindowState(int width, int height, bool maximized, bool sidebarCollapsed)
{
    if (width >= 820 && height >= 540) {
        m_settings.setValue(QStringLiteral("session/windowWidth"), width);
        m_settings.setValue(QStringLiteral("session/windowHeight"), height);
    }
    m_settings.setValue(QStringLiteral("session/windowMaximized"), maximized);
    m_settings.setValue(QStringLiteral("session/sidebarCollapsed"), sidebarCollapsed);
}

void AppSettings::saveAudioState(double volume, bool muted)
{
    m_settings.setValue(QStringLiteral("session/volume"), qBound(0.0, volume, 150.0));
    m_settings.setValue(QStringLiteral("session/muted"), muted);
}

void AppSettings::sync()
{
    m_settings.sync();
}

QVariantMap AppSettings::toVariantMap() const
{
    return {
        {QStringLiteral("qualityProfile"), qualityProfile()},
        {QStringLiteral("hwdec"), hwdec()},
        {QStringLiteral("toneMapping"), toneMapping()},
        {QStringLiteral("deband"), deband()},
        {QStringLiteral("pitchCorrection"), pitchCorrection()},
        {QStringLiteral("replayGain"), replayGain()},
        {QStringLiteral("preferredAudioLang"), preferredAudioLang()},
        {QStringLiteral("preferredSubLang"), preferredSubLang()},
        {QStringLiteral("subFont"), subFont()},
        {QStringLiteral("subFontSize"), subFontSize()},
        {QStringLiteral("filterSdh"), filterSdh()},
        {QStringLiteral("resumePlayback"), resumePlayback()},
        {QStringLiteral("ytdlMaxRes"), ytdlMaxRes()},
        {QStringLiteral("autoOpenTheater"), autoOpenTheater()},
        {QStringLiteral("mediaControls"), mediaControls()},
    };
}

void AppSettings::resetDefaults()
{
    m_settings.clear();
    emit settingsChanged();
    emit themeChanged();
    emit viewModeChanged();
}
