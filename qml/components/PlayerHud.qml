import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import QtQuick.Window
import Rayhum

Item {
    id: root
    property Window targetWindow: null
    property string audioRightPane: "lyrics"
    property bool signalPathOpen: false
    property string toastText: ""

    readonly property bool isAudioMode: mpv.hasMedia && !mpv.hasVideo
    property color seekAccent: isAudioMode ? mediaLib.paletteAccent : Theme.accent
    property color waveColor2: mediaLib.paletteWave2
    property color waveColor3: mediaLib.paletteWave3
    Behavior on seekAccent { ColorAnimation { duration: 650; easing.type: Easing.InOutCubic } }
    Behavior on waveColor2 { ColorAnimation { duration: 700; easing.type: Easing.InOutCubic } }
    Behavior on waveColor3 { ColorAnimation { duration: 700; easing.type: Easing.InOutCubic } }

    signal backToLibrary()
    signal toggleFullscreen()
    signal loadSubtitleRequested()
    signal openSubtitleSettingsRequested()
    signal setAudioRightPane(string pane)
    signal signalPathRequested(bool viaKeyboard)

    function focusAudioFormatBadge() {
        if (audioFormatBadgeBtn.visible && audioFormatBadgeBtn.signalEligible) {
            audioFormatBadgeBtn.forceActiveFocus(Qt.TabFocusReason)
        }
    }

    property bool hudVisible: true
    property string activePopover: "" // "" | "speed" | "tracks" | "chapters" | "queue" | "picture"
    readonly property bool hasOpenPopover: activePopover.length > 0
    readonly property bool hasEdgeVisuals: root.isAudioMode || topOverlay.visible || bottomOverlay.visible

    property color audioPopoverBase: Qt.darker(mediaLib.palettePrimary, 2.35)
    Behavior on audioPopoverBase { ColorAnimation { duration: 650; easing.type: Easing.InOutCubic } }

    readonly property bool shouldStayVisible: root.isAudioMode || mpv.paused || hasOpenPopover || scrubArea.containsMouse || scrubArea.pressed || bottomBarHover.hovered || topBarHover.hovered || playerPopover.hovered

    function togglePopover(kind) {
        if (activePopover === kind) {
            activePopover = ""
        } else {
            activePopover = kind
            wakeHud()
        }
    }

    function closePopover() {
        activePopover = ""
    }

    onIsAudioModeChanged: {
        if (isAudioMode) {
            hudVisible = true
            if (activePopover.length > 0 && activePopover !== "speed") {
                activePopover = ""
            }
        }
    }

    onVisibleChanged: {
        if (!visible) {
            activePopover = ""
        }
    }

    function wakeHud() {
        hudVisible = true
        hideTimer.restart()
    }

    function showToast(msg) {
        toastText = msg
        toastOpacity = 1.0
        toastTimer.restart()
    }

    property real toastOpacity: 0.0

    Timer {
        id: hideTimer
        interval: 2600
        running: true
        repeat: false
        onTriggered: {
            if (!root.shouldStayVisible && !mpv.paused) {
                root.hudVisible = false
            }
        }
    }

    Timer {
        id: toastTimer
        interval: 1500
        onTriggered: root.toastOpacity = 0.0
    }

    // Instant 0ms single-click play/pause with clean rollback if a 2nd click triggers double-click fullscreen
    property bool preClickPaused: false
    property bool clickToggledPause: false

    Timer {
        id: doubleClickRollbackTimer
        interval: 350
        repeat: false
        onTriggered: root.clickToggledPause = false
    }

    // Full-area mouse handler for video click, double-click fullscreen, wheel volume, and HUD wake
    MouseArea {
        anchors.fill: parent
        z: 0
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: (root.hudVisible || root.isAudioMode) ? Qt.ArrowCursor : Qt.BlankCursor

        onPositionChanged: root.wakeHud()
        onClicked: (mouse) => {
            if (mouse.button === Qt.RightButton) {
                if (!root.isAudioMode) {
                    root.togglePopover("picture")
                }
                return
            }
            if (root.hasOpenPopover) {
                root.clickToggledPause = false
                doubleClickRollbackTimer.stop()
                root.closePopover()
                return
            }
            if (!root.isAudioMode) {
                root.preClickPaused = mpv.paused
                root.clickToggledPause = true
                doubleClickRollbackTimer.restart()
                mpv.togglePause()
                root.wakeHud()
            }
        }
        onDoubleClicked: (mouse) => {
            if (mouse.button === Qt.LeftButton) {
                doubleClickRollbackTimer.stop()
                if (!root.isAudioMode && root.clickToggledPause) {
                    root.clickToggledPause = false
                    mpv.setPaused(root.preClickPaused)
                }
                root.toggleFullscreen()
            }
        }
        onWheel: (wheel) => {
            if (wheel.angleDelta.y > 0) mpv.adjustVolume(5)
            else if (wheel.angleDelta.y < 0) mpv.adjustVolume(-5)
            root.wakeHud()
        }
    }

    // Dedicated Audio Theater Canvas (lazy-loaded ONLY when playing audio; 0 bytes RAM/VRAM during video playback!)
    Loader {
        id: audioTheater
        anchors.fill: parent
        z: 2
        active: root.isAudioMode && root.visible
        visible: root.isAudioMode
        sourceComponent: Component {
            AudioTheaterView {
                anchors.fill: parent
                rightPane: root.audioRightPane
                onRequestRightPane: (pane) => root.setAudioRightPane(pane)
            }
        }
    }

    // Center buffering pill
    Rectangle {
        visible: mpv.pausedForCache
        z: 15
        anchors.centerIn: parent
        width: bufRow.implicitWidth + 28
        height: 40
        radius: 20
        color: "#CC101114"
        border.width: 1
        border.color: "#33FFFFFF"

        RowLayout {
            id: bufRow
            anchors.centerIn: parent
            spacing: 10
            Rectangle {
                width: 10
                height: 10
                radius: 5
                color: root.seekAccent
            }
            Text {
                text: "Buffering " + mpv.cacheBuffering + "%"
                color: "#F2F4F8"
                font.family: Theme.fontBody
                font.pixelSize: 13
                font.weight: Font.Medium
            }
        }
    }

    // Center feedback toast
    Rectangle {
        z: 15
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: 76
        width: toastLbl.implicitWidth + 28
        height: 36
        radius: 18
        color: "#D914161B"
        border.width: 1
        border.color: "#33FFFFFF"
        opacity: root.toastOpacity
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: Theme.animNormal } }

        Text {
            id: toastLbl
            anchors.centerIn: parent
            text: root.toastText
            color: "#F2F4F8"
            font.family: Theme.fontBody
            font.pixelSize: 13
            font.weight: Font.Medium
        }
    }

    // TOP SCRIM & HEADER BAR
    Item {
        id: topOverlay
        z: 10
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: 92
        opacity: (root.hudVisible || root.isAudioMode) ? 1.0 : 0.0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: Theme.animNormal } }

        HoverHandler { id: topBarHover }

        Rectangle {
            anchors.fill: parent
            visible: !root.isAudioMode
            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.scrimDark }
                GradientStop { position: 0.65; color: Theme.scrimMid }
                GradientStop { position: 1.0; color: Theme.scrimTransparent }
            }
        }

        // Window drag (after 5px threshold) & double-click maximize/restore across header
        MouseArea {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: Theme.titleBarHeight
            acceptedButtons: Qt.LeftButton
            property point pressPos: Qt.point(0, 0)
            property bool dragStarted: false

            onPressed: (mouse) => {
                pressPos = Qt.point(mouse.x, mouse.y)
                dragStarted = false
            }
            onPositionChanged: (mouse) => {
                if (!pressed || dragStarted) return
                if (Math.abs(mouse.x - pressPos.x) > 5 || Math.abs(mouse.y - pressPos.y) > 5) {
                    dragStarted = true
                    if (targetWindow && targetWindow.visibility !== Window.FullScreen) {
                        targetWindow.startSystemMove()
                    }
                }
            }
            onDoubleClicked: {
                dragStarted = true
                if (targetWindow) windowHelper.toggleMaximize(targetWindow)
            }
        }

        RowLayout {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 0
            anchors.rightMargin: targetWindow && targetWindow.visibility === Window.FullScreen ? 14 : 0
            height: Theme.titleBarHeight
            spacing: 6

            // Down-arrow button to collapse Theater back to previous Library page (flush top-left Fitts's Law hit zone)
            Item {
                Layout.preferredWidth: 52
                Layout.fillHeight: true

                Rectangle {
                    x: 18
                    anchors.verticalCenter: parent.verticalCenter
                    width: 32
                    height: 32
                    radius: 16
                    color: libBackArea.containsMouse ? "#26FFFFFF" : "transparent"
                    scale: libBackArea.pressed ? 0.90 : (libBackArea.containsMouse ? 1.06 : 1.0)
                    Behavior on color { ColorAnimation { duration: 110 } }
                    Behavior on scale { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }

                    IconGlyph {
                        anchors.centerIn: parent
                        name: "chevron-down"
                        width: 18
                        height: 18
                        strokeWidth: 2.0
                        color: "#FFFFFF"
                    }
                }

                MouseArea {
                    id: libBackArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.backToLibrary()
                }
            }

            // Video title only (clean single line, synced vertically with down-arrow; hidden in Audio mode where title sits under Album Art)
            Text {
                visible: !root.isAudioMode
                Layout.alignment: Qt.AlignVCenter
                Layout.fillWidth: true
                text: mpv.mediaTitle || "Rayhum"
                color: "#FFFFFF"
                font.family: Theme.fontDisplay
                font.pixelSize: 16
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }

            Item {
                visible: root.isAudioMode
                Layout.fillWidth: true
            }

            // Window controls (pixel-locked to CustomTitleBar with Fitts's Law full-height edge & top-right corner hit zones)
            Row {
                visible: !targetWindow || targetWindow.visibility !== Window.FullScreen
                Layout.fillHeight: true
                spacing: 0

                // Minimize
                Item {
                    width: 36; height: parent.height
                    Rectangle {
                        x: 2; anchors.verticalCenter: parent.verticalCenter
                        width: 32; height: 32; radius: 16
                        color: tMinArea.pressed ? "#38FFFFFF" : (tMinArea.containsMouse ? "#26FFFFFF" : "transparent")
                        scale: tMinArea.pressed ? 0.90 : 1.0
                        Behavior on color { ColorAnimation { duration: 120 } }
                        Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
                        IconGlyph { anchors.centerIn: parent; name: "minimize"; width: 18; height: 18; strokeWidth: 2.35; sharp: true; color: "#FFFFFF" }
                    }
                    MouseArea { id: tMinArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (targetWindow) targetWindow.showMinimized() }
                }

                // Maximize / Restore
                Item {
                    width: 36; height: parent.height
                    Rectangle {
                        x: 2; anchors.verticalCenter: parent.verticalCenter
                        width: 32; height: 32; radius: 16
                        color: tMaxArea.pressed ? "#38FFFFFF" : (tMaxArea.containsMouse ? "#26FFFFFF" : "transparent")
                        scale: tMaxArea.pressed ? 0.90 : 1.0
                        Behavior on color { ColorAnimation { duration: 120 } }
                        Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
                        IconGlyph {
                            anchors.centerIn: parent
                            name: targetWindow && targetWindow.visibility === Window.Maximized ? "restore" : "maximize"
                            width: 18; height: 18; strokeWidth: 2.35; sharp: true; color: "#FFFFFF"
                        }
                    }
                    MouseArea {
                        id: tMaxArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (targetWindow) windowHelper.toggleMaximize(targetWindow)
                        }
                    }
                }

                // Close (flush into top-right corner!)
                Item {
                    width: 44; height: parent.height
                    Rectangle {
                        x: 2; anchors.verticalCenter: parent.verticalCenter
                        width: 32; height: 32; radius: 16
                        color: tCloseArea.pressed ? Theme.closePressed : (tCloseArea.containsMouse ? Theme.closeHover : "transparent")
                        scale: tCloseArea.pressed ? 0.90 : 1.0
                        Behavior on color { ColorAnimation { duration: 120 } }
                        Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
                        IconGlyph { anchors.centerIn: parent; name: "close"; width: 18; height: 18; strokeWidth: 2.35; sharp: true; color: "#FFFFFF" }
                    }
                    MouseArea { id: tCloseArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (targetWindow) targetWindow.close() }
                }
            }
        }
    }

    // BOTTOM SCRIM & NETFLIX-STYLE CONTROLS
    Item {
        id: bottomOverlay
        z: 10
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 164
        opacity: (root.hudVisible || root.isAudioMode) ? 1.0 : 0.0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: Theme.animNormal } }

        HoverHandler { id: bottomBarHover }

        Rectangle {
            anchors.fill: parent
            opacity: root.isAudioMode ? 0.42 : 1.0
            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.scrimTransparent }
                GradientStop { position: 0.45; color: Theme.scrimMid }
                GradientStop { position: 1.0; color: Theme.scrimDark }
            }
        }

        // Control-bar click shield: when HUD controls are visible, clicking empty space
        // along the bottom control bar never leaks through to pause/play or fullscreen the video.
        MouseArea {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: bottomControlsRow.height + 36
            enabled: root.hudVisible || root.isAudioMode
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onPositionChanged: root.wakeHud()
            onPressed: (mouse) => {
                mouse.accepted = true
                singleClickPauseTimer.stop()
                if (root.hasOpenPopover) {
                    root.closePopover()
                }
                root.wakeHud()
            }
            onDoubleClicked: (mouse) => {
                mouse.accepted = true
                singleClickPauseTimer.stop()
            }
            onWheel: (wheel) => {
                if (wheel.angleDelta.y > 0) mpv.adjustVolume(5)
                else if (wheel.angleDelta.y < 0) mpv.adjustVolume(-5)
                root.wakeHud()
            }
        }

        ColumnLayout {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: 24
            anchors.rightMargin: 24
            anchors.bottomMargin: 20
            spacing: 12

            // Interactive Scrubber (Video: red bullseye ring + floating timestamp; Audio: adaptive bullseye + One UI animated waveform)
            Item {
                id: scrubberContainer
                Layout.fillWidth: true
                Layout.preferredHeight: root.isAudioMode ? 48 : 30

                property real hoverFraction: 0.0
                readonly property bool interactive: scrubArea.containsMouse || scrubArea.pressed
                readonly property bool positionActive: root.visible && (root.isAudioMode || bottomOverlay.visible)
                readonly property real trackCenterY: height - 15
                readonly property real progressFrac: (positionActive && mpv.duration > 0)
                    ? Math.min(1.0, Math.max(0.0, mpv.position / mpv.duration))
                    : 0.0
                readonly property real thumbCenterX: progressFrac * width
                readonly property double hoverSec: mpv.duration > 0 ? (hoverFraction * mpv.duration) : 0.0
                readonly property string hoverChapterTitle: {
                    if (!mpv.hasVideo || mpv.chapters.length === 0) return ""
                    var title = ""
                    for (var i = 0; i < mpv.chapters.length; ++i) {
                        var ch = mpv.chapters[i]
                        if ((ch.time || 0) <= hoverSec + 0.5) {
                            title = ch.title || ""
                        } else {
                            break
                        }
                    }
                    return title
                }

                // Instant in-process libmpv Hover Seek Preview Card (zero black flash + smooth cursor tracking)
                Rectangle {
                    id: previewPopup
                    z: 10
                    readonly property bool shouldShow: (scrubArea.containsMouse || scrubArea.pressed) && mpv.duration > 0
                    readonly property bool showVideoThumb: mpv.hasVideo && mpv.currentPath.length > 0
                        && (mpv.currentPath.indexOf("://") < 0 || mpv.currentPath.startsWith("file://"))
                    visible: opacity > 0.01
                    opacity: shouldShow ? 1.0 : 0.0
                    scale: shouldShow ? 1.0 : 0.94
                    Behavior on opacity { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
                    width: showVideoThumb ? 236 : 96
                    height: showVideoThumb
                        ? (136 + (scrubberContainer.hoverChapterTitle.length > 0 ? 44 : 28))
                        : 34
                    radius: Theme.radiusCard
                    color: "#EC121318"
                    border.width: 1
                    border.color: "#36FFFFFF"
                    y: scrubberContainer.trackCenterY - height - (root.isAudioMode ? 38 : 22)
                    x: Math.max(0, Math.min(scrubberContainer.width - width,
                        scrubberContainer.hoverFraction * scrubberContainer.width - width / 2))
                    Behavior on x {
                        enabled: previewPopup.visible
                        NumberAnimation { duration: 42; easing.type: Easing.OutCubic }
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 6
                        spacing: 5

                        Rectangle {
                            visible: previewPopup.showVideoThumb
                            Layout.fillWidth: true
                            Layout.preferredHeight: 126
                            radius: 7
                            color: "#090A0D"

                            // Instant GPU-textured frame from in-process libmpv SW preview worker + storyboard cache
                            // (anti-aliased rounded corners baked straight into premultiplied RGBA — zero FBO overhead)
                            SeekPreviewItem {
                                id: seekPreview
                                anchors.fill: parent
                                source: previewPopup.showVideoThumb ? mpv.currentPath : ""
                                duration: mpv.duration
                                targetTime: scrubberContainer.hoverSec
                                active: previewPopup.shouldShow && previewPopup.showVideoThumb
                            }

                            // Subtle inner rim on preview frame
                            Rectangle {
                                anchors.fill: parent
                                radius: 7
                                color: "transparent"
                                border.width: 1
                                border.color: "#1EFFFFFF"
                            }
                        }

                        Text {
                            visible: previewPopup.showVideoThumb && scrubberContainer.hoverChapterTitle.length > 0
                            Layout.fillWidth: true
                            Layout.leftMargin: 4
                            Layout.rightMargin: 4
                            horizontalAlignment: Text.AlignHCenter
                            text: scrubberContainer.hoverChapterTitle
                            color: "#D8E0EA"
                            font.family: Theme.fontBody
                            font.pixelSize: 11
                            font.weight: Font.Medium
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: mpv.formatTime(scrubberContainer.hoverSec)
                            color: "#F5F7FA"
                            font.family: Theme.fontMono
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                        }
                    }
                }

                // Track rail (unplayed + hover ghost + played fill + chapters)
                Rectangle {
                    id: trackBg
                    z: 1
                    anchors.left: parent.left
                    anchors.right: parent.right
                    y: scrubberContainer.trackCenterY - height / 2
                    height: scrubberContainer.interactive ? 4.5 : 3.5
                    radius: height / 2
                    color: root.isAudioMode ? "#52FFFFFF" : "#80B6BCC6"
                    Behavior on height { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

                    // Hover ghost fill
                    Rectangle {
                        visible: scrubArea.containsMouse
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        radius: parent.radius
                        color: "#33FFFFFF"
                        width: parent.width * scrubberContainer.hoverFraction
                    }

                    // Active playback fill (Video: solid red; Audio: adaptive luminous gradient)
                    Rectangle {
                        visible: !root.isAudioMode
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        radius: parent.radius
                        color: root.seekAccent
                        width: parent.width * scrubberContainer.progressFrac
                    }
                    Rectangle {
                        visible: root.isAudioMode
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        radius: parent.radius
                        width: parent.width * scrubberContainer.progressFrac
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: Qt.rgba(root.seekAccent.r, root.seekAccent.g, root.seekAccent.b, 0.55) }
                            GradientStop { position: 0.45; color: root.seekAccent }
                            GradientStop { position: 1.0; color: Qt.lighter(root.seekAccent, 1.32) }
                        }
                    }

                    // Chapter tick marks (Video mode)
                    Repeater {
                        model: root.isAudioMode ? [] : mpv.chapters
                        delegate: Rectangle {
                            visible: mpv.duration > 0 && modelData.time > 0
                            x: (modelData.time / mpv.duration) * trackBg.width - 1
                            y: 0
                            width: 2
                            height: trackBg.height
                            color: "#CC101114"
                        }
                    }
                }

                // One UI-style GPU-accelerated animated layered waveform visualization (Audio mode only)
                AudioWaveformItem {
                    id: audioWaveform
                    z: 2
                    anchors.fill: parent
                    visible: root.isAudioMode && mpv.duration > 0
                    mediaPath: root.isAudioMode ? mpv.currentPath : ""
                    position: root.isAudioMode ? mpv.position : 0.0
                    duration: root.isAudioMode ? mpv.duration : 0.0
                    progress: scrubberContainer.progressFrac
                    playing: root.isAudioMode && root.visible && !mpv.paused && mpv.hasMedia
                    color1: root.seekAccent
                    color2: root.waveColor2
                    color3: root.waveColor3
                    baselineY: scrubberContainer.trackCenterY
                    maxWaveHeight: 33
                }

                // Subtle adaptive radial glow halo behind Audio thumb ring
                Shape {
                    id: audioThumbGlow
                    z: 3
                    visible: root.isAudioMode && mpv.duration > 0
                    readonly property real glowSize: (scrubberContainer.interactive ? 46 : 38) + audioWaveform.liveEnergy * 8
                    width: glowSize
                    height: glowSize
                    x: Math.max(-width / 2 + 12, Math.min(scrubberContainer.width - width / 2 - 12,
                        scrubberContainer.thumbCenterX - width / 2))
                    y: scrubberContainer.trackCenterY - height / 2
                    opacity: mpv.paused ? 0.35 : (0.50 + audioWaveform.liveEnergy * 0.22)
                    Behavior on opacity { NumberAnimation { duration: 180 } }

                    ShapePath {
                        strokeWidth: 0
                        strokeColor: "transparent"
                        fillGradient: RadialGradient {
                            centerX: audioThumbGlow.width / 2
                            centerY: audioThumbGlow.height / 2
                            centerRadius: audioThumbGlow.width / 2
                            focalX: audioThumbGlow.width / 2
                            focalY: audioThumbGlow.height / 2
                            GradientStop { position: 0.0; color: Qt.rgba(root.seekAccent.r, root.seekAccent.g, root.seekAccent.b, 0.42) }
                            GradientStop { position: 0.45; color: Qt.rgba(root.seekAccent.r, root.seekAccent.g, root.seekAccent.b, 0.15) }
                            GradientStop { position: 1.0; color: "transparent" }
                        }
                        PathAngleArc {
                            centerX: audioThumbGlow.width / 2
                            centerY: audioThumbGlow.height / 2
                            radiusX: audioThumbGlow.width / 2
                            radiusY: audioThumbGlow.height / 2
                            startAngle: 0
                            sweepAngle: 360
                        }
                    }
                }

                // Bullseye Scrubber Thumb (outer hollow ring + solid center dot; red in Video, adaptive in Audio)
                Rectangle {
                    id: thumbRing
                    z: 4
                    visible: mpv.duration > 0
                    width: scrubberContainer.interactive ? 26 : 22
                    height: width
                    radius: width / 2
                    color: "transparent"
                    border.width: scrubberContainer.interactive ? 2.6 : 2.3
                    border.color: root.seekAccent
                    y: scrubberContainer.trackCenterY - height / 2
                    x: Math.max(0, Math.min(scrubberContainer.width - width,
                        scrubberContainer.thumbCenterX - width / 2))
                    Behavior on width { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                    Behavior on border.width { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

                    // Center dot inside the hollow ring
                    Rectangle {
                        anchors.centerIn: parent
                        width: scrubberContainer.interactive ? 8.5 : 7
                        height: width
                        radius: width / 2
                        color: root.seekAccent
                        Behavior on width { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                    }
                }

                // Floating timestamp centered directly above the Video thumb ring (matches reference Picture 1)
                Text {
                    id: videoThumbTime
                    z: 5
                    visible: !root.isAudioMode && mpv.duration > 0 && opacity > 0.01
                    opacity: !previewPopup.shouldShow ? 1.0 : 0.0
                    Behavior on opacity { NumberAnimation { duration: 120 } }
                    text: scrubberContainer.positionActive ? mpv.formatTime(mpv.position) : ""
                    color: "#F5FFFFFF"
                    font.family: Theme.fontBody
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    style: Text.Raised
                    styleColor: "#99000000"
                    y: thumbRing.y - height - 4
                    x: Math.max(0, Math.min(scrubberContainer.width - width,
                        scrubberContainer.thumbCenterX - width / 2))
                }

                MouseArea {
                    id: scrubArea
                    z: 6
                    anchors.left: parent.left
                    anchors.right: parent.right
                    y: Math.max(0, scrubberContainer.trackCenterY - 22)
                    height: Math.min(scrubberContainer.height, 44)
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor

                    function updateFrac(mx) {
                        scrubberContainer.hoverFraction = Math.max(0.0, Math.min(1.0, mx / width))
                    }
                    onEntered: updateFrac(mouseX)
                    onPressed: (mouse) => {
                        updateFrac(mouse.x)
                        if (mpv.duration > 0) mpv.seekAbsolute(scrubberContainer.hoverFraction * mpv.duration)
                    }
                    onPositionChanged: (mouse) => {
                        updateFrac(mouse.x)
                        if (pressed && mpv.duration > 0) {
                            mpv.seekAbsolute(scrubberContainer.hoverFraction * mpv.duration)
                        }
                    }
                }
            }

            // Transport & Feature Buttons Row
            RowLayout {
                id: bottomControlsRow
                Layout.fillWidth: true
                spacing: 8

                // 1. Previous (Audio mode: 1. Previous, 2. Play/Pause, 3. Next)
                HudIconBtn {
                    visible: root.isAudioMode
                    iconName: "prev"
                    iconSize: 25
                    btnSize: 44
                    strokeWidth: 1.9
                    onClicked: mpv.previous()
                }

                // 2. Play / Pause (Video: 1st, Audio: 2nd)
                HudIconBtn {
                    iconName: mpv.paused ? "play" : "pause"
                    iconSize: 26
                    btnSize: 44
                    onClicked: mpv.togglePause()
                }

                // 3. Next (Audio mode: right after Play/Pause)
                HudIconBtn {
                    visible: root.isAudioMode
                    iconName: "next"
                    iconSize: 25
                    btnSize: 44
                    strokeWidth: 1.9
                    opacity: (mpv.playlistCount > 1 || mpv.loopMode === "all") ? 1.0 : 0.45
                    onClicked: mpv.next()
                }

                // -10s / +10s skip buttons (Video mode only)
                Rectangle {
                    visible: !root.isAudioMode
                    Layout.preferredWidth: 44; Layout.preferredHeight: 42; radius: Theme.radiusControl
                    color: sb10Area.containsMouse ? "#26FFFFFF" : "transparent"
                    scale: sb10Area.pressed ? 0.90 : (sb10Area.containsMouse ? 1.06 : 1.0)
                    Behavior on color { ColorAnimation { duration: 110 } }
                    Behavior on scale { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }

                    IconGlyph {
                        id: sb10Icon
                        anchors.centerIn: parent
                        name: "skip-back-10"
                        width: 31
                        height: 31
                        strokeWidth: 1.32
                        color: sb10Area.pressed ? Theme.accent : (sb10Area.containsMouse ? "#FFFFFF" : "#F2F4F8")
                        Behavior on color { ColorAnimation { duration: 110 } }

                        SequentialAnimation on rotation {
                            id: sb10Kick
                            running: false
                            NumberAnimation { to: -14; duration: 85; easing.type: Easing.OutQuad }
                            NumberAnimation { to: 0; duration: 150; easing.type: Easing.OutCubic }
                        }
                    }

                    MouseArea {
                        id: sb10Area
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            sb10Kick.restart()
                            mpv.seekRelative(-10)
                        }
                    }
                }
                Rectangle {
                    visible: !root.isAudioMode
                    Layout.preferredWidth: 44; Layout.preferredHeight: 42; radius: Theme.radiusControl
                    color: sf10Area.containsMouse ? "#26FFFFFF" : "transparent"
                    scale: sf10Area.pressed ? 0.90 : (sf10Area.containsMouse ? 1.06 : 1.0)
                    Behavior on color { ColorAnimation { duration: 110 } }
                    Behavior on scale { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }

                    IconGlyph {
                        id: sf10Icon
                        anchors.centerIn: parent
                        name: "skip-fwd-10"
                        width: 31
                        height: 31
                        strokeWidth: 1.32
                        color: sf10Area.pressed ? Theme.accent : (sf10Area.containsMouse ? "#FFFFFF" : "#F2F4F8")
                        Behavior on color { ColorAnimation { duration: 110 } }

                        SequentialAnimation on rotation {
                            id: sf10Kick
                            running: false
                            NumberAnimation { to: 14; duration: 85; easing.type: Easing.OutQuad }
                            NumberAnimation { to: 0; duration: 150; easing.type: Easing.OutCubic }
                        }
                    }

                    MouseArea {
                        id: sf10Area
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            sf10Kick.restart()
                            mpv.seekRelative(10)
                        }
                    }
                }

                // Prev / Next in Queue (Video mode only when playlist > 1; Audio mode uses Prev-Play-Next order above)
                HudIconBtn {
                    visible: !root.isAudioMode && mpv.playlistCount > 1
                    iconName: "prev"
                    iconSize: 25
                    btnSize: 44
                    strokeWidth: 1.9
                    onClicked: mpv.previous()
                }
                HudIconBtn {
                    visible: !root.isAudioMode && mpv.playlistCount > 1
                    iconName: "next"
                    iconSize: 25
                    btnSize: 44
                    strokeWidth: 1.9
                    onClicked: mpv.next()
                }

                // Volume mute + inline slider (scaled cleanly for both Audio & Video modes)
                HudIconBtn {
                    iconName: mpv.muted || mpv.volume === 0 ? "volume-mute" : (mpv.volume < 50 ? "volume-low" : "volume")
                    iconSize: 26
                    btnSize: 44
                    strokeWidth: 1.85
                    onClicked: mpv.toggleMute()
                }

                Item {
                    Layout.preferredWidth: 100
                    Layout.preferredHeight: 28

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: 5
                        radius: 2.5
                        color: "#44FFFFFF"

                        Rectangle {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            radius: 2.5
                            color: mpv.muted ? "#80FFFFFF" : "#FFFFFF"
                            width: parent.width * Math.min(1.0, mpv.volume / 100.0)
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        function setVol(mx) { mpv.setVolume(Math.max(0, Math.min(1, mx / width)) * 100) }
                        onPressed: (mouse) => setVol(mouse.x)
                        onPositionChanged: (mouse) => { if (pressed) setVol(mouse.x) }
                    }
                }

                // Tabular Timecode (falls back to probed library duration while next track opens to avoid 0:00 / 0:00 flash)
                Text {
                    readonly property double effectiveDuration: mpv.duration > 0
                        ? mpv.duration
                        : (mpv.currentPath.length > 0 ? (mediaLib.mediaInfoFor(mpv.currentPath).duration || 0) : 0)
                    Layout.leftMargin: 10
                    text: scrubberContainer.positionActive
                        ? (mpv.formatTime(mpv.position) + " / " + mpv.formatTime(effectiveDuration))
                        : ""
                    color: "#F2F4F8"
                    font.family: Theme.fontMono
                    font.features: ({ "tnum": 1 })
                    font.pixelSize: 15
                    font.weight: Font.Medium
                }

                Item { Layout.fillWidth: true }

                // Audio Format Badge + Bitrate (Audio mode only).
                // When eligible for read-only Signal Path inspection, acts as a keyboard-accessible toggle pill;
                // otherwise keeps the exact compact non-interactive format + bitrate readout.
                Item {
                    id: audioFormatBadgeBtn
                    readonly property var sig: mpv.audioSignalPath || ({})
                    readonly property bool signalEligible: root.isAudioMode && sig.eligible === true
                    readonly property bool signalOpen: signalEligible && root.signalPathOpen
                    readonly property string fmtText: (signalEligible && sig.badgeFormat && sig.badgeFormat.length > 0)
                        ? sig.badgeFormat
                        : mpv.audioFormat
                    readonly property string specText: (signalEligible && sig.badgeSpec) ? sig.badgeSpec : ""
                    readonly property string detailText: specText.length > 0 ? specText : mpv.audioBitrateText
                    readonly property bool compactMode: root.width < 880

                    function activate(viaKeyboard) {
                        if (!signalEligible) return
                        root.signalPathRequested(viaKeyboard)
                    }

                    visible: root.isAudioMode && (fmtText.length > 0 || detailText.length > 0)
                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: signalEligible ? (badgeRow.implicitWidth + 24) : badgeRow.implicitWidth
                    implicitHeight: signalEligible ? 30 : 22
                    activeFocusOnTab: visible && signalEligible
                    Accessible.role: signalEligible ? Accessible.Button : Accessible.StaticText
                    Accessible.name: signalEligible
                        ? (sig.badgeAccessibleName || "Signal Path")
                        : (fmtText + (detailText.length > 0 ? (" " + detailText) : ""))
                    Accessible.checked: signalOpen

                    Keys.onReturnPressed: (event) => {
                        if (audioFormatBadgeBtn.signalEligible) {
                            event.accepted = true
                            audioFormatBadgeBtn.activate(true)
                        }
                    }
                    Keys.onEnterPressed: (event) => {
                        if (audioFormatBadgeBtn.signalEligible) {
                            event.accepted = true
                            audioFormatBadgeBtn.activate(true)
                        }
                    }

                    Rectangle {
                        visible: audioFormatBadgeBtn.signalEligible
                        anchors.fill: parent
                        radius: 15
                        color: audioFormatBadgeBtn.signalOpen
                            ? Qt.rgba(root.seekAccent.r, root.seekAccent.g, root.seekAccent.b, 0.20)
                            : (badgeArea.pressed
                                ? "#28FFFFFF"
                                : (badgeArea.containsMouse ? "#18FFFFFF" : "#1008090C"))
                        border.width: audioFormatBadgeBtn.activeFocus ? 2 : 1
                        border.color: audioFormatBadgeBtn.activeFocus
                            ? Qt.lighter(root.seekAccent, 1.3)
                            : (audioFormatBadgeBtn.signalOpen || badgeArea.containsMouse
                                ? Qt.rgba(root.seekAccent.r, root.seekAccent.g, root.seekAccent.b, 0.65)
                                : "#34FFFFFF")
                        Behavior on color { ColorAnimation { duration: Theme.animFast } }
                        Behavior on border.color { ColorAnimation { duration: Theme.animFast } }
                    }

                    Row {
                        id: badgeRow
                        anchors.centerIn: parent
                        spacing: audioFormatBadgeBtn.compactMode ? 6 : 8

                        Rectangle {
                            visible: audioFormatBadgeBtn.fmtText.length > 0
                                && !(audioFormatBadgeBtn.signalEligible && audioFormatBadgeBtn.specText.length > 0)
                            anchors.verticalCenter: parent.verticalCenter
                            width: audioFmtLbl.implicitWidth + 14
                            height: 22
                            radius: 4
                            color: "#FFFFFF"

                            Text {
                                id: audioFmtLbl
                                anchors.centerIn: parent
                                text: audioFormatBadgeBtn.fmtText.toUpperCase()
                                color: "#000000"
                                font.family: Theme.fontBody
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                font.letterSpacing: 0.6
                            }
                        }

                        Text {
                            visible: audioFormatBadgeBtn.signalEligible
                                && audioFormatBadgeBtn.specText.length > 0
                                && audioFormatBadgeBtn.fmtText.length > 0
                            anchors.verticalCenter: parent.verticalCenter
                            text: audioFormatBadgeBtn.fmtText.toUpperCase()
                            color: "#FFFFFF"
                            font.family: Theme.fontBody
                            font.pixelSize: 12
                            font.weight: Font.Bold
                            font.letterSpacing: 0.5
                        }

                        Text {
                            visible: audioFormatBadgeBtn.detailText.length > 0
                            anchors.verticalCenter: parent.verticalCenter
                            text: audioFormatBadgeBtn.detailText
                            color: audioFormatBadgeBtn.signalEligible ? "#DCFFFFFF" : "#EBFFFFFF"
                            font.family: Theme.fontMono
                            font.features: ({ "tnum": 1 })
                            font.pixelSize: audioFormatBadgeBtn.signalEligible && audioFormatBadgeBtn.specText.length > 0 ? 12 : 14
                            font.weight: Font.Medium
                        }

                        IconGlyph {
                            visible: audioFormatBadgeBtn.signalEligible
                            anchors.verticalCenter: parent.verticalCenter
                            name: "chevron-right"
                            width: 12
                            height: 12
                            strokeWidth: 2.0
                            color: audioFormatBadgeBtn.signalOpen
                                ? Qt.lighter(root.seekAccent, 1.3)
                                : (badgeArea.containsMouse ? "#FFFFFF" : "#B8FFFFFF")
                        }
                    }

                    MouseArea {
                        id: badgeArea
                        anchors.fill: parent
                        enabled: audioFormatBadgeBtn.signalEligible
                        hoverEnabled: audioFormatBadgeBtn.signalEligible
                        cursorShape: audioFormatBadgeBtn.signalEligible ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: audioFormatBadgeBtn.activate(false)
                    }
                }

                Item {
                    visible: root.isAudioMode
                    Layout.fillWidth: true
                }

                // Screenshot button (Video mode only)
                HudIconBtn {
                    visible: !root.isAudioMode
                    iconName: "camera"
                    tooltip: "Take screenshot"
                    onClicked: mpv.takeScreenshot(true)
                }

                // Speed button (exact 42x42 footprint matching all sibling HudIconBtn controls, zero HUD shake)
                Rectangle {
                    id: speedBtn
                    Layout.preferredWidth: 42
                    Layout.minimumWidth: 42
                    Layout.maximumWidth: 42
                    Layout.preferredHeight: 42
                    radius: Theme.radiusControl
                    color: root.activePopover === "speed"
                        ? Qt.rgba(root.seekAccent.r, root.seekAccent.g, root.seekAccent.b, 0.24)
                        : (speedArea.containsMouse ? "#26FFFFFF" : "transparent")
                    border.width: (root.activePopover !== "speed" && Math.abs(mpv.speed - 1.0) >= 0.01) ? 1 : 0
                    border.color: root.seekAccent
                    scale: speedArea.pressed ? 0.90 : (speedArea.containsMouse ? 1.06 : 1.0)
                    Behavior on color { ColorAnimation { duration: 110 } }
                    Behavior on scale { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }

                    Text {
                        id: speedLbl
                        anchors.centerIn: parent
                        width: parent.width - 4
                        horizontalAlignment: Text.AlignHCenter
                        text: Number(mpv.speed).toFixed(mpv.speed % 1 === 0 ? 0 : 2).replace(/\.?0+$/, "") + "x"
                        color: (root.activePopover === "speed" || Math.abs(mpv.speed - 1.0) >= 0.01) ? root.seekAccent : "#FFFFFF"
                        font.family: Theme.fontBody
                        font.pixelSize: text.length >= 5 ? 12 : (text.length === 4 ? 13 : 15)
                        font.letterSpacing: text.length >= 5 ? -0.35 : 0
                        font.weight: Font.DemiBold
                        fontSizeMode: Text.HorizontalFit
                        minimumPixelSize: 10
                        Behavior on color { ColorAnimation { duration: 110 } }
                    }
                    MouseArea {
                        id: speedArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.togglePopover("speed")
                    }
                }

                // Subtitles & Audio Popover (Video mode only)
                HudIconBtn {
                    id: tracksBtn
                    visible: !root.isAudioMode
                    iconName: "subtitles"
                    active: root.activePopover === "tracks"
                    accentColor: root.seekAccent
                    onClicked: root.togglePopover("tracks")
                }

                // Chapters Popover (Video mode only)
                HudIconBtn {
                    id: chaptersBtn
                    visible: !root.isAudioMode && mpv.chapters.length > 0
                    iconName: "chapters"
                    active: root.activePopover === "chapters"
                    accentColor: root.seekAccent
                    onClicked: root.togglePopover("chapters")
                }

                // Lyrics Toggle (Audio mode only — right beside Queue, matches ytm-rs)
                HudIconBtn {
                    visible: root.isAudioMode
                    iconName: "lyrics"
                    iconSize: 21
                    active: root.audioRightPane === "lyrics"
                    accentColor: root.seekAccent
                    tooltip: "Lyrics"
                    onClicked: root.setAudioRightPane(root.audioRightPane === "lyrics" ? "none" : "lyrics")
                }

                // Up Next / Play Queue (Audio mode toggles right-side inline queue; Video mode opens Queue popover)
                HudIconBtn {
                    id: queueBtn
                    iconName: "queue"
                    iconSize: 22
                    active: root.isAudioMode ? (root.audioRightPane === "queue") : (root.activePopover === "queue")
                    accentColor: root.seekAccent
                    onClicked: {
                        if (root.isAudioMode) {
                            root.setAudioRightPane(root.audioRightPane === "queue" ? "none" : "queue")
                        } else {
                            root.togglePopover("queue")
                        }
                    }
                }

                // Picture Settings Popover (Video mode only — Deband, Deinterlace, Aspect, Zoom, Rotate)
                HudIconBtn {
                    id: pictureBtn
                    visible: !root.isAudioMode
                    iconName: "sliders"
                    active: root.activePopover === "picture"
                    accentColor: root.seekAccent
                    onClicked: root.togglePopover("picture")
                }

                // Fullscreen toggle
                HudIconBtn {
                    iconName: targetWindow && targetWindow.visibility === Window.FullScreen ? "exit-fullscreen" : "fullscreen"
                    iconSize: 22
                    onClicked: root.toggleFullscreen()
                }
            }
        }
    }

    // =========================================================================
    // UNIFIED NON-MODAL FLOATING GLASS POPOVER (lazy-loaded ONLY when open!)
    // =========================================================================
    Loader {
        id: playerPopover
        z: 18
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.isAudioMode ? 126 : 108
        active: false
        readonly property bool hovered: item ? item.hovered : false

        Connections {
            target: root
            function onActivePopoverChanged() {
                if (root.activePopover.length > 0) {
                    popoverUnloadTimer.stop()
                    playerPopover.active = true
                } else if (playerPopover.active) {
                    popoverUnloadTimer.restart()
                }
            }
        }

        Timer {
            id: popoverUnloadTimer
            interval: 350
            onTriggered: if (root.activePopover.length === 0) {
                playerPopover.active = false
                windowHelper.trimMemory()
            }
        }

        sourceComponent: Component {
            PlayerPopover {
                activeKind: root.activePopover
                renderedKind: root.activePopover.length > 0 ? root.activePopover : "speed"
                availableWidth: root.width
                maxPopoverHeight: Math.max(200, root.height - (root.isAudioMode ? 226 : 206))
                isAudioMode: root.isAudioMode
                accentColor: root.seekAccent
                audioGlassBase: root.audioPopoverBase
                anchorCenterX: {
                    var btn = speedBtn
                    switch (renderedKind) {
                    case "tracks":   btn = tracksBtn; break
                    case "chapters": btn = chaptersBtn; break
                    case "queue":    btn = queueBtn; break
                    case "picture":  btn = pictureBtn; break
                    default:         btn = speedBtn; break
                    }
                    return 24 + btn.x + btn.width / 2
                }

                onLoadSubtitleRequested: root.loadSubtitleRequested()
                onOpenSubtitleSettingsRequested: {
                    root.closePopover()
                    root.openSubtitleSettingsRequested()
                }
                onInteractionOccurred: root.wakeHud()
            }
        }
    }

    component HudIconBtn: Rectangle {
        property string iconName: ""
        property int iconSize: 21
        property int btnSize: 42
        property real strokeWidth: 1.75
        property bool active: false
        property color accentColor: Theme.accent
        property string tooltip: ""
        signal clicked()

        Layout.preferredWidth: btnSize
        Layout.preferredHeight: btnSize
        radius: Theme.radiusControl
        color: active
            ? Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.24)
            : (hbArea.containsMouse ? "#26FFFFFF" : "transparent")
        scale: hbArea.pressed ? 0.90 : (hbArea.containsMouse ? 1.06 : 1.0)
        Behavior on color { ColorAnimation { duration: 110 } }
        Behavior on scale { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }

        IconGlyph {
            anchors.centerIn: parent
            name: parent.iconName
            width: parent.iconSize
            height: parent.iconSize
            strokeWidth: parent.strokeWidth
            color: parent.active ? parent.accentColor : "#FFFFFF"
        }

        MouseArea {
            id: hbArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: parent.clicked()
        }
    }
}
