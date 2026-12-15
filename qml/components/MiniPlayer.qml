import QtQuick
import QtQuick.Effects
import QtQuick.Layouts

Item {
    id: root
    property alias videoSlotItem: videoSlot
    signal expandRequested()
    signal queueRequested()
    signal fullscreenRequested()

    height: Theme.miniPlayerHeight
    readonly property bool liveVisible: visible && opacity > 0.01

    // Deep diffused macOS Liquid Glass elevation shadow (videoSlot stays mathematically locked at x=12, y=12)
    MultiEffect {
        anchors.fill: shadowSource
        source: shadowSource
        shadowEnabled: true
        shadowColor: Theme.isDark ? "#CC000000" : "#340F172A"
        shadowBlur: 0.88
        shadowHorizontalOffset: 0
        shadowVerticalOffset: 12
        shadowOpacity: Theme.isDark ? 0.78 : 0.42
    }

    Rectangle {
        id: shadowSource
        anchors.fill: parent
        radius: 24
        color: Theme.glassFill
        visible: false
        layer.enabled: true
    }

    // Floating macOS Tahoe Liquid Glass pill surface
    Rectangle {
        id: cardBg
        anchors.fill: parent
        radius: 24
        color: Theme.glassFill
        border.width: 1
        border.color: Theme.glassRim
        clip: true
        Behavior on color { ColorAnimation { duration: 150 } }
        Behavior on border.color { ColorAnimation { duration: 150 } }

        // Top glass specular sheen gradient
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: 32
            radius: parent.radius
            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.isDark ? "#18FFFFFF" : "#A8FFFFFF" }
                GradientStop { position: 1.0; color: "#00FFFFFF" }
            }
        }

        // Crisp 1px top specular highlight line
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 22
            anchors.rightMargin: 22
            anchors.topMargin: 1
            height: 1
            color: Theme.isDark ? "#2AFFFFFF" : "#DDFFFFFF"
        }

        // Swallow pointer clicks & scroll so interactions never leak to cards behind the floating pill
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onWheel: (wheel) => { wheel.accepted = true }
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 20
            anchors.topMargin: 12
            anchors.bottomMargin: 12
            spacing: 16

            // Live video preview slot (Main.qml docks MpvVideoItem right on top of (12, 12)!)
            // or Album art when playing audio-only — exact concentric radius: 24 - 12 = 12
            Item {
                id: videoSlot
                Layout.preferredWidth: mpv.hasVideo ? 128 : 72
                Layout.preferredHeight: 72

                Rectangle {
                    id: slotMask
                    anchors.fill: parent
                    radius: 12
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
                        maskSource: slotMask
                        maskThresholdMin: 0.5
                        maskSpreadAtMin: 1.0
                    }

                    Rectangle {
                        anchors.fill: parent
                        color: mpv.hasVideo ? "#0A0B0D" : Theme.panelActive
                    }

                    Image {
                        id: miniCoverImg
                        anchors.fill: parent
                        visible: !mpv.hasVideo && status === Image.Ready && implicitWidth > 0
                        source: mediaLib.thumbUrl(mpv.currentPath)
                        sourceSize.width: 160
                        sourceSize.height: 160
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        smooth: true
                        mipmap: true
                    }

                    IconGlyph {
                        anchors.centerIn: parent
                        visible: !mpv.hasVideo && (miniCoverImg.status !== Image.Ready || miniCoverImg.implicitWidth <= 0)
                        name: "music"
                        width: 24
                        height: 24
                        color: Theme.subtle
                    }

                    // Expand-to-theater hover badge
                    Rectangle {
                        anchors.fill: parent
                        color: "#66000000"
                        opacity: slotArea.containsMouse ? 1.0 : 0.0
                        z: 5
                        Behavior on opacity { NumberAnimation { duration: Theme.animFast } }
                        IconGlyph {
                            anchors.centerIn: parent
                            name: "chevron-up"
                            width: 22
                            height: 22
                            color: "#FFFFFF"
                        }
                    }
                }

                // Subtle macOS inner glass rim over artwork
                Rectangle {
                    anchors.fill: parent
                    radius: 12
                    color: "transparent"
                    border.width: 1
                    border.color: Theme.isDark ? "#22FFFFFF" : "#16000000"
                    z: 6
                }

                MouseArea {
                    id: slotArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.expandRequested()
                }
            }

            // Center column: title + seekbar + transport controls (exact 24 + 4 + 12 + 4 + 28 = 72px)
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 4

                // Title & tabular timecode row
                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 24
                    spacing: 10
                    readonly property var trackMeta: mpv.currentPath.length > 0 ? mediaLib.mediaInfoFor(mpv.currentPath) : ({})
                    readonly property real effectiveDuration: mpv.duration > 0 ? mpv.duration : (trackMeta.duration || 0)

                    Text {
                        text: mpv.tagTitle || parent.trackMeta.title || mpv.mediaTitle || "Playing"
                        color: Theme.ink
                        font.family: Theme.fontBody
                        font.pixelSize: 14
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    // Audio-only Love (Heart) toggle right inside MiniPlayer
                    Rectangle {
                        id: miniHeartBtn
                        visible: mpv.hasMedia && !mpv.hasVideo && mpv.currentPath.length > 0
                        readonly property bool isLikedTrack: (mediaLib.statsRevision >= 0)
                            ? mediaLib.isLiked(mpv.currentPath) : false
                        Layout.preferredWidth: 24
                        Layout.preferredHeight: 24
                        radius: 12
                        color: miniHeartArea.containsMouse ? Theme.capsuleHover : "transparent"
                        scale: miniHeartArea.pressed ? 0.84 : (isLikedTrack ? 1.0 : 0.96)
                        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }

                        IconGlyph {
                            anchors.centerIn: parent
                            name: miniHeartBtn.isLikedTrack ? "heart-filled" : "heart"
                            width: 14
                            height: 14
                            strokeWidth: 1.8
                            color: miniHeartBtn.isLikedTrack ? "#FF375F" : (miniHeartArea.containsMouse ? Theme.ink : Theme.muted)
                            Behavior on color { ColorAnimation { duration: 120 } }
                        }

                        MouseArea {
                            id: miniHeartArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: mediaLib.toggleLike(mpv.currentPath)
                        }
                    }

                    Text {
                        text: root.liveVisible
                            ? (mpv.formatTime(mpv.position) + " / " + mpv.formatTime(parent.effectiveDuration))
                            : ""
                        color: Theme.muted
                        font.family: Theme.fontMono
                        font.features: ({ "tnum": 1 })
                        font.pixelSize: 11
                    }
                }

                // Interactive macOS scrub bar
                Item {
                    id: scrubBar
                    Layout.fillWidth: true
                    Layout.preferredHeight: 12

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: scrubArea.containsMouse ? 5 : 4
                        radius: height / 2
                        color: Theme.isDark ? "#22FFFFFF" : "#18000000"
                        Behavior on height { NumberAnimation { duration: 100 } }

                        Rectangle {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            radius: parent.radius
                            color: Theme.accent
                            width: (root.liveVisible && mpv.duration > 0)
                                ? parent.width * Math.min(1.0, Math.max(0.0, mpv.position / mpv.duration))
                                : 0
                        }
                    }

                    Rectangle {
                        visible: mpv.duration > 0 && (scrubArea.containsMouse || scrubArea.pressed)
                        width: 12
                        height: 12
                        radius: 6
                        color: "#FFFFFF"
                        border.width: Theme.isDark ? 1 : 1.5
                        border.color: Theme.isDark ? "#40000000" : Theme.accent
                        anchors.verticalCenter: parent.verticalCenter
                        x: Math.max(0, Math.min(parent.width - width,
                            ((root.liveVisible && mpv.duration > 0) ? (mpv.position / mpv.duration) : 0) * parent.width - width / 2))
                    }

                    MouseArea {
                        id: scrubArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        function seekAt(mx) {
                            if (mpv.duration > 0) {
                                mpv.seekAbsolute(Math.max(0, Math.min(1, mx / width)) * mpv.duration)
                            }
                        }
                        onPressed: (mouse) => seekAt(mouse.x)
                        onPositionChanged: (mouse) => { if (pressed) seekAt(mouse.x) }
                    }
                }

                // Bottom transport row (generous breathing room & grouped controls)
                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 28
                    spacing: 6
                    readonly property var trackMeta: mpv.currentPath.length > 0 ? mediaLib.mediaInfoFor(mpv.currentPath) : ({})
                    readonly property string subArtist: mpv.artist || trackMeta.artist || ""
                    readonly property string subAlbum: mpv.album || trackMeta.album || ""

                    MiniBtn { iconName: "prev"; onClicked: mpv.previous() }
                    MiniBtn {
                        iconName: mpv.paused ? "play" : "pause"
                        iconSize: 15
                        onClicked: mpv.togglePause()
                    }
                    MiniBtn { iconName: "next"; onClicked: mpv.next() }

                    Text {
                        visible: parent.subArtist.length > 0
                        text: parent.subArtist + (parent.subAlbum.length > 0 ? "  ·  " + parent.subAlbum : "")
                        color: Theme.muted
                        font.family: Theme.fontBody
                        font.pixelSize: 12
                        elide: Text.ElideRight
                        Layout.leftMargin: 10
                        Layout.rightMargin: 10
                        Layout.fillWidth: true
                    }
                    Item { visible: parent.subArtist.length === 0; Layout.fillWidth: true }

                    // Volume control
                    MiniBtn {
                        iconName: mpv.muted || mpv.volume === 0 ? "volume-mute" : (mpv.volume < 50 ? "volume-low" : "volume")
                        onClicked: mpv.toggleMute()
                    }

                    Item {
                        visible: root.width >= 560
                        Layout.preferredWidth: 68
                        Layout.preferredHeight: 18
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.right: parent.right
                            height: 4
                            radius: 2
                            color: Theme.isDark ? "#22FFFFFF" : "#18000000"
                            Rectangle {
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                radius: 2
                                color: mpv.muted ? Theme.subtle : Theme.inkSoft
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

                    // Subtle visual divider between Volume and Right Utility Controls
                    Rectangle {
                        visible: root.width >= 560
                        Layout.preferredWidth: 1
                        Layout.preferredHeight: 16
                        Layout.leftMargin: 4
                        Layout.rightMargin: 4
                        color: Theme.hairline
                    }

                    MiniBtn {
                        iconName: "shuffle"
                        iconSize: 15
                        active: mpv.shuffled
                        onClicked: mpv.toggleShuffle()
                    }
                    MiniBtn {
                        iconName: mpv.loopMode === "one" ? "repeat-one" : "repeat"
                        iconSize: 15
                        active: mpv.loopMode !== "off"
                        solidActive: mpv.loopMode === "one"
                        onClicked: mpv.cycleLoopMode()
                    }
                    MiniBtn { iconName: "queue"; onClicked: root.queueRequested() }
                    MiniBtn { iconName: "fullscreen"; onClicked: root.fullscreenRequested() }
                }
            }
        }
    }

    component MiniBtn: Rectangle {
        property string iconName: ""
        property int iconSize: 14
        property bool active: false
        property bool solidActive: false
        signal clicked()

        width: 28
        height: 28
        Layout.preferredWidth: 28
        Layout.preferredHeight: 28
        radius: 14
        color: solidActive
            ? (btnArea.pressed ? Qt.darker(Theme.accent, 1.12) : Theme.accent)
            : (btnArea.pressed ? Theme.capsulePressed : (btnArea.containsMouse ? Theme.capsuleHover : (active ? Theme.accentMuted : "transparent")))
        scale: btnArea.pressed ? 0.90 : 1.0
        Behavior on color { ColorAnimation { duration: 110 } }
        Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }

        IconGlyph {
            anchors.centerIn: parent
            name: parent.iconName
            width: parent.iconSize
            height: parent.iconSize
            color: parent.solidActive
                ? Theme.onAccent
                : (parent.active ? Theme.accent : (btnArea.containsMouse ? Theme.ink : Theme.inkSoft))
        }

        MouseArea {
            id: btnArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: parent.clicked()
        }
    }
}
