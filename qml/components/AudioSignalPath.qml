import QtQuick
import QtQuick.Layouts

// Read-only Liquid Glass modal explaining the current song's audio quality and signal path
// in plain language without displacing Lyrics or Queue. Zero playback writes.
Item {
    id: root
    anchors.fill: parent
    visible: openProgress > 0.005

    property bool opened: false
    property real openProgress: opened ? 1.0 : 0.0
    property color accentColor: Theme.accent
    property var signalData: mpv.audioSignalPath

    Behavior on openProgress { NumberAnimation { duration: 155; easing.type: Easing.OutCubic } }

    signal closed(bool returnFocus)

    function open(viaKeyboard) {
        opened = true
        if (viaKeyboard) {
            Qt.callLater(function() { closeBtn.forceActiveFocus(Qt.TabFocusReason) })
        } else {
            modalScope.forceActiveFocus()
        }
    }

    function close(returnFocus) {
        if (!opened) return
        opened = false
        closeBtn.focus = false
        modalScope.focus = false
        root.closed(returnFocus === true)
    }

    function handleEscape() {
        if (!opened) return false
        close(true)
        return true
    }

    readonly property bool isCompact: modalScope.width < 420
    readonly property var sig: signalData || ({})
    readonly property string statusCode: sig.statusCode || "unknown"
    readonly property string statusLabel: sig.statusLabel || "Unknown"
    readonly property string qualityTag: sig.qualityTag || ""
    readonly property string headline: sig.headline || "Audio quality"
    readonly property string headlineSub: sig.headlineSub || ""
    readonly property string footerHint: sig.footerHint || sig.summaryText || ""
    readonly property var stages: sig.stages || []

    readonly property var trackMeta: mpv.currentPath.length > 0 ? mediaLib.mediaInfoFor(mpv.currentPath) : ({})
    readonly property string trackTitle: mpv.tagTitle || trackMeta.title || mpv.mediaTitle || "Now playing"
    readonly property string trackArtist: mpv.artist || trackMeta.artist || ""

    // Semantic hero palette: Green (same rate), Orange (rate changed), Red (unknown), Slate-Blue (checking)
    readonly property color statusDot: {
        if (statusCode === "same-rate") return Theme.isDark ? "#34D37E" : "#159954"
        if (statusCode === "rate-changed") return Theme.isDark ? "#F5AE42" : "#D97706"
        if (statusCode === "checking") return Theme.isDark ? "#60A5FA" : "#2563EB"
        return Theme.isDark ? "#F87171" : "#DC2626"
    }
    readonly property color heroBgTop: {
        if (statusCode === "same-rate") return Theme.isDark ? "#2926C970" : "#22159954"
        if (statusCode === "rate-changed") return Theme.isDark ? "#2CF59E0B" : "#22D97706"
        if (statusCode === "checking") return Theme.isDark ? "#1C60A5FA" : "#162563EB"
        return Theme.isDark ? "#28EF5350" : "#1FDC2626"
    }
    readonly property color heroBgBottom: {
        if (statusCode === "same-rate") return Theme.isDark ? "#1326C970" : "#0F159954"
        if (statusCode === "rate-changed") return Theme.isDark ? "#14F59E0B" : "#0FD97706"
        if (statusCode === "checking") return Theme.isDark ? "#0C60A5FA" : "#0A2563EB"
        return Theme.isDark ? "#13EF5350" : "#0EDC2626"
    }
    readonly property color statusBorder: {
        if (statusCode === "same-rate") return Theme.isDark ? "#4D34D37E" : "#44159954"
        if (statusCode === "rate-changed") return Theme.isDark ? "#52F5AE42" : "#4AD97706"
        if (statusCode === "checking") return Theme.isDark ? "#3D60A5FA" : "#382563EB"
        return Theme.isDark ? "#4DF87171" : "#42DC2626"
    }
    readonly property color statusInk: {
        if (statusCode === "same-rate") return Theme.isDark ? "#8EF2BC" : "#0C6B39"
        if (statusCode === "rate-changed") return Theme.isDark ? "#FFD48A" : "#92400E"
        if (statusCode === "checking") return Theme.isDark ? "#93C5FD" : "#1D4ED8"
        return Theme.isDark ? "#FCA5A5" : "#991B1B"
    }
    readonly property color heroSubInk: {
        if (statusCode === "same-rate") return Theme.isDark ? "#DCF7E8" : "#174A30"
        if (statusCode === "rate-changed") return Theme.isDark ? "#FDEFD6" : "#5C3508"
        if (statusCode === "checking") return Theme.inkSoft
        return Theme.isDark ? "#FDE2E2" : "#6B1D1D"
    }

    // Strict full-window backdrop blocker (blocks hover, clicks, right-clicks, wheel to background)
    Rectangle {
        anchors.fill: parent
        radius: Theme.activeWindowRadius
        color: Theme.isDark ? "#A806070A" : "#6610141C"
        opacity: root.openProgress

        HoverHandler { blocking: true }
        WheelHandler { onWheel: (event) => { event.accepted = true } }
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.AllButtons
            preventStealing: true
            onClicked: (mouse) => {
                if (mouse.button === Qt.LeftButton) root.close(false)
            }
        }
    }

    FocusScope {
        id: modalScope
        anchors.centerIn: parent
        width: Math.min(parent.width - 48, 520)
        readonly property real chromeHeight: headerBar.implicitHeight + heroBand.implicitHeight
            + (footerBand.visible ? footerBand.implicitHeight + 1 : 0) + 3
        readonly property real idealHeight: chromeHeight + stepsCol.implicitHeight + 36
        height: Math.max(240, Math.min(parent.height - 48, idealHeight))
        opacity: root.openProgress
        scale: 0.94 + 0.06 * root.openProgress

        // Subtle dark drop shadow via concentric translucent frame (no extra full-window MultiEffect)
        Rectangle {
            anchors.fill: card
            anchors.margins: -1
            radius: card.radius + 1
            color: "transparent"
            border.width: 1
            border.color: Theme.isDark ? "#66000000" : "#1A0F172A"
        }

        // Liquid Glass Modal Surface
        Rectangle {
            id: card
            anchors.fill: parent
            radius: Theme.radiusHero
            color: Theme.isDark ? "#F218191D" : "#F6F7F9FC"
            border.width: 1
            border.color: Theme.glassRim
            clip: true

            // Soft album-tinted glow limited to the header strip so the hero status color stays clean
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 1
                height: 64
                radius: Math.max(0, card.radius - 1)
                gradient: Gradient {
                    GradientStop {
                        position: 0.0
                        color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b,
                                       Theme.isDark ? 0.14 : 0.09)
                    }
                    GradientStop { position: 1.0; color: "transparent" }
                }
            }

            // Crisp 1px top specular highlight inset inside the rounded top corners
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.topMargin: 1
                anchors.leftMargin: card.radius
                anchors.rightMargin: card.radius
                height: 1
                color: Theme.capsuleSheen
                opacity: 0.78
            }

            // Swallow pointer/wheel events inside the sheet
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onWheel: (wheel) => { wheel.accepted = true }
            }

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

                // 1. Compact Header: mini cover art + track title/artist + Close button
                Item {
                    id: headerBar
                    Layout.fillWidth: true
                    implicitHeight: 64

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: root.isCompact ? 18 : 22
                        anchors.rightMargin: root.isCompact ? 16 : 18
                        spacing: 12

                        Rectangle {
                            Layout.preferredWidth: 38
                            Layout.preferredHeight: 38
                            radius: 8
                            color: Theme.panelActive
                            border.width: 1
                            border.color: Theme.hairline
                            clip: true

                            Image {
                                id: miniArt
                                anchors.fill: parent
                                source: mpv.currentPath.length > 0 ? mediaLib.thumbUrl(mpv.currentPath) : ""
                                sourceSize.width: 80
                                sourceSize.height: 80
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                smooth: true
                                visible: status === Image.Ready && implicitWidth > 0
                            }

                            IconGlyph {
                                anchors.centerIn: parent
                                visible: miniArt.status !== Image.Ready || miniArt.implicitWidth <= 0
                                name: "music"
                                width: 16
                                height: 16
                                color: Theme.muted
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            Text {
                                Layout.fillWidth: true
                                text: root.trackTitle
                                color: Theme.ink
                                font.family: Theme.fontDisplay
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }

                            Text {
                                Layout.fillWidth: true
                                text: root.trackArtist.length > 0
                                    ? (root.trackArtist + " \u00B7 Signal path")
                                    : "Audio signal path"
                                color: Theme.muted
                                font.family: Theme.fontBody
                                font.pixelSize: 12
                                font.weight: Font.Normal
                                elide: Text.ElideRight
                            }
                        }

                        Rectangle {
                            id: closeBtn
                            Layout.preferredWidth: 30
                            Layout.preferredHeight: 30
                            radius: 15
                            color: closeArea.pressed
                                ? Theme.capsulePressed
                                : (closeArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg)
                            border.width: activeFocus ? 2 : 1
                            border.color: activeFocus ? root.accentColor : Theme.hairline
                            activeFocusOnTab: true
                            Accessible.role: Accessible.Button
                            Accessible.name: "Close audio signal path"
                            Behavior on color { ColorAnimation { duration: Theme.animFast } }

                            Keys.onReturnPressed: (event) => {
                                event.accepted = true
                                root.close(true)
                            }
                            Keys.onEnterPressed: (event) => {
                                event.accepted = true
                                root.close(true)
                            }

                            IconGlyph {
                                anchors.centerIn: parent
                                name: "close"
                                width: 13
                                height: 13
                                strokeWidth: 2.0
                                color: closeArea.containsMouse || closeBtn.activeFocus ? Theme.ink : Theme.inkSoft
                            }

                            MouseArea {
                                id: closeArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.close(false)
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.leftMargin: 1
                    Layout.rightMargin: 1
                    Layout.preferredHeight: 1
                    color: root.statusBorder
                    Behavior on color { ColorAnimation { duration: 180 } }
                }

                // 2. Color-coded Hero Quality Summary (Green = same rate, Orange = rate changed, Red = unknown)
                Rectangle {
                    id: heroBand
                    Layout.fillWidth: true
                    Layout.leftMargin: 1
                    Layout.rightMargin: 1
                    implicitHeight: heroCol.implicitHeight + (root.isCompact ? 30 : 36)
                    Accessible.role: Accessible.StaticText
                    Accessible.name: root.statusLabel + ". " + root.headline + ". " + root.headlineSub

                    gradient: Gradient {
                        GradientStop {
                            position: 0.0
                            color: root.heroBgTop
                            Behavior on color { ColorAnimation { duration: 180 } }
                        }
                        GradientStop {
                            position: 1.0
                            color: root.heroBgBottom
                            Behavior on color { ColorAnimation { duration: 180 } }
                        }
                    }

                    // Crisp 3px left status accent bar for immediate visual scanning
                    Rectangle {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: 3
                        color: root.statusDot
                        Behavior on color { ColorAnimation { duration: 180 } }
                    }

                    ColumnLayout {
                        id: heroCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: root.isCompact ? 18 : 22
                        anchors.rightMargin: root.isCompact ? 18 : 22
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 7

                            Rectangle {
                                Layout.alignment: Qt.AlignVCenter
                                width: 8
                                height: 8
                                radius: 4
                                color: root.statusDot
                                Behavior on color { ColorAnimation { duration: 180 } }
                            }

                            Text {
                                Layout.fillWidth: true
                                text: root.qualityTag.length > 0
                                    ? (root.statusLabel + " \u00B7 " + root.qualityTag)
                                    : root.statusLabel
                                color: root.statusInk
                                font.family: Theme.fontBody
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                                Behavior on color { ColorAnimation { duration: 180 } }
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            text: root.headline
                            color: Theme.ink
                            font.family: Theme.fontDisplay
                            font.features: ({ "tnum": 1 })
                            font.pixelSize: root.isCompact ? 22 : 27
                            font.weight: Font.Bold
                            font.letterSpacing: -0.45
                            elide: Text.ElideRight
                        }

                        Text {
                            visible: root.headlineSub.length > 0
                            Layout.fillWidth: true
                            text: root.headlineSub
                            color: root.heroSubInk
                            font.family: Theme.fontBody
                            font.pixelSize: 13
                            font.weight: Font.Normal
                            wrapMode: Text.WordWrap
                            lineHeight: 1.32
                            Behavior on color { ColorAnimation { duration: 180 } }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.leftMargin: 1
                    Layout.rightMargin: 1
                    Layout.preferredHeight: 1
                    color: root.statusBorder
                    Behavior on color { ColorAnimation { duration: 180 } }
                }

                // 3. Step-by-step Audio Journey (smooth scrolling when window is short)
                SmoothScrollView {
                    id: stepsFlick
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    floatingPlayerPadding: false
                    forceDarkChrome: Theme.isDark
                    contentWidth: width
                    contentHeight: stepsCol.implicitHeight + 36

                    Column {
                        id: stepsCol
                        x: root.isCompact ? 18 : 22
                        y: 18
                        width: parent.width - x * 2
                        spacing: 0

                        Repeater {
                            model: root.stages

                            Item {
                                id: stepRow
                                required property var modelData
                                required property int index
                                readonly property bool isLast: index === root.stages.length - 1
                                readonly property bool isVerified: modelData.verified === true
                                readonly property string stepState: modelData.state || "ok"
                                readonly property var nextStage: isLast ? null : root.stages[index + 1]
                                readonly property bool nextUnverified: nextStage !== null && nextStage.verified !== true
                                readonly property color nodeColor: {
                                    if (!isVerified || stepState === "unknown") return Theme.subtle
                                    if (stepState === "changed") return Theme.isDark ? "#F5AE42" : "#C4770A"
                                    return Theme.isDark ? Qt.lighter(root.accentColor, 1.25) : root.accentColor
                                }
                                readonly property color nodeBg: {
                                    if (!isVerified || stepState === "unknown") return "transparent"
                                    return Qt.rgba(nodeColor.r, nodeColor.g, nodeColor.b, Theme.isDark ? 0.16 : 0.12)
                                }
                                readonly property int nodeSize: 30
                                readonly property int bottomPad: isLast ? 0 : 18

                                width: stepsCol.width
                                implicitHeight: Math.max(nodeSize, textArea.implicitHeight) + bottomPad
                                height: implicitHeight

                                // Circular icon node (solid tint for observed steps, hollow ring for OS/hardware handoff)
                                Rectangle {
                                    id: nodeCircle
                                    x: 0
                                    y: 1
                                    width: stepRow.nodeSize
                                    height: stepRow.nodeSize
                                    radius: stepRow.nodeSize / 2
                                    color: stepRow.nodeBg
                                    border.width: stepRow.isVerified ? 1 : 1.5
                                    border.color: stepRow.isVerified
                                        ? Qt.rgba(stepRow.nodeColor.r, stepRow.nodeColor.g, stepRow.nodeColor.b, 0.48)
                                        : (Theme.isDark ? Theme.hairlineStrong : Theme.hairline)

                                    IconGlyph {
                                        anchors.centerIn: parent
                                        name: stepRow.modelData.icon || "info"
                                        width: 15
                                        height: 15
                                        strokeWidth: 1.75
                                        color: stepRow.isVerified ? stepRow.nodeColor : Theme.muted
                                    }
                                }

                                // Solid vertical connector between observed steps; soft fading line across OS handoff
                                Rectangle {
                                    visible: !stepRow.isLast
                                    x: Math.round(nodeCircle.x + nodeCircle.width / 2 - width / 2)
                                    y: nodeCircle.y + nodeCircle.height + 3
                                    width: 1.5
                                    height: Math.max(8, stepRow.height - (nodeCircle.y + nodeCircle.height) - 5)
                                    radius: 1
                                    gradient: Gradient {
                                        GradientStop {
                                            position: 0.0
                                            color: stepRow.isVerified
                                                ? Qt.rgba(stepRow.nodeColor.r, stepRow.nodeColor.g, stepRow.nodeColor.b, 0.45)
                                                : Theme.hairline
                                        }
                                        GradientStop {
                                            position: 1.0
                                            color: stepRow.nextUnverified
                                                ? Theme.hairline
                                                : Qt.rgba(stepRow.nodeColor.r, stepRow.nodeColor.g, stepRow.nodeColor.b, 0.45)
                                        }
                                    }
                                }

                                // Step copy + right-aligned compact readout
                                ColumnLayout {
                                    id: textArea
                                    x: stepRow.nodeSize + 14
                                    y: 0
                                    width: Math.max(140, stepRow.width - x)
                                    spacing: 2

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 10

                                        Text {
                                            Layout.fillWidth: true
                                            text: stepRow.modelData.plainTitle || stepRow.modelData.title || ""
                                            color: stepRow.isVerified ? Theme.ink : Theme.inkSoft
                                            font.family: Theme.fontDisplay
                                            font.pixelSize: 14
                                            font.weight: Font.DemiBold
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            visible: (stepRow.modelData.rightValue || "").length > 0
                                            text: stepRow.modelData.rightValue || ""
                                            color: stepRow.stepState === "changed"
                                                ? root.statusInk
                                                : (stepRow.isVerified ? Theme.inkSoft : Theme.muted)
                                            font.family: Theme.fontBody
                                            font.features: ({ "tnum": 1 })
                                            font.pixelSize: 12
                                            font.weight: stepRow.stepState === "changed" ? Font.DemiBold : Font.Medium
                                        }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: stepRow.modelData.plainLine || stepRow.modelData.primary || "Unknown"
                                        color: Theme.inkSoft
                                        font.family: Theme.fontBody
                                        font.features: ({ "tnum": 1 })
                                        font.pixelSize: 13
                                        font.weight: Font.Normal
                                        wrapMode: Text.WordWrap
                                        lineHeight: 1.28
                                    }

                                    Text {
                                        visible: (stepRow.modelData.plainNote || "").length > 0
                                        Layout.fillWidth: true
                                        topPadding: 1
                                        text: stepRow.modelData.plainNote || ""
                                        color: Theme.muted
                                        font.family: Theme.fontBody
                                        font.pixelSize: 12
                                        font.weight: Font.Normal
                                        wrapMode: Text.WordWrap
                                        lineHeight: 1.28
                                    }
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    visible: footerBand.visible
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: Theme.hairlineSubtle
                }

                // 4. Honest plain-language footer note (transparent Item avoids bottom corner bleed)
                Item {
                    id: footerBand
                    visible: root.footerHint.length > 0
                    Layout.fillWidth: true
                    implicitHeight: footerRow.implicitHeight + 24

                    RowLayout {
                        id: footerRow
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: root.isCompact ? 18 : 22
                        anchors.rightMargin: root.isCompact ? 18 : 22
                        spacing: 10

                        IconGlyph {
                            Layout.alignment: Qt.AlignTop
                            Layout.topMargin: 2
                            name: "info"
                            width: 14
                            height: 14
                            strokeWidth: 1.8
                            color: Theme.muted
                        }

                        Text {
                            Layout.fillWidth: true
                            text: root.footerHint
                            color: Theme.muted
                            font.family: Theme.fontBody
                            font.pixelSize: 12
                            font.weight: Font.Normal
                            wrapMode: Text.WordWrap
                            lineHeight: 1.32
                        }
                    }
                }
            }
        }
    }
}
