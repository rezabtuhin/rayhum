import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts
import Rayhum
import "../components"

SmoothScrollView {
    id: root
    contentWidth: width
    contentHeight: mainCol.implicitHeight + 48

    property bool isActiveView: true
    property bool keepLoaded: true

    signal playMedia(string path, real resumePos)
    signal enqueueMedia(string path)
    signal enterTheaterRequested()
    signal openFileRequested()
    signal openUrlRequested()
    signal addFolderRequested(string kind)
    signal contextMenuRequested(string kind, var item, real winX, real winY, var opts)

    readonly property bool heroIsCurrentMedia: mpv.hasMedia && mpv.currentPath.length > 0

    readonly property var heroItem: {
        if (heroIsCurrentMedia) {
            var info = mediaLib.mediaInfoFor(mpv.currentPath)
            var isAudio = !mpv.hasVideo || (info && info.kind === "music") || mediaLib.isAudioFile(mpv.currentPath)
            var dur = mpv.duration > 0 ? mpv.duration : ((info && info.duration) ? info.duration : 0)
            return {
                path: mpv.currentPath,
                title: mpv.tagTitle || (info && info.title ? info.title : "") || mpv.mediaTitle || mpv.filename || "Now playing",
                artist: mpv.artist || (info && info.artist ? info.artist : ""),
                kind: isAudio ? "music" : "video",
                thumbUrl: (info && info.thumbUrl && info.thumbUrl.length > 0) ? info.thumbUrl : mediaLib.thumbUrl(mpv.currentPath),
                duration: dur,
                progress: (info && info.progress) ? info.progress : 0,
                lastPositionText: (info && info.lastPositionText) ? info.lastPositionText : "0:00",
                durationText: (info && info.durationText && info.durationText.length > 0) ? info.durationText : mpv.formatTime(dur)
            }
        }
        if (mediaLib.continueWatching.length > 0) return mediaLib.continueWatching[0]
        if (mediaLib.recentItems.length > 0) return mediaLib.recentItems[0]
        return null
    }

    readonly property bool heroIsMusic: heroItem !== null
        && (heroItem.kind === "music" || mediaLib.isAudioFile(heroItem.path || ""))

    readonly property string heroArtist: {
        if (!heroItem) return ""
        if (heroItem.artist && heroItem.artist.length > 0) return heroItem.artist
        if (mpv.hasMedia && mpv.currentPath === heroItem.path && mpv.artist && mpv.artist.length > 0) {
            return mpv.artist
        }
        return ""
    }

    readonly property real heroDuration: heroIsCurrentMedia
        ? (mpv.duration > 0 ? mpv.duration : (heroItem ? (heroItem.duration || 0) : 0))
        : (heroItem ? (heroItem.duration || 0) : 0)

    // Guard live mpv.position updates so hidden HomeView behind Theater Mode does zero work
    readonly property real heroPosition: (heroIsCurrentMedia && root.isActiveView && root.visible)
        ? mpv.position
        : (heroItem ? ((heroItem.progress || 0) * heroDuration) : 0)

    readonly property real heroProgress: heroIsCurrentMedia
        ? (heroDuration > 0 ? Math.min(1.0, Math.max(0.0, heroPosition / heroDuration)) : 0.0)
        : (heroItem ? (heroItem.progress || 0.0) : 0.0)

    readonly property string heroStatusText: {
        if (!heroItem) return ""
        if (heroIsCurrentMedia) {
            var prefix = mpv.paused
                ? (heroIsMusic ? "Paused listening" : "Paused")
                : (heroIsMusic ? "Now listening" : "Now playing")
            if (heroDuration > 0) {
                return prefix + "  —  " + mpv.formatTime(heroPosition) + " of " + mpv.formatTime(heroDuration)
            }
            return prefix
        }
        if (heroProgress > 0.02) {
            return (heroIsMusic ? "Continue listening" : "Continue watching")
                + "  —  " + heroItem.lastPositionText + " of " + heroItem.durationText
        }
        return "Ready to play"
    }

    property string lastHeroVisualKey: ""

    function syncHeroVisuals() {
        // Never spawn heavy background ffmpeg montage / visual fetches while Home is hidden behind Theater or another tab
        if (!root.isActiveView) return
        if (!heroItem) {
            lastHeroVisualKey = ""
            mediaVisuals.clearHero()
            return
        }
        var p = heroItem.path || ""
        var key = (heroIsMusic ? "M|" : "V|") + p + "|" + (heroIsMusic ? heroArtist : Math.round(heroItem.duration || 0))
        if (key === lastHeroVisualKey) return
        lastHeroVisualKey = key
        if (heroIsMusic) {
            mediaVisuals.requestHeroAudio(heroArtist, p)
        } else {
            mediaVisuals.requestHeroVideo(p, heroItem.duration || 0)
        }
    }

    onIsActiveViewChanged: if (isActiveView) syncHeroVisuals()
    onHeroItemChanged: if (isActiveView) syncHeroVisuals()
    onHeroArtistChanged: if (isActiveView && heroIsMusic) syncHeroVisuals()
    Component.onCompleted: if (isActiveView) syncHeroVisuals()

    ColumnLayout {
        id: mainCol
        width: root.width - Theme.pagePadding * 2
        x: Theme.pagePadding
        y: 22
        spacing: 28

        // Page Header
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            Text {
                text: "Home"
                color: Theme.ink
                font.family: Theme.fontDisplay
                font.pixelSize: 28
                font.weight: Font.Bold
                font.letterSpacing: -0.4
                Layout.fillWidth: true
            }

            // Rescan indicator
            Text {
                visible: mediaLib.scanning
                text: "Scanning library..."
                color: Theme.muted
                font.family: Theme.fontBody
                font.pixelSize: 13
            }

            HeaderBtn {
                iconName: "link"
                label: "Open URL"
                onClicked: root.openUrlRequested()
            }

            HeaderBtn {
                iconName: "folder"
                label: "Open file"
                primary: true
                onClicked: root.openFileRequested()
            }
        }

        // CINEMA HERO SPOTLIGHT (when media exists)
        Item {
            id: heroBanner
            visible: root.heroItem !== null
            Layout.fillWidth: true
            Layout.preferredHeight: 276
            clip: true

            // True rounded alpha mask so hero backdrop & scrims stay strictly inside Theme.radiusHero
            Rectangle {
                id: heroMask
                anchors.fill: parent
                radius: Theme.radiusHero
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
                    maskSource: heroMask
                    maskThresholdMin: 0.5
                    maskSpreadAtMin: 1.0
                }

                Rectangle {
                    anchors.fill: parent
                    color: Theme.panelSolid
                }

                // 1) Audio Hero: verified Artist photo slideshow (or album art cleanly if no artist image found)
                HeroSlideshow {
                    id: heroShow
                    anchors.fill: parent
                    visible: root.heroIsMusic
                    slides: root.heroIsMusic ? mediaVisuals.heroSlides : []
                    fallbackSource: root.heroItem ? root.heroItem.thumbUrl : ""
                    portraitFocus: true
                    active: root.heroIsMusic && root.isActiveView && root.visible && root.heroItem !== null
                    slideIntervalMs: 6200
                }

                // 2a) Video Hero live moving muted montage clips stitched locally from the video file (zero internet!)
                // Always rendered at opacity 1.0 when visible so Qt Quick runs HeroVideoRenderer::render() immediately;
                // the poster image above dissolves away smoothly the moment the first decoded frame is ready.
                HeroVideoPlayer {
                    id: heroVideoPreview
                    anchors.fill: parent
                    visible: !root.heroIsMusic && root.isActiveView && mediaVisuals.heroVideoClip.length > 0
                    source: (!root.heroIsMusic && root.isActiveView && root.heroItem !== null) ? mediaVisuals.heroVideoClip : ""
                    active: !root.heroIsMusic && root.isActiveView && root.visible && mediaVisuals.heroVideoClip.length > 0
                }

                // 2b) Video Hero instant poster cover (shown until live montage renders its first frame, then crossfades out)
                Image {
                    anchors.fill: parent
                    visible: !root.heroIsMusic && opacity > 0.005
                    opacity: (heroVideoPreview.visible && heroVideoPreview.hasFrame) ? 0.0 : 1.0
                    Behavior on opacity { NumberAnimation { duration: 650; easing.type: Easing.InOutCubic } }
                    source: !root.heroIsMusic
                        ? (mediaVisuals.heroVideoPoster.length > 0
                            ? mediaVisuals.heroVideoPoster
                            : (root.heroItem ? root.heroItem.thumbUrl : ""))
                        : ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    smooth: true
                    mipmap: true
                }

                // Left-to-right cinema scrim so left-aligned hero typography is effortlessly legible
                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: "#EB14151A" }
                        GradientStop { position: 0.48; color: "#B414151A" }
                        GradientStop { position: 1.0; color: "#2814151A" }
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: "transparent" }
                        GradientStop { position: 1.0; color: "#C214151A" }
                    }
                }
            }

            // Crisp translucent inner specular glass rim
            Rectangle {
                anchors.fill: parent
                radius: Theme.radiusHero
                color: "transparent"
                border.width: 1
                border.color: Theme.isDark ? "#26FFFFFF" : "#B0FFFFFF"
                z: 4
            }

            ColumnLayout {
                id: heroContentCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 28
                anchors.rightMargin: 28
                anchors.bottomMargin: 24
                spacing: 10

                readonly property real textCapWidth: Math.min(560, Math.max(200, heroBanner.width - 56))

                Text {
                    Layout.fillWidth: true
                    Layout.maximumWidth: heroContentCol.textCapWidth
                    text: root.heroStatusText
                    color: "#D0D4DE"
                    font.family: Theme.fontBody
                    font.pixelSize: heroBanner.width < 580 ? 12 : 13
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.maximumWidth: heroContentCol.textCapWidth
                    spacing: 3

                    Text {
                        Layout.fillWidth: true
                        Layout.maximumWidth: heroContentCol.textCapWidth
                        text: root.heroItem ? root.heroItem.title : ""
                        color: "#FFFFFF"
                        font.family: Theme.fontDisplay
                        font.pixelSize: {
                            var w = heroBanner.width
                            var len = text.length
                            if (w < 580) return len > 28 ? 19 : 22
                            if (w < 720) return len > 34 ? 21 : 25
                            return len > 42 ? 24 : 29
                        }
                        font.weight: Font.Bold
                        lineHeight: 1.15
                        elide: Text.ElideRight
                        maximumLineCount: 2
                        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                        clip: true
                    }

                    Text {
                        visible: root.heroIsMusic && root.heroArtist.length > 0
                        Layout.fillWidth: true
                        Layout.maximumWidth: heroContentCol.textCapWidth
                        text: root.heroArtist
                        color: "#C4C8D4"
                        font.family: Theme.fontBody
                        font.pixelSize: heroBanner.width < 580 ? 13 : 14
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                    }
                }

                RowLayout {
                    Layout.topMargin: 6
                    spacing: 10

                    Rectangle {
                        Layout.preferredWidth: playHeroRow.implicitWidth + 32
                        Layout.preferredHeight: 38
                        radius: 19
                        color: heroPlayArea.containsMouse ? Theme.accentHover : Theme.accent
                        border.width: 1
                        border.color: "#32FFFFFF"
                        scale: heroPlayArea.pressed ? 0.96 : 1.0
                        Behavior on color { ColorAnimation { duration: 110 } }
                        Behavior on scale { NumberAnimation { duration: 90 } }

                        RowLayout {
                            id: playHeroRow
                            anchors.centerIn: parent
                            spacing: 8
                            IconGlyph {
                                name: (root.heroIsCurrentMedia && !mpv.paused) ? "fullscreen" : "play"
                                width: 14
                                height: 14
                                color: Theme.onAccent
                            }
                            Text {
                                text: root.heroIsCurrentMedia
                                    ? (mpv.paused ? "Resume" : "Open player")
                                    : (root.heroProgress > 0.02 ? "Resume" : "Play now")
                                color: Theme.onAccent
                                font.family: Theme.fontBody
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                            }
                        }

                        MouseArea {
                            id: heroPlayArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (!root.heroItem) return
                                if (root.heroIsCurrentMedia) {
                                    if (mpv.paused) mpv.setPaused(false)
                                    root.enterTheaterRequested()
                                } else {
                                    root.playMedia(root.heroItem.path, 0)
                                }
                            }
                        }
                    }

                    Rectangle {
                        visible: !root.heroIsCurrentMedia
                        Layout.preferredWidth: addQRow.implicitWidth + 28
                        Layout.preferredHeight: 38
                        radius: 19
                        color: heroQArea.containsMouse ? "#3CFFFFFF" : "#24FFFFFF"
                        border.width: 1
                        border.color: "#36FFFFFF"
                        scale: heroQArea.pressed ? 0.96 : 1.0
                        Behavior on color { ColorAnimation { duration: 110 } }
                        Behavior on scale { NumberAnimation { duration: 90 } }

                        RowLayout {
                            id: addQRow
                            anchors.centerIn: parent
                            spacing: 7
                            IconGlyph { name: "plus"; width: 14; height: 14; color: "#FFFFFF" }
                            Text {
                                text: "Add to queue"
                                color: "#FFFFFF"
                                font.family: Theme.fontBody
                                font.pixelSize: 14
                                font.weight: Font.Medium
                            }
                        }

                        MouseArea {
                            id: heroQArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: if (root.heroItem) root.enqueueMedia(root.heroItem.path)
                        }
                    }
                }
            }
        }

        // ACTIONABLE EMPTY WELCOME STAGE (when no media indexed yet)
        Rectangle {
            visible: root.heroItem === null
            Layout.fillWidth: true
            Layout.preferredHeight: 280
            radius: Theme.radiusHero
            color: Theme.panel
            border.width: 1
            border.color: Theme.hairline

            ColumnLayout {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 32
                width: Math.min(540, parent.width - 64)
                spacing: 14

                RowLayout {
                    spacing: 14
                    Image {
                        Layout.preferredWidth: 44
                        Layout.preferredHeight: 44
                        source: "qrc:/qt/qml/Rayhum/assets/app-icon-tight.png"
                        fillMode: Image.PreserveAspectFit
                        smooth: true
                        mipmap: true
                    }
                    Text {
                        text: "Your theater is ready"
                        color: Theme.ink
                        font.family: Theme.fontDisplay
                        font.pixelSize: 26
                        font.weight: Font.Bold
                    }
                }

                Text {
                    Layout.fillWidth: true
                    text: "Drop any video or music file anywhere in this window, add your local folders to build your library, or paste a stream link."
                    color: Theme.muted
                    font.family: Theme.fontBody
                    font.pixelSize: 14
                    lineHeight: 1.45
                    wrapMode: Text.WordWrap
                }

                RowLayout {
                    Layout.topMargin: 6
                    spacing: 10

                    HeaderBtn {
                        iconName: "play"
                        label: "Open file"
                        primary: true
                        onClicked: root.openFileRequested()
                    }
                    HeaderBtn {
                        iconName: "folder-plus"
                        label: "Add video folder"
                        onClicked: root.addFolderRequested("video")
                    }
                    HeaderBtn {
                        iconName: "link"
                        label: "Play URL"
                        onClicked: root.openUrlRequested()
                    }
                }
            }
        }

        // CONTINUE WATCHING SECTION
        ColumnLayout {
            visible: mediaLib.continueWatching.length > 0
            Layout.fillWidth: true
            spacing: 14

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: "Continue watching"
                    color: Theme.ink
                    font.family: Theme.fontDisplay
                    font.pixelSize: 18
                    font.weight: Font.DemiBold
                    font.letterSpacing: -0.25
                    Layout.fillWidth: true
                }
                Text {
                    text: mediaLib.continueWatching.length === 1
                        ? "1 item"
                        : (mediaLib.continueWatching.length + " items")
                    color: Theme.muted
                    font.family: Theme.fontBody
                    font.pixelSize: 13
                }
            }

            Flow {
                Layout.fillWidth: true
                spacing: 16

                Repeater {
                    model: root.keepLoaded ? mediaLib.continueWatching : []
                    delegate: MediaCard {
                        readonly property int cols: Math.max(2, Math.floor((mainCol.width + 16) / 256))
                        width: Math.floor((mainCol.width - (cols - 1) * 16) / cols)
                        title: modelData.title
                        subtitle: modelData.lastPositionText + " / " + modelData.durationText
                        badge: modelData.durationText
                        thumbSource: modelData.thumbUrl
                        progress: modelData.progress
                        isPlaying: mpv.currentPath === modelData.path && !mpv.paused
                        onClicked: root.playMedia(modelData.path, 0)
                        onQueueClicked: root.enqueueMedia(modelData.path)
                        onRightClicked: (wx, wy) => root.contextMenuRequested(
                            modelData.kind === "music" ? "song" : "video",
                            modelData, wx, wy, { fromRecent: true })
                    }
                }
            }
        }

        // RECENT SECTION
        ColumnLayout {
            visible: mediaLib.recentItems.length > 0
            Layout.fillWidth: true
            spacing: 14

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: "Recent"
                    color: Theme.ink
                    font.family: Theme.fontDisplay
                    font.pixelSize: 18
                    font.weight: Font.DemiBold
                    font.letterSpacing: -0.25
                    Layout.fillWidth: true
                }
                Text {
                    text: mediaLib.recentItems.length === 1
                        ? "1 item"
                        : (mediaLib.recentItems.length + " items")
                    color: Theme.muted
                    font.family: Theme.fontBody
                    font.pixelSize: 13
                }
            }

            Flow {
                Layout.fillWidth: true
                spacing: 16

                Repeater {
                    model: root.keepLoaded ? mediaLib.recentItems : []
                    delegate: MediaCard {
                        readonly property int cols: Math.max(2, Math.floor((mainCol.width + 16) / 256))
                        width: Math.floor((mainCol.width - (cols - 1) * 16) / cols)
                        title: modelData.title
                        subtitle: modelData.kind === "music" && modelData.artist.length > 0
                            ? modelData.artist
                            : modelData.durationText
                        badge: modelData.durationText
                        thumbSource: modelData.thumbUrl
                        progress: modelData.progress
                        isPlaying: mpv.currentPath === modelData.path && !mpv.paused
                        onClicked: root.playMedia(modelData.path, 0)
                        onQueueClicked: root.enqueueMedia(modelData.path)
                        onRightClicked: (wx, wy) => root.contextMenuRequested(
                            modelData.kind === "music" ? "song" : "video",
                            modelData, wx, wy, { fromRecent: true })
                    }
                }
            }
        }
    }

    component HeaderBtn: Rectangle {
        property string iconName: ""
        property string label: ""
        property bool primary: false
        signal clicked()

        Layout.preferredWidth: hbRow.implicitWidth + 28
        Layout.preferredHeight: 34
        radius: 17
        color: primary
            ? (hbArea.containsMouse ? Theme.accentHover : Theme.accent)
            : (hbArea.pressed ? Theme.capsulePressed : (hbArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg))
        border.width: 1
        border.color: primary ? "#2EFFFFFF" : Theme.capsuleBorder
        scale: hbArea.pressed ? 0.96 : 1.0
        Behavior on color { ColorAnimation { duration: 110 } }
        Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }

        // Delicate Liquid Glass top specular edge
        Rectangle {
            visible: !parent.primary
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            anchors.topMargin: 1
            height: 1
            color: Theme.capsuleSheen
            opacity: Theme.isDark ? 0.35 : 0.80
        }

        RowLayout {
            id: hbRow
            anchors.centerIn: parent
            spacing: 7
            IconGlyph {
                name: parent.parent.iconName
                duotone: true
                width: 15
                height: 15
                color: parent.parent.primary ? Theme.onAccent : Theme.inkSoft
            }
            Text {
                text: parent.parent.label
                color: parent.parent.primary ? Theme.onAccent : Theme.ink
                font.family: Theme.fontBody
                font.pixelSize: 13
                font.weight: parent.parent.primary ? Font.DemiBold : Font.Medium
            }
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
