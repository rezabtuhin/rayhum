// SPDX-License-Identifier: GPL-3.0-or-later
#include <QTest>
#include <QtMath>

#include "SubtitleStyle.h"

using namespace Rayhum::Subtitles;

class TestSubtitleStyle : public QObject {
    Q_OBJECT

private slots:
    void colorFormattingAndHexNormalization()
    {
        QCOMPARE(normalizeHexRgb(QStringLiteral("#ffe066"), QStringLiteral("#FFFFFF")), QStringLiteral("#FFE066"));
        QCOMPARE(normalizeHexRgb(QStringLiteral("67e8f9"), QStringLiteral("#FFFFFF")), QStringLiteral("#67E8F9"));
        QCOMPARE(normalizeHexRgb(QStringLiteral("#80112233"), QStringLiteral("#FFFFFF")), QStringLiteral("#112233"));
        QCOMPARE(normalizeHexRgb(QStringLiteral("invalid"), QStringLiteral("#FFFFFF")), QStringLiteral("#FFFFFF"));

        QCOMPARE(formatMpvColor(QStringLiteral("#FFFFFF"), 100), QStringLiteral("#FFFFFFFF"));
        QCOMPARE(formatMpvColor(QStringLiteral("#FFE066"), 50), QStringLiteral("#80FFE066"));
        QCOMPARE(formatMpvColor(QStringLiteral("#000000"), 0), QStringLiteral("#00000000"));
        QCOMPARE(formatMpvColor(QStringLiteral("#000000"), 25), QStringLiteral("#40000000"));
    }

    void letterboxed239VideoBoundsToggleOffVsOn()
    {
        // 2.39:1 ultrawide movie (1920x804) inside a 16:9 (1920x1080) viewport
        const VideoRect vid = computeRenderedVideoRect(1920.0, 1080.0, 1920, 804);
        QVERIFY(vid.valid);
        QVERIFY(vid.letterboxed);
        QVERIFY(!vid.pillarboxed);
        QVERIFY(qAbs(vid.x - 0.0) < 0.5);
        QVERIFY(qAbs(vid.width - 1920.0) < 0.5);
        QVERIFY(qAbs(vid.height - 804.0) < 0.5);
        QVERIFY(qAbs(vid.y - 138.0) < 0.5);
        QVERIFY(qAbs(vid.marginTop - 138.0) < 0.5);
        QVERIFY(qAbs(vid.marginBottom - 138.0) < 0.5);

        // Toggle OFF: subtitles anchor to full 1920x1080 viewport (can sit in bottom black bar)
        const SubtitleBoundsRect offBounds = computeSubtitleBoundsRect(vid, 1920.0, 1080.0, false, 85, 0);
        QVERIFY(!offBounds.insideVideoFrame);
        QCOMPARE(offBounds.containerY, 0.0);
        QCOMPARE(offBounds.containerHeight, 1080.0);
        const double offSubBottomY = offBounds.containerY + offBounds.containerHeight - offBounds.bottomMargin;
        QVERIFY(offSubBottomY > vid.y + vid.height); // Inside bottom letterbox bar!

        // Toggle ON: subtitles anchor strictly inside the 1920x804 video picture box
        const SubtitleBoundsRect onBounds = computeSubtitleBoundsRect(vid, 1920.0, 1080.0, true, 85, 0);
        QVERIFY(onBounds.insideVideoFrame);
        QVERIFY(qAbs(onBounds.containerY - vid.y) < 0.5);
        QVERIFY(qAbs(onBounds.containerHeight - vid.height) < 0.5);
        const double onSubBottomY = onBounds.containerY + onBounds.containerHeight - onBounds.bottomMargin;
        QVERIFY(onSubBottomY < vid.y + vid.height); // Strictly above bottom black bar!
        QVERIFY(onSubBottomY > vid.y);

        // Corresponding mpv flags
        SubtitleConfig cfg;
        cfg.keepInsideVideoFrame = false;
        auto mpvOff = computeMpvSubtitleProps(cfg);
        QCOMPARE(mpvOff.subUseMargins, true);
        QCOMPARE(mpvOff.subScaleWithWindow, true);

        cfg.keepInsideVideoFrame = true;
        auto mpvOn = computeMpvSubtitleProps(cfg);
        QCOMPARE(mpvOn.subUseMargins, false);
        QCOMPARE(mpvOn.subScaleWithWindow, false);
        QCOMPARE(mpvOn.subAssForceMargins, false);
    }

    void pillarboxed43AndPortraitVideoBoundsClampWidth()
    {
        // 4:3 video (1440x1080) inside 16:9 (1920x1080) window -> 240px left/right black bars
        const VideoRect vid43 = computeRenderedVideoRect(1920.0, 1080.0, 1440, 1080);
        QVERIFY(vid43.valid);
        QVERIFY(vid43.pillarboxed);
        QVERIFY(!vid43.letterboxed);
        QVERIFY(qAbs(vid43.x - 240.0) < 0.5);
        QVERIFY(qAbs(vid43.width - 1440.0) < 0.5);
        QVERIFY(qAbs(vid43.marginLeft - 240.0) < 0.5);
        QVERIFY(qAbs(vid43.marginRight - 240.0) < 0.5);

        // Toggle ON with 85% max width -> strictly inside [240, 1680], never spilling into black bars
        const SubtitleBoundsRect on43 = computeSubtitleBoundsRect(vid43, 1920.0, 1080.0, true, 85, 5);
        QVERIFY(on43.insideVideoFrame);
        QVERIFY(on43.textX >= vid43.x);
        QVERIFY(on43.textX + on43.textMaxWidth <= vid43.x + vid43.width + 0.01);
        QVERIFY(qAbs(on43.textMaxWidth - 1440.0 * 0.85) < 0.5);

        // Vertical 9:16 video (1080x1920) inside 16:9 (1920x1080) window -> narrow 607.5x1080 strip
        const VideoRect vidVert = computeRenderedVideoRect(1920.0, 1080.0, 1080, 1920);
        QVERIFY(vidVert.valid);
        QVERIFY(vidVert.pillarboxed);
        QVERIFY(qAbs(vidVert.width - 607.5) < 0.5);
        const SubtitleBoundsRect onVert = computeSubtitleBoundsRect(vidVert, 1920.0, 1080.0, true, 85, 0);
        QVERIFY(onVert.textX >= vidVert.x);
        QVERIFY(onVert.textX + onVert.textMaxWidth <= vidVert.x + vidVert.width + 0.01);
        QVERIFY(qAbs(onVert.textMaxWidth - 607.5 * 0.85) < 0.5);
    }

    void resizeZoomRotationAndAspectOverrideRecalculation()
    {
        // Window resize updates bounds proportionally
        const VideoRect small = computeRenderedVideoRect(1280.0, 720.0, 1920, 800);
        const VideoRect full = computeRenderedVideoRect(2560.0, 1440.0, 1920, 800);
        QVERIFY(qAbs(full.height - small.height * 2.0) < 1.0);
        QVERIFY(qAbs(full.y - small.y * 2.0) < 1.0);

        // Aspect override forces 4:3 on a 16:9 video -> becomes pillarboxed
        const VideoRect forced43 = computeRenderedVideoRect(1920.0, 1080.0, 1920, 1080, 0.0, QStringLiteral("4:3"), 0.0, 0);
        QVERIFY(forced43.pillarboxed);
        QVERIFY(qAbs(forced43.width - 1440.0) < 0.5);

        // 90-degree rotation turns 16:9 video into 9:16 portrait -> pillarboxed
        const VideoRect rot90 = computeRenderedVideoRect(1920.0, 1080.0, 1920, 1080, 0.0, QStringLiteral("auto"), 0.0, 90);
        QVERIFY(rot90.pillarboxed);
        QVERIFY(qAbs(rot90.width - 607.5) < 0.5);

        // Zoom in (videoZoom = +1.0 -> 2x scale) expands picture to fill viewport and clamps cleanly
        const VideoRect zoomed = computeRenderedVideoRect(1920.0, 1080.0, 1920, 804, 0.0, QStringLiteral("auto"), 1.0, 0);
        QCOMPARE(zoomed.x, 0.0);
        QCOMPARE(zoomed.y, 0.0);
        QCOMPARE(zoomed.width, 1920.0);
        QCOMPARE(zoomed.height, 1080.0);
        QVERIFY(!zoomed.letterboxed);
        QVERIFY(!zoomed.pillarboxed);
    }

    void mpvStyleMappingEdgeStylesBackgroundAndAssOverride()
    {
        SubtitleConfig cfg;
        // Default state: ASS/SSA styling preserved ("scale"), outline mode, 100% size, center, 85% width
        auto defProps = computeMpvSubtitleProps(cfg);
        QCOMPARE(defProps.subFont, QStringLiteral("Inter"));
        QCOMPARE(defProps.subFontSize, 42.0);
        QCOMPARE(defProps.subBold, false);
        QCOMPARE(defProps.subItalic, false);
        QCOMPARE(defProps.subColor, QStringLiteral("#FFFFFFFF"));
        QCOMPARE(defProps.subBorderStyle, QStringLiteral("outline-and-shadow"));
        QCOMPARE(defProps.subOutlineSize, 1.8);
        QCOMPARE(defProps.subShadowOffset, 0.0);
        QCOMPARE(defProps.subPos, 100.0);
        QCOMPARE(defProps.subAlignX, QStringLiteral("center"));
        QCOMPARE(defProps.subMarginX, 72); // 960 * (100 - 85) / 200
        QCOMPARE(defProps.subAssOverride, QStringLiteral("scale"));
        QCOMPARE(defProps.subFilterSdh, false);

        // Edge styles: None, Drop Shadow, Raised, Depressed
        cfg.edgeStyle = QStringLiteral("none");
        auto noneProps = computeMpvSubtitleProps(cfg);
        QCOMPARE(noneProps.subOutlineSize, 0.0);
        QCOMPARE(noneProps.subShadowOffset, 0.0);

        cfg.edgeStyle = QStringLiteral("shadow");
        cfg.edgeThickness = 2.4;
        auto shProps = computeMpvSubtitleProps(cfg);
        QCOMPARE(shProps.subBorderStyle, QStringLiteral("outline-and-shadow"));
        QCOMPARE(shProps.subOutlineSize, 0.0);
        QVERIFY(shProps.subShadowOffset > 2.0);
        QVERIFY(shProps.subBlur > 0.0);

        cfg.edgeStyle = QStringLiteral("raised");
        auto raisedProps = computeMpvSubtitleProps(cfg);
        QVERIFY(raisedProps.subOutlineSize > 0.5);
        QVERIFY(raisedProps.subShadowOffset > 1.5);

        cfg.edgeStyle = QStringLiteral("depressed");
        auto depProps = computeMpvSubtitleProps(cfg);
        QVERIFY(depProps.subOutlineSize > 1.0);
        QVERIFY(depProps.subShadowOffset > 0.5);

        // Background Box mode switches to background-box with padding mapped to shadow-offset
        cfg.bgColor = QStringLiteral("#14161C");
        cfg.bgOpacity = 70;
        cfg.bgPadding = 12;
        cfg.edgeStyle = QStringLiteral("outline");
        cfg.edgeThickness = 1.5;
        auto bgProps = computeMpvSubtitleProps(cfg);
        QCOMPARE(bgProps.subBorderStyle, QStringLiteral("background-box"));
        QCOMPARE(bgProps.subBackColor, formatMpvColor(QStringLiteral("#14161C"), 70));
        QCOMPARE(bgProps.subShadowOffset, 12.0);
        QCOMPARE(bgProps.subOutlineSize, 1.5);

        // Typography, positioning, spacing, and ASS override ON
        cfg.fontSizePct = 150;
        cfg.fontWeight = QStringLiteral("semibold");
        cfg.italic = true;
        cfg.textColor = QStringLiteral("#FFE066");
        cfg.textOpacity = 80;
        cfg.verticalPosPct = 25;
        cfg.alignX = QStringLiteral("left");
        cfg.maxWidthPct = 70;
        cfg.lineHeight = 1.25;
        cfg.letterSpacing = 1.5;
        cfg.overrideStyled = true;
        cfg.filterSdh = true;

        // Native weight family present -> subBold stays false (avoid double-bolding)
        auto nativeSemi = computeMpvSubtitleProps(cfg, QStringLiteral("Inter SemiBold"), true);
        QCOMPARE(nativeSemi.subFont, QStringLiteral("Inter SemiBold"));
        QCOMPARE(nativeSemi.subBold, false);
        QCOMPARE(nativeSemi.subItalic, true);
        QCOMPARE(nativeSemi.subFontSize, 63.0);
        QCOMPARE(nativeSemi.subColor, formatMpvColor(QStringLiteral("#FFE066"), 80));
        QCOMPARE(nativeSemi.subPos, 75.0);
        QCOMPARE(nativeSemi.subAlignX, QStringLiteral("left"));
        QCOMPARE(nativeSemi.subJustify, QStringLiteral("left"));
        QCOMPARE(nativeSemi.subMarginX, 144); // 960 * (100 - 70) / 200
        QCOMPARE(nativeSemi.subLineSpacing, 8.0);
        QCOMPARE(nativeSemi.subSpacing, 1.5);
        QCOMPARE(nativeSemi.subAssOverride, QStringLiteral("force"));
        QCOMPARE(nativeSemi.subFilterSdh, true);

        // No native semibold family -> falls back to subBold=true
        auto fallbackSemi = computeMpvSubtitleProps(cfg, QStringLiteral("sans-serif"), false);
        QCOMPARE(fallbackSemi.subBold, true);
    }

    void variantMapRoundTripAndClamping()
    {
        QVariantMap bad;
        bad.insert(QStringLiteral("subSizePct"), 999);
        bad.insert(QStringLiteral("subTextOpacity"), 5);
        bad.insert(QStringLiteral("subVerticalPos"), 80);
        bad.insert(QStringLiteral("subMaxWidth"), 20);
        bad.insert(QStringLiteral("subBgOpacity"), -10);
        bad.insert(QStringLiteral("subEdgeThickness"), 40.0);
        bad.insert(QStringLiteral("subLineHeight"), 5.0);
        bad.insert(QStringLiteral("subLetterSpacing"), -10.0);
        bad.insert(QStringLiteral("subAlignX"), QStringLiteral("bogus"));
        bad.insert(QStringLiteral("subEdgeStyle"), QStringLiteral("bogus"));

        const SubtitleConfig norm = SubtitleConfig::fromVariantMap(bad);
        QCOMPARE(norm.fontSizePct, 200);
        QCOMPARE(norm.textOpacity, 25);
        QCOMPARE(norm.verticalPosPct, 40);
        QCOMPARE(norm.maxWidthPct, 50);
        QCOMPARE(norm.bgOpacity, 0);
        QCOMPARE(norm.edgeThickness, 6.0);
        QCOMPARE(norm.lineHeight, 1.8);
        QCOMPARE(norm.letterSpacing, -2.0);
        QCOMPARE(norm.alignX, QStringLiteral("center"));
        QCOMPARE(norm.edgeStyle, QStringLiteral("outline"));

        // Round-trip clean config
        SubtitleConfig orig;
        orig.fontFamily = QStringLiteral("Noto Sans");
        orig.fontSizePct = 135;
        orig.fontWeight = QStringLiteral("bold");
        orig.italic = true;
        orig.textColor = QStringLiteral("#67E8F9");
        orig.textOpacity = 90;
        orig.edgeStyle = QStringLiteral("shadow");
        orig.edgeColor = QStringLiteral("#0F1E3A");
        orig.edgeThickness = 2.6;
        orig.bgColor = QStringLiteral("#14161C");
        orig.bgOpacity = 55;
        orig.bgPadding = 10;
        orig.bgRadius = 8;
        orig.lineHeight = 1.2;
        orig.letterSpacing = 0.8;
        orig.verticalPosPct = 15;
        orig.alignX = QStringLiteral("right");
        orig.maxWidthPct = 75;
        orig.keepInsideVideoFrame = true;
        orig.overrideStyled = true;
        orig.filterSdh = true;

        const SubtitleConfig rt = SubtitleConfig::fromVariantMap(orig.toVariantMap());
        QCOMPARE(rt.fontFamily, orig.fontFamily);
        QCOMPARE(rt.fontSizePct, orig.fontSizePct);
        QCOMPARE(rt.fontWeight, orig.fontWeight);
        QCOMPARE(rt.italic, orig.italic);
        QCOMPARE(rt.textColor, orig.textColor);
        QCOMPARE(rt.textOpacity, orig.textOpacity);
        QCOMPARE(rt.edgeStyle, orig.edgeStyle);
        QCOMPARE(rt.edgeColor, orig.edgeColor);
        QCOMPARE(rt.edgeThickness, orig.edgeThickness);
        QCOMPARE(rt.bgColor, orig.bgColor);
        QCOMPARE(rt.bgOpacity, orig.bgOpacity);
        QCOMPARE(rt.bgPadding, orig.bgPadding);
        QCOMPARE(rt.bgRadius, orig.bgRadius);
        QCOMPARE(rt.lineHeight, orig.lineHeight);
        QCOMPARE(rt.letterSpacing, orig.letterSpacing);
        QCOMPARE(rt.verticalPosPct, orig.verticalPosPct);
        QCOMPARE(rt.alignX, orig.alignX);
        QCOMPARE(rt.maxWidthPct, orig.maxWidthPct);
        QCOMPARE(rt.keepInsideVideoFrame, orig.keepInsideVideoFrame);
        QCOMPARE(rt.overrideStyled, orig.overrideStyled);
        QCOMPARE(rt.filterSdh, orig.filterSdh);
    }
};

QTEST_GUILESS_MAIN(TestSubtitleStyle)
#include "test_subtitle_style.moc"
