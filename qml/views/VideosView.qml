import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts
import "../components"

SmoothScrollView {
    id: root
    contentWidth: width
    contentHeight: mainCol.implicitHeight + 48

    property bool isActiveView: true
    property string subTab: appSettings.videosTab // "folders" | "all" (persisted)
    property int slideDir: 1
    property string openedFolderPath: ""
    property string openedFolderName: ""
    property var folderVideos: []

    readonly property string viewMode: appSettings.videoViewMode // "grid" | "list" | "compact" | "details"
    readonly property bool showingVideoList: (subTab === "all" && mediaLib.videoItems.length > 0)
                                          || (subTab === "folders" && openedFolderPath.length > 0)
    readonly property var activeVideos: subTab === "all" ? mediaLib.videoItems : folderVideos

    signal playMedia(string path, real resumePos)
    signal playTracks(var paths, int startIndex)
    signal shuffleTracks(var paths)
    signal enqueueMedia(string path)
    signal addFolderRequested()
    signal contextMenuRequested(string kind, var item, real winX, real winY, var opts)

    function folderVideoPaths() {
        var paths = []
        for (var i = 0; i < folderVideos.length; ++i) paths.push(folderVideos[i].path)
        return paths
    }

    function isFolderQueueLoaded(dirPath, expectedCount) {
        if (!mpv.hasMedia || !mpv.hasVideo || mpv.currentPath.length === 0) return false
        if (expectedCount > 0 && mpv.playlistCount < expectedCount) return false
        var info = mediaLib.mediaInfoFor(mpv.currentPath)
        return !!(info && info.dirPath === dirPath)
    }

    function playFolderQueue(dirPath, expectedCount) {
        if (isFolderQueueLoaded(dirPath, expectedCount)) {
            mpv.togglePause()
            return
        }
        var vids = mediaLib.getVideosInFolder(dirPath)
        var paths = []
        for (var i = 0; i < vids.length; ++i) paths.push(vids[i].path)
        if (paths.length > 0) root.playTracks(paths, 0)
    }

    function playVideoItem(item, index) {
        if (root.subTab === "folders" && root.openedFolderPath.length > 0 && root.folderVideos.length > 1) {
            root.playTracks(root.folderVideoPaths(), index)
        } else {
            root.playMedia(item.path, 0)
        }
    }

    function videoContextOpts(index) {
        if (root.subTab === "folders" && root.openedFolderPath.length > 0 && root.folderVideos.length > 1) {
            return { paths: root.folderVideoPaths(), index: index }
        }
        return {}
    }

    function switchTab(nextTab) {
        if (nextTab === subTab && openedFolderPath.length === 0) return
        slideDir = (nextTab === "all") ? 1 : -1
        subTab = nextTab
        appSettings.videosTab = nextTab
        openedFolderPath = ""
        openedFolderName = ""
        folderVideos = []
        root.contentY = 0
        videoTabAnim.restart()
    }

    function openFolder(dirPath, name) {
        slideDir = 1
        subTab = "folders"
        appSettings.videosTab = "folders"
        openedFolderPath = dirPath
        openedFolderName = name
        folderVideos = mediaLib.getVideosInFolder(dirPath)
        root.contentY = 0
        videoTabAnim.restart()
    }

    function closeFolder() {
        var wasOpen = openedFolderPath.length > 0
        openedFolderPath = ""
        openedFolderName = ""
        folderVideos = []
        if (wasOpen) {
            slideDir = -1
            root.contentY = 0
            videoTabAnim.restart()
        }
    }

    function setViewMode(mode) {
        if (appSettings.videoViewMode === mode) return
        appSettings.videoViewMode = mode
        viewModeAnim.restart()
    }

    ParallelAnimation {
        id: videoTabAnim
        NumberAnimation {
            target: videoTabBody
            property: "opacity"
            from: 0.0
            to: 1.0
            duration: 210
            easing.type: Easing.OutCubic
        }
        NumberAnimation {
            target: videoTabShift
            property: "x"
            from: root.slideDir * 20
            to: 0
            duration: 220
            easing.type: Easing.OutCubic
        }
    }

    ParallelAnimation {
        id: viewModeAnim
        NumberAnimation {
            target: videoListWrap
            property: "opacity"
            from: 0.30
            to: 1.0
            duration: 185
            easing.type: Easing.OutCubic
        }
        NumberAnimation {
            target: videoListShift
            property: "y"
            from: 8
            to: 0
            duration: 195
            easing.type: Easing.OutCubic
        }
    }

    Connections {
        target: mediaLib
        function onLibraryChanged() {
            if (root.openedFolderPath.length > 0) {
                root.folderVideos = mediaLib.getVideosInFolder(root.openedFolderPath)
                if (root.folderVideos.length === 0) {
                    root.closeFolder()
                }
            }
        }
    }

    ColumnLayout {
        id: mainCol
        width: root.width - Theme.pagePadding * 2
        x: Theme.pagePadding
        y: 22
        spacing: 22

        // Row 1: Page Title + Add Folder
        RowLayout {
            Layout.fillWidth: true
            spacing: 16

            Text {
                text: "Videos"
                color: Theme.ink
                font.family: Theme.fontDisplay
                font.pixelSize: 28
                font.weight: Font.Bold
                font.letterSpacing: -0.4
            }

            Item { Layout.fillWidth: true }

            // macOS Liquid Glass capsule Add folder button
            Rectangle {
                Layout.preferredWidth: afRow.implicitWidth + 28
                Layout.preferredHeight: 34
                radius: 17
                color: afArea.pressed ? Theme.capsulePressed : (afArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg)
                border.width: 1
                border.color: Theme.capsuleBorder
                scale: afArea.pressed ? 0.96 : 1.0
                Behavior on color { ColorAnimation { duration: 110 } }
                Behavior on scale { NumberAnimation { duration: 90 } }

                RowLayout {
                    id: afRow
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
                    id: afArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.addFolderRequested()
                }
            }
        }

        // Row 2: Segmented Tabs (Folders / All) + Sort Selector + 4-Mode View Switcher
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: -6
            spacing: 12

            SegmentedTabs {
                currentId: root.subTab
                tabs: [
                    { id: "folders", label: "Folders" },
                    { id: "all", label: "All" }
                ]
                onSelected: (tabId) => root.switchTab(tabId)
            }

            Item { Layout.fillWidth: true }

            // Sort pills (hidden in Details mode since the table header sorts directly)
            Row {
                visible: root.showingVideoList && root.viewMode !== "details" && mainCol.width >= 600
                spacing: 4
                Repeater {
                    model: [
                        { id: "title",    label: "Title" },
                        { id: "recent",   label: "Recent" },
                        { id: "duration", label: "Duration" }
                    ]
                    delegate: Rectangle {
                        width: sortLbl.implicitWidth + 18
                        height: 30
                        radius: 15
                        color: mediaLib.videoSort === modelData.id ? Theme.capsuleHover : (sArea.containsMouse ? Theme.capsuleBg : "transparent")
                        border.width: mediaLib.videoSort === modelData.id ? 1 : 0
                        border.color: Theme.capsuleBorder
                        Behavior on color { ColorAnimation { duration: 110 } }
                        Text {
                            id: sortLbl
                            anchors.centerIn: parent
                            text: modelData.label
                            color: mediaLib.videoSort === modelData.id ? Theme.ink : Theme.muted
                            font.family: Theme.fontBody
                            font.pixelSize: 12
                            font.weight: mediaLib.videoSort === modelData.id ? Font.Medium : Font.Normal
                        }
                        MouseArea {
                            id: sArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: mediaLib.toggleVideoSort(modelData.id)
                        }
                    }
                }
            }

            // 4-Mode View Switcher (Grid | List | Compact | Details)
            ViewModeSwitcher {
                visible: root.showingVideoList
                currentMode: root.viewMode
                onSelected: (mode) => root.setViewMode(mode)
            }
        }

        // Animated Tab Content Container
        ColumnLayout {
            id: videoTabBody
            Layout.fillWidth: true
            spacing: 20
            transform: Translate { id: videoTabShift; x: 0 }

            // Breadcrumb & Play/Shuffle actions when inside a folder
            RowLayout {
                id: folderHeaderRow
                visible: root.subTab === "folders" && root.openedFolderPath.length > 0
                Layout.fillWidth: true
                spacing: 10

                readonly property bool isOpenedFolderLoaded: root.isFolderQueueLoaded(root.openedFolderPath, root.folderVideos.length)

                Rectangle {
                    Layout.preferredWidth: 32; Layout.preferredHeight: 32; radius: 16
                    color: fbArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg
                    border.width: 1; border.color: Theme.capsuleBorder
                    IconGlyph { anchors.centerIn: parent; name: "back"; width: 14; height: 14; color: Theme.ink }
                    MouseArea {
                        id: fbArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.closeFolder()
                    }
                }

                Text {
                    text: root.openedFolderName
                    color: Theme.ink
                    font.family: Theme.fontDisplay
                    font.pixelSize: 17
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    Layout.maximumWidth: Math.max(120, mainCol.width - 280)
                }

                Text {
                    text: "(" + root.folderVideos.length + ")"
                    color: Theme.muted
                    font.family: Theme.fontBody
                    font.pixelSize: 14
                }

                Item { Layout.fillWidth: true }

                Rectangle {
                    visible: root.folderVideos.length > 0
                    Layout.preferredWidth: fpRow.implicitWidth + 24
                    Layout.preferredHeight: 32
                    radius: 16
                    color: fpArea.containsMouse ? Theme.accentHover : Theme.accent
                    border.width: 1; border.color: "#2EFFFFFF"
                    scale: fpArea.pressed ? 0.96 : 1.0
                    Behavior on color { ColorAnimation { duration: 110 } }
                    Behavior on scale { NumberAnimation { duration: 90 } }

                    RowLayout {
                        id: fpRow
                        anchors.centerIn: parent
                        spacing: 7
                        IconGlyph {
                            name: (folderHeaderRow.isOpenedFolderLoaded && !mpv.paused) ? "pause" : "play"
                            width: 13; height: 13
                            color: Theme.onAccent
                        }
                        Text {
                            text: (folderHeaderRow.isOpenedFolderLoaded && !mpv.paused) ? "Pause" : "Play all"
                            color: Theme.onAccent
                            font.family: Theme.fontBody
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                        }
                    }

                    MouseArea {
                        id: fpArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.playFolderQueue(root.openedFolderPath, root.folderVideos.length)
                    }
                }

                Rectangle {
                    visible: root.folderVideos.length > 1
                    Layout.preferredWidth: fshRow.implicitWidth + 22
                    Layout.preferredHeight: 32
                    radius: 16
                    color: fshArea.pressed ? Theme.capsulePressed : (fshArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg)
                    border.width: 1; border.color: Theme.capsuleBorder
                    scale: fshArea.pressed ? 0.96 : 1.0
                    Behavior on color { ColorAnimation { duration: 110 } }
                    Behavior on scale { NumberAnimation { duration: 90 } }

                    RowLayout {
                        id: fshRow
                        anchors.centerIn: parent
                        spacing: 7
                        IconGlyph { name: "shuffle"; width: 13; height: 13; color: Theme.inkSoft }
                        Text {
                            text: "Shuffle"
                            color: Theme.ink
                            font.family: Theme.fontBody
                            font.pixelSize: 12
                            font.weight: Font.Medium
                        }
                    }

                    MouseArea {
                        id: fshArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            var p = root.folderVideoPaths()
                            if (p.length > 0) root.shuffleTracks(p)
                        }
                    }
                }
            }

            // Empty state
            Rectangle {
                visible: mediaLib.videoItems.length === 0
                Layout.fillWidth: true
                Layout.preferredHeight: 200
                radius: Theme.radiusHero
                color: Theme.panel
                border.width: 1
                border.color: Theme.hairline

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 12
                    IconGlyph { Layout.alignment: Qt.AlignHCenter; name: "videos"; duotone: true; width: 34; height: 34; color: Theme.muted }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "No videos indexed yet"
                        color: Theme.ink
                        font.family: Theme.fontDisplay
                        font.pixelSize: 17
                        font.weight: Font.DemiBold
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "Add a folder containing movies or clips to browse them with thumbnails."
                        color: Theme.muted
                        font.family: Theme.fontBody
                        font.pixelSize: 13
                    }
                }
            }

            // VIEW A: Video Folders Grid
            Flow {
                visible: root.subTab === "folders" && root.openedFolderPath.length === 0 && mediaLib.videoFolders.length > 0
                Layout.fillWidth: true
                spacing: 16

                Repeater {
                    model: (root.isActiveView && root.subTab === "folders" && root.openedFolderPath.length === 0) ? mediaLib.videoFolders : []
                    delegate: MediaCard {
                        readonly property int cols: Math.max(2, Math.floor((mainCol.width + 16) / 256))
                        readonly property bool isThisFolderLoaded: root.isFolderQueueLoaded(modelData.dirPath, modelData.count)
                        width: Math.floor((mainCol.width - (cols - 1) * 16) / cols)
                        title: modelData.name
                        subtitle: modelData.count === 1 ? "1 video" : (modelData.count + " videos")
                        badge: String(modelData.count)
                        thumbSource: modelData.thumbUrl
                        isFolder: true
                        separatePlayButton: true
                        isPlaying: isThisFolderLoaded && !mpv.paused
                        onClicked: root.openFolder(modelData.dirPath, modelData.name)
                        onPlayClicked: root.playFolderQueue(modelData.dirPath, modelData.count)
                        onRightClicked: (wx, wy) => root.contextMenuRequested("folder", modelData, wx, wy, {})
                    }
                }
            }

            // =================================================================
            // VIEW B: VIDEO COLLECTION IN 4 MODES (Grid | List | Compact | Details)
            // =================================================================
            ColumnLayout {
                id: videoListWrap
                visible: root.showingVideoList
                Layout.fillWidth: true
                spacing: 0
                transform: Translate { id: videoListShift; y: 0 }

                // -------------------------------------------------------------
                // MODE 1: GRID (16:9 Thumbnail Cards)
                // -------------------------------------------------------------
                Flow {
                    visible: root.viewMode === "grid"
                    Layout.fillWidth: true
                    spacing: 16

                    Repeater {
                        model: (root.isActiveView && root.showingVideoList && root.viewMode === "grid") ? root.activeVideos : []
                        delegate: MediaCard {
                            readonly property int cols: Math.max(2, Math.floor((mainCol.width + 16) / 256))
                            width: Math.floor((mainCol.width - (cols - 1) * 16) / cols)
                            title: modelData.title
                            subtitle: modelData.resolutionText || (modelData.width > 0 ? (modelData.height + "p") : "")
                            badge: modelData.durationText
                            thumbSource: modelData.thumbUrl
                            progress: modelData.progress
                            isPlaying: mpv.currentPath === modelData.path && !mpv.paused
                            onClicked: root.playVideoItem(modelData, index)
                            onRightClicked: (wx, wy) => root.contextMenuRequested("video", modelData, wx, wy, root.videoContextOpts(index))
                        }
                    }
                }

                // -------------------------------------------------------------
                // MODE 2: LIST (Rich 16:9 Thumbnail + Metadata Rows)
                // -------------------------------------------------------------
                Rectangle {
                    visible: root.viewMode === "list"
                    Layout.fillWidth: true
                    Layout.preferredHeight: vListCol.implicitHeight + 12
                    radius: 14
                    color: Theme.isDark ? "#0DFFFFFF" : "#62FFFFFF"
                    border.width: 1
                    border.color: Theme.hairline

                    ColumnLayout {
                        id: vListCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 6
                        spacing: 3

                        Repeater {
                            model: (root.isActiveView && root.showingVideoList && root.viewMode === "list") ? root.activeVideos : []
                            delegate: Rectangle {
                                id: vListRow
                                readonly property bool isCurrent: mpv.currentPath === modelData.path
                                Layout.fillWidth: true
                                Layout.preferredHeight: 78
                                radius: 11
                                color: isCurrent
                                    ? Theme.panelActive
                                    : (vlArea.containsMouse ? Theme.panelHover : (index % 2 === 1 ? Theme.rowAlt : "transparent"))
                                Behavior on color { ColorAnimation { duration: 110 } }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 16
                                    spacing: 14

                                    // 112x62 GPU-rounded 16:9 thumbnail
                                    Item {
                                        Layout.preferredWidth: 112
                                        Layout.preferredHeight: 62

                                        Rectangle {
                                            id: vlThumbMask
                                            anchors.fill: parent
                                            radius: 8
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
                                                maskSource: vlThumbMask
                                                maskThresholdMin: 0.5
                                                maskSpreadAtMin: 1.0
                                            }

                                            Rectangle { anchors.fill: parent; color: Theme.panelActive }
                                            Image {
                                                id: vlImg
                                                anchors.fill: parent
                                                source: modelData.thumbUrl
                                                sourceSize.width: 224
                                                sourceSize.height: 124
                                                fillMode: Image.PreserveAspectCrop
                                                asynchronous: true
                                                cache: true
                                                smooth: true
                                                mipmap: true
                                            }
                                            IconGlyph {
                                                anchors.centerIn: parent
                                                visible: vlImg.status !== Image.Ready
                                                name: "videos"
                                                duotone: true
                                                width: 24; height: 24
                                                color: Theme.muted
                                            }

                                            // Hover Play overlay
                                            Rectangle {
                                                anchors.fill: parent
                                                color: "#55000000"
                                                opacity: (vlArea.containsMouse || vListRow.isCurrent) ? 1.0 : 0.0
                                                Behavior on opacity { NumberAnimation { duration: 110 } }
                                                Rectangle {
                                                    anchors.centerIn: parent
                                                    width: 28; height: 28; radius: 14
                                                    color: Theme.accent
                                                    IconGlyph {
                                                        anchors.centerIn: parent
                                                        anchors.horizontalCenterOffset: (vListRow.isCurrent && !mpv.paused) ? 0 : 1
                                                        name: (vListRow.isCurrent && !mpv.paused) ? "pause" : "play"
                                                        width: 12; height: 12
                                                        color: Theme.onAccent
                                                    }
                                                }
                                            }

                                            // YouTube-style flush bottom progress bar (clipped by rounded thumbnail mask)
                                            Item {
                                                visible: (modelData.progress || 0) > 0.01
                                                z: 5
                                                anchors.left: parent.left
                                                anchors.right: parent.right
                                                anchors.bottom: parent.bottom
                                                height: 3

                                                Rectangle { anchors.fill: parent; color: "#7A121418" }
                                                Rectangle { anchors.fill: parent; color: "#38FFFFFF" }

                                                Rectangle {
                                                    anchors.left: parent.left
                                                    anchors.top: parent.top
                                                    anchors.bottom: parent.bottom
                                                    width: parent.width * Math.min(1.0, Math.max(0.0, modelData.progress || 0))
                                                    gradient: Gradient {
                                                        orientation: Gradient.Horizontal
                                                        GradientStop { position: 0.0; color: Theme.accent }
                                                        GradientStop { position: 0.78; color: Theme.accent }
                                                        GradientStop { position: 1.0; color: Qt.lighter(Theme.accent, 1.18) }
                                                    }
                                                }
                                            }
                                        }

                                        Rectangle {
                                            anchors.fill: parent
                                            radius: 8
                                            color: "transparent"
                                            border.width: 1
                                            border.color: Theme.isDark ? "#20FFFFFF" : "#70FFFFFF"
                                        }
                                    }

                                    // Title + metadata line
                                    Column {
                                        Layout.fillWidth: true
                                        spacing: 4

                                        Text {
                                            width: parent.width
                                            text: modelData.title
                                            color: vListRow.isCurrent ? Theme.accent : Theme.ink
                                            font.family: Theme.fontBody
                                            font.pixelSize: 14
                                            font.weight: vListRow.isCurrent ? Font.DemiBold : Font.Medium
                                            elide: Text.ElideRight
                                        }

                                        Row {
                                            spacing: 8
                                            Text {
                                                visible: (modelData.folderName || "").length > 0 && root.subTab === "all"
                                                text: modelData.folderName || ""
                                                color: Theme.muted
                                                font.family: Theme.fontBody
                                                font.pixelSize: 12
                                            }
                                            Text {
                                                visible: (modelData.resolutionText || "").length > 0
                                                text: (root.subTab === "all" && (modelData.folderName || "").length > 0 ? "·  " : "") + (modelData.resolutionText || "")
                                                color: Theme.muted
                                                font.family: Theme.fontMono
                                                font.pixelSize: 11
                                                anchors.verticalCenter: parent.verticalCenter
                                            }
                                            Text {
                                                visible: (modelData.fileExt || "").length > 0
                                                text: "·  " + (modelData.fileExt || "")
                                                color: Theme.muted
                                                font.family: Theme.fontMono
                                                font.pixelSize: 11
                                                anchors.verticalCenter: parent.verticalCenter
                                            }
                                            Text {
                                                visible: (modelData.fileSizeText || "—") !== "—"
                                                text: "·  " + (modelData.fileSizeText || "")
                                                color: Theme.muted
                                                font.family: Theme.fontMono
                                                font.pixelSize: 11
                                                anchors.verticalCenter: parent.verticalCenter
                                            }
                                        }
                                    }

                                    Text {
                                        text: modelData.durationText || "—"
                                        color: Theme.muted
                                        font.family: Theme.fontMono
                                        font.pixelSize: 12
                                        horizontalAlignment: Text.AlignRight
                                        Layout.preferredWidth: 64
                                    }
                                }

                                MouseArea {
                                    id: vlArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: (mouse) => {
                                        if (mouse.button === Qt.RightButton) {
                                            var pt = vlArea.mapToItem(null, mouse.x, mouse.y)
                                            root.contextMenuRequested("video", modelData, pt.x, pt.y, root.videoContextOpts(index))
                                        } else {
                                            root.playVideoItem(modelData, index)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // -------------------------------------------------------------
                // MODE 3: COMPACT (Ultra-dense High-Scanability Rows)
                // -------------------------------------------------------------
                Rectangle {
                    visible: root.viewMode === "compact"
                    Layout.fillWidth: true
                    Layout.preferredHeight: vCompCol.implicitHeight + 12
                    radius: 14
                    color: Theme.isDark ? "#0DFFFFFF" : "#62FFFFFF"
                    border.width: 1
                    border.color: Theme.hairline

                    ColumnLayout {
                        id: vCompCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 6
                        spacing: 1

                        Repeater {
                            model: (root.isActiveView && root.showingVideoList && root.viewMode === "compact") ? root.activeVideos : []
                            delegate: Rectangle {
                                id: vCompRow
                                readonly property bool isCurrent: mpv.currentPath === modelData.path
                                Layout.fillWidth: true
                                Layout.preferredHeight: 36
                                radius: 8
                                color: isCurrent
                                    ? Theme.panelActive
                                    : (vcArea.containsMouse ? Theme.panelHover : (index % 2 === 1 ? Theme.rowAlt : "transparent"))
                                Behavior on color { ColorAnimation { duration: 100 } }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 12
                                    spacing: 10

                                    IconGlyph {
                                        name: (vCompRow.isCurrent || vcArea.containsMouse)
                                            ? ((vCompRow.isCurrent && !mpv.paused) ? "pause" : "play")
                                            : "videos"
                                        duotone: !(vCompRow.isCurrent || vcArea.containsMouse)
                                        width: 14; height: 14
                                        color: vCompRow.isCurrent ? Theme.accent : (vcArea.containsMouse ? Theme.ink : Theme.muted)
                                    }

                                    Text {
                                        text: modelData.title
                                        color: vCompRow.isCurrent ? Theme.accent : Theme.inkSoft
                                        font.family: Theme.fontBody
                                        font.pixelSize: 13
                                        font.weight: vCompRow.isCurrent ? Font.DemiBold : Font.Normal
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }

                                    Rectangle {
                                        visible: (modelData.fileExt || "").length > 0 && mainCol.width >= 600
                                        Layout.preferredWidth: vcExtLbl.implicitWidth + 10
                                        Layout.preferredHeight: 18
                                        radius: 5
                                        color: Theme.capsuleBg
                                        border.width: 1; border.color: Theme.hairline
                                        Text {
                                            id: vcExtLbl
                                            anchors.centerIn: parent
                                            text: modelData.fileExt || ""
                                            color: Theme.muted
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                            font.weight: Font.Medium
                                        }
                                    }

                                    Text {
                                        visible: (modelData.resolutionText || "").length > 0 && mainCol.width >= 520
                                        text: modelData.resolutionText || ""
                                        color: Theme.muted
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                        horizontalAlignment: Text.AlignRight
                                        Layout.preferredWidth: 44
                                    }

                                    Text {
                                        text: modelData.durationText || "—"
                                        color: Theme.muted
                                        font.family: Theme.fontMono
                                        font.pixelSize: 12
                                        horizontalAlignment: Text.AlignRight
                                        Layout.preferredWidth: 58
                                    }
                                }

                                MouseArea {
                                    id: vcArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: (mouse) => {
                                        if (mouse.button === Qt.RightButton) {
                                            var pt = vcArea.mapToItem(null, mouse.x, mouse.y)
                                            root.contextMenuRequested("video", modelData, pt.x, pt.y, root.videoContextOpts(index))
                                        } else {
                                            root.playVideoItem(modelData, index)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // -------------------------------------------------------------
                // MODE 4: DETAILS (Full Sortable Glassmorphic Metadata Table)
                // -------------------------------------------------------------
                Rectangle {
                    visible: root.viewMode === "details"
                    Layout.fillWidth: true
                    Layout.preferredHeight: vDetTableCol.implicitHeight
                    radius: 14
                    color: Theme.isDark ? "#0DFFFFFF" : "#62FFFFFF"
                    border.width: 1
                    border.color: Theme.hairline

                    ColumnLayout {
                        id: vDetTableCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        spacing: 0

                        // Interactive Sortable Header Bar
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

                                VidSortHeader {
                                    colId: "title"
                                    label: "Title"
                                    alignment: Qt.AlignLeft
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 140
                                }

                                VidSortHeader {
                                    visible: mainCol.width >= 680
                                    colId: "resolution"
                                    label: "Quality"
                                    alignment: Qt.AlignRight
                                    Layout.preferredWidth: 82
                                }

                                VidSortHeader {
                                    visible: mainCol.width >= 600
                                    colId: "size"
                                    label: "Size"
                                    alignment: Qt.AlignRight
                                    Layout.preferredWidth: 82
                                }

                                Text {
                                    visible: mainCol.width >= 760
                                    text: "Format"
                                    color: Theme.muted
                                    font.family: Theme.fontBody
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                    horizontalAlignment: Text.AlignHCenter
                                    Layout.preferredWidth: 56
                                }

                                VidSortHeader {
                                    colId: "duration"
                                    iconName: "clock"
                                    alignment: Qt.AlignRight
                                    Layout.preferredWidth: 68
                                }
                            }
                        }

                        Rectangle { Layout.fillWidth: true; height: 1; color: Theme.hairline }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: 6
                            Layout.rightMargin: 6
                            Layout.topMargin: 6
                            Layout.bottomMargin: 6
                            spacing: 2

                            Repeater {
                                model: (root.isActiveView && root.showingVideoList && root.viewMode === "details") ? root.activeVideos : []
                                delegate: Rectangle {
                                    id: vDetRow
                                    readonly property bool isCurrent: mpv.currentPath === modelData.path
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 52
                                    radius: Theme.radiusControl
                                    color: isCurrent
                                        ? Theme.panelActive
                                        : (vdArea.containsMouse ? Theme.panelHover : (index % 2 === 1 ? Theme.rowAlt : "transparent"))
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
                                                visible: vDetRow.isCurrent || vdArea.containsMouse
                                                anchors.centerIn: parent
                                                name: (vDetRow.isCurrent && !mpv.paused) ? "pause" : "play"
                                                width: 13; height: 13
                                                color: vDetRow.isCurrent ? Theme.accent : Theme.ink
                                            }
                                            Text {
                                                visible: !vDetRow.isCurrent && !vdArea.containsMouse
                                                anchors.centerIn: parent
                                                text: String(index + 1)
                                                color: Theme.subtle
                                                font.family: Theme.fontMono
                                                font.pixelSize: 12
                                            }
                                        }

                                        // Mini 56x32 GPU-rounded thumbnail + Title/Folder
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 140
                                            spacing: 10

                                            Item {
                                                Layout.preferredWidth: 56
                                                Layout.preferredHeight: 32

                                                Rectangle {
                                                    id: vdThumbMask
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
                                                        maskSource: vdThumbMask
                                                        maskThresholdMin: 0.5
                                                        maskSpreadAtMin: 1.0
                                                    }
                                                    Rectangle { anchors.fill: parent; color: Theme.panelActive }
                                                    Image {
                                                        anchors.fill: parent
                                                        source: modelData.thumbUrl
                                                        fillMode: Image.PreserveAspectCrop
                                                        asynchronous: true
                                                        cache: true
                                                        smooth: true
                                                        mipmap: true
                                                    }
                                                }
                                            }

                                            Column {
                                                Layout.fillWidth: true
                                                spacing: 1
                                                Text {
                                                    width: parent.width
                                                    text: modelData.title
                                                    color: vDetRow.isCurrent ? Theme.accent : Theme.ink
                                                    font.family: Theme.fontBody
                                                    font.pixelSize: 13
                                                    font.weight: vDetRow.isCurrent ? Font.DemiBold : Font.Medium
                                                    elide: Text.ElideRight
                                                }
                                                Text {
                                                    visible: (modelData.folderName || "").length > 0 && root.subTab === "all"
                                                    width: parent.width
                                                    text: modelData.folderName || ""
                                                    color: Theme.muted
                                                    font.family: Theme.fontBody
                                                    font.pixelSize: 11
                                                    elide: Text.ElideRight
                                                }
                                            }
                                        }

                                        Text {
                                            visible: mainCol.width >= 680
                                            text: modelData.resolutionText || "—"
                                            color: mediaLib.videoSort === "resolution" ? Theme.inkSoft : Theme.muted
                                            font.family: Theme.fontMono
                                            font.pixelSize: 12
                                            horizontalAlignment: Text.AlignRight
                                            Layout.preferredWidth: 82
                                        }

                                        Text {
                                            visible: mainCol.width >= 600
                                            text: modelData.fileSizeText || "—"
                                            color: mediaLib.videoSort === "size" ? Theme.inkSoft : Theme.muted
                                            font.family: Theme.fontMono
                                            font.pixelSize: 12
                                            horizontalAlignment: Text.AlignRight
                                            Layout.preferredWidth: 82
                                        }

                                        Item {
                                            visible: mainCol.width >= 760
                                            Layout.preferredWidth: 56
                                            Layout.preferredHeight: 20
                                            Rectangle {
                                                visible: (modelData.fileExt || "").length > 0
                                                anchors.centerIn: parent
                                                width: vdExtLbl.implicitWidth + 10
                                                height: 19
                                                radius: 5
                                                color: Theme.capsuleBg
                                                border.width: 1; border.color: Theme.hairline
                                                Text {
                                                    id: vdExtLbl
                                                    anchors.centerIn: parent
                                                    text: modelData.fileExt || ""
                                                    color: Theme.muted
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 10
                                                    font.weight: Font.Medium
                                                }
                                            }
                                        }

                                        Text {
                                            text: modelData.durationText || "—"
                                            color: mediaLib.videoSort === "duration" ? Theme.inkSoft : Theme.muted
                                            font.family: Theme.fontMono
                                            font.pixelSize: 12
                                            horizontalAlignment: Text.AlignRight
                                            Layout.preferredWidth: 68
                                        }
                                    }

                                    MouseArea {
                                        id: vdArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: (mouse) => {
                                            if (mouse.button === Qt.RightButton) {
                                                var pt = vdArea.mapToItem(null, mouse.x, mouse.y)
                                                root.contextMenuRequested("video", modelData, pt.x, pt.y, root.videoContextOpts(index))
                                            } else {
                                                root.playVideoItem(modelData, index)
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
    }

    component VidSortHeader: Item {
        id: vCell
        property string colId: ""
        property string label: ""
        property string iconName: ""
        property int alignment: Qt.AlignLeft
        readonly property bool isActive: mediaLib.videoSort === colId
        readonly property bool isAsc: mediaLib.videoSortAsc

        Layout.preferredHeight: 32

        Rectangle {
            anchors.fill: vHdrRow
            anchors.leftMargin: -8
            anchors.rightMargin: -8
            anchors.topMargin: -5
            anchors.bottomMargin: -5
            radius: 7
            color: vshArea.pressed
                ? Theme.capsulePressed
                : (vCell.isActive
                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, Theme.isDark ? 0.14 : 0.10)
                    : (vshArea.containsMouse ? Theme.capsuleBg : "transparent"))
            Behavior on color { ColorAnimation { duration: 120 } }
        }

        Row {
            id: vHdrRow
            anchors.verticalCenter: parent.verticalCenter
            x: vCell.alignment === Qt.AlignLeft
                ? 0
                : (vCell.alignment === Qt.AlignRight
                    ? (parent.width - width)
                    : Math.round((parent.width - width) / 2))
            spacing: 5

            IconGlyph {
                visible: vCell.alignment === Qt.AlignRight
                anchors.verticalCenter: parent.verticalCenter
                name: "chevron-up"
                width: 11; height: 11; strokeWidth: 2.2
                color: vCell.isActive ? Theme.accent : Theme.muted
                opacity: vCell.isActive ? 1.0 : (vshArea.containsMouse ? 0.55 : 0.0)
                rotation: vCell.isActive ? (vCell.isAsc ? 0 : 180) : 180
                Behavior on rotation { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }

            IconGlyph {
                visible: vCell.iconName.length > 0
                anchors.verticalCenter: parent.verticalCenter
                name: vCell.iconName
                width: 14; height: 14; strokeWidth: 1.75
                color: vCell.isActive ? Theme.accent : (vshArea.containsMouse ? Theme.ink : Theme.muted)
            }

            Text {
                visible: vCell.label.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: vCell.label
                color: vCell.isActive ? Theme.accent : (vshArea.containsMouse ? Theme.ink : Theme.muted)
                font.family: Theme.fontBody
                font.pixelSize: 12
                font.weight: vCell.isActive ? Font.DemiBold : Font.Medium
            }

            IconGlyph {
                visible: vCell.alignment !== Qt.AlignRight
                anchors.verticalCenter: parent.verticalCenter
                name: "chevron-up"
                width: 11; height: 11; strokeWidth: 2.2
                color: vCell.isActive ? Theme.accent : Theme.muted
                opacity: vCell.isActive ? 1.0 : (vshArea.containsMouse ? 0.55 : 0.0)
                rotation: vCell.isActive ? (vCell.isAsc ? 0 : 180) : 0
                Behavior on rotation { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
        }

        MouseArea {
            id: vshArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: mediaLib.toggleVideoSort(vCell.colId)
        }
    }
}
