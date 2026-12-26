import QtQuick

// Live on-video subtitle preview overlay shown only while adjusting Subtitle Settings
// when no actual subtitle cue is active at the current timestamp.
// Dynamically tracks the true rendered video rectangle across resizes, fullscreen,
// zoom, rotation, aspect-ratio overrides, and video loads.
Item {
    id: root
    clip: true

    property bool active: false
    property string sampleText: "The quick brown fox jumps over the lazy dog."
    property bool showFrameGuide: false

    // Trigger reactive recomputation whenever viewport size, video metadata/transforms, or subtitle layout changes
    property int _geoRev: 0
    onWidthChanged: _geoRev++
    onHeightChanged: _geoRev++

    Connections {
        target: mpv
        function onVideoGeometryChanged() { root._geoRev++ }
        function onTechInfoChanged() { root._geoRev++ }
        function onVideoSettingsChanged() { root._geoRev++ }
    }

    readonly property var videoRect: {
        void(_geoRev)
        return mpv.computeVideoRect(root.width, root.height)
    }

    readonly property var bounds: {
        void(_geoRev)
        return mpv.computeSubtitleBounds(
            root.width, root.height,
            appSettings.subKeepInsideVideo,
            appSettings.subMaxWidth,
            appSettings.subVerticalPos)
    }

    readonly property bool hasBars: videoRect.valid && (videoRect.letterboxed || videoRect.pillarboxed)
    readonly property real activeH: Math.max(120, bounds.containerHeight || root.height)
    readonly property real computedFontPx: Math.max(11, Math.min(96, activeH * (42.0 / 720.0) * (appSettings.subSizePct / 100.0)))

    readonly property int qmlFontWeight: {
        switch (appSettings.subFontWeight) {
        case "medium":   return Font.Medium
        case "semibold": return Font.DemiBold
        case "bold":     return Font.Bold
        default:         return Font.Normal
        }
    }

    readonly property color fgColor: {
        var c = Qt.color(appSettings.subTextColor)
        return Qt.rgba(c.r, c.g, c.b, appSettings.subTextOpacity / 100.0)
    }
    readonly property color edgeCol: Qt.color(appSettings.subEdgeColor)
    readonly property color bgCol: {
        var c = Qt.color(appSettings.subBgColor)
        return Qt.rgba(c.r, c.g, c.b, appSettings.subBgOpacity / 100.0)
    }
    readonly property int textAlignFlag: {
        if (appSettings.subAlignX === "left") return Text.AlignLeft
        if (appSettings.subAlignX === "right") return Text.AlignRight
        return Text.AlignHCenter
    }
    readonly property real shadowDist: Math.max(1.0, appSettings.subEdgeThickness * 1.15)

    visible: active && width > 20 && height > 20
    opacity: visible ? 1.0 : 0.0
    Behavior on opacity { NumberAnimation { duration: 140 } }

    // Subtle video picture boundary guide when Keep Subtitles Inside Video Frame is active on letterboxed/pillarboxed video
    Rectangle {
        visible: root.showFrameGuide && appSettings.subKeepInsideVideo && root.hasBars
        x: root.videoRect.x || 0
        y: root.videoRect.y || 0
        width: root.videoRect.width || 0
        height: root.videoRect.height || 0
        color: "transparent"
        border.width: 1
        border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55)
    }

    // Active subtitle container (either exact rendered video picture box or full viewport)
    Item {
        id: subContainer
        x: root.bounds.containerX || 0
        y: root.bounds.containerY || 0
        width: root.bounds.containerWidth || root.width
        height: root.bounds.containerHeight || root.height
        clip: true

        Item {
            id: lineAnchor
            x: (root.bounds.textX || 0) - subContainer.x
            width: Math.max(40, root.bounds.textMaxWidth || subContainer.width)
            height: bgBox.height
            y: Math.max(8, subContainer.height - (root.bounds.bottomMargin || 24) - height)

            Rectangle {
                id: bgBox
                readonly property real padX: appSettings.subBgOpacity > 0 ? Math.max(4, appSettings.subBgPadding * 1.35) : 0
                readonly property real padY: appSettings.subBgOpacity > 0 ? Math.max(2, appSettings.subBgPadding * 0.75) : 0
                width: Math.min(lineAnchor.width, mainText.implicitWidth + padX * 2)
                height: mainText.implicitHeight + padY * 2
                radius: appSettings.subBgOpacity > 0 ? appSettings.subBgRadius : 0
                color: appSettings.subBgOpacity > 0 ? root.bgCol : "transparent"
                x: {
                    if (appSettings.subAlignX === "left") return 0
                    if (appSettings.subAlignX === "right") return Math.max(0, lineAnchor.width - width)
                    return Math.max(0, (lineAnchor.width - width) * 0.5)
                }

                // Drop shadow / Raised / Depressed secondary pass
                Text {
                    visible: appSettings.subEdgeStyle === "shadow"
                        || appSettings.subEdgeStyle === "raised"
                        || appSettings.subEdgeStyle === "depressed"
                    x: bgBox.padX + (appSettings.subEdgeStyle === "depressed" ? -root.shadowDist * 0.65 : root.shadowDist)
                    y: bgBox.padY + (appSettings.subEdgeStyle === "depressed" ? -root.shadowDist * 0.65 : root.shadowDist)
                    width: Math.max(20, bgBox.width - bgBox.padX * 2)
                    text: root.sampleText
                    color: Qt.rgba(root.edgeCol.r, root.edgeCol.g, root.edgeCol.b,
                                   appSettings.subEdgeStyle === "depressed" ? 0.85 : 0.78)
                    font.family: appSettings.subFont
                    font.pixelSize: Math.round(root.computedFontPx)
                    font.weight: root.qmlFontWeight
                    font.italic: appSettings.subItalic
                    font.letterSpacing: appSettings.subLetterSpacing
                    lineHeight: appSettings.subLineHeight
                    horizontalAlignment: root.textAlignFlag
                    wrapMode: Text.WordWrap
                }

                // Subtle opposite highlight pass for Raised / Depressed bevel
                Text {
                    visible: appSettings.subEdgeStyle === "raised" || appSettings.subEdgeStyle === "depressed"
                    x: bgBox.padX + (appSettings.subEdgeStyle === "raised" ? -0.9 : 0.9)
                    y: bgBox.padY + (appSettings.subEdgeStyle === "raised" ? -0.9 : 0.9)
                    width: Math.max(20, bgBox.width - bgBox.padX * 2)
                    text: root.sampleText
                    color: appSettings.subEdgeStyle === "raised" ? "#55FFFFFF" : "#38FFFFFF"
                    font.family: appSettings.subFont
                    font.pixelSize: Math.round(root.computedFontPx)
                    font.weight: root.qmlFontWeight
                    font.italic: appSettings.subItalic
                    font.letterSpacing: appSettings.subLetterSpacing
                    lineHeight: appSettings.subLineHeight
                    horizontalAlignment: root.textAlignFlag
                    wrapMode: Text.WordWrap
                }

                // Primary subtitle text
                Text {
                    id: mainText
                    x: bgBox.padX
                    y: bgBox.padY
                    width: Math.max(20, lineAnchor.width - bgBox.padX * 2)
                    text: root.sampleText
                    color: root.fgColor
                    font.family: appSettings.subFont
                    font.pixelSize: Math.round(root.computedFontPx)
                    font.weight: root.qmlFontWeight
                    font.italic: appSettings.subItalic
                    font.letterSpacing: appSettings.subLetterSpacing
                    lineHeight: appSettings.subLineHeight
                    horizontalAlignment: root.textAlignFlag
                    wrapMode: Text.WordWrap
                    style: (appSettings.subEdgeStyle === "outline" && appSettings.subEdgeThickness > 0.05)
                        ? Text.Outline
                        : (appSettings.subEdgeStyle === "raised"
                            ? Text.Raised
                            : (appSettings.subEdgeStyle === "depressed" ? Text.Sunken : Text.Normal))
                    styleColor: root.edgeCol
                }
            }
        }
    }
}
