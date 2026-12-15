import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts
import QtQuick.Shapes

Item {
    id: root
    property string rightPane: "lyrics" // "lyrics" | "queue" | "none"
    readonly property bool hasRightPane: rightPane === "lyrics" || rightPane === "queue"

    signal requestRightPane(string pane)

    // Smoothly animated adaptive palette driven by current album art
    property color animDeep: mediaLib.paletteDeep
    property color animPrimary: mediaLib.palettePrimary
    property color animSecondary: mediaLib.paletteSecondary
    property color animAccent: mediaLib.paletteAccent

    Behavior on animDeep { ColorAnimation { duration: 800; easing.type: Easing.InOutCubic } }
    Behavior on animPrimary { ColorAnimation { duration: 800; easing.type: Easing.InOutCubic } }
    Behavior on animSecondary { ColorAnimation { duration: 800; easing.type: Easing.InOutCubic } }
    Behavior on animAccent { ColorAnimation { duration: 650; easing.type: Easing.InOutCubic } }

    readonly property var trackMeta: mpv.currentPath.length > 0 ? mediaLib.mediaInfoFor(mpv.currentPath) : ({})
    readonly property string displayTitle: mpv.tagTitle || trackMeta.title || mpv.mediaTitle || "Now playing"
    readonly property string displayArtist: mpv.artist || trackMeta.artist || ""
    readonly property string displayAlbum: mpv.album || trackMeta.album || ""
    readonly property bool animateAmbient: root.visible && !mpv.paused

    property real usableWidth: Math.max(400, width)
    readonly property real topSafe: Theme.titleBarHeight + 18
    readonly property real bottomSafe: 146
    readonly property real stageHeight: Math.max(260, height - topSafe - bottomSafe)

    // Left column (Album Art + Title + Artist + Album) metrics matching YouTube Music / Apple Music proportions
    readonly property real leftMarginX: Math.max(44, usableWidth * 0.055)
    readonly property real coverSize: Math.max(
        196,
        Math.min(
            436,
            stageHeight - 114,
            root.hasRightPane ? usableWidth * 0.36 : usableWidth * 0.44
        )
    )

    Behavior on usableWidth { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }

    // =========================================================================
    // LAYER 1: ANIMATED ADAPTIVE AMBIENT MESH BACKGROUND
    // =========================================================================
    Item {
        id: ambientCanvas
        anchors.fill: parent
        clip: true

        // Deep base canvas gradient
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.0; color: root.animPrimary }
                GradientStop { position: 0.55; color: Qt.darker(root.animPrimary, 1.35) }
                GradientStop { position: 1.0; color: root.animDeep }
            }
        }

        // Drifting Ambient Orb 1 — warm luminous secondary bloom
        Shape {
            id: orb1
            property real cx: 0.24
            property real cy: 0.28
            x: ambientCanvas.width * cx - width / 2
            y: ambientCanvas.height * cy - height / 2
            width: Math.max(ambientCanvas.width, ambientCanvas.height) * 0.96
            height: width
            opacity: 0.78

            SequentialAnimation on cx {
                loops: Animation.Infinite
                running: root.animateAmbient
                NumberAnimation { to: 0.74; duration: 15000; easing.type: Easing.InOutSine }
                NumberAnimation { to: 0.24; duration: 15000; easing.type: Easing.InOutSine }
            }
            SequentialAnimation on cy {
                loops: Animation.Infinite
                running: root.animateAmbient
                NumberAnimation { to: 0.62; duration: 11500; easing.type: Easing.InOutSine }
                NumberAnimation { to: 0.22; duration: 11500; easing.type: Easing.InOutSine }
            }

            ShapePath {
                strokeWidth: 0
                strokeColor: "transparent"
                fillGradient: RadialGradient {
                    centerX: orb1.width / 2
                    centerY: orb1.height / 2
                    centerRadius: orb1.width / 2
                    focalX: orb1.width / 2
                    focalY: orb1.height / 2
                    GradientStop { position: 0.0; color: root.animSecondary }
                    GradientStop { position: 0.48; color: Qt.rgba(root.animSecondary.r, root.animSecondary.g, root.animSecondary.b, 0.42) }
                    GradientStop { position: 1.0; color: "transparent" }
                }
                PathAngleArc {
                    centerX: orb1.width / 2
                    centerY: orb1.height / 2
                    radiusX: orb1.width / 2
                    radiusY: orb1.height / 2
                    startAngle: 0
                    sweepAngle: 360
                }
            }
        }

        // Drifting Ambient Orb 2 — counter-orbiting primary richness
        Shape {
            id: orb2
            property real cx: 0.78
            property real cy: 0.68
            x: ambientCanvas.width * cx - width / 2
            y: ambientCanvas.height * cy - height / 2
            width: Math.max(ambientCanvas.width, ambientCanvas.height) * 0.88
            height: width
            opacity: 0.68

            SequentialAnimation on cx {
                loops: Animation.Infinite
                running: root.animateAmbient
                NumberAnimation { to: 0.26; duration: 18500; easing.type: Easing.InOutSine }
                NumberAnimation { to: 0.78; duration: 18500; easing.type: Easing.InOutSine }
            }
            SequentialAnimation on cy {
                loops: Animation.Infinite
                running: root.animateAmbient
                NumberAnimation { to: 0.24; duration: 13500; easing.type: Easing.InOutSine }
                NumberAnimation { to: 0.70; duration: 13500; easing.type: Easing.InOutSine }
            }

            ShapePath {
                strokeWidth: 0
                strokeColor: "transparent"
                fillGradient: RadialGradient {
                    centerX: orb2.width / 2
                    centerY: orb2.height / 2
                    centerRadius: orb2.width / 2
                    focalX: orb2.width / 2
                    focalY: orb2.height / 2
                    GradientStop { position: 0.0; color: Qt.lighter(root.animPrimary, 1.35) }
                    GradientStop { position: 0.50; color: Qt.rgba(root.animPrimary.r, root.animPrimary.g, root.animPrimary.b, 0.36) }
                    GradientStop { position: 1.0; color: "transparent" }
                }
                PathAngleArc {
                    centerX: orb2.width / 2
                    centerY: orb2.height / 2
                    radiusX: orb2.width / 2
                    radiusY: orb2.height / 2
                    startAngle: 0
                    sweepAngle: 360
                }
            }
        }

        // Drifting Ambient Orb 3 — soft accent aura breathing behind album art
        Shape {
            id: orb3
            property real cx: 0.32
            property real cy: 0.48
            x: ambientCanvas.width * cx - width / 2
            y: ambientCanvas.height * cy - height / 2
            width: Math.max(ambientCanvas.width, ambientCanvas.height) * 0.66
            height: width
            opacity: 0.28

            SequentialAnimation on cx {
                loops: Animation.Infinite
                running: root.animateAmbient
                NumberAnimation { to: 0.58; duration: 13000; easing.type: Easing.InOutSine }
                NumberAnimation { to: 0.28; duration: 13000; easing.type: Easing.InOutSine }
            }
            SequentialAnimation on cy {
                loops: Animation.Infinite
                running: root.animateAmbient
                NumberAnimation { to: 0.72; duration: 16500; easing.type: Easing.InOutSine }
                NumberAnimation { to: 0.38; duration: 16500; easing.type: Easing.InOutSine }
            }

            ShapePath {
                strokeWidth: 0
                strokeColor: "transparent"
                fillGradient: RadialGradient {
                    centerX: orb3.width / 2
                    centerY: orb3.height / 2
                    centerRadius: orb3.width / 2
                    focalX: orb3.width / 2
                    focalY: orb3.height / 2
                    GradientStop { position: 0.0; color: root.animAccent }
                    GradientStop { position: 0.45; color: Qt.rgba(root.animAccent.r, root.animAccent.g, root.animAccent.b, 0.28) }
                    GradientStop { position: 1.0; color: "transparent" }
                }
                PathAngleArc {
                    centerX: orb3.width / 2
                    centerY: orb3.height / 2
                    radiusX: orb3.width / 2
                    radiusY: orb3.height / 2
                    startAngle: 0
                    sweepAngle: 360
                }
            }
        }

        // Subtle dark atmospheric veil for consistent white text & HUD contrast
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.0; color: "#2A08090C" }
                GradientStop { position: 0.55; color: "#1F08090C" }
                GradientStop { position: 1.0; color: "#7808090C" }
            }
        }
    }

    // =========================================================================
    // LAYER 2: LEFT ALBUM ART + TRACK NAME + ARTIST + ALBUM NAME
    // =========================================================================
    Column {
        id: leftStage
        width: root.coverSize
        spacing: 18
        x: root.hasRightPane
            ? root.leftMarginX
            : Math.round((root.usableWidth - width) / 2)
        y: root.topSafe + Math.max(0, Math.round((root.stageHeight - implicitHeight) / 2))

        Behavior on x { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }

        // Hero Square Album Art with soft drop shadow (no border)
        Item {
            width: root.coverSize
            height: root.coverSize

            // Soft realistic drop shadow behind square cover
            MultiEffect {
                anchors.fill: coverSourceItem
                source: coverSourceItem
                shadowEnabled: true
                shadowColor: "#8A000000"
                shadowBlur: 0.85
                shadowHorizontalOffset: 0
                shadowVerticalOffset: 16
                shadowOpacity: 0.72
            }

            Item {
                id: coverSourceItem
                anchors.fill: parent
                visible: false
                layer.enabled: true

                Rectangle {
                    anchors.fill: parent
                    color: "#22FFFFFF"
                }

                Image {
                    id: heroCoverImg
                    anchors.fill: parent
                    source: mediaLib.thumbUrl(mpv.currentPath)
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    smooth: true
                    mipmap: true
                }

                // Fallback vinyl/note plate when track has no embedded/folder art
                Item {
                    anchors.fill: parent
                    visible: heroCoverImg.status !== Image.Ready

                    Rectangle {
                        anchors.fill: parent
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: Qt.lighter(root.animPrimary, 1.3) }
                            GradientStop { position: 1.0; color: root.animDeep }
                        }
                    }

                    IconGlyph {
                        anchors.centerIn: parent
                        name: "music"
                        width: Math.round(root.coverSize * 0.26)
                        height: Math.round(root.coverSize * 0.26)
                        strokeWidth: 1.4
                        color: "#88FFFFFF"
                    }
                }
            }
        }

        // Metadata block aligned cleanly with the Album Art left edge (Audio-only Love button beside title)
        Column {
            width: parent.width
            spacing: 4

            RowLayout {
                width: parent.width
                spacing: 10

                Text {
                    Layout.fillWidth: true
                    text: root.displayTitle
                    color: "#FFFFFF"
                    font.family: Theme.fontDisplay
                    font.pixelSize: root.coverSize < 260 ? 20 : 25
                    font.weight: Font.Bold
                    elide: Text.ElideRight
                }

                Rectangle {
                    id: theaterHeartBtn
                    visible: mpv.hasMedia && !mpv.hasVideo && mpv.currentPath.length > 0
                    readonly property bool isLikedTrack: (mediaLib.statsRevision >= 0)
                        ? mediaLib.isLiked(mpv.currentPath) : false
                    Layout.preferredWidth: 34
                    Layout.preferredHeight: 34
                    radius: 17
                    color: thHeartArea.pressed ? "#30FFFFFF" : (thHeartArea.containsMouse ? "#1EFFFFFF" : "transparent")
                    scale: thHeartArea.pressed ? 0.85 : (isLikedTrack ? 1.05 : 1.0)
                    Behavior on color { ColorAnimation { duration: 110 } }
                    Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutBack } }

                    IconGlyph {
                        anchors.centerIn: parent
                        name: theaterHeartBtn.isLikedTrack ? "heart-filled" : "heart"
                        width: 20
                        height: 20
                        strokeWidth: 1.9
                        color: theaterHeartBtn.isLikedTrack ? "#FF375F" : (thHeartArea.containsMouse ? "#FFFFFF" : "#AAFFFFFF")
                        Behavior on color { ColorAnimation { duration: 130 } }
                    }

                    MouseArea {
                        id: thHeartArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: mediaLib.toggleLike(mpv.currentPath)
                    }
                }
            }

            Text {
                visible: root.displayArtist.length > 0
                width: parent.width
                text: root.displayArtist
                color: "#D6FFFFFF"
                font.family: Theme.fontBody
                font.pixelSize: root.coverSize < 260 ? 14 : 16
                font.weight: Font.Medium
                elide: Text.ElideRight
            }

            Text {
                visible: root.displayAlbum.length > 0
                width: parent.width
                text: root.displayAlbum
                color: "#99FFFFFF"
                font.family: Theme.fontBody
                font.pixelSize: root.coverSize < 260 ? 13 : 14
                font.weight: Font.Normal
                elide: Text.ElideRight
            }
        }
    }

    // =========================================================================
    // LAYER 3A: RIGHT-SIDE KARAOKE LYRICS PANEL (ytm-rs / Better Lyrics style)
    // =========================================================================
    LyricsPanel {
        id: lyricsPanel
        readonly property real gapX: Math.max(40, root.usableWidth * 0.055)
        readonly property real rightMarginX: Math.max(32, root.usableWidth * 0.045)
        readonly property real glowGutter: 24

        x: root.leftMarginX + root.coverSize + gapX - glowGutter
        y: root.topSafe
        width: Math.max(288, root.usableWidth - x - rightMarginX + glowGutter)
        height: root.stageHeight

        accentColor: root.animAccent
        activePane: root.visible && root.rightPane === "lyrics"
        opacity: root.rightPane === "lyrics" ? 1.0 : 0.0
        visible: opacity > 0.01 && width >= 220
        Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }

        transform: Translate {
            x: root.rightPane === "lyrics" ? 0 : 24
            Behavior on x { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
        }

        onShowQueueRequested: root.requestRightPane("queue")
    }

    // =========================================================================
    // LAYER 3B: RIGHT-SIDE FROSTED QUEUE PANEL (Toggleable from bottom HUD)
    // =========================================================================
    Item {
        id: queuePanel
        readonly property real gapX: Math.max(36, root.usableWidth * 0.05)
        readonly property real rightMarginX: Math.max(32, root.usableWidth * 0.045)

        x: root.leftMarginX + root.coverSize + gapX
        y: root.topSafe
        width: Math.max(240, root.usableWidth - x - rightMarginX)
        height: root.stageHeight

        opacity: root.rightPane === "queue" ? 1.0 : 0.0
        visible: opacity > 0.01 && width >= 220
        Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }

        transform: Translate {
            x: root.rightPane === "queue" ? 0 : 24
            Behavior on x { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: 12

            // Queue Header (Up next + Shuffle / Repeat pills)
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Text {
                    text: "Up next"
                    color: "#F5FFFFFF"
                    font.family: Theme.fontDisplay
                    font.pixelSize: 16
                    font.weight: Font.DemiBold
                }

                Text {
                    text: mpv.playlistCount > 0
                        ? (mpv.playlistCount === 1 ? "1 track" : (mpv.playlistCount + " tracks"))
                        : ""
                    color: "#99FFFFFF"
                    font.family: Theme.fontBody
                    font.pixelSize: 13
                    Layout.fillWidth: true
                }

                // Shuffle toggle button (distinct Off / On states matching Audio Theater HUD)
                Rectangle {
                    id: qShufBtn
                    Layout.preferredWidth: 38
                    Layout.preferredHeight: 38
                    radius: 10
                    color: mpv.shuffled
                        ? Qt.rgba(root.animAccent.r, root.animAccent.g, root.animAccent.b,
                                  qShufArea.pressed ? 0.34 : (qShufArea.containsMouse ? 0.28 : 0.22))
                        : (qShufArea.pressed ? "#2EFFFFFF" : (qShufArea.containsMouse ? "#20FFFFFF" : "transparent"))
                    scale: qShufArea.pressed ? 0.90 : (qShufArea.containsMouse ? 1.05 : 1.0)
                    Behavior on color { ColorAnimation { duration: 130 } }
                    Behavior on scale { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }

                    IconGlyph {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: mpv.shuffled ? -2 : 0
                        name: "shuffle"
                        width: 20
                        height: 20
                        strokeWidth: 1.9
                        color: mpv.shuffled
                            ? root.animAccent
                            : (qShufArea.containsMouse ? "#F2FFFFFF" : "#A6FFFFFF")
                        Behavior on color { ColorAnimation { duration: 130 } }
                        Behavior on anchors.verticalCenterOffset { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    }

                    // Subtle active dot beneath Shuffle icon
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 4
                        width: 4
                        height: 4
                        radius: 2
                        color: root.animAccent
                        opacity: mpv.shuffled ? 1.0 : 0.0
                        scale: mpv.shuffled ? 1.0 : 0.2
                        Behavior on opacity { NumberAnimation { duration: 150 } }
                        Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack } }
                    }

                    MouseArea {
                        id: qShufArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: mpv.toggleShuffle()
                    }
                }

                // Repeat 3-state button (Off -> Repeat All -> Repeat One)
                Rectangle {
                    id: qRepBtn
                    readonly property bool isAll: mpv.loopMode === "all"
                    readonly property bool isOne: mpv.loopMode === "one"
                    readonly property color onAnimAccent: (0.299 * root.animAccent.r + 0.587 * root.animAccent.g + 0.114 * root.animAccent.b) > 0.62
                        ? "#111318" : "#FFFFFF"

                    Layout.preferredWidth: 38
                    Layout.preferredHeight: 38
                    radius: 10
                    color: isOne
                        ? (qRepArea.pressed ? Qt.darker(root.animAccent, 1.12) : (qRepArea.containsMouse ? Qt.lighter(root.animAccent, 1.08) : root.animAccent))
                        : (isAll
                            ? Qt.rgba(root.animAccent.r, root.animAccent.g, root.animAccent.b,
                                      qRepArea.pressed ? 0.34 : (qRepArea.containsMouse ? 0.28 : 0.22))
                            : (qRepArea.pressed ? "#2EFFFFFF" : (qRepArea.containsMouse ? "#20FFFFFF" : "transparent")))
                    scale: qRepArea.pressed ? 0.90 : (qRepArea.containsMouse ? 1.05 : 1.0)
                    Behavior on color { ColorAnimation { duration: 140 } }
                    Behavior on scale { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }

                    IconGlyph {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: qRepBtn.isAll ? -2 : 0
                        name: qRepBtn.isOne ? "repeat-one" : "repeat"
                        width: 20
                        height: 20
                        strokeWidth: qRepBtn.isOne ? 2.0 : 1.9
                        color: qRepBtn.isOne
                            ? qRepBtn.onAnimAccent
                            : (qRepBtn.isAll
                                ? root.animAccent
                                : (qRepArea.containsMouse ? "#F2FFFFFF" : "#A6FFFFFF"))
                        Behavior on color { ColorAnimation { duration: 130 } }
                        Behavior on anchors.verticalCenterOffset { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    }

                    // Active dot shown for Repeat All (Repeat One uses solid accent fill + integrated "1" glyph)
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 4
                        width: 4
                        height: 4
                        radius: 2
                        color: root.animAccent
                        opacity: qRepBtn.isAll ? 1.0 : 0.0
                        scale: qRepBtn.isAll ? 1.0 : 0.2
                        Behavior on opacity { NumberAnimation { duration: 150 } }
                        Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack } }
                    }

                    MouseArea {
                        id: qRepArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: mpv.cycleLoopMode()
                    }
                }
            }

            // Subtle hairline divider
            Rectangle {
                Layout.fillWidth: true
                height: 1
                color: "#1FFFFFFF"
            }

            // Scrollable track list matching Screenshot 3
            SmoothScrollView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                forceDarkChrome: true
                contentWidth: width
                contentHeight: queueCol.implicitHeight + 16

                Column {
                    id: queueCol
                    width: parent.width - 10
                    spacing: 4

                    Repeater {
                        model: (root.visible && root.rightPane === "queue") ? mpv.playlistItems : []
                        delegate: Rectangle {
                            id: trackRow
                            readonly property bool isCurrent: modelData.current === true
                            readonly property bool matchesCurrent: isCurrent && modelData.path === mpv.currentPath
                            readonly property var info: mediaLib.mediaInfoFor(modelData.path)
                            readonly property string rowTitle: matchesCurrent
                                ? root.displayTitle
                                : (info.title && info.title.length > 0 ? info.title : modelData.title)
                            readonly property string rowArtist: matchesCurrent
                                ? root.displayArtist
                                : (info.artist || "")
                            readonly property string rowDuration: matchesCurrent && mpv.duration > 0
                                ? mpv.formatTime(mpv.duration)
                                : (info.durationText || "")

                            width: queueCol.width
                            height: 58
                            radius: 10
                            color: isCurrent
                                ? "#26FFFFFF"
                                : (rowArea.containsMouse ? "#16FFFFFF" : "transparent")
                            border.width: isCurrent ? 1 : 0
                            border.color: "#22FFFFFF"
                            Behavior on color { ColorAnimation { duration: 120 } }

                            MouseArea {
                                id: rowArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (!trackRow.isCurrent) {
                                        mpv.playPlaylistIndex(modelData.index)
                                    } else {
                                        mpv.togglePause()
                                    }
                                }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 12
                                spacing: 12

                                // 42x42 Album Art Thumbnail + live equalizer on active track (true rounded mask)
                                Item {
                                    Layout.preferredWidth: 42
                                    Layout.preferredHeight: 42

                                    Rectangle {
                                        id: qThumbMask
                                        anchors.fill: parent
                                        radius: 7
                                        color: "#FFFFFF"
                                        antialiasing: true
                                        visible: false
                                        layer.enabled: true
                                        layer.smooth: true
                                    }

                                    Item {
                                        anchors.fill: parent
                                        layer.enabled: true
                                        layer.smooth: true
                                        layer.effect: MultiEffect {
                                            maskEnabled: true
                                            maskSource: qThumbMask
                                            maskThresholdMin: 0.5
                                            maskSpreadAtMin: 1.0
                                        }

                                        Rectangle {
                                            anchors.fill: parent
                                            color: "#22FFFFFF"
                                        }

                                        Image {
                                            id: rowThumb
                                            anchors.fill: parent
                                            source: mediaLib.thumbUrl(modelData.path)
                                            sourceSize.width: 128
                                            sourceSize.height: 128
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true
                                            cache: true
                                            smooth: true
                                            mipmap: true
                                        }

                                        IconGlyph {
                                            anchors.centerIn: parent
                                            visible: rowThumb.status !== Image.Ready && !modelData.current
                                            name: "music"
                                            width: 18
                                            height: 18
                                            color: "#88FFFFFF"
                                        }

                                        // Active playing equalizer bars overlay (like Screenshot 3)
                                        Rectangle {
                                            anchors.fill: parent
                                            visible: modelData.current
                                            color: "#75000000"

                                            Row {
                                                anchors.centerIn: parent
                                                spacing: 3
                                                height: 16

                                                Repeater {
                                                    model: [
                                                        { lo: 5, hi: 15, dur: 420 },
                                                        { lo: 7, hi: 16, dur: 310 },
                                                        { lo: 4, hi: 13, dur: 490 }
                                                    ]
                                                    delegate: Rectangle {
                                                        id: eqBar
                                                        width: 3
                                                        radius: 1.5
                                                        color: "#FFFFFF"
                                                        anchors.bottom: parent.bottom
                                                        height: mpv.paused ? 6 : modelData.lo

                                                        SequentialAnimation on height {
                                                            loops: Animation.Infinite
                                                            running: trackRow.isCurrent && root.visible && !mpv.paused
                                                            NumberAnimation { to: modelData.hi; duration: modelData.dur; easing.type: Easing.InOutSine }
                                                            NumberAnimation { to: modelData.lo; duration: modelData.dur; easing.type: Easing.InOutSine }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Track Title & Artist
                                Column {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        width: parent.width
                                        text: trackRow.rowTitle
                                        color: "#FFFFFF"
                                        font.family: Theme.fontBody
                                        font.pixelSize: 14
                                        font.weight: modelData.current ? Font.DemiBold : Font.Medium
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        visible: trackRow.rowArtist.length > 0
                                        width: parent.width
                                        text: trackRow.rowArtist
                                        color: modelData.current ? "#CCFFFFFF" : "#9EFFFFFF"
                                        font.family: Theme.fontBody
                                        font.pixelSize: 12
                                        elide: Text.ElideRight
                                    }
                                }

                                // Duration
                                Text {
                                    visible: trackRow.rowDuration.length > 0
                                    text: trackRow.rowDuration
                                    color: modelData.current ? "#D8FFFFFF" : "#A6FFFFFF"
                                    font.family: Theme.fontMono
                                    font.pixelSize: 13
                                }

                                // Subtle remove button on hover (for non-playing rows)
                                Rectangle {
                                    visible: !modelData.current && (rowArea.containsMouse || rmArea.containsMouse)
                                    Layout.preferredWidth: 26
                                    Layout.preferredHeight: 26
                                    radius: 13
                                    color: rmArea.containsMouse ? "#2AFFFFFF" : "transparent"

                                    IconGlyph {
                                        anchors.centerIn: parent
                                        name: "close"
                                        width: 12
                                        height: 12
                                        color: "#D8FFFFFF"
                                    }
                                    MouseArea {
                                        id: rmArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: mpv.removePlaylistIndex(modelData.index)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
