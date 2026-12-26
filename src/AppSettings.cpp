#include "AppSettings.h"
#include "SubtitleStyle.h"

#include <QColor>
#include <QFontDatabase>
#include <QGuiApplication>
#include <QPalette>
#include <QStyleHints>
#include <QtMath>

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

QString AppSettings::subFont() const
{
    const QString raw = m_settings.value(QStringLiteral("sub/font"), QStringLiteral("Inter")).toString().trimmed();
    return raw.isEmpty() ? QStringLiteral("Inter") : raw;
}

void AppSettings::setSubFont(const QString &v)
{
    const QString clean = v.trimmed().isEmpty() ? QStringLiteral("Inter") : v.trimmed();
    if (subFont() != clean) {
        m_settings.setValue(QStringLiteral("sub/font"), clean);
        m_settings.sync();
        emit subtitleSettingsChanged();
    }
}

int AppSettings::subSizePct() const
{
    if (m_settings.contains(QStringLiteral("sub/sizePct"))) {
        return qBound(50, m_settings.value(QStringLiteral("sub/sizePct"), 100).toInt(), 200);
    }
    if (m_settings.contains(QStringLiteral("sub/fontSize"))) {
        const double legacy = m_settings.value(QStringLiteral("sub/fontSize"), 42.0).toDouble();
        if (legacy > 0.0) {
            return qBound(50, static_cast<int>(qRound((legacy / 42.0) * 100.0)), 200);
        }
    }
    return 100;
}

void AppSettings::setSubSizePct(int v)
{
    const int clamped = qBound(50, v, 200);
    if (subSizePct() != clamped) {
        m_settings.setValue(QStringLiteral("sub/sizePct"), clamped);
        m_settings.setValue(QStringLiteral("sub/fontSize"), 42.0 * (static_cast<double>(clamped) / 100.0));
        m_settings.sync();
        emit subtitleSettingsChanged();
    }
}

double AppSettings::subFontSize() const
{
    return 42.0 * (static_cast<double>(subSizePct()) / 100.0);
}

void AppSettings::setSubFontSize(double v)
{
    if (v <= 0.0) return;
    setSubSizePct(static_cast<int>(qRound((v / 42.0) * 100.0)));
}

QString AppSettings::subFontWeight() const
{
    const QString w = m_settings.value(QStringLiteral("sub/fontWeight"), QStringLiteral("regular")).toString().trimmed().toLower();
    if (w == QLatin1String("medium") || w == QLatin1String("semibold") || w == QLatin1String("bold")) {
        return w;
    }
    return QStringLiteral("regular");
}

void AppSettings::setSubFontWeight(const QString &v)
{
    const QString w = v.trimmed().toLower();
    const QString clean = (w == QLatin1String("medium") || w == QLatin1String("semibold") || w == QLatin1String("bold"))
        ? w : QStringLiteral("regular");
    if (subFontWeight() != clean) {
        m_settings.setValue(QStringLiteral("sub/fontWeight"), clean);
        m_settings.sync();
        emit subtitleSettingsChanged();
    }
}

bool AppSettings::subItalic() const { return m_settings.value(QStringLiteral("sub/italic"), false).toBool(); }
void AppSettings::setSubItalic(bool v)
{
    if (subItalic() != v) {
        m_settings.setValue(QStringLiteral("sub/italic"), v);
        m_settings.sync();
        emit subtitleSettingsChanged();
    }
}

QString AppSettings::subTextColor() const
{
    return Rayhum::Subtitles::normalizeHexRgb(
        m_settings.value(QStringLiteral("sub/textColor"), QStringLiteral("#FFFFFF")).toString(),
        QStringLiteral("#FFFFFF"));
}

void AppSettings::setSubTextColor(const QString &v)
{
    const QString clean = Rayhum::Subtitles::normalizeHexRgb(v, QStringLiteral("#FFFFFF"));
    if (subTextColor() != clean) {
        m_settings.setValue(QStringLiteral("sub/textColor"), clean);
        m_settings.sync();
        emit subtitleSettingsChanged();
    }
}

int AppSettings::subTextOpacity() const { return qBound(25, m_settings.value(QStringLiteral("sub/textOpacity"), 100).toInt(), 100); }
void AppSettings::setSubTextOpacity(int v)
{
    const int clamped = qBound(25, v, 100);
    if (subTextOpacity() != clamped) {
        m_settings.setValue(QStringLiteral("sub/textOpacity"), clamped);
        m_settings.sync();
        emit subtitleSettingsChanged();
    }
}

QString AppSettings::subEdgeStyle() const
{
    const QString s = m_settings.value(QStringLiteral("sub/edgeStyle"), QStringLiteral("outline")).toString().trimmed().toLower();
    if (s == QLatin1String("none") || s == QLatin1String("shadow")
        || s == QLatin1String("raised") || s == QLatin1String("depressed")) {
        return s;
    }
    return QStringLiteral("outline");
}

void AppSettings::setSubEdgeStyle(const QString &v)
{
    const QString s = v.trimmed().toLower();
    const QString clean = (s == QLatin1String("none") || s == QLatin1String("shadow")
        || s == QLatin1String("raised") || s == QLatin1String("depressed"))
        ? s : QStringLiteral("outline");
    if (subEdgeStyle() != clean) {
        m_settings.setValue(QStringLiteral("sub/edgeStyle"), clean);
        m_settings.sync();
        emit subtitleSettingsChanged();
    }
}

QString AppSettings::subEdgeColor() const
{
    return Rayhum::Subtitles::normalizeHexRgb(
        m_settings.value(QStringLiteral("sub/edgeColor"), QStringLiteral("#000000")).toString(),
        QStringLiteral("#000000"));
}

void AppSettings::setSubEdgeColor(const QString &v)
{
    const QString clean = Rayhum::Subtitles::normalizeHexRgb(v, QStringLiteral("#000000"));
    if (subEdgeColor() != clean) {
        m_settings.setValue(QStringLiteral("sub/edgeColor"), clean);
        m_settings.sync();
        emit subtitleSettingsChanged();
    }
}

double AppSettings::subEdgeThickness() const
{
    return qBound(0.0, qRound(m_settings.value(QStringLiteral("sub/edgeThickness"), 1.8).toDouble() * 10.0) / 10.0, 6.0);
}

void AppSettings::setSubEdgeThickness(double v)
{
    const double clamped = qBound(0.0, qRound(v * 10.0) / 10.0, 6.0);
    if (!qFuzzyCompare(subEdgeThickness() + 1.0, clamped + 1.0)) {
        m_settings.setValue(QStringLiteral("sub/edgeThickness"), clamped);
        m_settings.sync();
        emit subtitleSettingsChanged();
    }
}

QString AppSettings::subBgColor() const
{
    return Rayhum::Subtitles::normalizeHexRgb(
        m_settings.value(QStringLiteral("sub/bgColor"), QStringLiteral("#000000")).toString(),
        QStringLiteral("#000000"));
}

void AppSettings::setSubBgColor(const QString &v)
{
    const QString clean = Rayhum::Subtitles::normalizeHexRgb(v, QStringLiteral("#000000"));
    if (subBgColor() != clean) {
        m_settings.setValue(QStringLiteral("sub/bgColor"), clean);
        m_settings.sync();
        emit subtitleSettingsChanged();
    }
}

int AppSettings::subBgOpacity() const { return qBound(0, m_settings.value(QStringLiteral("sub/bgOpacity"), 0).toInt(), 100); }
void AppSettings::setSubBgOpacity(int v)
{
    const int clamped = qBound(0, v, 100);
    if (subBgOpacity() != clamped) {
        m_settings.setValue(QStringLiteral("sub/bgOpacity"), clamped);
        m_settings.sync();
        emit subtitleSettingsChanged();
    }
}

int AppSettings::subBgPadding() const { return qBound(0, m_settings.value(QStringLiteral("sub/bgPadding"), 8).toInt(), 24); }
void AppSettings::setSubBgPadding(int v)
{
    const int clamped = qBound(0, v, 24);
    if (subBgPadding() != clamped) {
        m_settings.setValue(QStringLiteral("sub/bgPadding"), clamped);
        m_settings.sync();
        emit subtitleSettingsChanged();
    }
}

int AppSettings::subBgRadius() const { return qBound(0, m_settings.value(QStringLiteral("sub/bgRadius"), 6).toInt(), 16); }
void AppSettings::setSubBgRadius(int v)
{
    const int clamped = qBound(0, v, 16);
    if (subBgRadius() != clamped) {
        m_settings.setValue(QStringLiteral("sub/bgRadius"), clamped);
        m_settings.sync();
        emit subtitleSettingsChanged();
    }
}

double AppSettings::subLineHeight() const
{
    return qBound(0.8, qRound(m_settings.value(QStringLiteral("sub/lineHeight"), 1.0).toDouble() * 100.0) / 100.0, 1.8);
}

void AppSettings::setSubLineHeight(double v)
{
    const double clamped = qBound(0.8, qRound(v * 100.0) / 100.0, 1.8);
    if (!qFuzzyCompare(subLineHeight() + 1.0, clamped + 1.0)) {
        m_settings.setValue(QStringLiteral("sub/lineHeight"), clamped);
        m_settings.sync();
        emit subtitleSettingsChanged();
    }
}

double AppSettings::subLetterSpacing() const
{
    return qBound(-2.0, qRound(m_settings.value(QStringLiteral("sub/letterSpacing"), 0.0).toDouble() * 10.0) / 10.0, 6.0);
}

void AppSettings::setSubLetterSpacing(double v)
{
    const double clamped = qBound(-2.0, qRound(v * 10.0) / 10.0, 6.0);
    if (!qFuzzyCompare(subLetterSpacing() + 10.0, clamped + 10.0)) {
        m_settings.setValue(QStringLiteral("sub/letterSpacing"), clamped);
        m_settings.sync();
        emit subtitleSettingsChanged();
    }
}

int AppSettings::subVerticalPos() const { return qBound(0, m_settings.value(QStringLiteral("sub/verticalPos"), 0).toInt(), 40); }
void AppSettings::setSubVerticalPos(int v)
{
    const int clamped = qBound(0, v, 40);
    if (subVerticalPos() != clamped) {
        m_settings.setValue(QStringLiteral("sub/verticalPos"), clamped);
        m_settings.sync();
        emit subtitleSettingsChanged();
    }
}

QString AppSettings::subAlignX() const
{
    const QString a = m_settings.value(QStringLiteral("sub/alignX"), QStringLiteral("center")).toString().trimmed().toLower();
    if (a == QLatin1String("left") || a == QLatin1String("right")) return a;
    return QStringLiteral("center");
}

void AppSettings::setSubAlignX(const QString &v)
{
    const QString a = v.trimmed().toLower();
    const QString clean = (a == QLatin1String("left") || a == QLatin1String("right")) ? a : QStringLiteral("center");
    if (subAlignX() != clean) {
        m_settings.setValue(QStringLiteral("sub/alignX"), clean);
        m_settings.sync();
        emit subtitleSettingsChanged();
    }
}

int AppSettings::subMaxWidth() const { return qBound(50, m_settings.value(QStringLiteral("sub/maxWidth"), 85).toInt(), 100); }
void AppSettings::setSubMaxWidth(int v)
{
    const int clamped = qBound(50, v, 100);
    if (subMaxWidth() != clamped) {
        m_settings.setValue(QStringLiteral("sub/maxWidth"), clamped);
        m_settings.sync();
        emit subtitleSettingsChanged();
    }
}

bool AppSettings::subKeepInsideVideo() const { return m_settings.value(QStringLiteral("sub/keepInsideVideo"), false).toBool(); }
void AppSettings::setSubKeepInsideVideo(bool v)
{
    if (subKeepInsideVideo() != v) {
        m_settings.setValue(QStringLiteral("sub/keepInsideVideo"), v);
        m_settings.sync();
        emit subtitleSettingsChanged();
    }
}

bool AppSettings::subOverrideStyled() const { return m_settings.value(QStringLiteral("sub/overrideStyled"), false).toBool(); }
void AppSettings::setSubOverrideStyled(bool v)
{
    if (subOverrideStyled() != v) {
        m_settings.setValue(QStringLiteral("sub/overrideStyled"), v);
        m_settings.sync();
        emit subtitleSettingsChanged();
    }
}

bool AppSettings::filterSdh() const { return m_settings.value(QStringLiteral("sub/filterSdh"), false).toBool(); }
void AppSettings::setFilterSdh(bool v)
{
    if (filterSdh() != v) {
        m_settings.setValue(QStringLiteral("sub/filterSdh"), v);
        m_settings.sync();
        emit subtitleSettingsChanged();
    }
}

void AppSettings::ensureFontCacheLoaded() const
{
    if (m_fontCacheLoaded) return;
    m_fontCacheLoaded = true;
    m_installedFamilies = QFontDatabase::families();

    auto hasFamily = [&](const QString &name) -> bool {
        for (const QString &f : m_installedFamilies) {
            if (f.compare(name, Qt::CaseInsensitive) == 0) return true;
        }
        return false;
    };

    auto appendOption = [&](const QString &value, const QString &label, const QString &category) {
        m_subtitleFonts.append(QVariantMap{
            {QStringLiteral("value"), value},
            {QStringLiteral("label"), label},
            {QStringLiteral("category"), category},
        });
    };

    // Always-available presets + clean cinema/subtitle fonts discovered in the runtime
    if (hasFamily(QStringLiteral("Inter"))) {
        appendOption(QStringLiteral("Inter"), QStringLiteral("Inter"), QStringLiteral("UI"));
    }
    appendOption(QStringLiteral("sans-serif"), QStringLiteral("System Sans-Serif"), QStringLiteral("Default"));

    const QList<QPair<QString, QString>> candidates = {
        {QStringLiteral("Noto Sans"), QStringLiteral("Noto Sans")},
        {QStringLiteral("Roboto"), QStringLiteral("Roboto")},
        {QStringLiteral("Open Sans"), QStringLiteral("Open Sans")},
        {QStringLiteral("Lato"), QStringLiteral("Lato")},
        {QStringLiteral("Cantarell"), QStringLiteral("Cantarell")},
        {QStringLiteral("Carlito"), QStringLiteral("Carlito")},
        {QStringLiteral("Segoe UI"), QStringLiteral("Segoe UI")},
        {QStringLiteral("Liberation Sans"), QStringLiteral("Liberation Sans")},
        {QStringLiteral("DejaVu Sans"), QStringLiteral("DejaVu Sans")},
        {QStringLiteral("Arial"), QStringLiteral("Arial")},
        {QStringLiteral("Georgia"), QStringLiteral("Georgia")},
        {QStringLiteral("Liberation Serif"), QStringLiteral("Liberation Serif")},
    };
    for (const auto &c : candidates) {
        if (hasFamily(c.first)) {
            appendOption(c.first, c.second, QStringLiteral("Cinema"));
        }
    }

    appendOption(QStringLiteral("serif"), QStringLiteral("Serif"), QStringLiteral("Generic"));
    appendOption(QStringLiteral("monospace"), QStringLiteral("Monospace"), QStringLiteral("Generic"));
}

QVariantList AppSettings::availableSubtitleFonts() const
{
    ensureFontCacheLoaded();
    return m_subtitleFonts;
}

QString AppSettings::resolveSubtitleFontForWeight(const QString &family, const QString &weight, bool *hasNativeWeight) const
{
    if (hasNativeWeight) *hasNativeWeight = false;
    const QString base = family.trimmed().isEmpty() ? QStringLiteral("Inter") : family.trimmed();
    const QString w = weight.trimmed().toLower();
    if (w == QLatin1String("regular") || w.isEmpty()) {
        return base;
    }

    ensureFontCacheLoaded();
    QStringList suffixes;
    if (w == QLatin1String("medium")) {
        suffixes = {QStringLiteral(" Medium")};
    } else if (w == QLatin1String("semibold")) {
        suffixes = {QStringLiteral(" SemiBold"), QStringLiteral(" Semibold"), QStringLiteral(" DemiBold")};
    } else if (w == QLatin1String("bold")) {
        // Let libass handle Bold via sub-bold=yes so italic+bold combine reliably
        return base;
    }

    for (const QString &suf : suffixes) {
        const QString candidate = base + suf;
        for (const QString &f : m_installedFamilies) {
            if (f.compare(candidate, Qt::CaseInsensitive) == 0) {
                if (hasNativeWeight) *hasNativeWeight = true;
                return f;
            }
        }
    }
    return base;
}

QVariantMap AppSettings::subtitleSettingsMap() const
{
    Rayhum::Subtitles::SubtitleConfig cfg;
    cfg.fontFamily = subFont();
    cfg.fontSizePct = subSizePct();
    cfg.fontWeight = subFontWeight();
    cfg.italic = subItalic();
    cfg.textColor = subTextColor();
    cfg.textOpacity = subTextOpacity();
    cfg.edgeStyle = subEdgeStyle();
    cfg.edgeColor = subEdgeColor();
    cfg.edgeThickness = subEdgeThickness();
    cfg.bgColor = subBgColor();
    cfg.bgOpacity = subBgOpacity();
    cfg.bgPadding = subBgPadding();
    cfg.bgRadius = subBgRadius();
    cfg.lineHeight = subLineHeight();
    cfg.letterSpacing = subLetterSpacing();
    cfg.filterSdh = filterSdh();
    cfg.verticalPosPct = subVerticalPos();
    cfg.alignX = subAlignX();
    cfg.maxWidthPct = subMaxWidth();
    cfg.keepInsideVideoFrame = subKeepInsideVideo();
    cfg.overrideStyled = subOverrideStyled();

    bool nativeWeight = false;
    const QString resolved = resolveSubtitleFontForWeight(cfg.fontFamily, cfg.fontWeight, &nativeWeight);
    QVariantMap map = cfg.toVariantMap();
    map.insert(QStringLiteral("resolvedSubFont"), resolved);
    map.insert(QStringLiteral("subFontHasNativeWeight"), nativeWeight);
    return map;
}

void AppSettings::resetSubtitleDefaults()
{
    const QStringList keys = {
        QStringLiteral("sub/font"),
        QStringLiteral("sub/fontSize"),
        QStringLiteral("sub/sizePct"),
        QStringLiteral("sub/fontWeight"),
        QStringLiteral("sub/italic"),
        QStringLiteral("sub/textColor"),
        QStringLiteral("sub/textOpacity"),
        QStringLiteral("sub/edgeStyle"),
        QStringLiteral("sub/edgeColor"),
        QStringLiteral("sub/edgeThickness"),
        QStringLiteral("sub/bgColor"),
        QStringLiteral("sub/bgOpacity"),
        QStringLiteral("sub/bgPadding"),
        QStringLiteral("sub/bgRadius"),
        QStringLiteral("sub/lineHeight"),
        QStringLiteral("sub/letterSpacing"),
        QStringLiteral("sub/verticalPos"),
        QStringLiteral("sub/alignX"),
        QStringLiteral("sub/maxWidth"),
        QStringLiteral("sub/keepInsideVideo"),
        QStringLiteral("sub/overrideStyled"),
        QStringLiteral("sub/filterSdh"),
    };
    for (const QString &k : keys) {
        m_settings.remove(k);
    }
    m_settings.sync();
    emit subtitleSettingsChanged();
}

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
    m_settings.sync();
    emit settingsChanged();
    emit subtitleSettingsChanged();
    emit themeChanged();
    emit viewModeChanged();
}
