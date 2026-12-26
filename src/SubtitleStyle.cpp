// SPDX-License-Identifier: GPL-3.0-or-later
#include "SubtitleStyle.h"

#include <QtMath>
#include <cmath>

namespace Rayhum::Subtitles {

namespace {

bool isHexDigit(QChar c)
{
    const ushort u = c.unicode();
    return (u >= '0' && u <= '9') || (u >= 'a' && u <= 'f') || (u >= 'A' && u <= 'F');
}

QString normalizeFontWeight(const QString &raw)
{
    const QString w = raw.trimmed().toLower();
    if (w == QLatin1String("medium") || w == QLatin1String("semibold") || w == QLatin1String("bold")) {
        return w;
    }
    return QStringLiteral("regular");
}

QString normalizeEdgeStyle(const QString &raw)
{
    const QString s = raw.trimmed().toLower();
    if (s == QLatin1String("none") || s == QLatin1String("shadow")
        || s == QLatin1String("raised") || s == QLatin1String("depressed")) {
        return s;
    }
    return QStringLiteral("outline");
}

QString normalizeAlignX(const QString &raw)
{
    const QString a = raw.trimmed().toLower();
    if (a == QLatin1String("left") || a == QLatin1String("right")) {
        return a;
    }
    return QStringLiteral("center");
}

} // namespace

QString normalizeHexRgb(const QString &raw, const QString &fallback)
{
    QString s = raw.trimmed();
    if (s.startsWith(QLatin1Char('#'))) {
        s.remove(0, 1);
    }
    // Strip alpha prefix if caller passed #AARRGGBB
    if (s.size() == 8) {
        s = s.mid(2);
    }
    if (s.size() != 6) {
        return fallback;
    }
    for (QChar c : s) {
        if (!isHexDigit(c)) return fallback;
    }
    return QStringLiteral("#") + s.toUpper();
}

QString formatMpvColor(const QString &hexRgb, int opacityPct)
{
    const QString clean = normalizeHexRgb(hexRgb, QStringLiteral("#FFFFFF"));
    const int clampedPct = qBound(0, opacityPct, 100);
    const int alpha = qBound(0, static_cast<int>(qRound(clampedPct * 255.0 / 100.0)), 255);
    const QString alphaHex = QStringLiteral("%1").arg(alpha, 2, 16, QLatin1Char('0')).toUpper();
    return QStringLiteral("#") + alphaHex + clean.mid(1);
}

double parseAspectRatioString(const QString &aspectOverride)
{
    const QString s = aspectOverride.trimmed().toLower();
    if (s.isEmpty() || s == QLatin1String("auto") || s == QLatin1String("-1") || s == QLatin1String("no")) {
        return 0.0;
    }
    const int colon = s.indexOf(QLatin1Char(':'));
    if (colon > 0 && colon < s.size() - 1) {
        bool okW = false;
        bool okH = false;
        const double w = s.left(colon).toDouble(&okW);
        const double h = s.mid(colon + 1).toDouble(&okH);
        if (okW && okH && w > 0.0 && h > 0.0) {
            return w / h;
        }
        return 0.0;
    }
    bool ok = false;
    const double val = s.toDouble(&ok);
    return (ok && val > 0.05 && val < 20.0) ? val : 0.0;
}

SubtitleConfig SubtitleConfig::normalized() const
{
    SubtitleConfig c = *this;
    c.fontFamily = c.fontFamily.trimmed().isEmpty() ? QStringLiteral("Inter") : c.fontFamily.trimmed();
    c.fontSizePct = qBound(50, c.fontSizePct, 200);
    c.fontWeight = normalizeFontWeight(c.fontWeight);
    c.textColor = normalizeHexRgb(c.textColor, QStringLiteral("#FFFFFF"));
    c.textOpacity = qBound(25, c.textOpacity, 100);
    c.edgeStyle = normalizeEdgeStyle(c.edgeStyle);
    c.edgeColor = normalizeHexRgb(c.edgeColor, QStringLiteral("#000000"));
    c.edgeThickness = qBound(0.0, qRound(c.edgeThickness * 10.0) / 10.0, 6.0);
    c.bgColor = normalizeHexRgb(c.bgColor, QStringLiteral("#000000"));
    c.bgOpacity = qBound(0, c.bgOpacity, 100);
    c.bgPadding = qBound(0, c.bgPadding, 24);
    c.bgRadius = qBound(0, c.bgRadius, 16);
    c.lineHeight = qBound(0.8, qRound(c.lineHeight * 100.0) / 100.0, 1.8);
    c.letterSpacing = qBound(-2.0, qRound(c.letterSpacing * 10.0) / 10.0, 6.0);
    c.verticalPosPct = qBound(0, c.verticalPosPct, 40);
    c.alignX = normalizeAlignX(c.alignX);
    c.maxWidthPct = qBound(50, c.maxWidthPct, 100);
    return c;
}

QVariantMap SubtitleConfig::toVariantMap() const
{
    const SubtitleConfig c = normalized();
    return {
        {QStringLiteral("subFont"), c.fontFamily},
        {QStringLiteral("subSizePct"), c.fontSizePct},
        {QStringLiteral("subFontSize"), 42.0 * (static_cast<double>(c.fontSizePct) / 100.0)},
        {QStringLiteral("subFontWeight"), c.fontWeight},
        {QStringLiteral("subItalic"), c.italic},
        {QStringLiteral("subTextColor"), c.textColor},
        {QStringLiteral("subTextOpacity"), c.textOpacity},
        {QStringLiteral("subEdgeStyle"), c.edgeStyle},
        {QStringLiteral("subEdgeColor"), c.edgeColor},
        {QStringLiteral("subEdgeThickness"), c.edgeThickness},
        {QStringLiteral("subBgColor"), c.bgColor},
        {QStringLiteral("subBgOpacity"), c.bgOpacity},
        {QStringLiteral("subBgPadding"), c.bgPadding},
        {QStringLiteral("subBgRadius"), c.bgRadius},
        {QStringLiteral("subLineHeight"), c.lineHeight},
        {QStringLiteral("subLetterSpacing"), c.letterSpacing},
        {QStringLiteral("filterSdh"), c.filterSdh},
        {QStringLiteral("subVerticalPos"), c.verticalPosPct},
        {QStringLiteral("subAlignX"), c.alignX},
        {QStringLiteral("subMaxWidth"), c.maxWidthPct},
        {QStringLiteral("subKeepInsideVideo"), c.keepInsideVideoFrame},
        {QStringLiteral("subOverrideStyled"), c.overrideStyled},
    };
}

SubtitleConfig SubtitleConfig::fromVariantMap(const QVariantMap &map)
{
    SubtitleConfig c;
    if (map.contains(QStringLiteral("subFont"))) {
        c.fontFamily = map.value(QStringLiteral("subFont")).toString();
    }
    if (map.contains(QStringLiteral("subSizePct"))) {
        c.fontSizePct = map.value(QStringLiteral("subSizePct")).toInt();
    } else if (map.contains(QStringLiteral("subFontSize"))) {
        const double sz = map.value(QStringLiteral("subFontSize")).toDouble();
        if (sz > 0.0) c.fontSizePct = static_cast<int>(qRound((sz / 42.0) * 100.0));
    }
    if (map.contains(QStringLiteral("subFontWeight"))) {
        c.fontWeight = map.value(QStringLiteral("subFontWeight")).toString();
    }
    if (map.contains(QStringLiteral("subItalic"))) {
        c.italic = map.value(QStringLiteral("subItalic")).toBool();
    }
    if (map.contains(QStringLiteral("subTextColor"))) {
        c.textColor = map.value(QStringLiteral("subTextColor")).toString();
    }
    if (map.contains(QStringLiteral("subTextOpacity"))) {
        c.textOpacity = map.value(QStringLiteral("subTextOpacity")).toInt();
    }
    if (map.contains(QStringLiteral("subEdgeStyle"))) {
        c.edgeStyle = map.value(QStringLiteral("subEdgeStyle")).toString();
    }
    if (map.contains(QStringLiteral("subEdgeColor"))) {
        c.edgeColor = map.value(QStringLiteral("subEdgeColor")).toString();
    }
    if (map.contains(QStringLiteral("subEdgeThickness"))) {
        c.edgeThickness = map.value(QStringLiteral("subEdgeThickness")).toDouble();
    }
    if (map.contains(QStringLiteral("subBgColor"))) {
        c.bgColor = map.value(QStringLiteral("subBgColor")).toString();
    }
    if (map.contains(QStringLiteral("subBgOpacity"))) {
        c.bgOpacity = map.value(QStringLiteral("subBgOpacity")).toInt();
    }
    if (map.contains(QStringLiteral("subBgPadding"))) {
        c.bgPadding = map.value(QStringLiteral("subBgPadding")).toInt();
    }
    if (map.contains(QStringLiteral("subBgRadius"))) {
        c.bgRadius = map.value(QStringLiteral("subBgRadius")).toInt();
    }
    if (map.contains(QStringLiteral("subLineHeight"))) {
        c.lineHeight = map.value(QStringLiteral("subLineHeight")).toDouble();
    }
    if (map.contains(QStringLiteral("subLetterSpacing"))) {
        c.letterSpacing = map.value(QStringLiteral("subLetterSpacing")).toDouble();
    }
    if (map.contains(QStringLiteral("filterSdh"))) {
        c.filterSdh = map.value(QStringLiteral("filterSdh")).toBool();
    }
    if (map.contains(QStringLiteral("subVerticalPos"))) {
        c.verticalPosPct = map.value(QStringLiteral("subVerticalPos")).toInt();
    }
    if (map.contains(QStringLiteral("subAlignX"))) {
        c.alignX = map.value(QStringLiteral("subAlignX")).toString();
    }
    if (map.contains(QStringLiteral("subMaxWidth"))) {
        c.maxWidthPct = map.value(QStringLiteral("subMaxWidth")).toInt();
    }
    if (map.contains(QStringLiteral("subKeepInsideVideo"))) {
        c.keepInsideVideoFrame = map.value(QStringLiteral("subKeepInsideVideo")).toBool();
    }
    if (map.contains(QStringLiteral("subOverrideStyled"))) {
        c.overrideStyled = map.value(QStringLiteral("subOverrideStyled")).toBool();
    }
    return c.normalized();
}

MpvSubtitleProps computeMpvSubtitleProps(const SubtitleConfig &raw,
                                         const QString &resolvedFontName,
                                         bool fontFamilyHasNativeWeight)
{
    const SubtitleConfig cfg = raw.normalized();
    MpvSubtitleProps p;

    p.subFont = !resolvedFontName.trimmed().isEmpty() ? resolvedFontName.trimmed() : cfg.fontFamily;
    p.subFontSize = qRound((42.0 * (static_cast<double>(cfg.fontSizePct) / 100.0)) * 100.0) / 100.0;

    if (cfg.fontWeight == QLatin1String("bold")) {
        p.subBold = !fontFamilyHasNativeWeight;
    } else if (cfg.fontWeight == QLatin1String("semibold")) {
        p.subBold = !fontFamilyHasNativeWeight;
    } else {
        p.subBold = false;
    }
    p.subItalic = cfg.italic;
    p.subColor = formatMpvColor(cfg.textColor, cfg.textOpacity);

    const bool hasBg = (cfg.bgOpacity > 0);
    if (hasBg) {
        // libass BorderStyle=4: sub-back-color paints the background box,
        // sub-shadow-offset sets box padding, and sub-outline-* still paints text edge.
        p.subBorderStyle = QStringLiteral("background-box");
        p.subBackColor = formatMpvColor(cfg.bgColor, cfg.bgOpacity);
        p.subShadowOffset = static_cast<double>(cfg.bgPadding);

        if (cfg.edgeStyle == QLatin1String("none")) {
            p.subOutlineSize = 0.0;
            p.subOutlineColor = QStringLiteral("#00000000");
            p.subBlur = 0.0;
        } else if (cfg.edgeStyle == QLatin1String("outline")) {
            p.subOutlineSize = cfg.edgeThickness;
            p.subOutlineColor = formatMpvColor(cfg.edgeColor, 100);
            p.subBlur = 0.0;
        } else if (cfg.edgeStyle == QLatin1String("shadow")) {
            p.subOutlineSize = qMax(0.4, cfg.edgeThickness * 0.45);
            p.subOutlineColor = formatMpvColor(cfg.edgeColor, 85);
            p.subBlur = 0.4;
        } else if (cfg.edgeStyle == QLatin1String("raised")) {
            p.subOutlineSize = qMax(0.7, cfg.edgeThickness * 0.55);
            p.subOutlineColor = formatMpvColor(cfg.edgeColor, 90);
            p.subBlur = 0.2;
        } else { // "depressed"
            p.subOutlineSize = qMax(0.9, cfg.edgeThickness * 0.70);
            p.subOutlineColor = formatMpvColor(cfg.edgeColor, 100);
            p.subBlur = 0.0;
        }
    } else {
        // libass BorderStyle=1: sub-outline-* draws edge outline, sub-back-color + sub-shadow-offset draw shadow.
        p.subBorderStyle = QStringLiteral("outline-and-shadow");
        if (cfg.edgeStyle == QLatin1String("none")) {
            p.subOutlineSize = 0.0;
            p.subShadowOffset = 0.0;
            p.subBlur = 0.0;
            p.subOutlineColor = QStringLiteral("#00000000");
            p.subBackColor = QStringLiteral("#00000000");
        } else if (cfg.edgeStyle == QLatin1String("outline")) {
            p.subOutlineSize = cfg.edgeThickness;
            p.subShadowOffset = 0.0;
            p.subBlur = 0.0;
            p.subOutlineColor = formatMpvColor(cfg.edgeColor, 100);
            p.subBackColor = QStringLiteral("#00000000");
        } else if (cfg.edgeStyle == QLatin1String("shadow")) {
            p.subOutlineSize = 0.0;
            p.subShadowOffset = qMax(0.8, cfg.edgeThickness * 1.15);
            p.subBlur = 0.8;
            p.subOutlineColor = QStringLiteral("#00000000");
            p.subBackColor = formatMpvColor(cfg.edgeColor, 88);
        } else if (cfg.edgeStyle == QLatin1String("raised")) {
            p.subOutlineSize = qMax(0.75, cfg.edgeThickness * 0.45);
            p.subShadowOffset = qMax(1.1, cfg.edgeThickness * 1.1);
            p.subBlur = 0.25;
            p.subOutlineColor = formatMpvColor(cfg.edgeColor, 72);
            p.subBackColor = formatMpvColor(cfg.edgeColor, 94);
        } else { // "depressed"
            p.subOutlineSize = qMax(1.1, cfg.edgeThickness * 0.75);
            p.subShadowOffset = qMax(0.7, cfg.edgeThickness * 0.55);
            p.subBlur = 0.0;
            p.subOutlineColor = formatMpvColor(cfg.edgeColor, 100);
            p.subBackColor = formatMpvColor(cfg.edgeColor, 78);
        }
    }

    p.subLineSpacing = qRound((cfg.lineHeight - 1.0) * 32.0 * 10.0) / 10.0;
    p.subSpacing = cfg.letterSpacing;

    // PGS-style video picture bounding:
    // - keepInsideVideoFrame == true: sub-use-margins=no and sub-scale-with-window=no lock subtitles
    //   strictly inside the active video picture rectangle (excluding letterbox/pillarbox bars)
    //   and scale font size relative to the video frame height.
    // - keepInsideVideoFrame == false: sub-use-margins=yes and sub-scale-with-window=yes place
    //   subtitles relative to the full player viewport (allowing bottom black letterbox bars).
    p.subUseMargins = !cfg.keepInsideVideoFrame;
    p.subScaleWithWindow = !cfg.keepInsideVideoFrame;
    p.subAssForceMargins = false;

    p.subPos = 100.0 - static_cast<double>(cfg.verticalPosPct);
    p.subAlignX = cfg.alignX;
    p.subJustify = cfg.alignX;

    // In mpv/sub/sd_ass.c + ass_mp.c: MarginL / PlayResX = sub_margin_x / 960.0.
    // Mapping maxWidthPct (50..100%) across 960 ensures equal left/right margins on every aspect ratio.
    p.subMarginX = qMax(0, static_cast<int>(qRound(960.0 * (100.0 - static_cast<double>(cfg.maxWidthPct)) / 200.0)));
    p.subMarginY = cfg.keepInsideVideoFrame ? 22 : 28;

    p.subAssOverride = cfg.overrideStyled ? QStringLiteral("force") : QStringLiteral("scale");
    p.subFilterSdh = cfg.filterSdh;
    return p;
}

QVariantMap VideoRect::toVariantMap() const
{
    return {
        {QStringLiteral("valid"), valid},
        {QStringLiteral("x"), x},
        {QStringLiteral("y"), y},
        {QStringLiteral("width"), width},
        {QStringLiteral("height"), height},
        {QStringLiteral("marginLeft"), marginLeft},
        {QStringLiteral("marginRight"), marginRight},
        {QStringLiteral("marginTop"), marginTop},
        {QStringLiteral("marginBottom"), marginBottom},
        {QStringLiteral("letterboxed"), letterboxed},
        {QStringLiteral("pillarboxed"), pillarboxed},
    };
}

QVariantMap SubtitleBoundsRect::toVariantMap() const
{
    return {
        {QStringLiteral("containerX"), containerX},
        {QStringLiteral("containerY"), containerY},
        {QStringLiteral("containerWidth"), containerWidth},
        {QStringLiteral("containerHeight"), containerHeight},
        {QStringLiteral("textX"), textX},
        {QStringLiteral("textMaxWidth"), textMaxWidth},
        {QStringLiteral("bottomMargin"), bottomMargin},
        {QStringLiteral("insideVideoFrame"), insideVideoFrame},
    };
}

VideoRect computeRenderedVideoRect(double viewportW,
                                   double viewportH,
                                   int videoW,
                                   int videoH,
                                   double displayAspect,
                                   const QString &aspectOverride,
                                   double videoZoom,
                                   int videoRotate)
{
    VideoRect out;
    if (viewportW <= 0.5 || viewportH <= 0.5) {
        return out;
    }

    const double overrideAspect = parseAspectRatioString(aspectOverride);
    double effAspect = 0.0;
    if (overrideAspect > 0.0) {
        effAspect = overrideAspect;
    } else if (displayAspect > 0.05 && displayAspect < 20.0) {
        effAspect = displayAspect;
    } else if (videoW > 0 && videoH > 0) {
        effAspect = static_cast<double>(videoW) / static_cast<double>(videoH);
    } else {
        effAspect = viewportW / viewportH;
    }

    int rot = videoRotate % 360;
    if (rot < 0) rot += 360;
    if (overrideAspect <= 0.0 && (rot == 90 || rot == 270) && effAspect > 0.0) {
        effAspect = 1.0 / effAspect;
    }

    const double viewAspect = viewportW / viewportH;
    double baseW = viewportW;
    double baseH = viewportH;
    if (effAspect > viewAspect) {
        baseW = viewportW;
        baseH = viewportW / effAspect;
    } else {
        baseH = viewportH;
        baseW = viewportH * effAspect;
    }

    const double scale = std::pow(2.0, qBound(-1.0, videoZoom, 2.0));
    const double scaledW = baseW * scale;
    const double scaledH = baseH * scale;
    const double rawX = (viewportW - scaledW) * 0.5;
    const double rawY = (viewportH - scaledH) * 0.5;

    const double clampedLeft = qMax(0.0, rawX);
    const double clampedTop = qMax(0.0, rawY);
    const double clampedRight = qMin(viewportW, rawX + scaledW);
    const double clampedBottom = qMin(viewportH, rawY + scaledH);

    out.valid = true;
    out.x = clampedLeft;
    out.y = clampedTop;
    out.width = qMax(0.0, clampedRight - clampedLeft);
    out.height = qMax(0.0, clampedBottom - clampedTop);
    out.marginLeft = clampedLeft;
    out.marginRight = qMax(0.0, viewportW - clampedRight);
    out.marginTop = clampedTop;
    out.marginBottom = qMax(0.0, viewportH - clampedBottom);
    out.letterboxed = (out.marginTop > 1.0 || out.marginBottom > 1.0);
    out.pillarboxed = (out.marginLeft > 1.0 || out.marginRight > 1.0);
    return out;
}

SubtitleBoundsRect computeSubtitleBoundsRect(const VideoRect &videoRect,
                                             double viewportW,
                                             double viewportH,
                                             bool keepInsideVideoFrame,
                                             int maxWidthPct,
                                             int verticalPosPct)
{
    SubtitleBoundsRect b;
    const bool useVideo = keepInsideVideoFrame && videoRect.valid && videoRect.width > 1.0 && videoRect.height > 1.0;
    b.insideVideoFrame = useVideo;
    b.containerX = useVideo ? videoRect.x : 0.0;
    b.containerY = useVideo ? videoRect.y : 0.0;
    b.containerWidth = useVideo ? videoRect.width : qMax(0.0, viewportW);
    b.containerHeight = useVideo ? videoRect.height : qMax(0.0, viewportH);

    const int clampedMaxW = qBound(50, maxWidthPct, 100);
    const int clampedVert = qBound(0, verticalPosPct, 40);

    const double sideMargin = b.containerWidth * (100.0 - static_cast<double>(clampedMaxW)) / 200.0;
    b.textX = b.containerX + sideMargin;
    b.textMaxWidth = qMax(0.0, b.containerWidth - 2.0 * sideMargin);

    const double safeBottom = b.containerHeight * (useVideo ? 0.045 : 0.055);
    b.bottomMargin = safeBottom + b.containerHeight * (static_cast<double>(clampedVert) / 100.0);
    return b;
}

} // namespace Rayhum::Subtitles
