// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QString>
#include <QVariantMap>

namespace Rayhum::Subtitles {

struct SubtitleConfig {
    // Typography & Appearance
    QString fontFamily = QStringLiteral("Inter");
    int fontSizePct = 100;                         // 50..200 (%)
    QString fontWeight = QStringLiteral("regular"); // "regular" | "medium" | "semibold" | "bold"
    bool italic = false;
    QString textColor = QStringLiteral("#FFFFFF");
    int textOpacity = 100;                         // 25..100 (%)

    // Edge / Outline & Shadow
    QString edgeStyle = QStringLiteral("outline"); // "none" | "outline" | "shadow" | "raised" | "depressed"
    QString edgeColor = QStringLiteral("#000000");
    double edgeThickness = 1.8;                    // 0.0..6.0

    // Background Box
    QString bgColor = QStringLiteral("#000000");
    int bgOpacity = 0;                             // 0..100 (%)
    int bgPadding = 8;                             // 0..24 (px)
    int bgRadius = 6;                              // 0..16 (px)

    // Advanced Spacing & Filtering
    double lineHeight = 1.0;                       // 0.8..1.8
    double letterSpacing = 0.0;                    // -2.0..6.0 (px)
    bool filterSdh = false;

    // Positioning & Layout
    int verticalPosPct = 0;                        // 0..40 (%)
    QString alignX = QStringLiteral("center");     // "left" | "center" | "right"
    int maxWidthPct = 85;                          // 50..100 (%)
    bool keepInsideVideoFrame = false;             // PGS-style video picture bounding

    // Embedded ASS/SSA Style Override
    bool overrideStyled = false;                   // OFF by default ("scale" vs "force")

    SubtitleConfig normalized() const;
    QVariantMap toVariantMap() const;
    static SubtitleConfig fromVariantMap(const QVariantMap &map);
};

struct MpvSubtitleProps {
    QString subFont;
    double subFontSize = 42.0;
    bool subBold = false;
    bool subItalic = false;
    QString subColor;
    QString subBorderStyle;
    QString subOutlineColor;
    double subOutlineSize = 1.8;
    QString subBackColor;
    double subShadowOffset = 0.0;
    double subBlur = 0.0;
    double subLineSpacing = 0.0;
    double subSpacing = 0.0;
    double subPos = 100.0;
    QString subAlignX;
    QString subJustify;
    int subMarginX = 72;
    int subMarginY = 28;
    bool subUseMargins = true;
    bool subScaleWithWindow = true;
    bool subAssForceMargins = false;
    QString subAssOverride;
    bool subFilterSdh = false;
};

struct VideoRect {
    bool valid = false;
    double x = 0.0;
    double y = 0.0;
    double width = 0.0;
    double height = 0.0;
    double marginLeft = 0.0;
    double marginRight = 0.0;
    double marginTop = 0.0;
    double marginBottom = 0.0;
    bool letterboxed = false;
    bool pillarboxed = false;

    QVariantMap toVariantMap() const;
};

struct SubtitleBoundsRect {
    double containerX = 0.0;
    double containerY = 0.0;
    double containerWidth = 0.0;
    double containerHeight = 0.0;
    double textX = 0.0;
    double textMaxWidth = 0.0;
    double bottomMargin = 0.0;
    bool insideVideoFrame = false;

    QVariantMap toVariantMap() const;
};

QString normalizeHexRgb(const QString &raw, const QString &fallback);
QString formatMpvColor(const QString &hexRgb, int opacityPct);
double parseAspectRatioString(const QString &aspectOverride);

MpvSubtitleProps computeMpvSubtitleProps(const SubtitleConfig &config,
                                         const QString &resolvedFontName = QString(),
                                         bool fontFamilyHasNativeWeight = false);

VideoRect computeRenderedVideoRect(double viewportW,
                                   double viewportH,
                                   int videoW,
                                   int videoH,
                                   double displayAspect = 0.0,
                                   const QString &aspectOverride = QStringLiteral("auto"),
                                   double videoZoom = 0.0,
                                   int videoRotate = 0);

SubtitleBoundsRect computeSubtitleBoundsRect(const VideoRect &videoRect,
                                             double viewportW,
                                             double viewportH,
                                             bool keepInsideVideoFrame,
                                             int maxWidthPct,
                                             int verticalPosPct);

} // namespace Rayhum::Subtitles
