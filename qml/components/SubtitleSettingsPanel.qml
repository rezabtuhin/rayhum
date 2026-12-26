import QtQuick
import QtQuick.Layouts

// Comprehensive Subtitle Settings panel embedded inside SettingsModal's Subtitles section.
// All changes persist immediately via AppSettings and update libmpv live without playback restart.
ColumnLayout {
    id: root
    Layout.fillWidth: true
    spacing: 14

    property string searchQuery: ""
    readonly property bool isSearching: searchQuery.trim().length > 0
    property bool advancedExpanded: false
    property string previewAspect: "2.39:1" // "2.39:1" | "16:9" | "4:3"

    signal customColorRequested(string targetKey, color currentColor, string title)

    function matches(keywords) {
        if (!isSearching) return true
        var q = searchQuery.trim().toLowerCase()
        return (keywords || "").toLowerCase().indexOf(q) >= 0
    }

    function formatDelayMs(sec) {
        var ms = Math.round(sec * 1000)
        if (Math.abs(ms) < 5) return "0 ms"
        return (ms > 0 ? "+" : "") + ms + " ms"
    }

    readonly property var textSwatches: [
        { hex: "#FFFFFF", name: "White" },
        { hex: "#FFE066", name: "Soft Yellow" },
        { hex: "#D6DAE0", name: "Light Gray" },
        { hex: "#67E8F9", name: "Cyan" },
        { hex: "#86EFAC", name: "Green" }
    ]

    readonly property var edgeSwatches: [
        { hex: "#000000", name: "Black" },
        { hex: "#1B1E26", name: "Charcoal" },
        { hex: "#0F1E3A", name: "Deep Navy" },
        { hex: "#FFFFFF", name: "White" }
    ]

    readonly property var bgSwatches: [
        { hex: "#000000", name: "Black" },
        { hex: "#14161C", name: "Smoked Dark" },
        { hex: "#0B162C", name: "Midnight Blue" },
        { hex: "#11221A", name: "Forest Dark" }
    ]

    readonly property int previewFontWeight: {
        switch (appSettings.subFontWeight) {
        case "medium":   return Font.Medium
        case "semibold": return Font.DemiBold
        case "bold":     return Font.Bold
        default:         return Font.Normal
        }
    }

    readonly property color previewFgColor: {
        var c = Qt.color(appSettings.subTextColor)
        return Qt.rgba(c.r, c.g, c.b, appSettings.subTextOpacity / 100.0)
    }
    readonly property color previewEdgeColor: Qt.color(appSettings.subEdgeColor)
    readonly property color previewBgColor: {
        var c = Qt.color(appSettings.subBgColor)
        return Qt.rgba(c.r, c.g, c.b, appSettings.subBgOpacity / 100.0)
    }
    readonly property int previewAlignFlag: {
        if (appSettings.subAlignX === "left") return Text.AlignLeft
        if (appSettings.subAlignX === "right") return Text.AlignRight
        return Text.AlignHCenter
    }

    // =========================================================================
    // LIVE CINEMA PREVIEW STAGE (demonstrates styling & PGS video-frame bounds)
    // =========================================================================
    Rectangle {
        id: previewCard
        visible: !root.isSearching || root.matches("subtitle preview style font size color outline shadow background position frame letterbox pillarbox pgs")
        Layout.fillWidth: true
        Layout.preferredHeight: 220
        radius: 14
        color: "#050608"
        border.width: 1
        border.color: Theme.hairline
        clip: true

        readonly property real viewW: width
        readonly property real viewH: height
        readonly property real aspectVal: previewAspect === "2.39:1" ? 2.39 : (previewAspect === "4:3" ? (4.0 / 3.0) : (16.0 / 9.0))
        readonly property real viewAspect: viewH > 0 ? (viewW / viewH) : (16.0 / 9.0)
        readonly property real vidW: aspectVal > viewAspect ? viewW : (viewH * aspectVal)
        readonly property real vidH: aspectVal > viewAspect ? (viewW / aspectVal) : viewH
        readonly property real vidX: (viewW - vidW) * 0.5
        readonly property real vidY: (viewH - vidH) * 0.5

        readonly property real activeX: appSettings.subKeepInsideVideo ? vidX : 0
        readonly property real activeY: appSettings.subKeepInsideVideo ? vidY : 0
        readonly property real activeW: appSettings.subKeepInsideVideo ? vidW : viewW
        readonly property real activeH: appSettings.subKeepInsideVideo ? vidH : viewH
        readonly property real textScalePx: Math.max(9.5, Math.min(34, activeH * (42.0 / 720.0) * (appSettings.subSizePct / 100.0) * 1.15))
        readonly property real sideMargin: activeW * (100.0 - appSettings.subMaxWidth) / 200.0
        readonly property real textMaxW: Math.max(40, activeW - sideMargin * 2)
        readonly property real bottomOffset: activeH * (appSettings.subKeepInsideVideo ? 0.055 : 0.06) + activeH * (appSettings.subVerticalPos / 100.0)
        readonly property real shadowDist: Math.max(0.8, appSettings.subEdgeThickness * 0.75)

        // Simulated cinema video picture (letterboxed on 2.39:1, pillarboxed on 4:3)
        Rectangle {
            id: simVideoPic
            x: previewCard.vidX
            y: previewCard.vidY
            width: previewCard.vidW
            height: previewCard.vidH
            gradient: Gradient {
                GradientStop { position: 0.0; color: "#1A2334" }
                GradientStop { position: 0.52; color: "#26334A" }
                GradientStop { position: 1.0; color: "#131926" }
            }
            border.width: appSettings.subKeepInsideVideo && root.previewAspect !== "16:9" ? 1 : 0
            border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.65)
            Behavior on x { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            Behavior on y { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            Behavior on height { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

            // Subtle atmospheric horizon accent inside simulated frame
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: -parent.height * 0.12
                width: parent.width * 0.65
                height: parent.height * 0.48
                radius: width / 2
                color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
            }
        }

        // Top overlay toolbar: aspect simulator pills + active bounds readout
        RowLayout {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 10
            spacing: 6
            z: 5

            Row {
                spacing: 4
                Repeater {
                    model: ["2.39:1", "16:9", "4:3"]
                    delegate: Rectangle {
                        required property string modelData
                        readonly property bool isSel: root.previewAspect === modelData
                        width: aspLbl.implicitWidth + 14
                        height: 22
                        radius: 11
                        color: isSel ? "#D8FFFFFF" : "#6612141A"
                        border.width: 1
                        border.color: isSel ? "#FFFFFF" : "#34FFFFFF"

                        Text {
                            id: aspLbl
                            anchors.centerIn: parent
                            text: modelData
                            color: isSel ? "#0C0E13" : "#D8FFFFFF"
                            font.family: Theme.fontBody
                            font.pixelSize: 10
                            font.weight: isSel ? Font.DemiBold : Font.Medium
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.previewAspect = modelData
                        }
                    }
                }
            }

            Item { Layout.fillWidth: true }

            Rectangle {
                implicitWidth: modeLbl.implicitWidth + 14
                implicitHeight: 22
                radius: 11
                color: appSettings.subKeepInsideVideo
                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.28)
                    : "#6612141A"
                border.width: 1
                border.color: appSettings.subKeepInsideVideo
                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.72)
                    : "#30FFFFFF"

                Text {
                    id: modeLbl
                    anchors.centerIn: parent
                    text: appSettings.subKeepInsideVideo ? "Inside video frame" : "Full viewport"
                    color: "#F2FFFFFF"
                    font.family: Theme.fontBody
                    font.pixelSize: 10
                    font.weight: Font.Medium
                }
            }
        }

        // Subtitle bounds container (clamped to video picture when toggle ON, full viewport when OFF)
        Item {
            id: previewBounds
            x: previewCard.activeX
            y: previewCard.activeY
            width: previewCard.activeW
            height: previewCard.activeH
            clip: true
            Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            Behavior on y { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            Behavior on width { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            Behavior on height { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

            Item {
                id: previewLineHost
                x: previewCard.sideMargin
                width: previewCard.textMaxW
                height: previewBox.height
                y: Math.max(28, previewBounds.height - previewCard.bottomOffset - height)
                Behavior on y { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

                Rectangle {
                    id: previewBox
                    readonly property real padX: appSettings.subBgOpacity > 0 ? Math.max(3, appSettings.subBgPadding * 0.7) : 0
                    readonly property real padY: appSettings.subBgOpacity > 0 ? Math.max(2, appSettings.subBgPadding * 0.4) : 0
                    width: Math.min(previewLineHost.width, previewMainText.implicitWidth + padX * 2)
                    height: previewMainText.implicitHeight + padY * 2
                    radius: appSettings.subBgOpacity > 0 ? Math.round(appSettings.subBgRadius * 0.75) : 0
                    color: appSettings.subBgOpacity > 0 ? root.previewBgColor : "transparent"
                    x: {
                        if (appSettings.subAlignX === "left") return 0
                        if (appSettings.subAlignX === "right") return Math.max(0, previewLineHost.width - width)
                        return Math.max(0, (previewLineHost.width - width) * 0.5)
                    }

                    // Shadow / Raised / Depressed pass
                    Text {
                        visible: appSettings.subEdgeStyle === "shadow"
                            || appSettings.subEdgeStyle === "raised"
                            || appSettings.subEdgeStyle === "depressed"
                        x: previewBox.padX + (appSettings.subEdgeStyle === "depressed" ? -previewCard.shadowDist * 0.65 : previewCard.shadowDist)
                        y: previewBox.padY + (appSettings.subEdgeStyle === "depressed" ? -previewCard.shadowDist * 0.65 : previewCard.shadowDist)
                        width: Math.max(20, previewBox.width - previewBox.padX * 2)
                        text: "The quick brown fox jumps over the lazy dog."
                        color: Qt.rgba(root.previewEdgeColor.r, root.previewEdgeColor.g, root.previewEdgeColor.b, 0.80)
                        font.family: appSettings.subFont
                        font.pixelSize: Math.round(previewCard.textScalePx)
                        font.weight: root.previewFontWeight
                        font.italic: appSettings.subItalic
                        font.letterSpacing: appSettings.subLetterSpacing * 0.6
                        lineHeight: appSettings.subLineHeight
                        horizontalAlignment: root.previewAlignFlag
                        wrapMode: Text.WordWrap
                    }

                    // Subtle highlight bevel for Raised / Depressed
                    Text {
                        visible: appSettings.subEdgeStyle === "raised" || appSettings.subEdgeStyle === "depressed"
                        x: previewBox.padX + (appSettings.subEdgeStyle === "raised" ? -0.7 : 0.7)
                        y: previewBox.padY + (appSettings.subEdgeStyle === "raised" ? -0.7 : 0.7)
                        width: Math.max(20, previewBox.width - previewBox.padX * 2)
                        text: "The quick brown fox jumps over the lazy dog."
                        color: appSettings.subEdgeStyle === "raised" ? "#50FFFFFF" : "#35FFFFFF"
                        font.family: appSettings.subFont
                        font.pixelSize: Math.round(previewCard.textScalePx)
                        font.weight: root.previewFontWeight
                        font.italic: appSettings.subItalic
                        font.letterSpacing: appSettings.subLetterSpacing * 0.6
                        lineHeight: appSettings.subLineHeight
                        horizontalAlignment: root.previewAlignFlag
                        wrapMode: Text.WordWrap
                    }

                    Text {
                        id: previewMainText
                        x: previewBox.padX
                        y: previewBox.padY
                        width: Math.max(20, previewLineHost.width - previewBox.padX * 2)
                        text: "The quick brown fox jumps over the lazy dog."
                        color: root.previewFgColor
                        font.family: appSettings.subFont
                        font.pixelSize: Math.round(previewCard.textScalePx)
                        font.weight: root.previewFontWeight
                        font.italic: appSettings.subItalic
                        font.letterSpacing: appSettings.subLetterSpacing * 0.6
                        lineHeight: appSettings.subLineHeight
                        horizontalAlignment: root.previewAlignFlag
                        wrapMode: Text.WordWrap
                        style: (appSettings.subEdgeStyle === "outline" && appSettings.subEdgeThickness > 0.05)
                            ? Text.Outline
                            : (appSettings.subEdgeStyle === "raised"
                                ? Text.Raised
                                : (appSettings.subEdgeStyle === "depressed" ? Text.Sunken : Text.Normal))
                        styleColor: root.previewEdgeColor
                    }
                }
            }
        }
    }

    // =========================================================================
    // GROUP A: TYPOGRAPHY & APPEARANCE
    // =========================================================================
    SubSectionHeading {
        visible: root.matches("subtitle typography font family size weight bold semibold medium italic color opacity edge outline shadow raised depressed background box padding radius spacing line height letter sdh")
        text: "Typography & appearance"
    }

    SubCard {
        visible: root.matches("subtitle typography font family size weight bold semibold medium italic color opacity edge outline shadow raised depressed background box padding radius spacing line height letter sdh")

        // Font Family
        SubRow {
            visible: root.matches("subtitle font family inter sans serif monospace noto liberation roboto cinema")
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 10
                SubLabelBlock {
                    title: "Font family"
                    description: "Typeface used for plain-text subtitles."
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: 7
                    Repeater {
                        model: appSettings.availableSubtitleFonts
                        delegate: Rectangle {
                            required property var modelData
                            readonly property bool isSel: appSettings.subFont.toLowerCase() === modelData.value.toLowerCase()
                            width: fnLbl.implicitWidth + 22
                            height: 29
                            radius: 14
                            color: isSel ? Theme.accent : (fnArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg)
                            border.width: 1
                            border.color: isSel ? "#2CFFFFFF" : Theme.capsuleBorder
                            scale: fnArea.pressed ? 0.96 : 1.0
                            Behavior on color { ColorAnimation { duration: 110 } }
                            Behavior on scale { NumberAnimation { duration: 90 } }

                            Text {
                                id: fnLbl
                                anchors.centerIn: parent
                                text: modelData.label
                                color: isSel ? Theme.onAccent : Theme.inkSoft
                                font.family: modelData.value
                                font.pixelSize: 12
                                font.weight: isSel ? Font.DemiBold : Font.Medium
                            }
                            MouseArea {
                                id: fnArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: appSettings.subFont = modelData.value
                            }
                        }
                    }
                }
            }
        }

        // Font Size (50% - 200%, slider + quick step buttons)
        SubSliderRow {
            visible: root.matches("subtitle font size scale percent bigger smaller")
            title: "Font size"
            description: "Scale subtitle text from 50% to 200%."
            minVal: 50
            maxVal: 200
            stepSize: 5
            defaultValue: 100
            value: appSettings.subSizePct
            valueText: appSettings.subSizePct + "%"
            showSteppers: true
            onValueEdited: (v) => appSettings.subSizePct = Math.round(v)
        }

        // Font Weight & Italic
        SubRow {
            visible: root.matches("subtitle font weight regular medium semibold bold italic style")
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 10
                SubLabelBlock {
                    title: "Weight & style"
                    description: "Adjust text thickness and optional italic slant."
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Flow {
                        Layout.fillWidth: true
                        spacing: 7
                        Repeater {
                            model: [
                                { value: "regular",  label: "Regular",  w: Font.Normal },
                                { value: "medium",   label: "Medium",   w: Font.Medium },
                                { value: "semibold", label: "SemiBold", w: Font.DemiBold },
                                { value: "bold",     label: "Bold",     w: Font.Bold }
                            ]
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool isSel: appSettings.subFontWeight === modelData.value
                                width: wtLbl.implicitWidth + 22
                                height: 29
                                radius: 14
                                color: isSel ? Theme.accent : (wtArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg)
                                border.width: 1
                                border.color: isSel ? "#2CFFFFFF" : Theme.capsuleBorder
                                Behavior on color { ColorAnimation { duration: 110 } }

                                Text {
                                    id: wtLbl
                                    anchors.centerIn: parent
                                    text: modelData.label
                                    color: isSel ? Theme.onAccent : Theme.inkSoft
                                    font.family: Theme.fontBody
                                    font.pixelSize: 12
                                    font.weight: modelData.w
                                }
                                MouseArea {
                                    id: wtArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: appSettings.subFontWeight = modelData.value
                                }
                            }
                        }

                        // Italic toggle pill
                        Rectangle {
                            readonly property bool isSel: appSettings.subItalic
                            width: itLbl.implicitWidth + 22
                            height: 29
                            radius: 14
                            color: isSel ? Theme.accent : (itArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg)
                            border.width: 1
                            border.color: isSel ? "#2CFFFFFF" : Theme.capsuleBorder
                            Behavior on color { ColorAnimation { duration: 110 } }

                            Text {
                                id: itLbl
                                anchors.centerIn: parent
                                text: "Italic"
                                color: isSel ? Theme.onAccent : Theme.inkSoft
                                font.family: Theme.fontBody
                                font.pixelSize: 12
                                font.italic: true
                                font.weight: isSel ? Font.DemiBold : Font.Medium
                            }
                            MouseArea {
                                id: itArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: appSettings.subItalic = !appSettings.subItalic
                            }
                        }
                    }
                }
            }
        }

        // Text Color & Opacity
        SubRow {
            visible: root.matches("subtitle text color swatch white yellow gray cyan green picker opacity transparency")
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 12

                SubColorSwatches {
                    title: "Text color"
                    description: "Choose a preset swatch or pick any custom color."
                    swatches: root.textSwatches
                    currentHex: appSettings.subTextColor
                    onSwatchPicked: (hex) => appSettings.subTextColor = hex
                    onCustomClicked: root.customColorRequested("subText", Qt.color(appSettings.subTextColor), "Subtitle text color")
                }

                SubCompactSlider {
                    label: "Text opacity"
                    minVal: 25
                    maxVal: 100
                    stepSize: 5
                    defaultValue: 100
                    value: appSettings.subTextOpacity
                    valueText: appSettings.subTextOpacity + "%"
                    onValueEdited: (v) => appSettings.subTextOpacity = Math.round(v)
                }
            }
        }

        // Edge / Outline & Shadow
        SubRow {
            visible: root.matches("subtitle edge outline shadow raised depressed border thickness color")
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 12

                SubLabelBlock {
                    title: "Text edge & shadow"
                    description: "Improve subtitle legibility over bright scenes."
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 7
                    Repeater {
                        model: [
                            { value: "none",      label: "None" },
                            { value: "outline",   label: "Uniform Outline" },
                            { value: "shadow",    label: "Drop Shadow" },
                            { value: "raised",    label: "Raised" },
                            { value: "depressed", label: "Depressed" }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            readonly property bool isSel: appSettings.subEdgeStyle === modelData.value
                            width: esLbl.implicitWidth + 22
                            height: 29
                            radius: 14
                            color: isSel ? Theme.accent : (esArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg)
                            border.width: 1
                            border.color: isSel ? "#2CFFFFFF" : Theme.capsuleBorder
                            Behavior on color { ColorAnimation { duration: 110 } }

                            Text {
                                id: esLbl
                                anchors.centerIn: parent
                                text: modelData.label
                                color: isSel ? Theme.onAccent : Theme.inkSoft
                                font.family: Theme.fontBody
                                font.pixelSize: 12
                                font.weight: isSel ? Font.DemiBold : Font.Medium
                            }
                            MouseArea {
                                id: esArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: appSettings.subEdgeStyle = modelData.value
                            }
                        }
                    }
                }

                SubColorSwatches {
                    visible: appSettings.subEdgeStyle !== "none"
                    compactHeader: true
                    title: "Edge color"
                    swatches: root.edgeSwatches
                    currentHex: appSettings.subEdgeColor
                    onSwatchPicked: (hex) => appSettings.subEdgeColor = hex
                    onCustomClicked: root.customColorRequested("subEdge", Qt.color(appSettings.subEdgeColor), "Subtitle edge color")
                }

                SubCompactSlider {
                    visible: appSettings.subEdgeStyle !== "none"
                    label: appSettings.subEdgeStyle === "shadow" ? "Shadow intensity" : "Edge thickness"
                    minVal: 0.0
                    maxVal: 6.0
                    stepSize: 0.2
                    defaultValue: 1.8
                    value: appSettings.subEdgeThickness
                    valueText: appSettings.subEdgeThickness.toFixed(1)
                    onValueEdited: (v) => appSettings.subEdgeThickness = Math.round(v * 10) / 10
                }
            }
        }

        // Background Box
        SubRow {
            visible: root.matches("subtitle background box opacity transparent solid color padding corner radius")
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 12

                SubLabelBlock {
                    title: "Background box"
                    description: "Add a translucent or solid backdrop behind subtitle text."
                }

                SubCompactSlider {
                    label: "Box opacity"
                    minVal: 0
                    maxVal: 100
                    stepSize: 5
                    defaultValue: 0
                    value: appSettings.subBgOpacity
                    valueText: appSettings.subBgOpacity === 0 ? "Off (0%)" : (appSettings.subBgOpacity + "%")
                    onValueEdited: (v) => appSettings.subBgOpacity = Math.round(v)
                }

                SubColorSwatches {
                    visible: appSettings.subBgOpacity > 0
                    compactHeader: true
                    title: "Box color"
                    swatches: root.bgSwatches
                    currentHex: appSettings.subBgColor
                    onSwatchPicked: (hex) => appSettings.subBgColor = hex
                    onCustomClicked: root.customColorRequested("subBg", Qt.color(appSettings.subBgColor), "Subtitle background color")
                }

                SubCompactSlider {
                    visible: appSettings.subBgOpacity > 0
                    label: "Box padding"
                    minVal: 0
                    maxVal: 24
                    stepSize: 1
                    defaultValue: 8
                    value: appSettings.subBgPadding
                    valueText: appSettings.subBgPadding + " px"
                    onValueEdited: (v) => appSettings.subBgPadding = Math.round(v)
                }

                SubCompactSlider {
                    visible: appSettings.subBgOpacity > 0
                    label: "Box corner radius"
                    minVal: 0
                    maxVal: 16
                    stepSize: 1
                    defaultValue: 6
                    value: appSettings.subBgRadius
                    valueText: appSettings.subBgRadius + " px"
                    onValueEdited: (v) => appSettings.subBgRadius = Math.round(v)
                }
            }
        }

        // Collapsible Advanced Spacing & Filtering
        SubRow {
            visible: root.matches("subtitle advanced spacing line height letter spacing sdh hearing impaired")
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Column {
                        Layout.fillWidth: true
                        spacing: 2
                        Text {
                            text: "Advanced spacing & filtering"
                            color: Theme.ink
                            font.family: Theme.fontBody
                            font.pixelSize: 14
                            font.weight: Font.Medium
                        }
                        Text {
                            text: "Line height, letter spacing, and SDH cue filtering."
                            color: Theme.muted
                            font.family: Theme.fontBody
                            font.pixelSize: 12
                        }
                    }

                    Rectangle {
                        Layout.preferredWidth: 28
                        Layout.preferredHeight: 28
                        radius: 14
                        color: advToggleArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg
                        border.width: 1
                        border.color: Theme.capsuleBorder

                        IconGlyph {
                            anchors.centerIn: parent
                            name: (root.advancedExpanded || root.isSearching) ? "chevron-up" : "chevron-down"
                            width: 14
                            height: 14
                            color: Theme.inkSoft
                        }

                        MouseArea {
                            id: advToggleArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.advancedExpanded = !root.advancedExpanded
                        }
                    }
                }

                ColumnLayout {
                    visible: root.advancedExpanded || root.isSearching
                    Layout.fillWidth: true
                    spacing: 12

                    SubCompactSlider {
                        label: "Line height"
                        minVal: 0.8
                        maxVal: 1.8
                        stepSize: 0.05
                        defaultValue: 1.0
                        value: appSettings.subLineHeight
                        valueText: appSettings.subLineHeight.toFixed(2) + "×"
                        onValueEdited: (v) => appSettings.subLineHeight = Math.round(v * 20) / 20
                    }

                    SubCompactSlider {
                        label: "Letter spacing"
                        minVal: -2.0
                        maxVal: 6.0
                        stepSize: 0.2
                        defaultValue: 0.0
                        value: appSettings.subLetterSpacing
                        valueText: (appSettings.subLetterSpacing > 0.05 ? "+" : "") + appSettings.subLetterSpacing.toFixed(1) + " px"
                        onValueEdited: (v) => appSettings.subLetterSpacing = Math.round(v * 10) / 10
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 14

                        Column {
                            Layout.fillWidth: true
                            spacing: 2
                            Text {
                                text: "Hide hearing-impaired (SDH) cues"
                                color: Theme.ink
                                font.family: Theme.fontBody
                                font.pixelSize: 13
                                font.weight: Font.Medium
                            }
                            Text {
                                text: "Strip bracketed descriptions like [music playing] when supported."
                                color: Theme.muted
                                font.family: Theme.fontBody
                                font.pixelSize: 11
                                wrapMode: Text.WordWrap
                                width: parent.width
                            }
                        }

                        SubPillSwitch {
                            checked: appSettings.filterSdh
                            onToggled: (v) => appSettings.filterSdh = v
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // GROUP B: POSITIONING & LAYOUT
    // =========================================================================
    SubSectionHeading {
        visible: root.matches("subtitle position layout keep inside video frame pgs letterbox pillarbox margin vertical bottom alignment left center right max width")
        text: "Positioning & layout"
    }

    SubCard {
        visible: root.matches("subtitle position layout keep inside video frame pgs letterbox pillarbox margin vertical bottom alignment left center right max width")

        // Keep subtitles inside video frame (PGS-style bounds)
        SubRow {
            visible: root.matches("subtitle keep inside video frame pgs letterbox pillarbox bounds black bars")
            RowLayout {
                Layout.fillWidth: true
                spacing: 16

                Column {
                    Layout.fillWidth: true
                    spacing: 3
                    Text {
                        text: "Keep subtitles inside video frame"
                        color: Theme.ink
                        font.family: Theme.fontBody
                        font.pixelSize: 14
                        font.weight: Font.Medium
                    }
                    Text {
                        text: "Constrain text subtitles within the actual video picture bounds instead of black letterbox/pillarbox bars (like PGS subtitles)."
                        color: Theme.muted
                        font.family: Theme.fontBody
                        font.pixelSize: 12
                        wrapMode: Text.WordWrap
                        width: parent.width
                    }
                }

                SubPillSwitch {
                    checked: appSettings.subKeepInsideVideo
                    onToggled: (v) => appSettings.subKeepInsideVideo = v
                }
            }
        }

        // Vertical Position (Bottom Margin: 0% - 40%)
        SubSliderRow {
            visible: root.matches("subtitle vertical position bottom margin height raise lower offset")
            title: "Vertical position (bottom margin)"
            description: "Move subtitles higher or lower from the bottom edge."
            minVal: 0
            maxVal: 40
            stepSize: 1
            defaultValue: 0
            value: appSettings.subVerticalPos
            valueText: appSettings.subVerticalPos + "%"
            onValueEdited: (v) => appSettings.subVerticalPos = Math.round(v)
        }

        // Horizontal Alignment
        SubRow {
            visible: root.matches("subtitle horizontal alignment left center right")
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 10
                SubLabelBlock {
                    title: "Horizontal alignment"
                    description: "Align text inside the active subtitle area."
                }
                Row {
                    spacing: 7
                    Repeater {
                        model: [
                            { value: "left",   label: "Left" },
                            { value: "center", label: "Center" },
                            { value: "right",  label: "Right" }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            readonly property bool isSel: appSettings.subAlignX === modelData.value
                            width: Math.max(76, alLbl.implicitWidth + 24)
                            height: 29
                            radius: 14
                            color: isSel ? Theme.accent : (alArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg)
                            border.width: 1
                            border.color: isSel ? "#2CFFFFFF" : Theme.capsuleBorder
                            Behavior on color { ColorAnimation { duration: 110 } }

                            Text {
                                id: alLbl
                                anchors.centerIn: parent
                                text: modelData.label
                                color: isSel ? Theme.onAccent : Theme.inkSoft
                                font.family: Theme.fontBody
                                font.pixelSize: 12
                                font.weight: isSel ? Font.DemiBold : Font.Medium
                            }
                            MouseArea {
                                id: alArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: appSettings.subAlignX = modelData.value
                            }
                        }
                    }
                }
            }
        }

        // Max Text Width (50% - 100%)
        SubSliderRow {
            visible: root.matches("subtitle max text width wrap line margin")
            title: "Max text width"
            description: "Limit line width so long subtitles wrap cleanly instead of stretching edge to edge."
            minVal: 50
            maxVal: 100
            stepSize: 5
            defaultValue: 85
            value: appSettings.subMaxWidth
            valueText: appSettings.subMaxWidth + "%"
            onValueEdited: (v) => appSettings.subMaxWidth = Math.round(v)
        }
    }

    // =========================================================================
    // GROUP C: SYNC, STYLED SUBTITLES & RESET
    // =========================================================================
    SubSectionHeading {
        visible: root.matches("subtitle delay sync offset timing ass ssa override styled reset defaults")
        text: "Sync & track controls"
    }

    SubCard {
        visible: root.matches("subtitle delay sync offset timing ass ssa override styled reset defaults")

        // Subtitle Delay / Sync Offset (±50 ms)
        SubRow {
            visible: root.matches("subtitle delay sync offset timing milliseconds")
            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                Column {
                    Layout.fillWidth: true
                    spacing: 2
                    Text {
                        text: "Subtitle delay / sync offset"
                        color: Theme.ink
                        font.family: Theme.fontBody
                        font.pixelSize: 14
                        font.weight: Font.Medium
                    }
                    Text {
                        text: "Shift current video subtitles in 50 ms steps. Resets to 0 ms for each new video."
                        color: Theme.muted
                        font.family: Theme.fontBody
                        font.pixelSize: 12
                        wrapMode: Text.WordWrap
                        width: parent.width
                    }
                }

                Row {
                    spacing: 6

                    Rectangle {
                        width: 50; height: 28; radius: 14
                        color: dmArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg
                        border.width: 1; border.color: Theme.capsuleBorder
                        scale: dmArea.pressed ? 0.94 : 1.0
                        Behavior on scale { NumberAnimation { duration: 80 } }
                        Text {
                            anchors.centerIn: parent
                            text: "−50"
                            color: Theme.ink
                            font.family: Theme.fontBody
                            font.features: ({ "tnum": 1 })
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                        }
                        MouseArea {
                            id: dmArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: mpv.setSubDelay(mpv.subDelay - 0.05)
                        }
                    }

                    Rectangle {
                        width: Math.max(66, dvLbl.implicitWidth + 14)
                        height: 28
                        radius: 14
                        color: Theme.isDark ? "#12FFFFFF" : "#80FFFFFF"
                        border.width: 1
                        border.color: Math.abs(mpv.subDelay) >= 0.005 ? Theme.accent : Theme.hairline
                        Text {
                            id: dvLbl
                            anchors.centerIn: parent
                            text: root.formatDelayMs(mpv.subDelay)
                            color: Math.abs(mpv.subDelay) >= 0.005 ? Theme.accent : Theme.ink
                            font.family: Theme.fontBody
                            font.features: ({ "tnum": 1 })
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                        }
                    }

                    Rectangle {
                        width: 50; height: 28; radius: 14
                        color: dpArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg
                        border.width: 1; border.color: Theme.capsuleBorder
                        scale: dpArea.pressed ? 0.94 : 1.0
                        Behavior on scale { NumberAnimation { duration: 80 } }
                        Text {
                            anchors.centerIn: parent
                            text: "+50"
                            color: Theme.ink
                            font.family: Theme.fontBody
                            font.features: ({ "tnum": 1 })
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                        }
                        MouseArea {
                            id: dpArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: mpv.setSubDelay(mpv.subDelay + 0.05)
                        }
                    }

                    Rectangle {
                        visible: Math.abs(mpv.subDelay) >= 0.005
                        width: drLbl.implicitWidth + 16
                        height: 28
                        radius: 14
                        color: drArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg
                        border.width: 1; border.color: Theme.capsuleBorder
                        Text {
                            id: drLbl
                            anchors.centerIn: parent
                            text: "Reset (0 ms)"
                            color: Theme.inkSoft
                            font.family: Theme.fontBody
                            font.pixelSize: 11
                            font.weight: Font.Medium
                        }
                        MouseArea {
                            id: drArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: mpv.setSubDelay(0.0)
                        }
                    }
                }
            }
        }

        // Override Styled Subtitles (ASS/SSA)
        SubRow {
            visible: root.matches("subtitle ass ssa override styled typesetting force")
            RowLayout {
                Layout.fillWidth: true
                spacing: 16

                Column {
                    Layout.fillWidth: true
                    spacing: 2
                    Text {
                        text: "Override styled subtitles"
                        color: Theme.ink
                        font.family: Theme.fontBody
                        font.pixelSize: 14
                        font.weight: Font.Medium
                    }
                    Text {
                        text: "Apply your custom styling and video-frame bounds onto ASS/SSA tracks instead of their embedded typesetting. Bitmap tracks (PGS/VobSub) are unaffected."
                        color: Theme.muted
                        font.family: Theme.fontBody
                        font.pixelSize: 12
                        wrapMode: Text.WordWrap
                        width: parent.width
                    }
                }

                SubPillSwitch {
                    checked: appSettings.subOverrideStyled
                    onToggled: (v) => appSettings.subOverrideStyled = v
                }
            }
        }

        // Reset to Defaults
        SubRow {
            visible: root.matches("subtitle reset defaults restore factory")
            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                Column {
                    Layout.fillWidth: true
                    spacing: 2
                    Text {
                        text: "Reset subtitle settings"
                        color: Theme.ink
                        font.family: Theme.fontBody
                        font.pixelSize: 14
                        font.weight: Font.Medium
                    }
                    Text {
                        text: "Restore typography, colors, edge style, background box, layout, and 0 ms sync delay."
                        color: Theme.muted
                        font.family: Theme.fontBody
                        font.pixelSize: 12
                        wrapMode: Text.WordWrap
                        width: parent.width
                    }
                }

                Rectangle {
                    id: resetSubBtn
                    property bool confirmed: false
                    Timer {
                        id: resetConfirmTimer
                        interval: 1800
                        onTriggered: resetSubBtn.confirmed = false
                    }
                    implicitWidth: Math.max(122, rsbRow.implicitWidth + 24)
                    implicitHeight: 32
                    radius: 16
                    color: confirmed
                        ? Theme.accentMuted
                        : (rsbArea.pressed ? Theme.capsulePressed : (rsbArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg))
                    border.width: 1
                    border.color: confirmed ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55) : Theme.capsuleBorder
                    Behavior on color { ColorAnimation { duration: 130 } }

                    Row {
                        id: rsbRow
                        anchors.centerIn: parent
                        spacing: 5
                        IconGlyph {
                            visible: resetSubBtn.confirmed
                            anchors.verticalCenter: parent.verticalCenter
                            name: "check"
                            width: 13; height: 13
                            strokeWidth: 2.2
                            color: Theme.accent
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: resetSubBtn.confirmed ? "Defaults restored" : "Reset to defaults"
                            color: resetSubBtn.confirmed ? Theme.accent : Theme.ink
                            font.family: Theme.fontBody
                            font.pixelSize: 12
                            font.weight: resetSubBtn.confirmed ? Font.DemiBold : Font.Medium
                        }
                    }

                    MouseArea {
                        id: rsbArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            appSettings.resetSubtitleDefaults()
                            mpv.setSubDelay(0.0)
                            resetSubBtn.confirmed = true
                            resetConfirmTimer.restart()
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // INTERNAL REUSABLE SUBTITLE SETTINGS WIDGETS
    // =========================================================================
    component SubSectionHeading: Text {
        Layout.fillWidth: true
        Layout.leftMargin: 4
        Layout.topMargin: 2
        color: Theme.muted
        font.family: Theme.fontBody
        font.pixelSize: 11
        font.weight: Font.DemiBold
        font.letterSpacing: 0.7
        font.capitalization: Font.AllUppercase
    }

    component SubCard: Rectangle {
        default property alias rows: cardCol.data
        Layout.fillWidth: true
        Layout.preferredHeight: cardCol.implicitHeight
        radius: 14
        color: Theme.isDark ? "#0DFFFFFF" : "#C4FFFFFF"
        border.width: 1
        border.color: Theme.isDark ? "#18FFFFFF" : "#D4FFFFFF"
        clip: true

        ColumnLayout {
            id: cardCol
            anchors.left: parent.left
            anchors.right: parent.right
            spacing: 0
        }
    }

    component SubRow: Item {
        default property alias content: innerCol.data
        Layout.fillWidth: true
        Layout.preferredHeight: innerCol.implicitHeight + 28

        Rectangle {
            visible: parent.y > 1
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            height: 1
            color: Theme.isDark ? "#14FFFFFF" : "#14000000"
        }

        ColumnLayout {
            id: innerCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            spacing: 0
        }
    }

    component SubLabelBlock: Column {
        property string title: ""
        property string description: ""
        Layout.fillWidth: true
        spacing: 2
        Text {
            text: parent.title
            color: Theme.ink
            font.family: Theme.fontBody
            font.pixelSize: 14
            font.weight: Font.Medium
        }
        Text {
            visible: parent.description.length > 0
            text: parent.description
            color: Theme.muted
            font.family: Theme.fontBody
            font.pixelSize: 12
            wrapMode: Text.WordWrap
            width: parent.width
        }
    }

    component SubPillSwitch: Rectangle {
        id: swRoot
        property bool checked: false
        signal toggled(bool value)

        Layout.preferredWidth: 44
        Layout.preferredHeight: 24
        radius: 12
        color: checked ? Theme.accent : (Theme.isDark ? "#28FFFFFF" : "#22000000")
        border.width: 1
        border.color: checked ? "#2CFFFFFF" : Theme.hairline
        Behavior on color { ColorAnimation { duration: 140 } }

        Rectangle {
            width: 20; height: 20; radius: 10
            color: "#FFFFFF"
            border.width: Theme.isDark ? 0 : 1
            border.color: "#18000000"
            anchors.verticalCenter: parent.verticalCenter
            x: swRoot.checked ? parent.width - width - 2 : 2
            Behavior on x { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: swRoot.toggled(!swRoot.checked)
        }
    }

    component SubTrackSlider: Item {
        id: slRoot
        property real minVal: 0
        property real maxVal: 100
        property real stepSize: 1
        property real value: 0
        signal valueEdited(real val)

        readonly property real ratio: maxVal > minVal ? Math.max(0, Math.min(1, (value - minVal) / (maxVal - minVal))) : 0

        function updateFromX(px) {
            if (width <= 0 || maxVal <= minVal) return
            var frac = Math.max(0, Math.min(1, px / width))
            var raw = minVal + frac * (maxVal - minVal)
            if (stepSize > 0) {
                raw = minVal + Math.round((raw - minVal) / stepSize) * stepSize
            }
            raw = Math.max(minVal, Math.min(maxVal, raw))
            slRoot.valueEdited(raw)
        }

        implicitHeight: 24
        Layout.preferredHeight: 24

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            height: 5
            radius: 2.5
            color: Theme.isDark ? "#22FFFFFF" : "#20000000"

            Rectangle {
                width: parent.width * slRoot.ratio
                height: parent.height
                radius: parent.radius
                color: Theme.accent
            }
        }

        Rectangle {
            width: slMouse.pressed ? 16 : 14
            height: width
            radius: width / 2
            anchors.verticalCenter: parent.verticalCenter
            x: Math.max(0, Math.min(parent.width - width, parent.width * slRoot.ratio - width / 2))
            color: "#FFFFFF"
            border.width: 2
            border.color: Theme.accent
            Behavior on width { NumberAnimation { duration: 80 } }
        }

        MouseArea {
            id: slMouse
            anchors.fill: parent
            hoverEnabled: true
            preventStealing: true
            cursorShape: Qt.PointingHandCursor
            onPressed: (mouse) => slRoot.updateFromX(mouse.x)
            onPositionChanged: (mouse) => { if (pressed) slRoot.updateFromX(mouse.x) }
        }
    }

    component SubSliderRow: SubRow {
        id: srRoot
        property string title: ""
        property string description: ""
        property real minVal: 0
        property real maxVal: 100
        property real stepSize: 1
        property real defaultValue: 0
        property real value: 0
        property string valueText: ""
        property bool showSteppers: false
        signal valueEdited(real val)

        readonly property bool isModified: Math.abs(value - defaultValue) > (stepSize * 0.25)

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                SubLabelBlock {
                    title: srRoot.title
                    description: srRoot.description
                }

                Row {
                    spacing: 5
                    Layout.alignment: Qt.AlignVCenter

                    Rectangle {
                        visible: srRoot.showSteppers
                        width: 26; height: 26; radius: 13
                        color: decA.containsMouse ? Theme.capsuleHover : Theme.capsuleBg
                        border.width: 1; border.color: Theme.capsuleBorder
                        opacity: srRoot.value > srRoot.minVal + 0.001 ? 1.0 : 0.35
                        Text { anchors.centerIn: parent; text: "−"; color: Theme.ink; font.pixelSize: 13; font.weight: Font.Bold }
                        MouseArea {
                            id: decA
                            anchors.fill: parent
                            enabled: srRoot.value > srRoot.minVal + 0.001
                            hoverEnabled: true
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: srRoot.valueEdited(Math.max(srRoot.minVal, srRoot.value - srRoot.stepSize))
                        }
                    }

                    Rectangle {
                        width: Math.max(52, srValLbl.implicitWidth + 14)
                        height: 26
                        radius: 13
                        color: srRoot.isModified && srResetA.containsMouse ? Theme.capsuleHover : "transparent"
                        Text {
                            id: srValLbl
                            anchors.centerIn: parent
                            text: srRoot.valueText
                            color: srRoot.isModified ? Theme.accent : Theme.ink
                            font.family: Theme.fontBody
                            font.features: ({ "tnum": 1 })
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                        }
                        MouseArea {
                            id: srResetA
                            anchors.fill: parent
                            enabled: srRoot.isModified
                            hoverEnabled: true
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: srRoot.valueEdited(srRoot.defaultValue)
                        }
                    }

                    Rectangle {
                        visible: srRoot.showSteppers
                        width: 26; height: 26; radius: 13
                        color: incA.containsMouse ? Theme.capsuleHover : Theme.capsuleBg
                        border.width: 1; border.color: Theme.capsuleBorder
                        opacity: srRoot.value < srRoot.maxVal - 0.001 ? 1.0 : 0.35
                        Text { anchors.centerIn: parent; text: "+"; color: Theme.ink; font.pixelSize: 13; font.weight: Font.Bold }
                        MouseArea {
                            id: incA
                            anchors.fill: parent
                            enabled: srRoot.value < srRoot.maxVal - 0.001
                            hoverEnabled: true
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: srRoot.valueEdited(Math.min(srRoot.maxVal, srRoot.value + srRoot.stepSize))
                        }
                    }
                }
            }

            SubTrackSlider {
                Layout.fillWidth: true
                minVal: srRoot.minVal
                maxVal: srRoot.maxVal
                stepSize: srRoot.stepSize
                value: srRoot.value
                onValueEdited: (v) => srRoot.valueEdited(v)
            }
        }
    }

    component SubCompactSlider: ColumnLayout {
        id: csRoot
        property string label: ""
        property real minVal: 0
        property real maxVal: 100
        property real stepSize: 1
        property real defaultValue: 0
        property real value: 0
        property string valueText: ""
        signal valueEdited(real val)

        readonly property bool isModified: Math.abs(value - defaultValue) > (stepSize * 0.25)

        Layout.fillWidth: true
        spacing: 6

        RowLayout {
            Layout.fillWidth: true
            Text {
                Layout.fillWidth: true
                text: csRoot.label
                color: Theme.inkSoft
                font.family: Theme.fontBody
                font.pixelSize: 12
                font.weight: Font.Medium
            }
            Rectangle {
                implicitWidth: csValLbl.implicitWidth + 10
                implicitHeight: 22
                radius: 11
                color: csRoot.isModified && csValA.containsMouse ? Theme.capsuleHover : "transparent"
                Text {
                    id: csValLbl
                    anchors.centerIn: parent
                    text: csRoot.valueText
                    color: csRoot.isModified ? Theme.accent : Theme.muted
                    font.family: Theme.fontBody
                    font.features: ({ "tnum": 1 })
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                }
                MouseArea {
                    id: csValA
                    anchors.fill: parent
                    enabled: csRoot.isModified
                    hoverEnabled: true
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: csRoot.valueEdited(csRoot.defaultValue)
                }
            }
        }

        SubTrackSlider {
            Layout.fillWidth: true
            minVal: csRoot.minVal
            maxVal: csRoot.maxVal
            stepSize: csRoot.stepSize
            value: csRoot.value
            onValueEdited: (v) => csRoot.valueEdited(v)
        }
    }

    component SubColorSwatches: ColumnLayout {
        id: swGrp
        property string title: ""
        property string description: ""
        property bool compactHeader: false
        property var swatches: []
        property string currentHex: "#FFFFFF"
        signal swatchPicked(string hex)
        signal customClicked()

        Layout.fillWidth: true
        spacing: 8

        Column {
            Layout.fillWidth: true
            spacing: 2
            Text {
                text: swGrp.title
                color: swGrp.compactHeader ? Theme.inkSoft : Theme.ink
                font.family: Theme.fontBody
                font.pixelSize: swGrp.compactHeader ? 12 : 14
                font.weight: Font.Medium
            }
            Text {
                visible: !swGrp.compactHeader && swGrp.description.length > 0
                text: swGrp.description
                color: Theme.muted
                font.family: Theme.fontBody
                font.pixelSize: 12
            }
        }

        Flow {
            Layout.fillWidth: true
            spacing: 8

            Repeater {
                model: swGrp.swatches
                delegate: Rectangle {
                    required property var modelData
                    readonly property bool isSel: swGrp.currentHex.toUpperCase() === modelData.hex.toUpperCase()
                    width: 28
                    height: 28
                    radius: 14
                    color: modelData.hex
                    border.width: isSel ? 2.5 : 1
                    border.color: isSel ? Theme.accent : (Theme.isDark ? "#44FFFFFF" : "#36000000")
                    scale: swA.pressed ? 0.90 : (swA.containsMouse ? 1.08 : 1.0)
                    Behavior on scale { NumberAnimation { duration: 90 } }

                    IconGlyph {
                        visible: isSel
                        anchors.centerIn: parent
                        name: "check"
                        width: 13; height: 13
                        strokeWidth: 2.3
                        color: {
                            var c = Qt.color(modelData.hex)
                            return (0.299 * c.r + 0.587 * c.g + 0.114 * c.b) > 0.62 ? "#111318" : "#FFFFFF"
                        }
                    }

                    MouseArea {
                        id: swA
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: swGrp.swatchPicked(modelData.hex)
                    }
                }
            }

            // Custom color picker pill showing current hex + swatch dot
            Rectangle {
                width: cpRow.implicitWidth + 18
                height: 28
                radius: 14
                color: cpA.containsMouse ? Theme.capsuleHover : Theme.capsuleBg
                border.width: 1
                border.color: Theme.capsuleBorder

                Row {
                    id: cpRow
                    anchors.centerIn: parent
                    spacing: 6
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 12; height: 12; radius: 6
                        color: swGrp.currentHex
                        border.width: 1
                        border.color: Theme.isDark ? "#55FFFFFF" : "#40000000"
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Custom (" + swGrp.currentHex + ")"
                        color: Theme.inkSoft
                        font.family: Theme.fontBody
                        font.features: ({ "tnum": 1 })
                        font.pixelSize: 11
                        font.weight: Font.Medium
                    }
                }

                MouseArea {
                    id: cpA
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: swGrp.customClicked()
                }
            }
        }
    }
}
