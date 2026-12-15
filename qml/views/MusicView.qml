import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts
import "../components"

SmoothScrollView {
    id: root
    contentWidth: width
    contentHeight: mainCol.implicitHeight + 52

    property bool isActiveView: true
    property string subTab: appSettings.musicTab // "songs" | "albums" | "artists" (persisted)
    property int slideDir: 1
    property real sortPulse: 0.0
    property string selectedGroupKind: ""   // "" | "album" | "artist"
    property string selectedGroupTitle: ""
    property string selectedGroupArtist: ""
    property string selectedGroupThumb: ""
    property var selectedGroupTracks: []

    readonly property bool inDetailPage: selectedGroupKind.length > 0 && selectedGroupTitle.length > 0

    readonly property real selectedGroupTotalDuration: {
        var total = 0
        for (var i = 0; i < selectedGroupTracks.length; ++i) {
            total += (selectedGroupTracks[i].duration || 0)
        }
        return total
    }

    readonly property bool isCurrentGroupPlaying: {
        if (!inDetailPage || !mpv.hasMedia || mpv.paused) return false
        for (var i = 0; i < selectedGroupTracks.length; ++i) {
            if (selectedGroupTracks[i].path === mpv.currentPath) return true
        }
        return false
    }

    readonly property bool isCurrentGroupLoaded: {
        if (!inDetailPage || !mpv.hasMedia) return false
        for (var i = 0; i < selectedGroupTracks.length; ++i) {
            if (selectedGroupTracks[i].path === mpv.currentPath) return true
        }
        return false
    }

    signal playTracks(var paths, int startIndex)
    signal shuffleTracks(var paths)
    signal enqueueTrack(string path)
    signal shuffleAllMusic()
    signal addFolderRequested()
    signal contextMenuRequested(string kind, var item, real winX, real winY, var opts)

    readonly property string viewMode: appSettings.musicViewMode // "grid" | "list" | "compact" | "details"

    function setViewMode(mode) {
        if (appSettings.musicViewMode === mode) return
        appSettings.musicViewMode = mode
        musicViewModeAnim.restart()
    }

    function allSongPaths() {
        var paths = []
        for (var i = 0; i < songsTableModel.count; ++i) paths.push(songsTableModel.get(i).path)
        return paths
    }

    function groupSongPaths() {
        var paths = []
        for (var i = 0; i < root.selectedGroupTracks.length; ++i) paths.push(root.selectedGroupTracks[i].path)
        return paths
    }

    function formatAlbumDuration(totalSec) {
        var s = Math.max(0, Math.round(totalSec || 0))
        var hrs = Math.floor(s / 3600)
        var mins = Math.floor((s % 3600) / 60)
        var secs = s % 60
        if (hrs > 0) return hrs + " hr " + mins + " min"
        if (mins > 0) return mins + " min " + secs + " sec"
        return secs + " sec"
    }

    function tabOrder(tabId) {
        if (tabId === "albums") return 1
        if (tabId === "artists") return 2
        return 0
    }

    function formatPlayCount(n) {
        if (!n || n <= 0) return "—"
        return n === 1 ? "1 play" : (n + " plays")
    }

    function syncSongsModel(animateFallback) {
        var tracks = mediaLib.musicTracks || []
        var sameSet = (songsTableModel.count === tracks.length && tracks.length > 0 && tracks.length <= 400)
        if (sameSet) {
            var oldSet = {}
            for (var i = 0; i < songsTableModel.count; ++i) {
                oldSet[songsTableModel.get(i).path] = true
            }
            for (var j = 0; j < tracks.length; ++j) {
                if (!oldSet[tracks[j].path]) {
                    sameSet = false
                    break
                }
            }
        }

        if (sameSet) {
            for (var targetIdx = 0; targetIdx < tracks.length; ++targetIdx) {
                var t = tracks[targetIdx]
                if (songsTableModel.get(targetIdx).path !== t.path) {
                    var curIdx = -1
                    for (var k = targetIdx + 1; k < songsTableModel.count; ++k) {
                        if (songsTableModel.get(k).path === t.path) {
                            curIdx = k
                            break
                        }
                    }
                    if (curIdx > targetIdx) {
                        songsTableModel.move(curIdx, targetIdx, 1)
                    }
                }
                var row = songsTableModel.get(targetIdx)
                var pc = t.playCount || 0
                var lk = t.liked === true
                var ttl = t.title || ""
                var art = t.artist || ""
                var alb = t.album || ""
                var dur = t.durationText || "0:00"
                var thm = t.thumbUrl || ""
                if (row.playCount !== pc) songsTableModel.setProperty(targetIdx, "playCount", pc)
                if (row.liked !== lk) songsTableModel.setProperty(targetIdx, "liked", lk)
                if (row.title !== ttl) songsTableModel.setProperty(targetIdx, "title", ttl)
                if (row.artist !== art) songsTableModel.setProperty(targetIdx, "artist", art)
                if (row.album !== alb) songsTableModel.setProperty(targetIdx, "album", alb)
                if (row.durationText !== dur) songsTableModel.setProperty(targetIdx, "durationText", dur)
                if (row.thumbUrl !== thm) songsTableModel.setProperty(targetIdx, "thumbUrl", thm)
            }
        } else {
            songsTableModel.clear()
            for (var m = 0; m < tracks.length; ++m) {
                var item = tracks[m]
                songsTableModel.append({
                    path: item.path || "",
                    title: item.title || "",
                    artist: item.artist || "",
                    album: item.album || "",
                    playCount: item.playCount || 0,
                    liked: item.liked === true,
                    durationText: item.durationText || "0:00",
                    thumbUrl: item.thumbUrl || ""
                })
            }
            if (animateFallback) songsFallbackSortAnim.restart()
        }
    }

    function sortSongsBy(colId) {
        mediaLib.toggleMusicSort(colId)
        sortPulseAnim.restart()
        if (songsTableModel.count > 400) {
            songsFallbackSortAnim.restart()
        }
    }

    ListModel {
        id: songsTableModel
    }

    Component.onCompleted: syncSongsModel(false)

    function switchTab(nextTab) {
        if (nextTab === subTab && !inDetailPage) return
        slideDir = tabOrder(nextTab) >= tabOrder(subTab) ? 1 : -1
        subTab = nextTab
        appSettings.musicTab = nextTab
        selectedGroupKind = ""
        selectedGroupTitle = ""
        selectedGroupArtist = ""
        selectedGroupThumb = ""
        selectedGroupTracks = []
        root.contentY = 0
        musicTabAnim.restart()
    }

    function openAlbum(albumName, artistName, thumbUrl) {
        slideDir = 1
        var tracks = mediaLib.getTracksForAlbum(albumName)
        selectedGroupKind = "album"
        selectedGroupTitle = albumName
        selectedGroupArtist = artistName || (tracks.length > 0 ? (tracks[0].artist || "Unknown artist") : "Unknown artist")
        selectedGroupThumb = thumbUrl || (tracks.length > 0 ? (tracks[0].thumbUrl || "") : "")
        selectedGroupTracks = tracks
        root.contentY = 0
        musicTabAnim.restart()
    }

    function openArtist(artistName, thumbUrl) {
        slideDir = 1
        var tracks = mediaLib.getTracksForArtist(artistName)
        selectedGroupKind = "artist"
        selectedGroupTitle = artistName
        selectedGroupArtist = artistName
        selectedGroupThumb = thumbUrl || (tracks.length > 0 ? (tracks[0].thumbUrl || "") : "")
        selectedGroupTracks = tracks
        root.contentY = 0
        musicTabAnim.restart()
    }

    function clearGroup() {
        var wasOpen = inDetailPage
        selectedGroupKind = ""
        selectedGroupTitle = ""
        selectedGroupArtist = ""
        selectedGroupThumb = ""
        selectedGroupTracks = []
        if (wasOpen) {
            slideDir = -1
            root.contentY = 0
            musicTabAnim.restart()
        }
    }

    function playOrToggleGroup() {
        if (selectedGroupTracks.length === 0) return
        if (isCurrentGroupLoaded) {
            mpv.togglePause()
            return
        }
        var paths = []
        for (var i = 0; i < selectedGroupTracks.length; ++i) paths.push(selectedGroupTracks[i].path)
        root.playTracks(paths, 0)
    }

    function shuffleCurrentGroup() {
        if (selectedGroupTracks.length === 0) return
        var paths = []
        for (var i = 0; i < selectedGroupTracks.length; ++i) paths.push(selectedGroupTracks[i].path)
        root.shuffleTracks(paths)
    }

    function prefetchArtistPortraits() {
        const list = mediaLib.musicArtists
        if (!list || list.length === 0) return
        var names = []
        for (var i = 0; i < list.length; ++i) {
            if (list[i] && list[i].artist) names.push(list[i].artist)
        }
        if (names.length > 0) mediaVisuals.prefetchArtistAvatars(names)
    }

    onSubTabChanged: {
        if (subTab === "artists") prefetchArtistPortraits()
    }

    Connections {
        target: mediaLib
        function onLibraryChanged() {
            root.syncSongsModel(false)
            if (root.subTab === "artists") root.prefetchArtistPortraits()
            if (root.selectedGroupKind === "album" && root.selectedGroupTitle.length > 0) {
                root.selectedGroupTracks = mediaLib.getTracksForAlbum(root.selectedGroupTitle)
                if (root.selectedGroupTracks.length === 0) root.clearGroup()
            } else if (root.selectedGroupKind === "artist" && root.selectedGroupTitle.length > 0) {
                root.selectedGroupTracks = mediaLib.getTracksForArtist(root.selectedGroupTitle)
                if (root.selectedGroupTracks.length === 0) root.clearGroup()
            }
        }
    }

    Timer {
        interval: 450
        running: true
        repeat: false
        onTriggered: root.prefetchArtistPortraits()
    }

    ParallelAnimation {
        id: musicTabAnim
        NumberAnimation {
            target: musicTabBody
            property: "opacity"
            from: 0.0
            to: 1.0
            duration: 210
            easing.type: Easing.OutCubic
        }
        NumberAnimation {
            target: musicTabShift
            property: "x"
            from: root.slideDir * 20
            to: 0
            duration: 220
            easing.type: Easing.OutCubic
        }
    }

    SequentialAnimation {
        id: sortPulseAnim
        NumberAnimation { target: root; property: "sortPulse"; from: 0.0; to: 1.0; duration: 110; easing.type: Easing.OutQuad }
        NumberAnimation { target: root; property: "sortPulse"; from: 1.0; to: 0.0; duration: 290; easing.type: Easing.OutCubic }
    }

    ParallelAnimation {
        id: songsFallbackSortAnim
        NumberAnimation {
            target: songsListView
            property: "opacity"
            from: 0.45
            to: 1.0
            duration: 210
            easing.type: Easing.OutCubic
        }
        NumberAnimation {
            target: songsListShift
            property: "y"
            from: mediaLib.musicSortAsc ? 10 : -10
            to: 0
            duration: 220
            easing.type: Easing.OutCubic
        }
    }

    ParallelAnimation {
        id: musicViewModeAnim
        NumberAnimation {
            target: musicTabBody
            property: "opacity"
            from: 0.30
            to: 1.0
            duration: 185
            easing.type: Easing.OutCubic
        }
        NumberAnimation {
            target: songsModeShift
            property: "y"
            from: 8
            to: 0
            duration: 195
            easing.type: Easing.OutCubic
        }
    }

    ColumnLayout {
        id: mainCol
        width: root.width - Theme.pagePadding * 2
        x: Theme.pagePadding
        y: root.inDetailPage ? 16 : 22
        spacing: 20

        // Row 1: Page Title + Actions (hidden on individual Album / Artist detail pages)
        RowLayout {
            visible: !root.inDetailPage
            Layout.fillWidth: true
            spacing: 12

            Text {
                text: "Music"
                color: Theme.ink
                font.family: Theme.fontDisplay
                font.pixelSize: 28
                font.weight: Font.Bold
                font.letterSpacing: -0.4
            }

            Item { Layout.fillWidth: true }

            Rectangle {
                visible: mediaLib.musicTracks.length > 0
                Layout.preferredWidth: shRow.implicitWidth + 28
                Layout.preferredHeight: 34
                radius: 17
                color: shArea.containsMouse ? Theme.accentHover : Theme.accent
                border.width: 1
                border.color: "#2EFFFFFF"
                scale: shArea.pressed ? 0.96 : 1.0
                Behavior on color { ColorAnimation { duration: 110 } }
                Behavior on scale { NumberAnimation { duration: 90 } }

                RowLayout {
                    id: shRow
                    anchors.centerIn: parent
                    spacing: 8
                    IconGlyph { name: "shuffle"; width: 15; height: 15; color: Theme.onAccent }
                    Text {
                        text: "Shuffle and play"
                        color: Theme.onAccent
                        font.family: Theme.fontBody
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                    }
                }
                MouseArea {
                    id: shArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.shuffleAllMusic()
                }
            }

            Rectangle {
                Layout.preferredWidth: addMRow.implicitWidth + 28
                Layout.preferredHeight: 34
                radius: 17
                color: addMArea.pressed ? Theme.capsulePressed : (addMArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg)
                border.width: 1
                border.color: Theme.capsuleBorder
                scale: addMArea.pressed ? 0.96 : 1.0
                Behavior on color { ColorAnimation { duration: 110 } }
                Behavior on scale { NumberAnimation { duration: 90 } }

                RowLayout {
                    id: addMRow
                    anchors.centerIn: parent
                    spacing: 8
                    IconGlyph { name: "folder-plus"; duotone: true; width: 16; height: 16; color: Theme.inkSoft }
                    Text {
                        text: "Add folder"
                        color: Theme.ink
                        font.family: Theme.fontBody
                        font.pixelSize: 13
                        font.weight: Font.Medium
                    }
                }
                MouseArea {
                    id: addMArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.addFolderRequested()
                }
            }
        }

        // Row 2: Segmented Tabs (Songs / Albums / Artists) + subtle item count (hidden on detail pages)
        RowLayout {
            visible: !root.inDetailPage
            Layout.fillWidth: true
            Layout.topMargin: -4
            spacing: 12

            SegmentedTabs {
                currentId: root.subTab
                tabs: [
                    { id: "songs", label: "Songs" },
                    { id: "albums", label: "Albums" },
                    { id: "artists", label: "Artists" }
                ]
                onSelected: (tabId) => root.switchTab(tabId)
            }

            Item { Layout.fillWidth: true }

            Text {
                visible: mediaLib.musicTracks.length > 0 && mainCol.width >= 560
                text: {
                    if (root.subTab === "songs") {
                        var n = mediaLib.musicTracks.length
                        return n === 1 ? "1 song" : (n + " songs")
                    }
                    if (root.subTab === "albums") {
                        var a = mediaLib.musicAlbums.length
                        return a === 1 ? "1 album" : (a + " albums")
                    }
                    var ar = mediaLib.musicArtists.length
                    return ar === 1 ? "1 artist" : (ar + " artists")
                }
                color: Theme.muted
                font.family: Theme.fontBody
                font.pixelSize: 12
                font.weight: Font.Medium
            }

            // 4-Mode View Switcher for Songs (Grid | List | Compact | Details)
            ViewModeSwitcher {
                visible: mediaLib.musicTracks.length > 0 && root.subTab === "songs"
                currentMode: root.viewMode
                onSelected: (mode) => root.setViewMode(mode)
            }
        }

        // Animated Content Container
        ColumnLayout {
            id: musicTabBody
            Layout.fillWidth: true
            spacing: 22
            transform: Translate { id: musicTabShift; x: 0 }

            // =================================================================
            // INDIVIDUAL ARTIST PAGE (Spotify-inspired Hero + Play/Shuffle + Songs)
            // =================================================================
            ColumnLayout {
                visible: root.selectedGroupKind === "artist"
                Layout.fillWidth: true
                spacing: 22

                // Full-width Artist Banner with Real Artist Photo & Back Button (taller cinematic framing)
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: mainCol.width >= 760 ? 364 : 280

                    Rectangle {
                        id: artistHeroMask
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
                            maskSource: artistHeroMask
                            maskThresholdMin: 0.5
                            maskSpreadAtMin: 1.0
                        }

                        Rectangle {
                            anchors.fill: parent
                            color: "#1B1C20"
                        }

                        Image {
                            id: artistBannerImg
                            anchors.fill: parent
                            source: root.selectedGroupKind === "artist"
                                ? (mediaVisuals.artistRevision >= 0
                                    ? mediaVisuals.artistBannerUrl(root.selectedGroupTitle, root.selectedGroupThumb)
                                    : root.selectedGroupThumb)
                                : ""
                            fillMode: Image.PreserveAspectCrop
                            verticalAlignment: (sourceSize.width > 0 && sourceSize.height >= sourceSize.width * 0.85)
                                ? Image.AlignTop : Image.AlignVCenter
                            asynchronous: true
                            cache: true
                            smooth: true
                            mipmap: true
                        }

                        // Soft atmospheric bottom & left vignette so huge bold Artist Name pops cleanly
                        Rectangle {
                            anchors.fill: parent
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: "#28101114" }
                                GradientStop { position: 0.45; color: "#45101114" }
                                GradientStop { position: 1.0; color: "#E6121316" }
                            }
                        }

                        Rectangle {
                            anchors.fill: parent
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0.0; color: "#8C121316" }
                                GradientStop { position: 0.55; color: "#26121316" }
                                GradientStop { position: 1.0; color: "#00121316" }
                            }
                        }
                    }

                    // Crisp glass specular rim
                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.radiusHero
                        color: "transparent"
                        border.width: 1
                        border.color: Theme.isDark ? "#28FFFFFF" : "#B4FFFFFF"
                        z: 4
                    }

                    // Floating frosted Back button (top-left)
                    Rectangle {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.margins: 16
                        width: 36
                        height: 36
                        radius: 18
                        z: 6
                        color: aBackArea.pressed ? "#AA16171B" : (aBackArea.containsMouse ? "#8A16171B" : "#62141518")
                        border.width: 1
                        border.color: "#38FFFFFF"
                        scale: aBackArea.pressed ? 0.92 : 1.0
                        Behavior on color { ColorAnimation { duration: 110 } }
                        Behavior on scale { NumberAnimation { duration: 90 } }

                        IconGlyph {
                            anchors.centerIn: parent
                            name: "back"
                            width: 16
                            height: 16
                            color: "#FFFFFF"
                        }
                        MouseArea {
                            id: aBackArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.clearGroup()
                        }
                    }

                    // Bold Artist Name anchored bottom-left (clean, no Spotify verified/listeners clutter)
                    Text {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.leftMargin: 28
                        anchors.rightMargin: 28
                        anchors.bottomMargin: 24
                        z: 5
                        text: root.selectedGroupTitle
                        color: "#FFFFFF"
                        font.family: Theme.fontDisplay
                        font.pixelSize: mainCol.width >= 760 ? 50 : 34
                        font.weight: Font.ExtraBold
                        font.letterSpacing: -1.1
                        elide: Text.ElideRight
                        maximumLineCount: 2
                        wrapMode: Text.WordWrap
                    }
                }

                // Clean Action Strip: Big Circular Play/Pause + Shuffle
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 14

                    Rectangle {
                        Layout.preferredWidth: 52
                        Layout.preferredHeight: 52
                        radius: 26
                        color: artistPlayArea.containsMouse ? Theme.accentHover : Theme.accent
                        border.width: 1
                        border.color: "#34FFFFFF"
                        scale: artistPlayArea.pressed ? 0.93 : (artistPlayArea.containsMouse ? 1.04 : 1.0)
                        Behavior on color { ColorAnimation { duration: 110 } }
                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

                        IconGlyph {
                            anchors.centerIn: parent
                            anchors.horizontalCenterOffset: root.isCurrentGroupPlaying ? 0 : 2
                            name: root.isCurrentGroupPlaying ? "pause" : "play"
                            width: 22
                            height: 22
                            color: Theme.onAccent
                        }
                        MouseArea {
                            id: artistPlayArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.playOrToggleGroup()
                        }
                    }

                    Rectangle {
                        Layout.preferredWidth: 40
                        Layout.preferredHeight: 40
                        radius: 20
                        color: artistShufArea.pressed ? Theme.capsulePressed : (artistShufArea.containsMouse ? Theme.capsuleHover : "transparent")
                        border.width: artistShufArea.containsMouse ? 1 : 0
                        border.color: Theme.capsuleBorder
                        scale: artistShufArea.pressed ? 0.92 : 1.0
                        Behavior on color { ColorAnimation { duration: 110 } }
                        Behavior on scale { NumberAnimation { duration: 90 } }

                        IconGlyph {
                            anchors.centerIn: parent
                            name: "shuffle"
                            width: 19
                            height: 19
                            color: artistShufArea.containsMouse ? Theme.ink : Theme.muted
                        }
                        MouseArea {
                            id: artistShufArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.shuffleCurrentGroup()
                        }
                    }

                    Item { Layout.fillWidth: true }
                }

                // Songs section title
                Text {
                    text: "Songs"
                    color: Theme.ink
                    font.family: Theme.fontDisplay
                    font.pixelSize: 19
                    font.weight: Font.Bold
                    font.letterSpacing: -0.3
                }

                // Artist Track Table (matching Songs glassmorphic table shell; all track data preserved)
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: artistTableCol.implicitHeight
                    radius: 14
                    color: Theme.isDark ? "#0DFFFFFF" : "#62FFFFFF"
                    border.width: 1
                    border.color: Theme.hairline

                    ColumnLayout {
                        id: artistTableCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        spacing: 0

                        // Table Header Bar (# | Title | Plays | Heart | Clock)
                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 42

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 16
                                anchors.rightMargin: 16
                                spacing: 14

                                Text {
                                    text: "#"
                                    color: Theme.subtle
                                    font.family: Theme.fontMono
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                    horizontalAlignment: Text.AlignHCenter
                                    Layout.preferredWidth: 24
                                }

                                Text {
                                    text: "Title"
                                    color: Theme.muted
                                    font.family: Theme.fontBody
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                    Layout.fillWidth: true
                                }

                                Text {
                                    visible: mainCol.width >= 560
                                    text: "Plays"
                                    color: Theme.muted
                                    font.family: Theme.fontBody
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                    horizontalAlignment: Text.AlignRight
                                    Layout.preferredWidth: 74
                                }

                                Item {
                                    Layout.preferredWidth: 42
                                    Layout.preferredHeight: 16
                                    IconGlyph {
                                        anchors.centerIn: parent
                                        name: "heart"
                                        width: 14
                                        height: 14
                                        strokeWidth: 1.75
                                        color: Theme.muted
                                    }
                                }

                                Item {
                                    Layout.preferredWidth: 64
                                    Layout.preferredHeight: 16
                                    IconGlyph {
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        name: "clock"
                                        width: 14
                                        height: 14
                                        strokeWidth: 1.75
                                        color: Theme.muted
                                    }
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            height: 1
                            color: Theme.hairline
                        }

                        // Artist Track Rows (Index + 40x40 Rounded Album Art + Title/Album + Numeric Plays + Heart + Duration)
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: 6
                            Layout.rightMargin: 6
                            Layout.topMargin: 6
                            Layout.bottomMargin: 6
                            spacing: 2

                            Repeater {
                                model: root.selectedGroupKind === "artist" ? root.selectedGroupTracks : []
                                delegate: Rectangle {
                                    id: aTrackRow
                                    readonly property bool isCurrent: mpv.currentPath === modelData.path
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 56
                                    radius: Theme.radiusControl
                                    color: isCurrent
                                        ? Theme.panelActive
                                        : (atrArea.containsMouse ? Theme.panelHover : (index % 2 === 1 ? Theme.rowAlt : "transparent"))
                                    Behavior on color { ColorAnimation { duration: 110 } }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 10
                                        spacing: 14

                                        Item {
                                            Layout.preferredWidth: 24
                                            Layout.preferredHeight: 24
                                            IconGlyph {
                                                visible: aTrackRow.isCurrent || atrArea.containsMouse
                                                anchors.centerIn: parent
                                                name: aTrackRow.isCurrent && !mpv.paused ? "pause" : "play"
                                                width: 13; height: 13
                                                color: aTrackRow.isCurrent ? Theme.accent : Theme.ink
                                            }
                                            Text {
                                                visible: !aTrackRow.isCurrent && !atrArea.containsMouse
                                                anchors.centerIn: parent
                                                text: String(index + 1)
                                                color: Theme.subtle
                                                font.family: Theme.fontMono
                                                font.pixelSize: 12
                                            }
                                        }

                                        // 40x40 GPU-rounded album thumbnail
                                        Item {
                                            Layout.preferredWidth: 40
                                            Layout.preferredHeight: 40

                                            Rectangle {
                                                id: aRowThumbMask
                                                anchors.fill: parent
                                                radius: 6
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
                                                    maskSource: aRowThumbMask
                                                    maskThresholdMin: 0.5
                                                    maskSpreadAtMin: 1.0
                                                }

                                                Rectangle {
                                                    anchors.fill: parent
                                                    color: Theme.panelActive
                                                }

                                                Image {
                                                    id: aRowThumb
                                                    anchors.fill: parent
                                                    source: modelData.thumbUrl
                                                    fillMode: Image.PreserveAspectCrop
                                                    asynchronous: true
                                                    cache: true
                                                    smooth: true
                                                    mipmap: true
                                                }

                                                IconGlyph {
                                                    anchors.centerIn: parent
                                                    visible: aRowThumb.status !== Image.Ready
                                                    name: "music"
                                                    duotone: true
                                                    width: 18; height: 18
                                                    color: Theme.muted
                                                }
                                            }

                                            Rectangle {
                                                anchors.fill: parent
                                                radius: 6
                                                color: "transparent"
                                                border.width: 1
                                                border.color: Theme.isDark ? "#1CFFFFFF" : "#66FFFFFF"
                                            }
                                        }

                                        Column {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Text {
                                                width: parent.width
                                                text: modelData.title
                                                color: aTrackRow.isCurrent ? Theme.accent : Theme.ink
                                                font.family: Theme.fontBody
                                                font.pixelSize: 14
                                                font.weight: aTrackRow.isCurrent ? Font.DemiBold : Font.Medium
                                                elide: Text.ElideRight
                                            }
                                            Text {
                                                visible: Boolean(modelData.album && modelData.album.length > 0)
                                                width: parent.width
                                                text: modelData.album || ""
                                                color: Theme.muted
                                                font.family: Theme.fontBody
                                                font.pixelSize: 12
                                                elide: Text.ElideRight
                                            }
                                        }

                                        Text {
                                            visible: mainCol.width >= 560
                                            text: modelData.playCount > 0 ? String(modelData.playCount) : "—"
                                            color: Theme.muted
                                            font.family: Theme.fontMono
                                            font.pixelSize: 12
                                            horizontalAlignment: Text.AlignRight
                                            Layout.preferredWidth: 74
                                        }

                                        Item {
                                            Layout.preferredWidth: 42
                                            Layout.preferredHeight: 30
                                            HeartBtn {
                                                anchors.centerIn: parent
                                                liked: modelData.liked === true
                                                rowHovered: atrArea.containsMouse
                                                onToggled: mediaLib.toggleLike(modelData.path)
                                            }
                                        }

                                        Text {
                                            text: modelData.durationText || "0:00"
                                            color: Theme.muted
                                            font.family: Theme.fontMono
                                            font.pixelSize: 12
                                            horizontalAlignment: Text.AlignRight
                                            Layout.preferredWidth: 64
                                        }
                                    }

                                    MouseArea {
                                        id: atrArea
                                        anchors.fill: parent
                                        z: -1
                                        hoverEnabled: true
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: (mouse) => {
                                            var paths = root.groupSongPaths()
                                            if (mouse.button === Qt.RightButton) {
                                                var pt = atrArea.mapToItem(null, mouse.x, mouse.y)
                                                root.contextMenuRequested("song", modelData, pt.x, pt.y, { paths: paths, index: index })
                                            } else {
                                                root.playTracks(paths, index)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // =================================================================
            // INDIVIDUAL ALBUM PAGE (Spotify-inspired Tinted Cover Hero + Play + Table)
            // =================================================================
            ColumnLayout {
                visible: root.selectedGroupKind === "album"
                Layout.fillWidth: true
                spacing: 22

                // Adaptive-Tinted Album Hero Card (matches Artist Hero height identically)
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: mainCol.width >= 760 ? 364 : 280

                    Rectangle {
                        id: albumHeroMask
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
                            maskSource: albumHeroMask
                            maskThresholdMin: 0.5
                            maskSpreadAtMin: 1.0
                        }

                        Rectangle {
                            anchors.fill: parent
                            color: "#1F2227"
                        }

                        // Soft blurred album art ambient color wash (matches Spotify album header tint)
                        Image {
                            id: albumBgSource
                            anchors.fill: parent
                            source: root.selectedGroupKind === "album" ? root.selectedGroupThumb : ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            visible: false
                            layer.enabled: true
                        }

                        MultiEffect {
                            anchors.fill: parent
                            source: albumBgSource
                            visible: albumBgSource.status === Image.Ready
                            blurEnabled: true
                            blurMax: 64
                            blur: 1.0
                            saturation: 0.15
                            opacity: 0.58
                        }

                        Rectangle {
                            anchors.fill: parent
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: "#32101216" }
                                GradientStop { position: 1.0; color: "#C814161A" }
                            }
                        }
                    }

                    // Crisp glass specular rim
                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.radiusHero
                        color: "transparent"
                        border.width: 1
                        border.color: Theme.isDark ? "#28FFFFFF" : "#B4FFFFFF"
                        z: 4
                    }

                    // Floating frosted Back button (top-left)
                    Rectangle {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.margins: 16
                        width: 36
                        height: 36
                        radius: 18
                        z: 6
                        color: albBackArea.pressed ? "#AA16171B" : (albBackArea.containsMouse ? "#8A16171B" : "#62141518")
                        border.width: 1
                        border.color: "#38FFFFFF"
                        scale: albBackArea.pressed ? 0.92 : 1.0
                        Behavior on color { ColorAnimation { duration: 110 } }
                        Behavior on scale { NumberAnimation { duration: 90 } }

                        IconGlyph {
                            anchors.centerIn: parent
                            name: "back"
                            width: 16
                            height: 16
                            color: "#FFFFFF"
                        }
                        MouseArea {
                            id: albBackArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.clearGroup()
                        }
                    }

                    // Main Album Cover + Metadata Row
                    RowLayout {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.leftMargin: 28
                        anchors.rightMargin: 28
                        anchors.bottomMargin: 26
                        spacing: 26
                        z: 5

                        // Square Rounded Album Cover with soft elevation shadow
                        Item {
                            readonly property int artSz: mainCol.width >= 760 ? 228 : 168
                            Layout.preferredWidth: artSz
                            Layout.preferredHeight: artSz

                            MultiEffect {
                                anchors.fill: albCoverShadowSrc
                                source: albCoverShadowSrc
                                shadowEnabled: true
                                shadowColor: "#AA000000"
                                shadowBlur: 0.78
                                shadowVerticalOffset: 10
                                shadowOpacity: 0.65
                            }

                            Rectangle {
                                id: albCoverShadowSrc
                                anchors.fill: parent
                                radius: 10
                                color: "#1A1B1F"
                                visible: false
                                layer.enabled: true
                            }

                            Rectangle {
                                id: albCoverMask
                                anchors.fill: parent
                                radius: 10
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
                                    maskSource: albCoverMask
                                    maskThresholdMin: 0.5
                                    maskSpreadAtMin: 1.0
                                }

                                Rectangle {
                                    anchors.fill: parent
                                    color: "#282A30"
                                }

                                Image {
                                    id: albCoverImg
                                    anchors.fill: parent
                                    source: root.selectedGroupKind === "album" ? root.selectedGroupThumb : ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    cache: true
                                    smooth: true
                                    mipmap: true
                                }

                                IconGlyph {
                                    anchors.centerIn: parent
                                    visible: albCoverImg.status !== Image.Ready
                                    name: "music"
                                    duotone: true
                                    width: 44; height: 44
                                    color: "#88FFFFFF"
                                }
                            }

                            Rectangle {
                                anchors.fill: parent
                                radius: 10
                                color: "transparent"
                                border.width: 1
                                border.color: "#2CFFFFFF"
                            }
                        }

                        // Right Column: "Album" label + Huge Bold Title + Artist Avatar & Track/Duration Stats
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignBottom
                            spacing: 8

                            Text {
                                text: "Album"
                                color: "#D6DAE4"
                                font.family: Theme.fontBody
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                            }

                            Text {
                                Layout.fillWidth: true
                                text: root.selectedGroupTitle
                                color: "#FFFFFF"
                                font.family: Theme.fontDisplay
                                font.pixelSize: mainCol.width >= 780 ? 40 : 26
                                font.weight: Font.ExtraBold
                                font.letterSpacing: -0.8
                                elide: Text.ElideRight
                                maximumLineCount: 2
                                wrapMode: Text.WordWrap
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.topMargin: 2
                                spacing: 8

                                // Tiny circular real artist portrait
                                Item {
                                    Layout.preferredWidth: 24
                                    Layout.preferredHeight: 24

                                    Rectangle {
                                        id: albArtChipMask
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
                                            maskSource: albArtChipMask
                                            maskThresholdMin: 0.5
                                            maskSpreadAtMin: 1.0
                                        }

                                        Rectangle { anchors.fill: parent; color: "#32343C" }

                                        Image {
                                            anchors.fill: parent
                                            source: root.selectedGroupKind === "album"
                                                ? (mediaVisuals.artistRevision >= 0
                                                    ? mediaVisuals.artistAvatarUrl(root.selectedGroupArtist, root.selectedGroupThumb)
                                                    : root.selectedGroupThumb)
                                                : ""
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true
                                            cache: true
                                            smooth: true
                                            mipmap: true
                                        }
                                    }
                                }

                                // Clickable Artist Name -> navigates cleanly to Artist Page
                                Text {
                                    text: root.selectedGroupArtist
                                    color: "#FFFFFF"
                                    font.family: Theme.fontBody
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    font.underline: albArtistLinkArea.containsMouse

                                    MouseArea {
                                        id: albArtistLinkArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.openArtist(root.selectedGroupArtist, root.selectedGroupThumb)
                                    }
                                }

                                Text {
                                    text: "·  " + root.selectedGroupTracks.length
                                        + (root.selectedGroupTracks.length === 1 ? " song" : " songs")
                                        + (root.selectedGroupTotalDuration > 0
                                            ? (", " + root.formatAlbumDuration(root.selectedGroupTotalDuration))
                                            : "")
                                    color: "#CFD3DE"
                                    font.family: Theme.fontBody
                                    font.pixelSize: 13
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                            }
                        }
                    }
                }

                // Clean Action Strip: Big Circular Play / Pause button only (matching Screenshot 2)
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 14

                    Rectangle {
                        Layout.preferredWidth: 52
                        Layout.preferredHeight: 52
                        radius: 26
                        color: albumPlayArea.containsMouse ? Theme.accentHover : Theme.accent
                        border.width: 1
                        border.color: "#34FFFFFF"
                        scale: albumPlayArea.pressed ? 0.93 : (albumPlayArea.containsMouse ? 1.04 : 1.0)
                        Behavior on color { ColorAnimation { duration: 110 } }
                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

                        IconGlyph {
                            anchors.centerIn: parent
                            anchors.horizontalCenterOffset: root.isCurrentGroupPlaying ? 0 : 2
                            name: root.isCurrentGroupPlaying ? "pause" : "play"
                            width: 22
                            height: 22
                            color: Theme.onAccent
                        }
                        MouseArea {
                            id: albumPlayArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.playOrToggleGroup()
                        }
                    }

                    Item { Layout.fillWidth: true }
                }

                // Album Track Table (matching Songs glassmorphic table shell; all track data preserved)
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: albumTableCol.implicitHeight
                    radius: 14
                    color: Theme.isDark ? "#0DFFFFFF" : "#62FFFFFF"
                    border.width: 1
                    border.color: Theme.hairline

                    ColumnLayout {
                        id: albumTableCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        spacing: 0

                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 42

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 16
                                anchors.rightMargin: 16
                                spacing: 14

                                Text {
                                    text: "#"
                                    color: Theme.subtle
                                    font.family: Theme.fontMono
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                    horizontalAlignment: Text.AlignHCenter
                                    Layout.preferredWidth: 24
                                }

                                Text {
                                    text: "Title"
                                    color: Theme.muted
                                    font.family: Theme.fontBody
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                    Layout.fillWidth: true
                                }

                                Text {
                                    visible: mainCol.width >= 560
                                    text: "Plays"
                                    color: Theme.muted
                                    font.family: Theme.fontBody
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                    horizontalAlignment: Text.AlignRight
                                    Layout.preferredWidth: 74
                                }

                                Item {
                                    Layout.preferredWidth: 42
                                    Layout.preferredHeight: 16
                                    IconGlyph {
                                        anchors.centerIn: parent
                                        name: "heart"
                                        width: 14
                                        height: 14
                                        strokeWidth: 1.75
                                        color: Theme.muted
                                    }
                                }

                                Item {
                                    Layout.preferredWidth: 64
                                    Layout.preferredHeight: 16
                                    IconGlyph {
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        name: "clock"
                                        width: 14
                                        height: 14
                                        strokeWidth: 1.75
                                        color: Theme.muted
                                    }
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            height: 1
                            color: Theme.hairline
                        }

                        // Album Track Rows (Index + Stacked Title/Artist + Numeric Plays + Heart + Duration)
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: 6
                            Layout.rightMargin: 6
                            Layout.topMargin: 6
                            Layout.bottomMargin: 6
                            spacing: 2

                            Repeater {
                                model: root.selectedGroupKind === "album" ? root.selectedGroupTracks : []
                                delegate: Rectangle {
                                    id: albTrackRow
                                    readonly property bool isCurrent: mpv.currentPath === modelData.path
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 54
                                    radius: Theme.radiusControl
                                    color: isCurrent
                                        ? Theme.panelActive
                                        : (albTrArea.containsMouse ? Theme.panelHover : (index % 2 === 1 ? Theme.rowAlt : "transparent"))
                                    Behavior on color { ColorAnimation { duration: 110 } }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 10
                                        spacing: 14

                                        Item {
                                            Layout.preferredWidth: 24
                                            Layout.preferredHeight: 24
                                            IconGlyph {
                                                visible: albTrackRow.isCurrent || albTrArea.containsMouse
                                                anchors.centerIn: parent
                                                name: albTrackRow.isCurrent && !mpv.paused ? "pause" : "play"
                                                width: 13; height: 13
                                                color: albTrackRow.isCurrent ? Theme.accent : Theme.ink
                                            }
                                            Text {
                                                visible: !albTrackRow.isCurrent && !albTrArea.containsMouse
                                                anchors.centerIn: parent
                                                text: String(index + 1)
                                                color: Theme.subtle
                                                font.family: Theme.fontMono
                                                font.pixelSize: 12
                                            }
                                        }

                                        Column {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Text {
                                                width: parent.width
                                                text: modelData.title
                                                color: albTrackRow.isCurrent ? Theme.accent : Theme.ink
                                                font.family: Theme.fontBody
                                                font.pixelSize: 14
                                                font.weight: albTrackRow.isCurrent ? Font.DemiBold : Font.Medium
                                                elide: Text.ElideRight
                                            }
                                            Text {
                                                width: parent.width
                                                text: modelData.artist || root.selectedGroupArtist || "Unknown artist"
                                                color: Theme.muted
                                                font.family: Theme.fontBody
                                                font.pixelSize: 12
                                                elide: Text.ElideRight
                                            }
                                        }

                                        Text {
                                            visible: mainCol.width >= 560
                                            text: modelData.playCount > 0 ? String(modelData.playCount) : "—"
                                            color: Theme.muted
                                            font.family: Theme.fontMono
                                            font.pixelSize: 12
                                            horizontalAlignment: Text.AlignRight
                                            Layout.preferredWidth: 74
                                        }

                                        Item {
                                            Layout.preferredWidth: 42
                                            Layout.preferredHeight: 30
                                            HeartBtn {
                                                anchors.centerIn: parent
                                                liked: modelData.liked === true
                                                rowHovered: albTrArea.containsMouse
                                                onToggled: mediaLib.toggleLike(modelData.path)
                                            }
                                        }

                                        Text {
                                            text: modelData.durationText || "0:00"
                                            color: Theme.muted
                                            font.family: Theme.fontMono
                                            font.pixelSize: 12
                                            horizontalAlignment: Text.AlignRight
                                            Layout.preferredWidth: 64
                                        }
                                    }

                                    MouseArea {
                                        id: albTrArea
                                        anchors.fill: parent
                                        z: -1
                                        hoverEnabled: true
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: (mouse) => {
                                            var paths = root.groupSongPaths()
                                            if (mouse.button === Qt.RightButton) {
                                                var pt = albTrArea.mapToItem(null, mouse.x, mouse.y)
                                                root.contextMenuRequested("song", modelData, pt.x, pt.y, { paths: paths, index: index })
                                            } else {
                                                root.playTracks(paths, index)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // =================================================================
            // EMPTY STATE
            // =================================================================
            Rectangle {
                visible: !root.inDetailPage && mediaLib.musicTracks.length === 0
                Layout.fillWidth: true
                Layout.preferredHeight: 200
                radius: Theme.radiusHero
                color: Theme.panel
                border.width: 1
                border.color: Theme.hairline

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 12
                    IconGlyph { Layout.alignment: Qt.AlignHCenter; name: "music"; duotone: true; width: 34; height: 34; color: Theme.muted }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "No music found"
                        color: Theme.ink
                        font.family: Theme.fontDisplay
                        font.pixelSize: 17
                        font.weight: Font.DemiBold
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "Add your music folder to browse songs, albums, and artists with gapless playback."
                        color: Theme.muted
                        font.family: Theme.fontBody
                        font.pixelSize: 13
                    }
                }
            }

            // =================================================================
            // SONGS TAB — 4 VIEWING MODES (Details | Grid | List | Compact)
            // =================================================================
            ColumnLayout {
                id: songsModeWrap
                visible: !root.inDetailPage && root.subTab === "songs" && mediaLib.musicTracks.length > 0
                Layout.fillWidth: true
                spacing: 0
                transform: Translate { id: songsModeShift; y: 0 }

                // MODE 1: DETAILS (Interactive Sortable Table with Animated Row Reordering)
                Rectangle {
                    id: songsTableCard
                    visible: root.viewMode === "details"
                    Layout.fillWidth: true
                    Layout.preferredHeight: songsTableCol.implicitHeight
                    radius: 14
                    color: Theme.isDark ? "#0DFFFFFF" : "#62FFFFFF"
                    border.width: 1
                    border.color: Theme.hairline

                ColumnLayout {
                    id: songsTableCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    spacing: 0

                    // Interactive Sortable Table Header Bar
                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 42

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 16
                            anchors.rightMargin: 16
                            spacing: 14

                            Text {
                                text: "#"
                                color: Theme.subtle
                                font.family: Theme.fontMono
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                horizontalAlignment: Text.AlignHCenter
                                Layout.preferredWidth: 24
                            }

                            SortHeaderCell {
                                colId: "title"
                                label: "Title"
                                alignment: Qt.AlignLeft
                                Layout.fillWidth: true
                                Layout.minimumWidth: 120
                            }

                            SortHeaderCell {
                                colId: "artist"
                                label: "Artist"
                                alignment: Qt.AlignLeft
                                Layout.preferredWidth: mainCol.width >= 680 ? 160 : 115
                            }

                            SortHeaderCell {
                                visible: mainCol.width >= 680
                                colId: "album"
                                label: "Album"
                                alignment: Qt.AlignLeft
                                Layout.preferredWidth: 160
                            }

                            SortHeaderCell {
                                visible: mainCol.width >= 760
                                colId: "plays"
                                label: "Plays"
                                alignment: Qt.AlignRight
                                Layout.preferredWidth: 76
                            }

                            SortHeaderCell {
                                colId: "liked"
                                iconName: "heart"
                                alignment: Qt.AlignHCenter
                                Layout.preferredWidth: 42
                            }

                            SortHeaderCell {
                                colId: "duration"
                                iconName: "clock"
                                alignment: Qt.AlignRight
                                Layout.preferredWidth: 64
                            }
                        }
                    }

                    // Crisp Table Header Hairline + Subtle Sort Shimmer Accent Line
                    Rectangle {
                        Layout.fillWidth: true
                        height: 1
                        color: Theme.hairline

                        Rectangle {
                            anchors.fill: parent
                            color: Theme.accent
                            opacity: root.sortPulse * 0.72
                        }
                    }

                    // Animated Table Rows (Physical FLIP Row-Glide via ListView.move & moveDisplaced)
                    ListView {
                        id: songsListView
                        Layout.fillWidth: true
                        Layout.preferredHeight: songsTableModel.count > 0 ? (10 + songsTableModel.count * 50) : 0
                        model: songsTableModel
                        interactive: false
                        boundsBehavior: Flickable.StopAtBounds
                        clip: true
                        spacing: 2
                        topMargin: 6
                        bottomMargin: 6

                        transform: Translate { id: songsListShift; y: 0 }

                        move: Transition {
                            NumberAnimation {
                                properties: "y"
                                duration: 320
                                easing.type: Easing.OutCubic
                            }
                        }

                        moveDisplaced: Transition {
                            NumberAnimation {
                                properties: "y"
                                duration: 320
                                easing.type: Easing.OutCubic
                            }
                        }

                        delegate: Item {
                            id: rowSlot
                            width: songsListView.width
                            height: 48

                            Rectangle {
                                id: trackRow
                                readonly property bool isCurrent: mpv.currentPath === model.path
                                anchors.fill: parent
                                anchors.leftMargin: 6
                                anchors.rightMargin: 6
                                radius: Theme.radiusControl
                                color: isCurrent
                                    ? Theme.panelActive
                                    : (trArea.containsMouse ? Theme.panelHover : (index % 2 === 1 ? Theme.rowAlt : "transparent"))
                                Behavior on color { ColorAnimation { duration: 110 } }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    spacing: 14

                                    Item {
                                        Layout.preferredWidth: 24
                                        Layout.preferredHeight: 24
                                        IconGlyph {
                                            visible: trackRow.isCurrent || trArea.containsMouse
                                            anchors.centerIn: parent
                                            name: trackRow.isCurrent && !mpv.paused ? "pause" : "play"
                                            width: 13; height: 13
                                            color: trackRow.isCurrent ? Theme.accent : Theme.ink
                                        }
                                        Text {
                                            visible: !trackRow.isCurrent && !trArea.containsMouse
                                            anchors.centerIn: parent
                                            text: String(index + 1)
                                            color: Theme.subtle
                                            font.family: Theme.fontMono
                                            font.pixelSize: 12
                                        }
                                    }

                                    Text {
                                        text: model.title
                                        color: trackRow.isCurrent
                                            ? Theme.accent
                                            : (mediaLib.musicSort === "title" ? Theme.ink : Theme.inkSoft)
                                        font.family: Theme.fontBody
                                        font.pixelSize: 14
                                        font.weight: trackRow.isCurrent ? Font.DemiBold : (mediaLib.musicSort === "title" ? Font.Medium : Font.Normal)
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 120
                                        Behavior on color { ColorAnimation { duration: 140 } }
                                    }

                                    Text {
                                        text: model.artist || "Unknown artist"
                                        color: mediaLib.musicSort === "artist" ? Theme.inkSoft : Theme.muted
                                        font.family: Theme.fontBody
                                        font.pixelSize: 13
                                        font.weight: mediaLib.musicSort === "artist" ? Font.Medium : Font.Normal
                                        elide: Text.ElideRight
                                        Layout.preferredWidth: mainCol.width >= 680 ? 160 : 115
                                        Behavior on color { ColorAnimation { duration: 140 } }
                                    }

                                    Text {
                                        visible: mainCol.width >= 680
                                        text: model.album || "Unknown album"
                                        color: mediaLib.musicSort === "album" ? Theme.inkSoft : Theme.muted
                                        font.family: Theme.fontBody
                                        font.pixelSize: 13
                                        font.weight: mediaLib.musicSort === "album" ? Font.Medium : Font.Normal
                                        elide: Text.ElideRight
                                        Layout.preferredWidth: 160
                                        Behavior on color { ColorAnimation { duration: 140 } }
                                    }

                                    Text {
                                        visible: mainCol.width >= 760
                                        text: model.playCount > 0 ? String(model.playCount) : "—"
                                        color: mediaLib.musicSort === "plays" ? Theme.inkSoft : Theme.muted
                                        font.family: Theme.fontMono
                                        font.pixelSize: 12
                                        font.weight: mediaLib.musicSort === "plays" ? Font.Medium : Font.Normal
                                        horizontalAlignment: Text.AlignRight
                                        Layout.preferredWidth: 76
                                        Behavior on color { ColorAnimation { duration: 140 } }
                                    }

                                    Item {
                                        Layout.preferredWidth: 42
                                        Layout.preferredHeight: 30
                                        HeartBtn {
                                            anchors.centerIn: parent
                                            liked: model.liked === true
                                            rowHovered: trArea.containsMouse
                                            onToggled: mediaLib.toggleLike(model.path)
                                        }
                                    }

                                    Text {
                                        text: model.durationText || "0:00"
                                        color: mediaLib.musicSort === "duration" ? Theme.inkSoft : Theme.muted
                                        font.family: Theme.fontMono
                                        font.pixelSize: 12
                                        font.weight: mediaLib.musicSort === "duration" ? Font.Medium : Font.Normal
                                        horizontalAlignment: Text.AlignRight
                                        Layout.preferredWidth: 64
                                        Behavior on color { ColorAnimation { duration: 140 } }
                                    }
                                }

                                MouseArea {
                                    id: trArea
                                    anchors.fill: parent
                                    z: -1
                                    hoverEnabled: true
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: (mouse) => {
                                        var paths = root.allSongPaths()
                                        if (mouse.button === Qt.RightButton) {
                                            var pt = trArea.mapToItem(null, mouse.x, mouse.y)
                                            var itemMap = {
                                                path: model.path,
                                                title: model.title,
                                                artist: model.artist,
                                                album: model.album,
                                                playCount: model.playCount,
                                                liked: model.liked,
                                                durationText: model.durationText,
                                                thumbUrl: model.thumbUrl,
                                                kind: "music"
                                            }
                                            root.contextMenuRequested("song", itemMap, pt.x, pt.y, { paths: paths, index: index })
                                        } else {
                                            root.playTracks(paths, index)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                }

                // MODE 2: GRID (Square Album-Art Song Tiles)
                Flow {
                    visible: root.viewMode === "grid"
                    Layout.fillWidth: true
                    spacing: 18

                    Repeater {
                        model: (root.isActiveView && !root.inDetailPage && root.subTab === "songs" && root.viewMode === "grid") ? mediaLib.musicTracks : []
                        delegate: MediaCard {
                            readonly property int cols: Math.max(3, Math.floor((mainCol.width + 18) / 184))
                            width: Math.floor((mainCol.width - (cols - 1) * 18) / cols)
                            square: true
                            title: modelData.title
                            subtitle: modelData.artist || "Unknown artist"
                            badge: modelData.durationText || ""
                            thumbSource: modelData.thumbUrl
                            isPlaying: mpv.currentPath === modelData.path && !mpv.paused
                            onClicked: root.playTracks(root.allSongPaths(), index)
                            onRightClicked: (wx, wy) => root.contextMenuRequested("song", modelData, wx, wy, { paths: root.allSongPaths(), index: index })
                        }
                    }
                }

                // MODE 3: LIST (Spacious Artwork + Stacked Metadata Rows)
                Rectangle {
                    visible: root.viewMode === "list"
                    Layout.fillWidth: true
                    Layout.preferredHeight: songsListModeCol.implicitHeight + 12
                    radius: 14
                    color: Theme.isDark ? "#0DFFFFFF" : "#62FFFFFF"
                    border.width: 1
                    border.color: Theme.hairline

                    ColumnLayout {
                        id: songsListModeCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 6
                        spacing: 2

                        Repeater {
                            model: (root.isActiveView && !root.inDetailPage && root.subTab === "songs" && root.viewMode === "list") ? mediaLib.musicTracks : []
                            delegate: Rectangle {
                                id: sListRow
                                readonly property bool isCurrent: mpv.currentPath === modelData.path
                                Layout.fillWidth: true
                                Layout.preferredHeight: 58
                                radius: Theme.radiusControl
                                color: isCurrent
                                    ? Theme.panelActive
                                    : (slArea.containsMouse ? Theme.panelHover : (index % 2 === 1 ? Theme.rowAlt : "transparent"))
                                Behavior on color { ColorAnimation { duration: 110 } }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 14
                                    spacing: 14

                                    Item {
                                        Layout.preferredWidth: 22
                                        Layout.preferredHeight: 22
                                        IconGlyph {
                                            visible: sListRow.isCurrent || slArea.containsMouse
                                            anchors.centerIn: parent
                                            name: (sListRow.isCurrent && !mpv.paused) ? "pause" : "play"
                                            width: 13; height: 13
                                            color: sListRow.isCurrent ? Theme.accent : Theme.ink
                                        }
                                        Text {
                                            visible: !sListRow.isCurrent && !slArea.containsMouse
                                            anchors.centerIn: parent
                                            text: String(index + 1)
                                            color: Theme.subtle
                                            font.family: Theme.fontMono
                                            font.pixelSize: 12
                                        }
                                    }

                                    Item {
                                        Layout.preferredWidth: 42
                                        Layout.preferredHeight: 42

                                        Rectangle {
                                            id: slMask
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
                                                maskSource: slMask
                                                maskThresholdMin: 0.5
                                                maskSpreadAtMin: 1.0
                                            }
                                            Rectangle { anchors.fill: parent; color: Theme.panelActive }
                                            Image {
                                                id: slImg
                                                anchors.fill: parent
                                                source: modelData.thumbUrl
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
                                                visible: slImg.status !== Image.Ready
                                                name: "music"
                                                duotone: true
                                                width: 18; height: 18
                                                color: Theme.muted
                                            }
                                        }
                                        Rectangle {
                                            anchors.fill: parent
                                            radius: 7
                                            color: "transparent"
                                            border.width: 1
                                            border.color: Theme.isDark ? "#1CFFFFFF" : "#66FFFFFF"
                                        }
                                    }

                                    Column {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text {
                                            width: parent.width
                                            text: modelData.title
                                            color: sListRow.isCurrent ? Theme.accent : Theme.ink
                                            font.family: Theme.fontBody
                                            font.pixelSize: 14
                                            font.weight: sListRow.isCurrent ? Font.DemiBold : Font.Medium
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            width: parent.width
                                            text: (modelData.artist || "Unknown artist")
                                                + (modelData.album && modelData.album.length > 0 ? ("  ·  " + modelData.album) : "")
                                            color: Theme.muted
                                            font.family: Theme.fontBody
                                            font.pixelSize: 12
                                            elide: Text.ElideRight
                                        }
                                    }

                                    Text {
                                        visible: mainCol.width >= 600 && (modelData.playCount || 0) > 0
                                        text: String(modelData.playCount)
                                        color: Theme.muted
                                        font.family: Theme.fontMono
                                        font.pixelSize: 12
                                        horizontalAlignment: Text.AlignRight
                                        Layout.preferredWidth: 44
                                    }

                                    HeartBtn {
                                        liked: modelData.liked === true
                                        rowHovered: slArea.containsMouse
                                        onToggled: mediaLib.toggleLike(modelData.path)
                                    }

                                    Text {
                                        text: modelData.durationText || "0:00"
                                        color: Theme.muted
                                        font.family: Theme.fontMono
                                        font.pixelSize: 12
                                        horizontalAlignment: Text.AlignRight
                                        Layout.preferredWidth: 52
                                    }
                                }

                                MouseArea {
                                    id: slArea
                                    anchors.fill: parent
                                    z: -1
                                    hoverEnabled: true
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: (mouse) => {
                                        var paths = root.allSongPaths()
                                        if (mouse.button === Qt.RightButton) {
                                            var pt = slArea.mapToItem(null, mouse.x, mouse.y)
                                            root.contextMenuRequested("song", modelData, pt.x, pt.y, { paths: paths, index: index })
                                        } else {
                                            root.playTracks(paths, index)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // MODE 4: COMPACT (High-Density Single-Line Scannable Rows)
                Rectangle {
                    visible: root.viewMode === "compact"
                    Layout.fillWidth: true
                    Layout.preferredHeight: songsCompCol.implicitHeight + 12
                    radius: 14
                    color: Theme.isDark ? "#0DFFFFFF" : "#62FFFFFF"
                    border.width: 1
                    border.color: Theme.hairline

                    ColumnLayout {
                        id: songsCompCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 6
                        spacing: 1

                        Repeater {
                            model: (root.isActiveView && !root.inDetailPage && root.subTab === "songs" && root.viewMode === "compact") ? mediaLib.musicTracks : []
                            delegate: Rectangle {
                                id: sCompRow
                                readonly property bool isCurrent: mpv.currentPath === modelData.path
                                Layout.fillWidth: true
                                Layout.preferredHeight: 34
                                radius: 8
                                color: isCurrent
                                    ? Theme.panelActive
                                    : (scArea.containsMouse ? Theme.panelHover : (index % 2 === 1 ? Theme.rowAlt : "transparent"))
                                Behavior on color { ColorAnimation { duration: 100 } }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 12
                                    spacing: 12

                                    Item {
                                        Layout.preferredWidth: 20
                                        Layout.preferredHeight: 20
                                        IconGlyph {
                                            visible: sCompRow.isCurrent || scArea.containsMouse
                                            anchors.centerIn: parent
                                            name: (sCompRow.isCurrent && !mpv.paused) ? "pause" : "play"
                                            width: 12; height: 12
                                            color: sCompRow.isCurrent ? Theme.accent : Theme.ink
                                        }
                                        Text {
                                            visible: !sCompRow.isCurrent && !scArea.containsMouse
                                            anchors.centerIn: parent
                                            text: String(index + 1)
                                            color: Theme.subtle
                                            font.family: Theme.fontMono
                                            font.pixelSize: 11
                                        }
                                    }

                                    Text {
                                        text: modelData.title
                                        color: sCompRow.isCurrent ? Theme.accent : Theme.inkSoft
                                        font.family: Theme.fontBody
                                        font.pixelSize: 13
                                        font.weight: sCompRow.isCurrent ? Font.DemiBold : Font.Normal
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 120
                                    }

                                    Text {
                                        text: modelData.artist || "Unknown artist"
                                        color: Theme.muted
                                        font.family: Theme.fontBody
                                        font.pixelSize: 12
                                        elide: Text.ElideRight
                                        Layout.preferredWidth: mainCol.width >= 680 ? 170 : 120
                                    }

                                    HeartBtn {
                                        liked: modelData.liked === true
                                        rowHovered: scArea.containsMouse
                                        onToggled: mediaLib.toggleLike(modelData.path)
                                    }

                                    Text {
                                        text: modelData.durationText || "0:00"
                                        color: Theme.muted
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                        horizontalAlignment: Text.AlignRight
                                        Layout.preferredWidth: 48
                                    }
                                }

                                MouseArea {
                                    id: scArea
                                    anchors.fill: parent
                                    z: -1
                                    hoverEnabled: true
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: (mouse) => {
                                        var paths = root.allSongPaths()
                                        if (mouse.button === Qt.RightButton) {
                                            var pt = scArea.mapToItem(null, mouse.x, mouse.y)
                                            root.contextMenuRequested("song", modelData, pt.x, pt.y, { paths: paths, index: index })
                                        } else {
                                            root.playTracks(paths, index)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // =================================================================
            // ALBUMS TAB GRID
            // =================================================================
            Flow {
                visible: !root.inDetailPage && root.subTab === "albums" && mediaLib.musicAlbums.length > 0
                Layout.fillWidth: true
                spacing: 18

                Repeater {
                    model: (root.isActiveView && !root.inDetailPage && root.subTab === "albums") ? mediaLib.musicAlbums : []
                    delegate: MediaCard {
                        readonly property int cols: Math.max(3, Math.floor((mainCol.width + 18) / 192))
                        readonly property bool isThisAlbumLoaded: mpv.hasMedia
                            && !mpv.hasVideo
                            && ((mpv.album && mpv.album === modelData.album)
                                || (mpv.currentPath.length > 0 && mediaLib.mediaInfoFor(mpv.currentPath).album === modelData.album))
                        width: Math.floor((mainCol.width - (cols - 1) * 18) / cols)
                        square: true
                        separatePlayButton: true
                        isPlaying: isThisAlbumLoaded && !mpv.paused
                        title: modelData.album
                        subtitle: modelData.artist
                        badge: modelData.trackCount + (modelData.trackCount === 1 ? " song" : " songs")
                        thumbSource: modelData.thumbUrl
                        onClicked: root.openAlbum(modelData.album, modelData.artist, modelData.thumbUrl)
                        onPlayClicked: {
                            if (isThisAlbumLoaded) {
                                mpv.togglePause()
                                return
                            }
                            var tracks = mediaLib.getTracksForAlbum(modelData.album)
                            var paths = []
                            for (var i = 0; i < tracks.length; ++i) paths.push(tracks[i].path)
                            if (paths.length > 0) root.playTracks(paths, 0)
                        }
                        onRightClicked: (wx, wy) => root.contextMenuRequested("album", modelData, wx, wy, {})
                    }
                }
            }

            // =================================================================
            // ARTISTS TAB GRID (Real Artist Portraits with Album Art Fallback)
            // =================================================================
            Flow {
                visible: !root.inDetailPage && root.subTab === "artists" && mediaLib.musicArtists.length > 0
                Layout.fillWidth: true
                spacing: 16

                Repeater {
                    model: (root.isActiveView && !root.inDetailPage && root.subTab === "artists") ? mediaLib.musicArtists : []
                    delegate: Rectangle {
                        readonly property int cols: Math.max(2, Math.floor((mainCol.width + 16) / 260))
                        width: Math.floor((mainCol.width - (cols - 1) * 16) / cols)
                        height: 76
                        radius: Theme.radiusCard
                        color: artArea.containsMouse ? Theme.panelHover : Theme.panel
                        border.width: 1
                        border.color: Theme.hairline
                        Behavior on color { ColorAnimation { duration: 110 } }

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 14

                            Item {
                                Layout.preferredWidth: 50
                                Layout.preferredHeight: 50

                                Rectangle {
                                    id: artistMask
                                    anchors.fill: parent
                                    radius: 25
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
                                        maskSource: artistMask
                                        maskThresholdMin: 0.5
                                        maskSpreadAtMin: 1.0
                                    }

                                    Rectangle {
                                        anchors.fill: parent
                                        color: Theme.panelActive
                                    }

                                    Image {
                                        id: artistImg
                                        anchors.fill: parent
                                        source: mediaVisuals.artistRevision >= 0
                                            ? mediaVisuals.artistAvatarUrl(modelData.artist, modelData.thumbUrl)
                                            : modelData.thumbUrl
                                        sourceSize.width: 128
                                        sourceSize.height: 128
                                        fillMode: Image.PreserveAspectCrop
                                        verticalAlignment: (implicitWidth > 0 && implicitHeight > implicitWidth * 1.15)
                                            ? Image.AlignTop : Image.AlignVCenter
                                        asynchronous: true
                                        cache: true
                                        smooth: true
                                        mipmap: true
                                    }

                                    IconGlyph {
                                        anchors.centerIn: parent
                                        visible: artistImg.status !== Image.Ready
                                        name: "music"
                                        duotone: true
                                        width: 21; height: 21
                                        color: Theme.muted
                                    }
                                }

                                // Crisp frosted circular glass rim around real artist portrait
                                Rectangle {
                                    anchors.fill: parent
                                    radius: 25
                                    color: "transparent"
                                    border.width: 1
                                    border.color: Theme.isDark ? "#28FFFFFF" : "#CCFFFFFF"
                                }
                            }

                            Column {
                                Layout.fillWidth: true
                                spacing: 3
                                Text {
                                    width: parent.width
                                    text: modelData.artist
                                    color: Theme.ink
                                    font.family: Theme.fontBody
                                    font.pixelSize: 14
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                }
                                Text {
                                    text: modelData.albumCount + (modelData.albumCount === 1 ? " album, " : " albums, ")
                                        + modelData.trackCount + (modelData.trackCount === 1 ? " song" : " songs")
                                    color: Theme.muted
                                    font.family: Theme.fontBody
                                    font.pixelSize: 12
                                }
                            }
                        }

                        MouseArea {
                            id: artArea
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            cursorShape: Qt.PointingHandCursor
                            onClicked: (mouse) => {
                                if (mouse.button === Qt.RightButton) {
                                    var pt = artArea.mapToItem(null, mouse.x, mouse.y)
                                    root.contextMenuRequested("artist", modelData, pt.x, pt.y, {})
                                } else {
                                    root.openArtist(modelData.artist, modelData.thumbUrl)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    component SortHeaderCell: Item {
        id: cell
        property string colId: ""
        property string label: ""
        property string iconName: ""
        property int alignment: Qt.AlignLeft
        readonly property bool isActive: mediaLib.musicSort === colId
        readonly property bool isAsc: mediaLib.musicSortAsc

        Layout.preferredHeight: 32

        // Soft hover / active pill anchored directly around the label+chevron so text stays pixel-aligned with rows
        Rectangle {
            anchors.fill: hdrRow
            anchors.leftMargin: -8
            anchors.rightMargin: -8
            anchors.topMargin: -5
            anchors.bottomMargin: -5
            radius: 7
            color: shArea.pressed
                ? Theme.capsulePressed
                : (cell.isActive
                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, Theme.isDark ? 0.14 : 0.10)
                    : (shArea.containsMouse ? Theme.capsuleBg : "transparent"))
            Behavior on color { ColorAnimation { duration: 120 } }
        }

        Row {
            id: hdrRow
            anchors.verticalCenter: parent.verticalCenter
            x: cell.alignment === Qt.AlignLeft
                ? 0
                : (cell.alignment === Qt.AlignRight
                    ? (parent.width - width)
                    : Math.round((parent.width - width) / 2))
            spacing: 5
            scale: shArea.pressed ? 0.95 : 1.0
            Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }

            // Leading chevron for right-aligned columns (keeps right edge locked above numbers)
            IconGlyph {
                visible: cell.alignment === Qt.AlignRight
                anchors.verticalCenter: parent.verticalCenter
                name: "chevron-up"
                width: 11
                height: 11
                strokeWidth: 2.2
                color: cell.isActive ? Theme.accent : Theme.muted
                opacity: cell.isActive ? 1.0 : (shArea.containsMouse ? 0.55 : 0.0)
                rotation: cell.isActive ? (cell.isAsc ? 0 : 180) : 180
                Behavior on rotation { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: 140 } }
                Behavior on color { ColorAnimation { duration: 140 } }
            }

            IconGlyph {
                visible: cell.iconName.length > 0
                anchors.verticalCenter: parent.verticalCenter
                name: (cell.iconName === "heart" && cell.isActive) ? "heart-filled" : cell.iconName
                width: 14
                height: 14
                strokeWidth: 1.75
                color: cell.isActive
                    ? (cell.iconName === "heart" ? "#FF375F" : Theme.accent)
                    : (shArea.containsMouse ? Theme.ink : Theme.muted)
                Behavior on color { ColorAnimation { duration: 140 } }
            }

            Text {
                visible: cell.label.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: cell.label
                color: cell.isActive ? Theme.accent : (shArea.containsMouse ? Theme.ink : Theme.muted)
                font.family: Theme.fontBody
                font.pixelSize: 12
                font.weight: cell.isActive ? Font.DemiBold : Font.Medium
                Behavior on color { ColorAnimation { duration: 140 } }
            }

            // Trailing chevron for left- and center-aligned columns
            IconGlyph {
                visible: cell.alignment !== Qt.AlignRight && (cell.alignment !== Qt.AlignHCenter || cell.isActive || shArea.containsMouse)
                anchors.verticalCenter: parent.verticalCenter
                name: "chevron-up"
                width: 11
                height: 11
                strokeWidth: 2.2
                color: cell.isActive
                    ? (cell.iconName === "heart" ? "#FF375F" : Theme.accent)
                    : Theme.muted
                opacity: cell.isActive ? 1.0 : (shArea.containsMouse ? 0.55 : 0.0)
                rotation: cell.isActive ? (cell.isAsc ? 0 : 180) : (cell.iconName === "heart" ? 180 : 0)
                Behavior on rotation { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: 140 } }
                Behavior on color { ColorAnimation { duration: 140 } }
            }
        }

        MouseArea {
            id: shArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.sortSongsBy(cell.colId)
        }
    }

    component HeartBtn: Rectangle {
        id: hb
        property bool liked: false
        property bool rowHovered: false
        signal toggled()

        width: 30
        height: 30
        Layout.preferredWidth: 30
        Layout.preferredHeight: 30
        radius: 15
        color: hbArea.containsMouse ? Theme.capsuleHover : "transparent"
        opacity: (liked || rowHovered || hbArea.containsMouse) ? 1.0 : 0.0
        scale: hbArea.pressed ? 0.82 : (liked ? 1.04 : 1.0)
        Behavior on opacity { NumberAnimation { duration: 120 } }
        Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutBack } }

        IconGlyph {
            anchors.centerIn: parent
            name: hb.liked ? "heart-filled" : "heart"
            width: 15
            height: 15
            strokeWidth: 1.85
            color: hb.liked ? "#FF375F" : (hbArea.containsMouse ? Theme.ink : Theme.muted)
            Behavior on color { ColorAnimation { duration: 120 } }
        }

        MouseArea {
            id: hbArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: (mouse) => {
                mouse.accepted = true
                hb.toggled()
            }
        }
    }
}
