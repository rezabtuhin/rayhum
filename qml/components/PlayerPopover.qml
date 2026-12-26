import QtQuick
import QtQuick.Effects
import QtQuick.Layouts

Item {
    id: root

    property string activeKind: ""       // "" | "speed" | "tracks" | "chapters" | "queue" | "picture"
    property string renderedKind: "speed"
    property real anchorCenterX: 0
    property real availableWidth: 800
    property real maxPopoverHeight: 430
    property bool isAudioMode: false
    property color accentColor: Theme.accent
    property color audioGlassBase: "#18191D"

    property string tracksSubTab: "subtitles" // "subtitles" | "audio"

    readonly property bool opened: activeKind.length > 0
    readonly property bool hovered: popHover.hovered
    property real openProgress: opened ? 1.0 : 0.0
    Behavior on openProgress { NumberAnimation { duration: 165; easing.type: Easing.OutCubic } }

    signal loadSubtitleRequested()
    signal openSubtitleSettingsRequested()
    signal interactionOccurred()

    onActiveKindChanged: {
        if (activeKind.length > 0) {
            var switching = (renderedKind !== activeKind && openProgress > 0.2)
            renderedKind = activeKind
            if (switching) contentSwapAnim.restart()
        }
    }

    visible: openProgress > 0.005

    readonly property int targetWidth: {
        switch (renderedKind) {
        case "speed":    return 306
        case "tracks":   return 348
        case "chapters": return 326
        case "queue":    return 338
        case "picture":  return 326
        default:         return 306
        }
    }

    readonly property real activeContentHeight: {
        switch (renderedKind) {
        case "speed":    return speedPanel.implicitHeight + 36
        case "tracks":   return tracksPanel.implicitHeight + 36
        case "chapters": return chaptersPanel.implicitHeight + 36
        case "queue":    return queuePanel.implicitHeight + 36
        case "picture":  return picturePanel.implicitHeight + 36
        default:         return 180
        }
    }

    readonly property color onAccentColor: (0.299 * accentColor.r + 0.587 * accentColor.g + 0.114 * accentColor.b) > 0.62
        ? "#111318" : "#FFFFFF"

    width: Math.min(availableWidth - 40, targetWidth)
    height: Math.max(120, Math.min(maxPopoverHeight, activeContentHeight))
    x: Math.max(20, Math.min(availableWidth - width - 20, anchorCenterX - width / 2))

    Behavior on width  { enabled: root.openProgress > 0.4; NumberAnimation { duration: 175; easing.type: Easing.OutCubic } }
    Behavior on height { enabled: root.openProgress > 0.4; NumberAnimation { duration: 175; easing.type: Easing.OutCubic } }
    Behavior on x      { enabled: root.openProgress > 0.4; NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }

    opacity: openProgress
    transformOrigin: Item.Bottom
    scale: 0.93 + 0.07 * openProgress
    transform: Translate { y: (1.0 - root.openProgress) * 10 }

    HoverHandler { id: popHover }

    NumberAnimation {
        id: contentSwapAnim
        target: contentBody
        property: "opacity"
        from: 0.25
        to: 1.0
        duration: 150
        easing.type: Easing.OutCubic
    }

    // Deep diffused macOS glass elevation shadow
    MultiEffect {
        anchors.fill: popShadowSource
        source: popShadowSource
        shadowEnabled: true
        shadowColor: "#CC000000"
        shadowBlur: 0.90
        shadowHorizontalOffset: 0
        shadowVerticalOffset: 12
        shadowOpacity: 0.78
    }

    Rectangle {
        id: popShadowSource
        anchors.fill: parent
        radius: 18
        color: "#EB18191D"
        visible: false
        layer.enabled: true
    }

    // Sibling rounded alpha mask for true GPU anti-aliased clipping of inner scroll views
    Rectangle {
        id: popClipMask
        anchors.fill: parent
        radius: 18
        color: "#FFFFFF"
        antialiasing: true
        visible: false
        layer.enabled: true
        layer.smooth: true
    }

    // Clipped Liquid Glass Popover Card
    Item {
        anchors.fill: parent
        layer.enabled: true
        layer.smooth: true
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: popClipMask
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
        }

        Rectangle {
            anchors.fill: parent
            color: root.isAudioMode
                ? Qt.rgba(root.audioGlassBase.r, root.audioGlassBase.g, root.audioGlassBase.b, 0.90)
                : "#EB17181C"
            Behavior on color { ColorAnimation { duration: 400 } }
        }

        // Swallow stray clicks & scroll so video doesn't pause or change volume behind popover
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onWheel: (wheel) => { wheel.accepted = true }
        }

        Item {
            id: contentBody
            anchors.fill: parent
            anchors.margins: 18

            // =================================================================
            // PANEL 1: PLAYBACK SPEED & AUDIO DELAY (Audio & Video Theater)
            // =================================================================
            ColumnLayout {
                id: speedPanel
                visible: root.renderedKind === "speed"
                anchors.left: parent.left
                anchors.right: parent.right
                spacing: 14

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    IconGlyph {
                        name: "speed"
                        width: 15; height: 15
                        strokeWidth: 1.9
                        color: root.accentColor
                    }

                    Text {
                        text: "Playback speed"
                        color: "#F5FFFFFF"
                        font.family: Theme.fontDisplay
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        Layout.fillWidth: true
                    }

                    Text {
                        Layout.preferredWidth: 46
                        horizontalAlignment: Text.AlignRight
                        text: Number(mpv.speed).toFixed(2) + "x"
                        color: Math.abs(mpv.speed - 1.0) >= 0.01 ? root.accentColor : "#FFFFFF"
                        font.family: Theme.fontMono
                        font.pixelSize: 13
                        font.weight: Font.Bold
                        Behavior on color { ColorAnimation { duration: 120 } }
                    }

                    PopResetBtn {
                        modified: Math.abs(mpv.speed - 1.0) >= 0.01
                        onClicked: {
                            mpv.setSpeed(1.0)
                            root.interactionOccurred()
                        }
                    }
                }

                // Continuous Tactile Speed Slider (0.25x – 3.00x)
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Item {
                        id: speedSliderWrap
                        Layout.fillWidth: true
                        Layout.preferredHeight: 26

                        readonly property real minSpeed: 0.25
                        readonly property real maxSpeed: 3.0
                        readonly property real normVal: Math.max(0.0, Math.min(1.0, (mpv.speed - minSpeed) / (maxSpeed - minSpeed)))
                        readonly property real normalNotchFrac: (1.0 - minSpeed) / (maxSpeed - minSpeed)

                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            height: 6
                            radius: 3
                            color: "#26FFFFFF"

                            Rectangle {
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                width: Math.max(height, parent.width * speedSliderWrap.normVal)
                                radius: 3
                                color: root.accentColor
                            }
                        }

                        Rectangle {
                            width: 2; height: 12; radius: 1
                            anchors.verticalCenter: parent.verticalCenter
                            x: Math.round(parent.width * speedSliderWrap.normalNotchFrac - width / 2)
                            color: Math.abs(mpv.speed - 1.0) < 0.01 ? "#FFFFFF" : "#66FFFFFF"
                            opacity: 0.85
                        }

                        Rectangle {
                            width: 18; height: 18; radius: 9
                            anchors.verticalCenter: parent.verticalCenter
                            x: Math.max(0, Math.min(parent.width - width,
                                speedSliderWrap.normVal * parent.width - width / 2))
                            color: "#FFFFFF"
                            border.width: (spSliderArea.containsMouse || spSliderArea.pressed) ? 2 : 1
                            border.color: (spSliderArea.containsMouse || spSliderArea.pressed) ? root.accentColor : "#40000000"
                            scale: spSliderArea.pressed ? 1.15 : (spSliderArea.containsMouse ? 1.06 : 1.0)
                            Behavior on scale { NumberAnimation { duration: 95; easing.type: Easing.OutCubic } }
                            Behavior on border.color { ColorAnimation { duration: 110 } }
                        }

                        MouseArea {
                            id: spSliderArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor

                            function applyX(mx, magnetic) {
                                var frac = Math.max(0.0, Math.min(1.0, mx / Math.max(1, width)))
                                var raw = speedSliderWrap.minSpeed + frac * (speedSliderWrap.maxSpeed - speedSliderWrap.minSpeed)
                                var stepped = Math.round(raw * 20.0) / 20.0
                                if (magnetic && Math.abs(stepped - 1.0) <= 0.05) stepped = 1.0
                                mpv.setSpeed(Math.max(speedSliderWrap.minSpeed, Math.min(speedSliderWrap.maxSpeed, stepped)))
                                root.interactionOccurred()
                            }

                            onPressed: (mouse) => applyX(mouse.x, false)
                            onPositionChanged: (mouse) => { if (pressed) applyX(mouse.x, true) }
                            onDoubleClicked: { mpv.setSpeed(1.0); root.interactionOccurred() }
                            onWheel: (wheel) => {
                                wheel.accepted = true
                                var delta = wheel.angleDelta.y > 0 ? 0.05 : -0.05
                                var next = Math.round((mpv.speed + delta) * 20.0) / 20.0
                                mpv.setSpeed(Math.max(speedSliderWrap.minSpeed, Math.min(speedSliderWrap.maxSpeed, next)))
                                root.interactionOccurred()
                            }
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 16

                        Repeater {
                            model: [
                                { val: 0.25, label: "0.25x", frac: 0.0,   align: 0 },
                                { val: 1.0,  label: "1x",    frac: 0.273, align: 1 },
                                { val: 2.0,  label: "2x",    frac: 0.636, align: 1 },
                                { val: 3.0,  label: "3x",    frac: 1.0,   align: 2 }
                            ]
                            delegate: Text {
                                readonly property bool isNear: Math.abs(mpv.speed - modelData.val) < 0.03
                                text: modelData.label
                                color: isNear ? root.accentColor : (spTickArea.containsMouse ? "#F0FFFFFF" : "#80FFFFFF")
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                                font.weight: isNear ? Font.DemiBold : Font.Normal
                                x: modelData.align === 0
                                    ? 0
                                    : (modelData.align === 2
                                        ? (parent.width - width)
                                        : Math.round(parent.width * modelData.frac - width / 2))
                                Behavior on color { ColorAnimation { duration: 100 } }

                                MouseArea {
                                    id: spTickArea
                                    anchors.fill: parent
                                    anchors.margins: -4
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: { mpv.setSpeed(modelData.val); root.interactionOccurred() }
                                }
                            }
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: "#1AFFFFFF" }

                PopStepperRow {
                    label: "Audio delay"
                    valueText: (mpv.audioDelay >= 0 ? "+" : "") + mpv.audioDelay.toFixed(1) + "s"
                    modified: Math.abs(mpv.audioDelay) >= 0.05
                    onMinus: { mpv.setAudioDelay(mpv.audioDelay - 0.1); root.interactionOccurred() }
                    onPlus:  { mpv.setAudioDelay(mpv.audioDelay + 0.1); root.interactionOccurred() }
                    onReset: { mpv.setAudioDelay(0.0); root.interactionOccurred() }
                }
            }

            // =================================================================
            // PANEL 2: AUDIO & SUBTITLES (Video Theater)
            // =================================================================
            ColumnLayout {
                id: tracksPanel
                visible: root.renderedKind === "tracks"
                anchors.left: parent.left
                anchors.right: parent.right
                spacing: 12

                // Header + Load external subtitle file button
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    IconGlyph {
                        name: "subtitles"
                        width: 15; height: 15
                        strokeWidth: 1.9
                        color: root.accentColor
                    }

                    Text {
                        text: "Audio & Subtitles"
                        color: "#F5FFFFFF"
                        font.family: Theme.fontDisplay
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        Layout.fillWidth: true
                    }

                    Rectangle {
                        Layout.preferredWidth: loadSubLbl.implicitWidth + 16
                        Layout.preferredHeight: 24
                        radius: 12
                        color: loadSubArea.pressed ? "#30FFFFFF" : (loadSubArea.containsMouse ? "#22FFFFFF" : "#12FFFFFF")
                        border.width: 1
                        border.color: "#24FFFFFF"
                        scale: loadSubArea.pressed ? 0.94 : 1.0
                        Behavior on color { ColorAnimation { duration: 100 } }
                        Behavior on scale { NumberAnimation { duration: 85 } }

                        Text {
                            id: loadSubLbl
                            anchors.centerIn: parent
                            text: "Load file"
                            color: "#EBFFFFFF"
                            font.family: Theme.fontBody
                            font.pixelSize: 11
                            font.weight: Font.Medium
                        }
                        MouseArea {
                            id: loadSubArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.loadSubtitleRequested()
                        }
                    }
                }

                // Compact 2-way Segmented Pill Switcher (Subtitles | Audio)
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 32
                    radius: 10
                    color: "#12FFFFFF"
                    border.width: 1
                    border.color: "#1CFFFFFF"

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 3
                        spacing: 3

                        Repeater {
                            model: [
                                { id: "subtitles", label: mpv.subtitleTracks.length > 0 ? ("Subtitles (" + mpv.subtitleTracks.length + ")") : "Subtitles" },
                                { id: "audio",     label: mpv.audioTracks.length > 0 ? ("Audio (" + mpv.audioTracks.length + ")") : "Audio" }
                            ]
                            delegate: Rectangle {
                                readonly property bool isSel: root.tracksSubTab === modelData.id
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: 7
                                color: isSel ? root.accentColor : (trTabArea.containsMouse ? "#18FFFFFF" : "transparent")
                                Behavior on color { ColorAnimation { duration: 120 } }

                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.label
                                    color: isSel ? root.onAccentColor : "#CCFFFFFF"
                                    font.family: Theme.fontBody
                                    font.pixelSize: 12
                                    font.weight: isSel ? Font.DemiBold : Font.Medium
                                }

                                MouseArea {
                                    id: trTabArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        root.tracksSubTab = modelData.id
                                        tracksScroll.contentY = 0
                                        root.interactionOccurred()
                                    }
                                }
                            }
                        }
                    }
                }

                // Scrollable Track List (bounded so popover stays sleek and never hits top bar)
                SmoothScrollView {
                    id: tracksScroll
                    forceDarkChrome: true
                    floatingPlayerPadding: false
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(Math.max(100, root.maxPopoverHeight - 210),
                        root.tracksSubTab === "subtitles" ? subTracksCol.implicitHeight : audTracksCol.implicitHeight)
                    contentWidth: width
                    contentHeight: root.tracksSubTab === "subtitles" ? subTracksCol.implicitHeight : audTracksCol.implicitHeight

                    // Subtitles list (Primary + optional Secondary dual subtitle)
                    ColumnLayout {
                        id: subTracksCol
                        visible: root.tracksSubTab === "subtitles"
                        width: parent.width
                        spacing: 3

                        PopOptionRow {
                            label: "Off"
                            checked: mpv.currentSubId <= 0 || !mpv.subVisible
                            onClicked: { mpv.selectSubtitleTrack(0); root.interactionOccurred() }
                        }
                        Repeater {
                            model: mpv.subtitleTracks
                            delegate: PopOptionRow {
                                label: modelData.label
                                checked: modelData.id === mpv.currentSubId && mpv.subVisible
                                onClicked: { mpv.selectSubtitleTrack(modelData.id); root.interactionOccurred() }
                            }
                        }

                        // Dual secondary subtitles when multiple subtitle tracks exist
                        Rectangle {
                            visible: mpv.subtitleTracks.length > 1
                            Layout.fillWidth: true
                            Layout.topMargin: 6
                            Layout.bottomMargin: 2
                            height: 1
                            color: "#1AFFFFFF"
                        }
                        Text {
                            visible: mpv.subtitleTracks.length > 1
                            text: "Secondary subtitle"
                            color: "#88FFFFFF"
                            font.family: Theme.fontBody
                            font.pixelSize: 11
                            font.weight: Font.Medium
                            Layout.leftMargin: 8
                            Layout.bottomMargin: 2
                        }
                        PopOptionRow {
                            visible: mpv.subtitleTracks.length > 1
                            label: "None"
                            checked: mpv.currentSecondarySubId <= 0
                            onClicked: { mpv.selectSecondarySubtitleTrack(0); root.interactionOccurred() }
                        }
                        Repeater {
                            model: mpv.subtitleTracks.length > 1 ? mpv.subtitleTracks : []
                            delegate: PopOptionRow {
                                label: modelData.label
                                checked: modelData.id === mpv.currentSecondarySubId
                                onClicked: { mpv.selectSecondarySubtitleTrack(modelData.id); root.interactionOccurred() }
                            }
                        }
                    }

                    // Audio tracks list
                    ColumnLayout {
                        id: audTracksCol
                        visible: root.tracksSubTab === "audio"
                        width: parent.width
                        spacing: 3

                        PopOptionRow {
                            label: "Disabled"
                            checked: mpv.currentAudioId <= 0
                            onClicked: { mpv.selectAudioTrack(0); root.interactionOccurred() }
                        }
                        Repeater {
                            model: mpv.audioTracks
                            delegate: PopOptionRow {
                                label: modelData.label
                                checked: modelData.id === mpv.currentAudioId
                                onClicked: { mpv.selectAudioTrack(modelData.id); root.interactionOccurred() }
                            }
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: "#1AFFFFFF" }

                // Subtitle Timing, Size, Video-Frame Bounds & Full Style Settings (Subtitles tab)
                ColumnLayout {
                    visible: root.tracksSubTab === "subtitles"
                    Layout.fillWidth: true
                    spacing: 10

                    PopStepperRow {
                        label: "Subtitle delay"
                        valueText: {
                            var ms = Math.round(mpv.subDelay * 1000)
                            if (Math.abs(ms) < 5) return "0 ms"
                            return (ms > 0 ? "+" : "") + ms + " ms"
                        }
                        modified: Math.abs(mpv.subDelay) >= 0.005
                        onMinus: { mpv.setSubDelay(mpv.subDelay - 0.05); root.interactionOccurred() }
                        onPlus:  { mpv.setSubDelay(mpv.subDelay + 0.05); root.interactionOccurred() }
                        onReset: { mpv.setSubDelay(0.0); root.interactionOccurred() }
                    }

                    PopStepperRow {
                        label: "Subtitle size"
                        valueText: appSettings.subSizePct + "%"
                        modified: appSettings.subSizePct !== 100
                        onMinus: { appSettings.subSizePct = Math.max(50, appSettings.subSizePct - 5); root.interactionOccurred() }
                        onPlus:  { appSettings.subSizePct = Math.min(200, appSettings.subSizePct + 5); root.interactionOccurred() }
                        onReset: { appSettings.subSizePct = 100; root.interactionOccurred() }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Text {
                            Layout.fillWidth: true
                            text: "Keep inside video frame"
                            color: "#D8FFFFFF"
                            font.family: Theme.fontBody
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            elide: Text.ElideRight
                        }

                        Rectangle {
                            Layout.preferredWidth: 38
                            Layout.preferredHeight: 20
                            radius: 10
                            color: appSettings.subKeepInsideVideo ? root.accentColor : "#2EFFFFFF"
                            Behavior on color { ColorAnimation { duration: 130 } }

                            Rectangle {
                                width: 16; height: 16; radius: 8
                                color: "#FFFFFF"
                                anchors.verticalCenter: parent.verticalCenter
                                x: appSettings.subKeepInsideVideo ? parent.width - width - 2 : 2
                                Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    appSettings.subKeepInsideVideo = !appSettings.subKeepInsideVideo
                                    root.interactionOccurred()
                                }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 32
                        radius: 9
                        color: subStyleBtnArea.pressed ? "#28FFFFFF" : (subStyleBtnArea.containsMouse ? "#1CFFFFFF" : "#12FFFFFF")
                        border.width: 1
                        border.color: subStyleBtnArea.containsMouse ? "#38FFFFFF" : "#1EFFFFFF"
                        Behavior on color { ColorAnimation { duration: 110 } }

                        Row {
                            anchors.centerIn: parent
                            spacing: 6
                            IconGlyph {
                                anchors.verticalCenter: parent.verticalCenter
                                name: "sliders"
                                width: 13; height: 13
                                strokeWidth: 1.9
                                color: root.accentColor
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Subtitle appearance & position..."
                                color: "#F2FFFFFF"
                                font.family: Theme.fontBody
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }
                        }

                        MouseArea {
                            id: subStyleBtnArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.openSubtitleSettingsRequested()
                                root.interactionOccurred()
                            }
                        }
                    }
                }

                // Quick Audio delay stepper (Audio tab)
                PopStepperRow {
                    visible: root.tracksSubTab === "audio"
                    label: "Audio delay"
                    valueText: (mpv.audioDelay >= 0 ? "+" : "") + mpv.audioDelay.toFixed(1) + "s"
                    modified: Math.abs(mpv.audioDelay) >= 0.05
                    onMinus: { mpv.setAudioDelay(mpv.audioDelay - 0.1); root.interactionOccurred() }
                    onPlus:  { mpv.setAudioDelay(mpv.audioDelay + 0.1); root.interactionOccurred() }
                    onReset: { mpv.setAudioDelay(0.0); root.interactionOccurred() }
                }
            }

            // =================================================================
            // PANEL 3: CHAPTERS (Video Theater)
            // =================================================================
            ColumnLayout {
                id: chaptersPanel
                visible: root.renderedKind === "chapters"
                anchors.left: parent.left
                anchors.right: parent.right
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    IconGlyph {
                        name: "chapters"
                        width: 15; height: 15
                        strokeWidth: 1.9
                        color: root.accentColor
                    }

                    Text {
                        text: "Chapters"
                        color: "#F5FFFFFF"
                        font.family: Theme.fontDisplay
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        Layout.fillWidth: true
                    }

                    Text {
                        text: mpv.chapters.length === 1 ? "1 chapter" : (mpv.chapters.length + " chapters")
                        color: "#88FFFFFF"
                        font.family: Theme.fontMono
                        font.pixelSize: 11
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: "#1AFFFFFF" }

                SmoothScrollView {
                    forceDarkChrome: true
                    floatingPlayerPadding: false
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(Math.max(100, root.maxPopoverHeight - 86), chaptersCol.implicitHeight)
                    contentWidth: width
                    contentHeight: chaptersCol.implicitHeight

                    ColumnLayout {
                        id: chaptersCol
                        width: parent.width
                        spacing: 3

                        Text {
                            visible: mpv.chapters.length === 0
                            text: "No chapters in this file."
                            color: "#88FFFFFF"
                            font.family: Theme.fontBody
                            font.pixelSize: 12
                            Layout.leftMargin: 6
                        }

                        Repeater {
                            model: mpv.chapters
                            delegate: Rectangle {
                                id: chRowItem
                                readonly property bool isCur: modelData.index === mpv.currentChapter
                                Layout.fillWidth: true
                                Layout.preferredHeight: 38
                                radius: 10
                                color: isCur
                                    ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.20)
                                    : (chRowArea.containsMouse ? "#1CFFFFFF" : "transparent")
                                Behavior on color { ColorAnimation { duration: 100 } }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    spacing: 10

                                    Rectangle {
                                        width: 6; height: 6; radius: 3
                                        color: chRowItem.isCur ? root.accentColor : "#33FFFFFF"
                                    }

                                    Text {
                                        text: modelData.title
                                        color: chRowItem.isCur ? "#FFFFFF" : "#D6FFFFFF"
                                        font.family: Theme.fontBody
                                        font.pixelSize: 13
                                        font.weight: chRowItem.isCur ? Font.DemiBold : Font.Normal
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }

                                    Text {
                                        text: modelData.timeText
                                        color: chRowItem.isCur ? root.accentColor : "#88FFFFFF"
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                    }
                                }

                                MouseArea {
                                    id: chRowArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        mpv.jumpToChapter(modelData.index)
                                        root.interactionOccurred()
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // =================================================================
            // PANEL 4: UP NEXT QUEUE (Video Theater)
            // =================================================================
            ColumnLayout {
                id: queuePanel
                visible: root.renderedKind === "queue"
                anchors.left: parent.left
                anchors.right: parent.right
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    IconGlyph {
                        name: "queue"
                        width: 15; height: 15
                        strokeWidth: 1.9
                        color: root.accentColor
                    }

                    Text {
                        text: "Up next"
                        color: "#F5FFFFFF"
                        font.family: Theme.fontDisplay
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                    }

                    Text {
                        text: mpv.playlistCount > 0 ? String(mpv.playlistCount) : ""
                        color: "#80FFFFFF"
                        font.family: Theme.fontMono
                        font.pixelSize: 11
                        Layout.fillWidth: true
                    }

                    // Shuffle compact icon button
                    Rectangle {
                        Layout.preferredWidth: 28
                        Layout.preferredHeight: 28
                        radius: 8
                        color: mpv.shuffled
                            ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.24)
                            : (pqShufArea.containsMouse ? "#22FFFFFF" : "transparent")
                        scale: pqShufArea.pressed ? 0.90 : 1.0
                        Behavior on color { ColorAnimation { duration: 110 } }
                        Behavior on scale { NumberAnimation { duration: 85 } }

                        IconGlyph {
                            anchors.centerIn: parent
                            name: "shuffle"
                            width: 15; height: 15
                            strokeWidth: 1.9
                            color: mpv.shuffled ? root.accentColor : "#CCFFFFFF"
                        }
                        MouseArea {
                            id: pqShufArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: { mpv.toggleShuffle(); root.interactionOccurred() }
                        }
                    }

                    // Clear upcoming pill
                    Rectangle {
                        visible: mpv.playlistCount > 1
                        Layout.preferredWidth: pqClrLbl.implicitWidth + 14
                        Layout.preferredHeight: 24
                        radius: 12
                        color: pqClrArea.pressed ? "#30FFFFFF" : (pqClrArea.containsMouse ? "#22FFFFFF" : "#12FFFFFF")
                        border.width: 1
                        border.color: "#22FFFFFF"
                        Behavior on color { ColorAnimation { duration: 100 } }

                        Text {
                            id: pqClrLbl
                            anchors.centerIn: parent
                            text: "Clear"
                            color: "#D6FFFFFF"
                            font.family: Theme.fontBody
                            font.pixelSize: 11
                            font.weight: Font.Medium
                        }
                        MouseArea {
                            id: pqClrArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: { mpv.clearPlaylist(); root.interactionOccurred() }
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: "#1AFFFFFF" }

                SmoothScrollView {
                    forceDarkChrome: true
                    floatingPlayerPadding: false
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(Math.max(100, root.maxPopoverHeight - 90), queueCol.implicitHeight)
                    contentWidth: width
                    contentHeight: queueCol.implicitHeight

                    ColumnLayout {
                        id: queueCol
                        width: parent.width
                        spacing: 3

                        Text {
                            visible: mpv.playlistItems.length === 0
                            text: "Queue is empty."
                            color: "#88FFFFFF"
                            font.family: Theme.fontBody
                            font.pixelSize: 12
                            Layout.leftMargin: 6
                        }

                        Repeater {
                            model: mpv.playlistItems
                            delegate: Rectangle {
                                id: pqRowItem
                                readonly property bool isCur: modelData.current === true
                                Layout.fillWidth: true
                                Layout.preferredHeight: 38
                                radius: 10
                                color: isCur
                                    ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.20)
                                    : (pqRowArea.containsMouse ? "#1CFFFFFF" : "transparent")
                                Behavior on color { ColorAnimation { duration: 100 } }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    spacing: 10

                                    Item {
                                        Layout.preferredWidth: 18
                                        Layout.preferredHeight: 18
                                        IconGlyph {
                                            visible: pqRowItem.isCur || pqRowArea.containsMouse
                                            anchors.centerIn: parent
                                            name: (pqRowItem.isCur && !mpv.paused) ? "pause" : "play"
                                            width: 11; height: 11
                                            color: pqRowItem.isCur ? root.accentColor : "#FFFFFF"
                                        }
                                        Text {
                                            visible: !pqRowItem.isCur && !pqRowArea.containsMouse
                                            anchors.centerIn: parent
                                            text: String(index + 1)
                                            color: "#77FFFFFF"
                                            font.family: Theme.fontMono
                                            font.pixelSize: 11
                                        }
                                    }

                                    Text {
                                        text: modelData.title
                                        color: pqRowItem.isCur ? root.accentColor : "#E0FFFFFF"
                                        font.family: Theme.fontBody
                                        font.pixelSize: 13
                                        font.weight: pqRowItem.isCur ? Font.DemiBold : Font.Normal
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                }

                                MouseArea {
                                    id: pqRowArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        mpv.playPlaylistIndex(modelData.index)
                                        root.interactionOccurred()
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // =================================================================
            // PANEL 5: PICTURE CONTROLS (Video Theater — No Stream Info!)
            // =================================================================
            ColumnLayout {
                id: picturePanel
                visible: root.renderedKind === "picture"
                anchors.left: parent.left
                anchors.right: parent.right
                spacing: 14

                // Header + Always-visible Reset button
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    IconGlyph {
                        name: "sliders"
                        width: 15; height: 15
                        strokeWidth: 1.9
                        color: root.accentColor
                    }

                    Text {
                        text: "Picture"
                        color: "#F5FFFFFF"
                        font.family: Theme.fontDisplay
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        Layout.fillWidth: true
                    }

                    PopResetBtn {
                        modified: Math.abs(mpv.videoZoom) >= 0.01 || mpv.videoRotate !== 0 || mpv.aspectOverride !== "auto"
                        onClicked: {
                            mpv.resetVideoTransforms()
                            root.interactionOccurred()
                        }
                    }
                }

                // Enhancements: Clean macOS pill switches
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    PopToggleRow {
                        label: "Deband"
                        checked: mpv.deband
                        onToggled: (v) => { mpv.setDeband(v); root.interactionOccurred() }
                    }

                    PopToggleRow {
                        label: "Deinterlace"
                        checked: mpv.deinterlace
                        onToggled: (v) => { mpv.setDeinterlace(v); root.interactionOccurred() }
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: "#1AFFFFFF" }

                // Aspect ratio segmented bar
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Text {
                        text: "Aspect ratio"
                        color: "#A8FFFFFF"
                        font.family: Theme.fontBody
                        font.pixelSize: 12
                        font.weight: Font.Medium
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 32
                        radius: 10
                        color: "#12FFFFFF"
                        border.width: 1
                        border.color: "#1CFFFFFF"

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 3
                            spacing: 3

                            Repeater {
                                model: ["auto", "16:9", "4:3", "2.35:1"]
                                delegate: Rectangle {
                                    readonly property bool isSel: mpv.aspectOverride === modelData
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    radius: 7
                                    color: isSel ? root.accentColor : (arArea.containsMouse ? "#18FFFFFF" : "transparent")
                                    Behavior on color { ColorAnimation { duration: 120 } }

                                    Text {
                                        anchors.centerIn: parent
                                        text: modelData === "auto" ? "Auto" : modelData
                                        color: isSel ? root.onAccentColor : "#D6FFFFFF"
                                        font.family: Theme.fontBody
                                        font.pixelSize: 12
                                        font.weight: isSel ? Font.DemiBold : Font.Medium
                                    }

                                    MouseArea {
                                        id: arArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: { mpv.setAspectOverride(modelData); root.interactionOccurred() }
                                    }
                                }
                            }
                        }
                    }
                }

                // Continuous Zoom Slider (50% – 200%, 100% center home notch, matches Speed slider!)
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: "Zoom"
                            color: "#A8FFFFFF"
                            font.family: Theme.fontBody
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            Layout.fillWidth: true
                        }
                        Text {
                            text: Math.round(Math.pow(2, mpv.videoZoom) * 100) + "%"
                            color: Math.abs(mpv.videoZoom) >= 0.01 ? root.accentColor : "#EBFFFFFF"
                            font.family: Theme.fontMono
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                        }
                    }

                    Item {
                        id: zoomSliderWrap
                        Layout.fillWidth: true
                        Layout.preferredHeight: 24

                        readonly property real minZ: -1.0
                        readonly property real maxZ: 1.0
                        readonly property real normVal: Math.max(0.0, Math.min(1.0, (mpv.videoZoom - minZ) / (maxZ - minZ)))

                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            height: 6
                            radius: 3
                            color: "#26FFFFFF"

                            Rectangle {
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                width: Math.max(height, parent.width * zoomSliderWrap.normVal)
                                radius: 3
                                color: root.accentColor
                            }
                        }

                        // 100% center notch
                        Rectangle {
                            width: 2; height: 12; radius: 1
                            anchors.verticalCenter: parent.verticalCenter
                            x: Math.round(parent.width * 0.5 - width / 2)
                            color: Math.abs(mpv.videoZoom) < 0.01 ? "#FFFFFF" : "#66FFFFFF"
                            opacity: 0.85
                        }

                        Rectangle {
                            width: 18; height: 18; radius: 9
                            anchors.verticalCenter: parent.verticalCenter
                            x: Math.max(0, Math.min(parent.width - width,
                                zoomSliderWrap.normVal * parent.width - width / 2))
                            color: "#FFFFFF"
                            border.width: (zmArea.containsMouse || zmArea.pressed) ? 2 : 1
                            border.color: (zmArea.containsMouse || zmArea.pressed) ? root.accentColor : "#40000000"
                            scale: zmArea.pressed ? 1.15 : (zmArea.containsMouse ? 1.06 : 1.0)
                            Behavior on scale { NumberAnimation { duration: 95; easing.type: Easing.OutCubic } }
                            Behavior on border.color { ColorAnimation { duration: 110 } }
                        }

                        MouseArea {
                            id: zmArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor

                            function applyZoomX(mx, magnetic) {
                                var frac = Math.max(0.0, Math.min(1.0, mx / Math.max(1, width)))
                                var z = zoomSliderWrap.minZ + frac * (zoomSliderWrap.maxZ - zoomSliderWrap.minZ)
                                z = Math.round(z * 20.0) / 20.0
                                if (magnetic && Math.abs(z) <= 0.05) z = 0.0
                                mpv.setVideoZoom(z)
                                root.interactionOccurred()
                            }

                            onPressed: (mouse) => applyZoomX(mouse.x, false)
                            onPositionChanged: (mouse) => { if (pressed) applyZoomX(mouse.x, true) }
                            onDoubleClicked: { mpv.setVideoZoom(0.0); root.interactionOccurred() }
                            onWheel: (wheel) => {
                                wheel.accepted = true
                                var d = wheel.angleDelta.y > 0 ? 0.05 : -0.05
                                var next = Math.max(-1.0, Math.min(1.0, Math.round((mpv.videoZoom + d) * 20.0) / 20.0))
                                mpv.setVideoZoom(next)
                                root.interactionOccurred()
                            }
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 14

                        Repeater {
                            model: [
                                { z: -1.0, label: "50%",  frac: 0.0, align: 0 },
                                { z:  0.0, label: "100%", frac: 0.5, align: 1 },
                                { z:  1.0, label: "200%", frac: 1.0, align: 2 }
                            ]
                            delegate: Text {
                                readonly property bool isNear: Math.abs(mpv.videoZoom - modelData.z) < 0.03
                                text: modelData.label
                                color: isNear ? root.accentColor : (ztArea.containsMouse ? "#F0FFFFFF" : "#78FFFFFF")
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                                font.weight: isNear ? Font.DemiBold : Font.Normal
                                x: modelData.align === 0
                                    ? 0
                                    : (modelData.align === 2
                                        ? (parent.width - width)
                                        : Math.round(parent.width * modelData.frac - width / 2))
                                MouseArea {
                                    id: ztArea
                                    anchors.fill: parent
                                    anchors.margins: -4
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: { mpv.setVideoZoom(modelData.z); root.interactionOccurred() }
                                }
                            }
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: "#1AFFFFFF" }

                // Rotation control row
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Text {
                        text: "Rotation"
                        color: "#D6FFFFFF"
                        font.family: Theme.fontBody
                        font.pixelSize: 13
                        font.weight: Font.Medium
                        Layout.fillWidth: true
                    }

                    Text {
                        text: mpv.videoRotate + "°"
                        color: mpv.videoRotate !== 0 ? root.accentColor : "#88FFFFFF"
                        font.family: Theme.fontMono
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                    }

                    Rectangle {
                        Layout.preferredWidth: rotBtnRow.implicitWidth + 18
                        Layout.preferredHeight: 28
                        radius: 14
                        color: rotArea.pressed ? "#30FFFFFF" : (rotArea.containsMouse ? "#22FFFFFF" : "#12FFFFFF")
                        border.width: 1
                        border.color: "#24FFFFFF"
                        scale: rotArea.pressed ? 0.93 : 1.0
                        Behavior on color { ColorAnimation { duration: 100 } }
                        Behavior on scale { NumberAnimation { duration: 85 } }

                        Row {
                            id: rotBtnRow
                            anchors.centerIn: parent
                            spacing: 6
                            IconGlyph {
                                anchors.verticalCenter: parent.verticalCenter
                                name: "rotate"
                                width: 13; height: 13
                                strokeWidth: 1.9
                                color: "#FFFFFF"
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Rotate 90°"
                                color: "#F0FFFFFF"
                                font.family: Theme.fontBody
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }
                        }

                        MouseArea {
                            id: rotArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: { mpv.rotateClockwise(); root.interactionOccurred() }
                        }
                    }
                }
            }
        }
    }

    // Crisp outer glass rim + top specular edge highlight
    Rectangle {
        anchors.fill: parent
        radius: 18
        color: "transparent"
        border.width: 1
        border.color: "#32FFFFFF"
        z: 2
    }

    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.leftMargin: 18
        anchors.rightMargin: 18
        anchors.topMargin: 1
        height: 1
        color: "#2CFFFFFF"
        z: 3
    }

    // =========================================================================
    // REUSABLE POPOVER SUB-COMPONENTS
    // =========================================================================
    component PopResetBtn: Rectangle {
        id: rst
        property bool modified: false
        signal clicked()

        Layout.preferredWidth: rstRow.implicitWidth + 14
        Layout.preferredHeight: 24
        radius: 12
        color: modified
            ? (rstArea.pressed
                ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.36)
                : (rstArea.containsMouse
                    ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.28)
                    : Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.18)))
            : "#10FFFFFF"
        border.width: 1
        border.color: modified
            ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.55)
            : "#1CFFFFFF"
        opacity: modified ? 1.0 : 0.45
        scale: modified && rstArea.pressed ? 0.92 : 1.0
        Behavior on color { ColorAnimation { duration: 120 } }
        Behavior on border.color { ColorAnimation { duration: 120 } }
        Behavior on opacity { NumberAnimation { duration: 140 } }
        Behavior on scale { NumberAnimation { duration: 85; easing.type: Easing.OutCubic } }

        Row {
            id: rstRow
            anchors.centerIn: parent
            spacing: 4

            IconGlyph {
                anchors.verticalCenter: parent.verticalCenter
                name: "rotate"
                width: 11; height: 11
                strokeWidth: 2.0
                color: rst.modified ? root.accentColor : "#CCFFFFFF"
                Behavior on color { ColorAnimation { duration: 120 } }
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "Reset"
                color: rst.modified ? "#FFFFFF" : "#CCFFFFFF"
                font.family: Theme.fontBody
                font.pixelSize: 11
                font.weight: Font.Medium
            }
        }

        MouseArea {
            id: rstArea
            anchors.fill: parent
            enabled: rst.modified
            hoverEnabled: true
            cursorShape: rst.modified ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: rst.clicked()
        }
    }

    component PopOptionRow: Rectangle {
        id: opt
        property string label: ""
        property bool checked: false
        signal clicked()

        Layout.fillWidth: true
        Layout.preferredHeight: 36
        radius: 10
        color: checked
            ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.20)
            : (optArea.containsMouse ? "#1CFFFFFF" : "transparent")
        Behavior on color { ColorAnimation { duration: 100 } }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            spacing: 10

            Text {
                text: opt.label
                color: opt.checked ? "#FFFFFF" : "#D6FFFFFF"
                font.family: Theme.fontBody
                font.pixelSize: 13
                font.weight: opt.checked ? Font.DemiBold : Font.Normal
                elide: Text.ElideRight
                Layout.fillWidth: true
            }

            IconGlyph {
                visible: opt.checked
                name: "check"
                width: 14; height: 14
                strokeWidth: 2.2
                color: root.accentColor
            }
        }

        MouseArea {
            id: optArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: opt.clicked()
        }
    }

    component PopToggleRow: RowLayout {
        id: ptg
        property string label: ""
        property bool checked: false
        signal toggled(bool value)

        Layout.fillWidth: true
        spacing: 12

        Text {
            text: ptg.label
            color: "#E0FFFFFF"
            font.family: Theme.fontBody
            font.pixelSize: 13
            font.weight: Font.Medium
            Layout.fillWidth: true
        }

        Rectangle {
            Layout.preferredWidth: 40
            Layout.preferredHeight: 22
            radius: 11
            color: ptg.checked ? root.accentColor : "#26FFFFFF"
            border.width: 1
            border.color: ptg.checked ? "#2CFFFFFF" : "#22FFFFFF"
            Behavior on color { ColorAnimation { duration: 130 } }

            Rectangle {
                width: 18; height: 18; radius: 9
                color: "#FFFFFF"
                anchors.verticalCenter: parent.verticalCenter
                x: ptg.checked ? parent.width - width - 2 : 2
                Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: ptg.toggled(!ptg.checked)
            }
        }
    }

    component PopStepperRow: RowLayout {
        id: pst
        property string label: ""
        property string valueText: ""
        property bool modified: false
        signal minus()
        signal plus()
        signal reset()

        Layout.fillWidth: true
        spacing: 10

        Text {
            text: pst.label
            color: "#D6FFFFFF"
            font.family: Theme.fontBody
            font.pixelSize: 13
            font.weight: Font.Medium
            Layout.fillWidth: true
        }

        Row {
            spacing: 6

            Rectangle {
                width: 26; height: 26; radius: 13
                color: pmArea.pressed ? "#30FFFFFF" : (pmArea.containsMouse ? "#22FFFFFF" : "#12FFFFFF")
                border.width: 1; border.color: "#22FFFFFF"
                scale: pmArea.pressed ? 0.90 : 1.0
                Behavior on color { ColorAnimation { duration: 100 } }
                Behavior on scale { NumberAnimation { duration: 85 } }
                Text { anchors.centerIn: parent; text: "−"; color: "#FFFFFF"; font.pixelSize: 14; font.weight: Font.Bold }
                MouseArea {
                    id: pmArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: pst.minus()
                }
            }

            Rectangle {
                width: 54; height: 26; radius: 13
                color: pst.modified && prArea.containsMouse ? "#22FFFFFF" : "transparent"
                Text {
                    anchors.centerIn: parent
                    text: pst.valueText
                    color: pst.modified ? root.accentColor : "#EBFFFFFF"
                    font.family: Theme.fontMono
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                }
                MouseArea {
                    id: prArea
                    anchors.fill: parent
                    enabled: pst.modified
                    hoverEnabled: true
                    cursorShape: pst.modified ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: pst.reset()
                }
            }

            Rectangle {
                width: 26; height: 26; radius: 13
                color: ppArea.pressed ? "#30FFFFFF" : (ppArea.containsMouse ? "#22FFFFFF" : "#12FFFFFF")
                border.width: 1; border.color: "#22FFFFFF"
                scale: ppArea.pressed ? 0.90 : 1.0
                Behavior on color { ColorAnimation { duration: 100 } }
                Behavior on scale { NumberAnimation { duration: 85 } }
                Text { anchors.centerIn: parent; text: "+"; color: "#FFFFFF"; font.pixelSize: 14; font.weight: Font.Bold }
                MouseArea {
                    id: ppArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: pst.plus()
                }
            }
        }
    }
}
