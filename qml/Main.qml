import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts
import QtQuick.Window
import Rayhum
import "components"
import "views"

Window {
    id: appWindow
    visible: true
    width: appSettings.windowWidth
    height: appSettings.windowHeight
    minimumWidth: 820
    minimumHeight: 540
    title: mpv.hasMedia ? (mpv.mediaTitle + " - Rayhum") : "Rayhum"
    color: "transparent"
    flags: Qt.Window | Qt.FramelessWindowHint

    readonly property int winRadius: appWindow.visibility === Window.Windowed ? Theme.radiusWindow : 0

    function syncWindowBlur() {
        windowHelper.updateWindowBlur(appWindow, !appWindow.theaterMode, appWindow.winRadius, Theme.isDark)
    }

    Binding {
        target: Theme
        property: "isDark"
        value: appSettings.darkTheme
    }
    Binding {
        target: Theme
        property: "customAccent"
        value: appSettings.accentColor
    }
    Binding {
        target: Theme
        property: "nativeBlur"
        value: windowHelper.nativeBlurAvailable
    }
    Binding {
        target: Theme
        property: "activeWindowRadius"
        value: appWindow.winRadius
    }

    Connections {
        target: Theme
        function onIsDarkChanged() { appWindow.syncWindowBlur() }
    }

    onWinRadiusChanged: syncWindowBlur()
    onTheaterModeChanged: {
        syncWindowBlur()
        if (!theaterMode) {
            mediaLib.refreshLibraryModelsIfDirty()
        } else {
            memoryTrimTimer.restart()
        }
    }

    Timer {
        id: memoryTrimTimer
        interval: 900
        repeat: false
        onTriggered: windowHelper.trimMemory()
    }

    property int lastNormalWidth: appSettings.windowWidth
    property int lastNormalHeight: appSettings.windowHeight

    Timer {
        id: saveWindowTimer
        interval: 400
        repeat: false
        onTriggered: {
            appSettings.saveWindowState(
                appWindow.lastNormalWidth,
                appWindow.lastNormalHeight,
                windowHelper.isMaximized(appWindow),
                sidebar.collapsed
            )
            appSettings.sync()
        }
    }

    onWidthChanged: {
        if (visibility === Window.Windowed && width >= minimumWidth) {
            lastNormalWidth = width
            saveWindowTimer.restart()
        }
    }
    onHeightChanged: {
        if (visibility === Window.Windowed && height >= minimumHeight) {
            lastNormalHeight = height
            saveWindowTimer.restart()
        }
    }
    onVisibilityChanged: (vis) => {
        if (vis === Window.Maximized || vis === Window.Windowed) {
            saveWindowTimer.restart()
        }
    }

    onClosing: {
        saveWindowTimer.stop()
        mpv.flushPlaybackState()
        appSettings.saveWindowState(
            lastNormalWidth,
            lastNormalHeight,
            windowHelper.isMaximized(appWindow),
            sidebar.collapsed
        )
        appSettings.saveAudioState(mpv.volume, mpv.muted)
        appSettings.sync()
    }

    Component.onCompleted: {
        Theme.isDark = appSettings.darkTheme
        Theme.customAccent = appSettings.accentColor
        Theme.nativeBlur = windowHelper.nativeBlurAvailable
        Theme.activeWindowRadius = appWindow.winRadius
        if (appSettings.windowMaximized) {
            windowHelper.toggleMaximize(appWindow)
        }
        syncWindowBlur()
    }

    property string currentSection: "home"
    property bool theaterMode: startupFiles && startupFiles.length > 0
    property real theaterProgress: theaterMode ? 1.0 : 0.0
    readonly property bool theaterAnimating: theaterProgress > 0.001 && theaterProgress < 0.999
    property string audioRightPane: "lyrics"
    property string lastLyricsPath: ""
    property string pendingFolderKind: "video"
    property int pendingPlaylistId: -1
    readonly property bool popupDialogOpen: openUrlDialog.opened
    readonly property bool modalDialogOpen: openUrlDialog.opened || commandPalette.opened || settingsModal.opened || mediaContextMenu.isAnyModalOpen || propertiesModal.opened || screenshotModal.opened || signalPathModal.opened || colorPickerModal.opened || fileBrowserModal.opened

    function openMediaFilesPicker() {
        fileBrowserModal.openBrowser({
            purpose: "open-media",
            mode: "files",
            filterMode: "media",
            title: "Open media file(s)",
            subtitle: "Choose one or more videos or audio tracks to play",
            confirmLabel: "Open"
        })
    }

    function openAppendQueuePicker() {
        fileBrowserModal.openBrowser({
            purpose: "append-queue",
            mode: "files",
            filterMode: "media",
            title: "Add files to play queue",
            subtitle: "Selected media will be appended to your current queue",
            confirmLabel: "Add to queue"
        })
    }

    function openSubtitlePicker() {
        var initDir = ""
        if (mpv.currentPath && mpv.currentPath.length > 0 && mpv.currentPath.indexOf("://") < 0) {
            var slash = mpv.currentPath.lastIndexOf("/")
            if (slash > 0) initDir = mpv.currentPath.slice(0, slash)
        }
        fileBrowserModal.openBrowser({
            purpose: "subtitle",
            mode: "file",
            filterMode: "subtitles",
            title: "Load subtitle file",
            subtitle: "Supports SRT, ASS, SSA, VTT, SUB, SRV3, and IDX",
            confirmLabel: "Load subtitle",
            initialPath: initDir
        })
    }

    function openImportM3uPicker() {
        fileBrowserModal.openBrowser({
            purpose: "import-m3u",
            mode: "file",
            filterMode: "playlists",
            title: "Import M3U playlist",
            subtitle: "Select an M3U or M3U8 playlist file to import",
            confirmLabel: "Import"
        })
    }

    function openAddToPlaylistPicker(plId) {
        pendingPlaylistId = plId
        fileBrowserModal.openBrowser({
            purpose: "playlist-files",
            mode: "files",
            filterMode: "media",
            title: "Add files to playlist",
            subtitle: "Choose videos or songs to include in this playlist",
            confirmLabel: "Add files"
        })
    }

    function openAddFolderPicker(kind) {
        pendingFolderKind = (kind === "music") ? "music" : "video"
        fileBrowserModal.openBrowser({
            purpose: "add-folder",
            mode: "folder",
            filterMode: "folders",
            title: pendingFolderKind === "music" ? "Add music folder" : "Add video folder",
            subtitle: pendingFolderKind === "music"
                ? "Rayhum will index songs, albums, and artwork inside this folder"
                : "Rayhum will index videos and generate thumbnails for this folder",
            confirmLabel: "Add",
            defaultHint: pendingFolderKind
        })
    }

    function openScreenshotFolderPicker(currentDir) {
        fileBrowserModal.openBrowser({
            purpose: "screenshot-save-dir",
            mode: "folder",
            filterMode: "folders",
            title: "Choose screenshot folder",
            subtitle: "Select where screenshots should be saved on your device",
            confirmLabel: "Select folder",
            initialPath: currentDir
        })
    }

    property string appToastText: ""
    property real appToastOpacity: 0.0
    Timer {
        id: appToastTimer
        interval: 1800
        onTriggered: appWindow.appToastOpacity = 0.0
    }
    function showAppToast(msg) {
        if (!msg || msg.length === 0) return
        if (appWindow.theaterMode) {
            playerHud.showToast(msg)
            return
        }
        appToastText = msg
        appToastOpacity = 1.0
        appToastTimer.restart()
    }

    Behavior on theaterProgress {
        NumberAnimation { duration: 260; easing.type: Easing.OutCubic }
    }

    function enterTheater() {
        if (!mpv.hasMedia) return
        windowHelper.clearTextFocus()
        theaterMode = true
        playerHud.wakeHud()
    }

    function exitFullscreen() {
        windowHelper.exitFullscreen(appWindow)
    }

    function leaveTheater() {
        windowHelper.exitFullscreen(appWindow)
        playerHud.closePopover()
        signalPathModal.close(false)
        theaterMode = false
    }

    function toggleFullscreenMode() {
        if (!windowHelper.isFullscreen(appWindow) && mpv.hasMedia) {
            theaterMode = true
        }
        windowHelper.toggleFullscreen(appWindow)
        playerHud.wakeHud()
    }

    function playMediaFile(path, resumePos, openTheater) {
        windowHelper.clearTextFocus()
        mpv.openFile(path, false, resumePos)
        if (openTheater !== false && (appSettings.autoOpenTheater || mediaLib.isVideoFile(path))) {
            theaterMode = true
            playerHud.wakeHud()
        }
    }

    function playTrackList(paths, startIndex, openTheater) {
        windowHelper.clearTextFocus()
        mpv.openFiles(paths, startIndex, false)
        if (openTheater === true) {
            theaterMode = true
            playerHud.wakeHud()
        }
    }

    property bool startupLoaded: false

    function loadStartupFilesIfNeeded() {
        if (startupLoaded) return
        startupLoaded = true
        if (startupFiles && startupFiles.length > 0) {
            if (startupFiles.length === 1) {
                mpv.openFile(startupFiles[0], false, 0)
            } else {
                mpv.openFiles(startupFiles, 0, false)
            }
            theaterMode = true
            playerHud.wakeHud()
        } else if (appSettings.resumePlayback) {
            mpv.restoreLastSession()
        }
    }

    // Fallback timer if running under software QML without OpenGL renderReady
    Timer {
        interval: 600
        running: !appWindow.startupLoaded
        repeat: false
        onTriggered: appWindow.loadStartupFilesIfNeeded()
    }

    // Coalesce rapid path + metadata + duration signals on audio track load before requesting lyrics
    Timer {
        id: lyricsFetchTimer
        interval: 75
        repeat: false
        onTriggered: {
            if (!mpv.hasMedia || mpv.hasVideo || mpv.currentPath.length === 0) {
                appWindow.lastLyricsPath = ""
                lyricsMgr.clear()
                return
            }
            var info = mediaLib.mediaInfoFor(mpv.currentPath)
            var title = mpv.tagTitle || info.title || mpv.mediaTitle || ""
            var artist = mpv.artist || info.artist || ""
            var album = mpv.album || info.album || ""
            var dur = mpv.duration > 0 ? mpv.duration : (info.duration || 0)
            lyricsMgr.requestLyrics(mpv.currentPath, title, artist, album, dur, mpv.embeddedLyrics)
        }
    }

    function scheduleLyricsSync() {
        if (!mpv.hasMedia || mpv.hasVideo || mpv.currentPath.length === 0) {
            lyricsFetchTimer.stop()
            appWindow.lastLyricsPath = ""
            lyricsMgr.clear()
            return
        }
        if (appWindow.lastLyricsPath !== mpv.currentPath) {
            appWindow.lastLyricsPath = mpv.currentPath
            lyricsMgr.clear()
        }
        lyricsFetchTimer.restart()
    }

    Connections {
        target: lyricsMgr
        function onToastMessage(msg) {
            if (appWindow.theaterMode) {
                playerHud.showToast(msg)
            } else {
                appWindow.showAppToast(msg)
            }
        }
    }

    property bool pendingShotSubtitles: true
    property int pendingShotW: 0
    property int pendingShotH: 0

    Timer {
        id: nativeShotDelayTimer
        interval: 55
        repeat: false
        onTriggered: {
            if (!screenshotModal.opened) {
                mpv.finishNativeScreenshot()
                return
            }
            if (!mpvVideo.captureNativeFrame(appWindow.pendingShotW, appWindow.pendingShotH)) {
                mpv.finishNativeScreenshot()
                mpv.captureScreenshotFrame(appWindow.pendingShotSubtitles)
            }
        }
    }

    function triggerNativeScreenshotCapture(includeSubtitles) {
        if (!mpv.hasVideo) return
        nativeShotDelayTimer.stop()
        pendingShotSubtitles = includeSubtitles
        screenshotMgr.beginCapture(mpv.mediaTitle || mpv.filename, mpv.position, includeSubtitles)
        var sz = mpv.nativeFrameSize()
        if (mpvVideo.renderReady && sz.width > 0 && sz.height > 0) {
            pendingShotW = sz.width
            pendingShotH = sz.height
            var needsWait = mpv.prepareNativeScreenshot(includeSubtitles)
            if (needsWait) {
                nativeShotDelayTimer.restart()
            } else if (!mpvVideo.captureNativeFrame(sz.width, sz.height)) {
                mpv.finishNativeScreenshot()
                mpv.captureScreenshotFrame(includeSubtitles)
            }
        } else {
            mpv.captureScreenshotFrame(includeSubtitles)
        }
    }

    Connections {
        target: mpv
        function onToastMessage(msg) {
            playerHud.showToast(msg)
        }
        function onScreenshotRequested(includeSubtitles) {
            if (!mpv.hasVideo) return
            playerHud.closePopover()
            commandPalette.close()
            mediaContextMenu.closeAll()
            settingsModal.close()
            var wasPlaying = !mpv.paused
            if (wasPlaying) mpv.setPaused(true)
            appWindow.triggerNativeScreenshotCapture(includeSubtitles)
            screenshotModal.open(wasPlaying)
        }
        function onScreenshotFrameFailed() {
            mpv.finishNativeScreenshot()
            if (!screenshotModal.opened) return
            screenshotMgr.setCaptureError("Could not capture native video frame")
        }
        function onCurrentPathChanged() {
            if (mpv.currentPath.length > 0 && !mpv.hasVideo) {
                mediaLib.updateAlbumPalette(mpv.currentPath)
            }
            appWindow.scheduleLyricsSync()
        }
        function onMetadataChanged() {
            if (mpv.hasMedia && !mpv.hasVideo) {
                appWindow.scheduleLyricsSync()
            }
        }
        function onDurationChanged() {
            if (mpv.hasMedia && !mpv.hasVideo && mpv.duration > 0) {
                appWindow.scheduleLyricsSync()
            }
        }
        function onHasMediaChanged() {
            if (!mpv.hasMedia && mpv.idleActive && appWindow.theaterMode) {
                appWindow.leaveTheater()
            }
            appWindow.scheduleLyricsSync()
        }
        function onIdleActiveChanged() {
            if (mpv.idleActive && !mpv.hasMedia && appWindow.theaterMode && appWindow.startupLoaded) {
                appWindow.leaveTheater()
            }
        }
        function onAudioSignalPathChanged() {
            if ((!mpv.audioSignalPath || mpv.audioSignalPath.eligible !== true)
                && signalPathModal.opened) {
                signalPathModal.close(false)
            }
        }
        function onHasVideoChanged() {
            if (mpv.hasMedia && !mpv.hasVideo) {
                if (mpv.currentPath.length > 0) {
                    mediaLib.updateAlbumPalette(mpv.currentPath)
                }
            }
            appWindow.scheduleLyricsSync()
        }
    }

    // =========================================================================
    // LAYER 0: FULL-WINDOW SPLIT GLASSMORPHIC BACKDROP (Smoked Dark / Milky Light)
    // =========================================================================
    Rectangle {
        id: windowCornerMask
        anchors.fill: parent
        radius: appWindow.winRadius
        color: "#FFFFFF"
        antialiasing: true
        visible: false
        layer.enabled: appWindow.winRadius > 0 && (glassBackdrop.visible || (playerHud.visible && playerHud.hasEdgeVisuals))
        layer.smooth: true
    }

    Item {
        id: glassBackdrop
        anchors.fill: parent
        z: 0
        visible: appWindow.theaterProgress < 0.999
        layer.enabled: visible && appWindow.winRadius > 0
        layer.smooth: true
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: windowCornerMask
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
        }

        // Left full-height frosted glass sidebar backdrop (extends cleanly behind top-left sidebar toggle)
        Rectangle {
            id: leftGlassPane
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: sidebar.width

            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.sidebarGlassTop }
                GradientStop { position: 1.0; color: Theme.sidebarGlassBottom }
            }

            // Soft upper-left ambient glass light wash
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: Theme.isDark ? "#0AFFFFFF" : "#30FFFFFF" }
                    GradientStop { position: 0.55; color: "#00FFFFFF" }
                    GradientStop { position: 1.0; color: Theme.isDark ? "#08000000" : "#08000000" }
                }
            }
        }

        // Right smoked charcoal / milky silver frosted content backdrop
        Rectangle {
            anchors.left: leftGlassPane.right
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom

            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.contentGlassTop }
                GradientStop { position: 1.0; color: Theme.contentGlassBottom }
            }

            // Delicate top ambient glass highlight sheen
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: 120
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Theme.isDark ? "#0AFFFFFF" : "#34FFFFFF" }
                    GradientStop { position: 1.0; color: "#00FFFFFF" }
                }
            }
        }

        // Razor-crisp full-height vertical glass seam between Sidebar and Content
        Rectangle {
            x: sidebar.width - 1
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: 1
            color: Theme.splitDividerShadow
        }
        Rectangle {
            x: sidebar.width
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: 1
            color: Theme.splitDivider
        }
    }

    // =========================================================================
    // LAYER 1: LIBRARY SHELL (Title Bar + Sidebar + Views + MiniPlayer Dock)
    // =========================================================================
    ColumnLayout {
        id: libraryShell
        anchors.fill: parent
        z: 1
        spacing: 0
        visible: appWindow.theaterProgress < 0.999
        enabled: !appWindow.modalDialogOpen

        CustomTitleBar {
            Layout.fillWidth: true
            targetWindow: appWindow
            titleText: "Rayhum"
            showBackButton: false
            showSidebarToggle: true
            sidebarCollapsed: sidebar.collapsed
            sidebarWidth: sidebar.width
            searchOpen: commandPalette.opened
            onSidebarToggleClicked: {
                sidebar.collapsed = !sidebar.collapsed
                saveWindowTimer.restart()
            }
            onSearchClicked: commandPalette.open("")
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            Sidebar {
                id: sidebar
                collapsed: appSettings.sidebarCollapsed
                Layout.fillHeight: true
                Layout.preferredWidth: implicitWidth
                Layout.minimumWidth: implicitWidth
                Layout.maximumWidth: implicitWidth
                activeSection: appWindow.currentSection
                settingsOpen: settingsModal.opened
                queueCount: mpv.playlistCount
                onSectionSelected: (sec) => {
                    if (sec === "settings") {
                        settingsModal.open("")
                        return
                    }
                    if (sec === "music" && appWindow.currentSection === "music") {
                        musicView.clearGroup()
                    }
                    appWindow.currentSection = sec
                }
                onOpenFileClicked: appWindow.openMediaFilesPicker()
            }

            // Right content area + bottom mini-player
            Item {
                id: contentArea
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true

                StackLayout {
                    id: viewStack
                    anchors.fill: parent
                    onCurrentIndexChanged: viewRevealAnim.restart()

                    ParallelAnimation {
                        id: viewRevealAnim
                        NumberAnimation { target: viewStack; property: "opacity"; from: 0.55; to: 1.0; duration: 160; easing.type: Easing.OutCubic }
                        NumberAnimation { target: viewStack; property: "anchors.topMargin"; from: 6; to: 0; duration: 170; easing.type: Easing.OutCubic }
                    }
                    currentIndex: {
                        switch (appWindow.currentSection) {
                        case "home": return 0
                        case "videos": return 1
                        case "music": return 2
                        case "network": return 3
                        case "queue": return 4
                        case "playlists": return 5
                        default: return 0
                        }
                    }

                    HomeView {
                        isActiveView: appWindow.currentSection === "home" && !appWindow.theaterMode
                        keepLoaded: appWindow.currentSection === "home" && appWindow.theaterProgress < 0.999
                        onPlayMedia: (p, pos) => appWindow.playMediaFile(p, pos, true)
                        onEnqueueMedia: (p) => mpv.openFile(p, true, 0)
                        onEnterTheaterRequested: appWindow.enterTheater()
                        onOpenFileRequested: appWindow.openMediaFilesPicker()
                        onOpenUrlRequested: openUrlDialog.open()
                        onAddFolderRequested: (k) => appWindow.openAddFolderPicker(k)
                        onContextMenuRequested: (kind, item, wx, wy, opts) => mediaContextMenu.openMenu(kind, item, wx, wy, opts)
                    }

                    VideosView {
                        id: videosView
                        isActiveView: appWindow.currentSection === "videos"
                        onPlayMedia: (p, pos) => appWindow.playMediaFile(p, pos, true)
                        onPlayTracks: (paths, idx) => appWindow.playTrackList(paths, idx, true)
                        onShuffleTracks: (paths) => {
                            if (paths && paths.length > 0) {
                                var copy = paths.slice()
                                for (var i = copy.length - 1; i > 0; --i) {
                                    var j = Math.floor(Math.random() * (i + 1))
                                    var tmp = copy[i]; copy[i] = copy[j]; copy[j] = tmp
                                }
                                appWindow.playTrackList(copy, 0, true)
                            }
                        }
                        onEnqueueMedia: (p) => mpv.openFile(p, true, 0)
                        onAddFolderRequested: appWindow.openAddFolderPicker("video")
                        onContextMenuRequested: (kind, item, wx, wy, opts) => mediaContextMenu.openMenu(kind, item, wx, wy, opts)
                    }

                    MusicView {
                        id: musicView
                        isActiveView: appWindow.currentSection === "music"
                        onPlayTracks: (paths, idx) => appWindow.playTrackList(paths, idx, false)
                        onShuffleTracks: (paths) => {
                            if (paths && paths.length > 0) {
                                var copy = paths.slice()
                                for (var i = copy.length - 1; i > 0; --i) {
                                    var j = Math.floor(Math.random() * (i + 1))
                                    var tmp = copy[i]; copy[i] = copy[j]; copy[j] = tmp
                                }
                                appWindow.playTrackList(copy, 0, false)
                            }
                        }
                        onEnqueueTrack: (p) => mpv.openFile(p, true, 0)
                        onShuffleAllMusic: {
                            var all = mediaLib.allMusicPaths()
                            if (all.length > 0) {
                                appWindow.playTrackList(all, 0, false)
                                mpv.toggleShuffle()
                            }
                        }
                        onAddFolderRequested: appWindow.openAddFolderPicker("music")
                        onContextMenuRequested: (kind, item, wx, wy, opts) => mediaContextMenu.openMenu(kind, item, wx, wy, opts)
                    }

                    NetworkView {
                        onPlayUrl: (u) => {
                            mpv.openUrl(u, false)
                            appWindow.theaterMode = true
                            playerHud.wakeHud()
                        }
                    }

                    QueueView {
                        onAddFilesRequested: appWindow.openAppendQueuePicker()
                        onOpenTheaterRequested: appWindow.enterTheater()
                    }

                    PlaylistsView {
                        isActiveView: appWindow.currentSection === "playlists"
                        onPlayTracks: (paths, idx) => appWindow.playTrackList(paths, idx, true)
                        onImportPlaylistRequested: appWindow.openImportM3uPicker()
                        onAddFilesToPlaylistRequested: (plId) => appWindow.openAddToPlaylistPicker(plId)
                    }
                }

                // Centered Floating Mini-Player Pill (smoothly reveals when media is loaded / restored)
                MiniPlayer {
                    id: miniPlayer
                    z: 12
                    visible: mpv.hasMedia
                    width: Math.min(parent.width - 36, 740)
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 18
                    opacity: Math.max(0.0, Math.min(1.0, 1.0 - appWindow.theaterProgress * 1.6))
                    onExpandRequested: appWindow.enterTheater()
                    onQueueRequested: appWindow.currentSection = "queue"
                    onFullscreenRequested: appWindow.toggleFullscreenMode()
                }
            }
        }
    }

    // =========================================================================
    // LAYER 2: SINGLE PERSISTENT libmpv GPU VIDEO SURFACE
    // Smooth GPU pop-up / pop-down morph between MiniPlayer slot and Theater
    // with ZERO FBO reallocation during the animation and ZERO playback glitch!
    // =========================================================================
    Rectangle {
        id: theaterBackdrop
        anchors.fill: parent
        radius: appWindow.winRadius
        color: (mpv.hasMedia && !mpv.hasVideo) ? mediaLib.paletteDeep : "#000000"
        opacity: appWindow.theaterProgress
        visible: appWindow.theaterProgress > 0.001
        z: 10
    }

    MpvVideoItem {
        id: mpvVideo
        controller: mpv
        z: appWindow.theaterProgress > 0.001 ? 11 : 15
        // Always keep visible=true inside viewport bounds so Qt creates MpvRenderer
        // and mpv_render_context on frame 1 before any video loads.
        // Only reveal the video surface for real video streams (audio files use AudioTheaterView).
        visible: true
        readonly property bool showingVideo: mpv.hasMedia && mpv.hasVideo
        opacity: showingVideo ? 1.0 : 0.0

        // Fully reactive window coordinates mathematically locked to miniPlayer.videoSlotItem at (12, 12)
        readonly property real miniX: contentArea.x + miniPlayer.x + 12
        readonly property real miniY: Theme.titleBarHeight + miniPlayer.y + 12
        readonly property real miniW: mpv.hasVideo ? 128 : 72
        readonly property real miniH: 72
        readonly property bool useFullCanvas: appWindow.theaterMode || appWindow.theaterAnimating

        // Direct zero-FBO OpenGL rounded corners (12px docked in MiniPlayer, winRadius in windowed Theater, 0 maximized/fullscreen)
        cornerRadius: !showingVideo ? 0 : (useFullCanvas ? appWindow.winRadius : 12)

        x: !showingVideo ? 0 : (useFullCanvas ? 0 : miniX)
        y: !showingVideo ? 0 : (useFullCanvas ? 0 : miniY)
        width: !showingVideo ? 2 : (useFullCanvas ? appWindow.width : miniW)
        height: !showingVideo ? 2 : (useFullCanvas ? appWindow.height : miniH)

        // GPU-only morph transform during Theater pop-up / pop-down (zero per-frame FBO churn!)
        transform: [
            Scale {
                origin.x: 0
                origin.y: 0
                xScale: mpvVideo.useFullCanvas && appWindow.width > 0
                    ? (mpvVideo.miniW / appWindow.width) + (1.0 - mpvVideo.miniW / appWindow.width) * appWindow.theaterProgress
                    : 1.0
                yScale: mpvVideo.useFullCanvas && appWindow.height > 0
                    ? (mpvVideo.miniH / appWindow.height) + (1.0 - mpvVideo.miniH / appWindow.height) * appWindow.theaterProgress
                    : 1.0
            },
            Translate {
                x: mpvVideo.useFullCanvas ? mpvVideo.miniX * (1.0 - appWindow.theaterProgress) : 0
                y: mpvVideo.useFullCanvas ? mpvVideo.miniY * (1.0 - appWindow.theaterProgress) : 0
            }
        ]

        onRenderReadyChanged: {
            if (renderReady) appWindow.loadStartupFilesIfNeeded()
        }
        onNativeFrameCaptured: (image) => {
            mpv.finishNativeScreenshot()
            if (screenshotModal.opened) {
                screenshotMgr.setCapturedImage(image)
            }
        }
        onNativeFrameCaptureFailed: {
            mpv.finishNativeScreenshot()
            if (screenshotModal.opened) {
                mpv.captureScreenshotFrame(appWindow.pendingShotSubtitles)
            }
        }

        // Hover expand overlay & click-to-theater when docked in MiniPlayer
        Rectangle {
            anchors.fill: parent
            visible: mpvVideo.showingVideo && !appWindow.theaterMode && !appWindow.theaterAnimating
            color: "#66000000"
            opacity: miniVideoArea.containsMouse ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: Theme.animFast } }

            IconGlyph {
                anchors.centerIn: parent
                name: "chevron-up"
                width: 22
                height: 22
                color: "#FFFFFF"
            }
        }

        // Crisp concentric inner glass rim matching MiniPlayer artwork slot when docked
        Rectangle {
            anchors.fill: parent
            visible: mpvVideo.showingVideo && !appWindow.theaterMode && !appWindow.theaterAnimating
            radius: 12
            color: "transparent"
            border.width: 1
            border.color: Theme.isDark ? "#22FFFFFF" : "#16000000"
        }

        MouseArea {
            id: miniVideoArea
            anchors.fill: parent
            enabled: mpvVideo.showingVideo && !appWindow.theaterMode && !appWindow.theaterAnimating && !appWindow.modalDialogOpen
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: appWindow.enterTheater()
        }
    }

    // Live on-video subtitle preview overlay (shown only while tuning Subtitle Settings
    // when no real subtitle cue is currently visible at the active timestamp)
    SubtitlePreviewOverlay {
        id: subtitlePreviewOverlay
        z: 14
        x: mpvVideo.x
        y: mpvVideo.y
        width: mpvVideo.width
        height: mpvVideo.height
        active: mpv.hasVideo
            && appWindow.theaterMode
            && !appWindow.theaterAnimating
            && mpv.subVisible
            && mpv.currentSubText.length === 0
            && ((settingsModal.opened && settingsModal.activeSection === "subtitles")
                || playerHud.activePopover === "tracks")
        showFrameGuide: settingsModal.opened && settingsModal.activeSection === "subtitles"
    }

    // =========================================================================
    // LAYER 3: NETFLIX-STYLE THEATER HUD & NON-MODAL FLOATING POPOVERS
    // =========================================================================
    PlayerHud {
        id: playerHud
        anchors.fill: parent
        z: 20
        visible: appWindow.theaterProgress > 0.05
        enabled: !appWindow.modalDialogOpen
        opacity: mpv.hasVideo
            ? Math.max(0.0, Math.min(1.0, (appWindow.theaterProgress - 0.30) / 0.70))
            : appWindow.theaterProgress
        targetWindow: appWindow
        audioRightPane: appWindow.audioRightPane
        signalPathOpen: signalPathModal.opened

        // Clip Audio Theater ambient canvas & Video Theater top/bottom scrims strictly inside rounded window corners;
        // release the full-screen HUD FBO immediately when HUD fades out during movie playback!
        layer.enabled: visible && appWindow.winRadius > 0 && playerHud.hasEdgeVisuals
        layer.smooth: true
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: windowCornerMask
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
        }

        onBackToLibrary: appWindow.leaveTheater()
        onToggleFullscreen: appWindow.toggleFullscreenMode()
        onSetAudioRightPane: (pane) => appWindow.audioRightPane = pane
        onSignalPathRequested: (viaKeyboard) => {
            if (signalPathModal.opened) {
                signalPathModal.close(viaKeyboard)
            } else if (mpv.audioSignalPath && mpv.audioSignalPath.eligible === true) {
                signalPathModal.open(viaKeyboard)
            }
        }
        onLoadSubtitleRequested: appWindow.openSubtitlePicker()
        onOpenSubtitleSettingsRequested: settingsModal.open("subtitles")
    }

    // =========================================================================
    // LAYER 4: DRAG-AND-DROP OVERLAY (Files & Subtitles anywhere in window)
    // =========================================================================
    DropArea {
        anchors.fill: parent
        z: 40
        enabled: !appWindow.modalDialogOpen
        onDropped: (drop) => {
            if (!drop.hasUrls || drop.urls.length === 0) return
            var mediaPaths = []
            for (var i = 0; i < drop.urls.length; ++i) {
                var p = drop.urls[i].toString()
                var lower = p.toLowerCase()
                if (lower.endsWith(".srt") || lower.endsWith(".ass") || lower.endsWith(".ssa")
                    || lower.endsWith(".vtt") || lower.endsWith(".sub") || lower.endsWith(".srv3")) {
                    mpv.addSubtitleFile(p)
                } else {
                    mediaPaths.push(p)
                }
            }
            if (mediaPaths.length === 1) {
                appWindow.playMediaFile(mediaPaths[0], 0, true)
            } else if (mediaPaths.length > 1) {
                appWindow.playTrackList(mediaPaths, 0, true)
            }
        }
    }

    // =========================================================================
    // LAYER 5: GLOBAL KEYBOARD ROUTER (Handled reliably by WindowHelper C++ eventFilter)
    // =========================================================================
    Connections {
        target: windowHelper
        function onWakeHudRequested() {
            if (appWindow.theaterMode) playerHud.wakeHud()
        }
        function onToggleFullscreenRequested() {
            appWindow.toggleFullscreenMode()
        }
        function onEscapeRequested() {
            if (fileBrowserModal.handleEscape()) return
            if (colorPickerModal.handleEscape()) return
            if (screenshotModal.handleEscape()) return
            if (signalPathModal.handleEscape()) return
            if (propertiesModal.handleEscape()) return
            if (mediaContextMenu.handleEscape()) return
            if (commandPalette.opened) commandPalette.close()
            else if (settingsModal.opened) settingsModal.handleEscape()
            else if (playerHud.hasOpenPopover) playerHud.closePopover()
            else if (windowHelper.isFullscreen(appWindow)) appWindow.exitFullscreen()
            else if (appWindow.theaterMode) appWindow.leaveTheater()
        }
        function onOpenCommandPaletteRequested(prefix) {
            fileBrowserModal.close()
            colorPickerModal.close()
            screenshotModal.close()
            signalPathModal.close(false)
            propertiesModal.close()
            mediaContextMenu.closeAll()
            if (settingsModal.opened) settingsModal.close()
            if (commandPalette.opened && prefix === "") {
                commandPalette.close()
            } else {
                commandPalette.open(prefix)
            }
        }
        function onOpenSettingsRequested() {
            fileBrowserModal.close()
            colorPickerModal.close()
            screenshotModal.close()
            signalPathModal.close(false)
            mediaContextMenu.closeAll()
            if (commandPalette.opened) commandPalette.close()
            if (settingsModal.opened) settingsModal.close()
            else settingsModal.open("")
        }
        function onOpenFileRequested() { appWindow.openMediaFilesPicker() }
        function onOpenUrlRequested() { openUrlDialog.open() }
        function onOpenTracksDrawerRequested() {
            if (!appWindow.theaterMode || !mpv.hasVideo) return
            playerHud.togglePopover("tracks")
        }
    }

    // =========================================================================
    // LAYER 6: BORDERLESS 8px EDGE/CORNER RESIZE GRIPS (Wayland & X11 native!)
    // =========================================================================
    Item {
        anchors.fill: parent
        z: 100
        visible: appWindow.visibility === Window.Windowed

        readonly property int g: Theme.resizeMargin

        MouseArea { anchors { top: parent.top; left: parent.left; right: parent.right; leftMargin: parent.g; rightMargin: parent.g } height: parent.g; cursorShape: Qt.SizeVerCursor; onPressed: appWindow.startSystemResize(Qt.TopEdge) }
        MouseArea { anchors { bottom: parent.bottom; left: parent.left; right: parent.right; leftMargin: parent.g; rightMargin: parent.g } height: parent.g; cursorShape: Qt.SizeVerCursor; onPressed: appWindow.startSystemResize(Qt.BottomEdge) }
        MouseArea { anchors { left: parent.left; top: parent.top; bottom: parent.bottom; topMargin: parent.g; bottomMargin: parent.g } width: parent.g; cursorShape: Qt.SizeHorCursor; onPressed: appWindow.startSystemResize(Qt.LeftEdge) }
        MouseArea { anchors { right: parent.right; top: parent.top; bottom: parent.bottom; topMargin: parent.g; bottomMargin: parent.g } width: parent.g; cursorShape: Qt.SizeHorCursor; onPressed: appWindow.startSystemResize(Qt.RightEdge) }

        MouseArea { anchors { top: parent.top; left: parent.left } width: parent.g; height: parent.g; cursorShape: Qt.SizeFDiagCursor; onPressed: appWindow.startSystemResize(Qt.TopEdge | Qt.LeftEdge) }
        MouseArea { anchors { top: parent.top; right: parent.right } width: parent.g; height: parent.g; cursorShape: Qt.SizeBDiagCursor; onPressed: appWindow.startSystemResize(Qt.TopEdge | Qt.RightEdge) }
        MouseArea { anchors { bottom: parent.bottom; left: parent.left } width: parent.g; height: parent.g; cursorShape: Qt.SizeBDiagCursor; onPressed: appWindow.startSystemResize(Qt.BottomEdge | Qt.LeftEdge) }
        MouseArea { anchors { bottom: parent.bottom; right: parent.right } width: parent.g; height: parent.g; cursorShape: Qt.SizeFDiagCursor; onPressed: appWindow.startSystemResize(Qt.BottomEdge | Qt.RightEdge) }
    }

    // Crisp 1px outer frosted glass specular rim in windowed mode
    Rectangle {
        anchors.fill: parent
        z: 99
        radius: appWindow.winRadius
        color: "transparent"
        border.width: appWindow.visibility === Window.Windowed ? 1 : 0
        border.color: Theme.windowRim
    }

    // =========================================================================
    // DIALOGS, CONTEXT MENU, SETTINGS MODAL & COMMAND PALETTE
    // =========================================================================
    // Floating Library Toast Pill (for context menu actions outside Theater)
    Rectangle {
        z: 65
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: Theme.titleBarHeight + 14
        width: appToastLbl.implicitWidth + 28
        height: 34
        radius: 17
        color: Theme.glassFillStrong
        border.width: 1
        border.color: Theme.glassRim
        opacity: appWindow.appToastOpacity
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: 150 } }

        Text {
            id: appToastLbl
            anchors.centerIn: parent
            text: appWindow.appToastText
            color: Theme.ink
            font.family: Theme.fontBody
            font.pixelSize: 12
            font.weight: Font.Medium
        }
    }

    // =========================================================================
    // LAZY-LOADED MODALS (0 bytes RAM / 0 GPU FBOs until opened, auto-unloaded when closed)
    // =========================================================================
    Loader {
        id: mediaContextMenu
        anchors.fill: parent
        z: 62
        active: false
        readonly property bool isAnyModalOpen: item ? item.isAnyModalOpen : false
        function openMenu(kind, it, wx, wy, opts) { active = true; if (item) item.openMenu(kind, it, wx, wy, opts) }
        function closeAll() { if (item) item.closeAll() }
        function handleEscape() { return item ? item.handleEscape() : false }

        sourceComponent: Component {
            MediaContextMenu {
                anchors.fill: parent
                onPlayMedia: (p, pos) => appWindow.playMediaFile(p, pos, true)
                onPlayFromStart: (p) => {
                    windowHelper.clearTextFocus()
                    mpv.playFromStart(p)
                    if (appSettings.autoOpenTheater || mediaLib.isVideoFile(p)) {
                        appWindow.theaterMode = true
                        playerHud.wakeHud()
                    }
                }
                onPlayTracks: (paths, idx, openTh) => appWindow.playTrackList(paths, idx, openTh)
                onShuffleTracks: (paths) => {
                    if (paths && paths.length > 0) {
                        var copy = paths.slice()
                        for (var i = copy.length - 1; i > 0; --i) {
                            var j = Math.floor(Math.random() * (i + 1))
                            var tmp = copy[i]; copy[i] = copy[j]; copy[j] = tmp
                        }
                        appWindow.playTrackList(copy, 0, false)
                    }
                }
                onOpenAlbumRequested: (alb, art, th) => {
                    appWindow.currentSection = "music"
                    musicView.openAlbum(alb, art, th)
                }
                onOpenArtistRequested: (art, th) => {
                    appWindow.currentSection = "music"
                    musicView.openArtist(art, th)
                }
                onOpenFolderRequested: (dir, name) => {
                    appWindow.currentSection = "videos"
                    videosView.openFolder(dir, name)
                }
                onPropertiesRequested: (it) => propertiesModal.openFor(it)
                onToastRequested: (msg) => appWindow.showAppToast(msg)
                onVisibleChanged: if (!visible && !opened && !isAnyModalOpen) ctxUnloadTimer.restart()
            }
        }
        Timer {
            id: ctxUnloadTimer
            interval: 600
            onTriggered: if (mediaContextMenu.item && !mediaContextMenu.item.visible && !mediaContextMenu.item.opened && !mediaContextMenu.item.isAnyModalOpen) {
                mediaContextMenu.active = false
                memoryTrimTimer.restart()
            }
        }
    }

    Loader {
        id: propertiesModal
        anchors.fill: parent
        z: 63
        active: false
        readonly property bool opened: item ? item.opened : false
        function openFor(it) { active = true; if (item) item.openFor(it) }
        function close() { if (item) item.close() }
        function handleEscape() { return item ? item.handleEscape() : false }

        sourceComponent: Component {
            PropertiesModal {
                anchors.fill: parent
                onToastRequested: (msg) => appWindow.showAppToast(msg)
                onFileUpdated: (oldPath, newPath, title, artist, album) => {
                    mpv.handleFileUpdated(oldPath, newPath, title, artist, album)
                }
                onVisibleChanged: if (!visible && !opened) propsUnloadTimer.restart()
            }
        }
        Timer {
            id: propsUnloadTimer
            interval: 600
            onTriggered: if (propertiesModal.item && !propertiesModal.item.visible && !propertiesModal.item.opened) {
                propertiesModal.active = false
                memoryTrimTimer.restart()
            }
        }
    }

    Loader {
        id: settingsModal
        anchors.fill: parent
        z: 58
        active: false
        readonly property bool opened: item ? item.opened : false
        readonly property string activeSection: item ? item.activeSection : ""
        function open(sec) { active = true; if (item) item.open(sec) }
        function close() { if (item) item.close() }
        function handleEscape() { return item ? item.handleEscape() : false }

        sourceComponent: Component {
            SettingsModal {
                anchors.fill: parent
                enabled: !fileBrowserModal.opened && !colorPickerModal.opened
                onAddFolderRequested: (k) => appWindow.openAddFolderPicker(k)
                onCustomColorRequested: (c) => colorPickerModal.openPickerFor("accent", c, "Choose accent color")
                onSubtitleColorRequested: (targetKey, c, title) => colorPickerModal.openPickerFor(targetKey, c, title)
                onVisibleChanged: if (!visible && !opened) settingsUnloadTimer.restart()
            }
        }
        Timer {
            id: settingsUnloadTimer
            interval: 600
            onTriggered: if (settingsModal.item && !settingsModal.item.visible && !settingsModal.item.opened) {
                settingsModal.active = false
                memoryTrimTimer.restart()
            }
        }
    }

    Loader {
        id: commandPalette
        anchors.fill: parent
        z: 60
        active: false
        readonly property bool opened: item ? item.opened : false
        function open(prefix) { active = true; if (item) item.open(prefix) }
        function close() { if (item) item.close() }

        sourceComponent: Component {
            CommandPalette {
                anchors.fill: parent
                onPlayMedia: (p, pos) => appWindow.playMediaFile(p, pos, true)
                onEnqueueMedia: (p) => mpv.openFile(p, true, 0)
                onPlayTracks: (paths, idx, openTh) => appWindow.playTrackList(paths, idx, openTh)
                onPlayUrl: (u) => {
                    mediaLib.recordNetworkStream(u, "")
                    mpv.openUrl(u, false)
                    appWindow.theaterMode = true
                    playerHud.wakeHud()
                }
                onNavigateSection: (sec) => {
                    if (sec === "settings") {
                        settingsModal.open("")
                        return
                    }
                    if (appWindow.theaterMode) appWindow.leaveTheater()
                    appWindow.currentSection = sec
                }
                onOpenFileRequested: appWindow.openMediaFilesPicker()
                onOpenUrlRequested: openUrlDialog.open()
                onToggleSidebarRequested: {
                    sidebar.collapsed = !sidebar.collapsed
                    saveWindowTimer.restart()
                }
                onToggleFullscreenRequested: appWindow.toggleFullscreenMode()
                onToggleTheaterRequested: {
                    if (appWindow.theaterMode) appWindow.leaveTheater()
                    else appWindow.enterTheater()
                }
                onSetAudioRightPaneRequested: (pane) => appWindow.audioRightPane = pane
                onShuffleAllMusicRequested: {
                    var all = mediaLib.allMusicPaths()
                    if (all.length > 0) {
                        appWindow.playTrackList(all, 0, true)
                        mpv.toggleShuffle()
                    }
                }
                onVisibleChanged: if (!visible && !opened) cmdUnloadTimer.restart()
            }
        }
        Timer {
            id: cmdUnloadTimer
            interval: 600
            onTriggered: if (commandPalette.item && !commandPalette.item.visible && !commandPalette.item.opened) {
                commandPalette.active = false
                memoryTrimTimer.restart()
            }
        }
    }

    OpenUrlDialog {
        id: openUrlDialog
        onStreamSubmitted: (url) => {
            mediaLib.recordNetworkStream(url, "")
            mpv.openUrl(url, false)
            appWindow.theaterMode = true
            playerHud.wakeHud()
        }
    }

    Loader {
        id: screenshotModal
        anchors.fill: parent
        z: 63
        active: false
        readonly property bool opened: item ? item.opened : false
        function open(wasPlaying) { active = true; if (item) item.open(wasPlaying) }
        function close() { if (item) item.close() }
        function handleEscape() { return item ? item.handleEscape() : false }

        sourceComponent: Component {
            ScreenshotModal {
                anchors.fill: parent
                enabled: !fileBrowserModal.opened
                onChooseFolderRequested: (dir) => appWindow.openScreenshotFolderPicker(dir)
                onRecaptureRequested: (includeSubs) => appWindow.triggerNativeScreenshotCapture(includeSubs)
                onClosedWithResume: (shouldResume) => {
                    nativeShotDelayTimer.stop()
                    mpv.finishNativeScreenshot()
                    if (shouldResume && mpv.hasMedia && mpv.paused) {
                        mpv.setPaused(false)
                    }
                }
                onToastRequested: (msg) => appWindow.showAppToast(msg)
                onVisibleChanged: if (!visible && !opened) shotUnloadTimer.restart()
            }
        }
        Timer {
            id: shotUnloadTimer
            interval: 600
            onTriggered: if (screenshotModal.item && !screenshotModal.item.visible && !screenshotModal.item.opened) {
                screenshotModal.active = false
                memoryTrimTimer.restart()
            }
        }
    }

    Loader {
        id: signalPathModal
        anchors.fill: parent
        z: 63
        active: false
        readonly property bool opened: item ? item.opened : false
        function open(viaKeyboard) { active = true; if (item) item.open(viaKeyboard) }
        function close(returnFocus) { if (item) item.close(returnFocus) }
        function handleEscape() { return item ? item.handleEscape() : false }

        sourceComponent: Component {
            AudioSignalPath {
                anchors.fill: parent
                accentColor: mediaLib.paletteAccent
                onClosed: (returnFocus) => {
                    if (returnFocus) {
                        Qt.callLater(function() { playerHud.focusAudioFormatBadge() })
                    }
                }
                onVisibleChanged: if (!visible && !opened) signalPathUnloadTimer.restart()
            }
        }
        Timer {
            id: signalPathUnloadTimer
            interval: 600
            onTriggered: if (signalPathModal.item && !signalPathModal.item.visible && !signalPathModal.item.opened) {
                signalPathModal.active = false
                memoryTrimTimer.restart()
            }
        }
    }

    Loader {
        id: colorPickerModal
        anchors.fill: parent
        z: 65
        active: false
        property string colorTarget: "accent"
        readonly property bool opened: item ? item.opened : false
        function openPicker(hex, title) { openPickerFor("accent", hex, title) }
        function openPickerFor(targetKey, hex, title) {
            colorTarget = targetKey || "accent"
            active = true
            if (item) item.openPicker(hex, title)
        }
        function close() { if (item) item.close() }
        function handleEscape() { return item ? item.handleEscape() : false }

        sourceComponent: Component {
            ColorPickerModal {
                anchors.fill: parent
                onAccepted: (hex) => {
                    if (colorPickerModal.colorTarget === "subText") appSettings.subTextColor = hex
                    else if (colorPickerModal.colorTarget === "subEdge") appSettings.subEdgeColor = hex
                    else if (colorPickerModal.colorTarget === "subBg") appSettings.subBgColor = hex
                    else appSettings.accentColor = hex
                }
                onResetRequested: {
                    if (colorPickerModal.colorTarget === "subText") appSettings.subTextColor = "#FFFFFF"
                    else if (colorPickerModal.colorTarget === "subEdge") appSettings.subEdgeColor = "#000000"
                    else if (colorPickerModal.colorTarget === "subBg") appSettings.subBgColor = "#000000"
                    else appSettings.accentColor = ""
                }
                onVisibleChanged: if (!visible && !opened) colorUnloadTimer.restart()
            }
        }
        Timer {
            id: colorUnloadTimer
            interval: 600
            onTriggered: if (colorPickerModal.item && !colorPickerModal.item.visible && !colorPickerModal.item.opened) {
                colorPickerModal.active = false
                memoryTrimTimer.restart()
            }
        }
    }

    Loader {
        id: fileBrowserModal
        anchors.fill: parent
        z: 64
        active: false
        readonly property bool opened: item ? item.opened : false
        function openBrowser(opts) { active = true; if (item) item.openBrowser(opts) }
        function close() { if (item) item.close() }
        function handleEscape() { return item ? item.handleEscape() : false }

        sourceComponent: Component {
            FileBrowserModal {
                anchors.fill: parent
                onAccepted: (purpose, paths) => {
                    if (!paths || paths.length === 0) return
                    if (purpose === "open-media") {
                        if (paths.length === 1) {
                            appWindow.playMediaFile(paths[0], 0, true)
                        } else {
                            appWindow.playTrackList(paths, 0, true)
                        }
                    } else if (purpose === "append-queue") {
                        for (var i = 0; i < paths.length; ++i) {
                            mpv.openFile(paths[i], true, 0)
                        }
                        appWindow.showAppToast(paths.length === 1 ? "Added to play queue" : ("Added " + paths.length + " files to play queue"))
                    } else if (purpose === "subtitle") {
                        mpv.addSubtitleFile(paths[0])
                    } else if (purpose === "import-m3u") {
                        mediaLib.importM3uPlaylist(paths[0])
                        appWindow.showAppToast("Playlist imported")
                    } else if (purpose === "playlist-files") {
                        if (appWindow.pendingPlaylistId <= 0) return
                        for (var j = 0; j < paths.length; ++j) {
                            mediaLib.addToPlaylist(appWindow.pendingPlaylistId, paths[j], "")
                        }
                        appWindow.showAppToast(paths.length === 1 ? "Added to playlist" : ("Added " + paths.length + " files to playlist"))
                    } else if (purpose === "add-folder") {
                        mediaLib.addFolder(paths[0], appWindow.pendingFolderKind)
                        appWindow.showAppToast(appWindow.pendingFolderKind === "music" ? "Music folder added" : "Video folder added")
                    } else if (purpose === "screenshot-save-dir") {
                        screenshotMgr.saveDir = paths[0]
                    }
                }
                onVisibleChanged: if (!visible && !opened) fbUnloadTimer.restart()
            }
        }
        Timer {
            id: fbUnloadTimer
            interval: 600
            onTriggered: if (fileBrowserModal.item && !fileBrowserModal.item.visible && !fileBrowserModal.item.opened) {
                fileBrowserModal.active = false
                memoryTrimTimer.restart()
            }
        }
    }
}
