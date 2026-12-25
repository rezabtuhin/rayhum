import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts

Item {
    id: root
    anchors.fill: parent
    visible: openProgress > 0.005

    property bool opened: false
    property real openProgress: opened ? 1.0 : 0.0
    Behavior on openProgress { NumberAnimation { duration: 135; easing.type: Easing.OutCubic } }

    property var rows: []
    property int selectedIndex: 0

    signal playMedia(string path, real resumePos)
    signal enqueueMedia(string path)
    signal playTracks(var paths, int startIndex, bool openTheater)
    signal playUrl(string url)
    signal navigateSection(string section)
    signal openFileRequested()
    signal openUrlRequested()
    signal toggleSidebarRequested()
    signal toggleFullscreenRequested()
    signal toggleTheaterRequested()
    signal setAudioRightPaneRequested(string pane)
    signal shuffleAllMusicRequested()

    function open(initialText) {
        searchInput.text = initialText || ""
        resultsList.wheelAnimating = false
        resultsList.momentumVel = 0
        resultsList.contentY = 0
        resultsList.wheelTargetY = 0
        rebuildRows()
        selectedIndex = firstSelectableIndex()
        opened = true
        Qt.callLater(function() {
            searchInput.forceActiveFocus()
            searchInput.cursorPosition = searchInput.text.length
        })
    }

    function close() {
        if (!opened) return
        opened = false
        searchInput.focus = false
    }

    function firstSelectableIndex() {
        for (var i = 0; i < rows.length; ++i) {
            if (!rows[i].separator) return i
        }
        return -1
    }

    function moveSelection(delta) {
        if (rows.length === 0) return
        var n = rows.length
        var idx = selectedIndex
        for (var step = 0; step < n; ++step) {
            idx = (idx + delta + n) % n
            if (!rows[idx].separator) {
                selectedIndex = idx
                resultsList.positionViewAtIndex(idx, ListView.Contain)
                return
            }
        }
    }

    function looksLikeUrl(s) {
        var t = (s || "").trim().toLowerCase()
        return t.startsWith("http://") || t.startsWith("https://")
            || t.startsWith("rtsp://") || t.startsWith("rtmp://")
            || t.startsWith("mms://")
    }

    function allCommands() {
        var cmds = [
            { type: "cmd", cmdId: "open-file",    icon: "folder",      title: "Open Media File…",           subtitle: "Browse local videos or audio",   keys: ["Ctrl", "O"] },
            { type: "cmd", cmdId: "open-url",     icon: "link",        title: "Open Network Stream / URL…", subtitle: "Play web stream or yt-dlp link", keys: ["Ctrl", "U"] },
            { type: "cmd", cmdId: "nav-home",     icon: "home",        title: "Go to Home",                 subtitle: "Continue watching & recent",     keys: [] },
            { type: "cmd", cmdId: "nav-videos",   icon: "videos",      title: "Go to Videos",               subtitle: "Video folders & all videos",     keys: [] },
            { type: "cmd", cmdId: "nav-music",    icon: "music",       title: "Go to Music",                subtitle: "Songs, albums & artists",        keys: [] },
            { type: "cmd", cmdId: "nav-network",  icon: "network",     title: "Go to Network Streams",      subtitle: "Recent URLs & streams",          keys: [] },
            { type: "cmd", cmdId: "nav-queue",    icon: "queue",       title: "Go to Play Queue",           subtitle: "Manage upcoming tracks",         keys: [] },
            { type: "cmd", cmdId: "nav-playlists",icon: "playlists",   title: "Go to Playlists",            subtitle: "Saved playlists & M3U",          keys: [] },
            { type: "cmd", cmdId: "nav-settings", icon: "settings",    title: "Open Settings",              subtitle: "Theme, lyrics, GPU & playback",  keys: ["Ctrl", ","] },
            { type: "cmd", cmdId: "shuffle-music",icon: "shuffle",     title: "Shuffle All Music",          subtitle: "Play entire music library",      keys: [] },
            { type: "cmd", cmdId: "rescan",       icon: "refresh",     title: "Rescan Media Library",       subtitle: "Refresh folders & metadata",     keys: [] },
            { type: "cmd", cmdId: "toggle-sidebar",icon: "sidebar-open",title: "Toggle Sidebar",            subtitle: "Collapse or expand navigation",  keys: [] },
            { type: "cmd", cmdId: "toggle-fs",    icon: "fullscreen",  title: "Toggle Fullscreen",          subtitle: "Enter or exit fullscreen",       keys: ["F11"] },
            { type: "cmd", cmdId: "theme-dark",   icon: "moon",        title: "Theme: Dark Mode",           subtitle: "Obsidian cinema appearance",     keys: [] },
            { type: "cmd", cmdId: "theme-light",  icon: "sun",         title: "Theme: Light Mode",          subtitle: "Clean studio appearance",        keys: [] },
            { type: "cmd", cmdId: "theme-system", icon: "monitor",     title: "Theme: Match Device",        subtitle: "Follow system color scheme",     keys: [] },
            { type: "cmd", cmdId: "clear-lyrics", icon: "trash",       title: "Clear Lyrics Cache",         subtitle: "Force fresh lyrics lookup",      keys: [] }
        ]

        if (mpv.hasMedia) {
            cmds.splice(2, 0,
                { type: "cmd", cmdId: "play-pause",     icon: mpv.paused ? "play" : "pause", title: mpv.paused ? "Resume Playback" : "Pause Playback", subtitle: mpv.mediaTitle || "", keys: ["Space"] },
                { type: "cmd", cmdId: "toggle-theater", icon: "chevron-up",  title: "Toggle Theater View",        subtitle: "Switch between library & player", keys: [] },
                { type: "cmd", cmdId: "next-track",     icon: "next",        title: "Next Track",                 subtitle: "Skip to next item in queue",     keys: ["N"] },
                { type: "cmd", cmdId: "prev-track",     icon: "prev",        title: "Previous Track",             subtitle: "Restart or previous in queue",   keys: ["P"] },
                { type: "cmd", cmdId: "toggle-mute",    icon: "volume-mute", title: mpv.muted ? "Unmute Audio" : "Mute Audio", subtitle: "", keys: ["M"] },
                { type: "cmd", cmdId: "toggle-shuffle", icon: "shuffle",     title: mpv.shuffled ? "Disable Queue Shuffle" : "Enable Queue Shuffle", subtitle: "", keys: [] },
                { type: "cmd", cmdId: "cycle-repeat",   icon: "repeat",      title: "Cycle Repeat Mode",          subtitle: "Current: " + mpv.loopMode,       keys: [] }
            )
            if (mpv.hasVideo) {
                cmds.push({ type: "cmd", cmdId: "screenshot", icon: "camera", title: "Take Video Screenshot", subtitle: "Capture current frame", keys: ["S"] })
            } else {
                cmds.push(
                    { type: "cmd", cmdId: "show-lyrics", icon: "lyrics", title: "Show Karaoke Lyrics", subtitle: "Open lyrics in Audio Theater", keys: [] },
                    { type: "cmd", cmdId: "show-queue",  icon: "queue",  title: "Show Up Next Queue",  subtitle: "Open queue in Audio Theater",  keys: [] }
                )
                if (lyricsMgr.hasLyrics) {
                    cmds.push({ type: "cmd", cmdId: "copy-lyrics", icon: "copy", title: "Copy Current Track Lyrics", subtitle: lyricsMgr.providerName, keys: [] })
                }
            }
            if (mpv.playlistCount > 0) {
                cmds.push({ type: "cmd", cmdId: "clear-queue", icon: "trash", title: "Clear Play Queue", subtitle: "Remove queued items", keys: [] })
            }
        }
        return cmds
    }

    function rebuildRows() {
        var raw = searchInput.text || ""
        var trimmed = raw.trim()
        var out = []

        // 1. Direct URL paste handling
        if (looksLikeUrl(trimmed)) {
            out.push({
                type: "open-direct-url",
                icon: "link",
                title: "Play Stream URL",
                subtitle: trimmed,
                path: trimmed,
                badge: "Stream"
            })
        }

        // 2. Command Palette Mode (starts with ">")
        if (trimmed.startsWith(">")) {
            var qCmd = trimmed.slice(1).trim().toLowerCase()
            var cmds = allCommands()
            for (var c = 0; c < cmds.length; ++c) {
                var cm = cmds[c]
                if (qCmd.length === 0
                    || cm.title.toLowerCase().indexOf(qCmd) >= 0
                    || cm.subtitle.toLowerCase().indexOf(qCmd) >= 0) {
                    out.push(cm)
                }
            }
            rows = out
            selectedIndex = firstSelectableIndex()
            return
        }

        // 3. Empty query (State 2: Quick Actions + Recently Played, matching VS Code)
        if (trimmed.length === 0) {
            out.push(
                { type: "cmd", cmdId: "open-file",      icon: "folder",    title: "Open Media File…",           subtitle: "", keys: ["Ctrl", "O"] },
                { type: "cmd", cmdId: "open-url",       icon: "link",      title: "Open Network Stream / URL…", subtitle: "", keys: ["Ctrl", "U"] },
                { type: "enter-commands",               icon: "sliders",   title: "Show and Run Commands",      subtitle: ">", keys: ["Ctrl", "Shift", "P"] },
                { type: "cmd", cmdId: "nav-videos",     icon: "videos",    title: "Go to Videos",               subtitle: "", keys: [] },
                { type: "cmd", cmdId: "nav-music",      icon: "music",     title: "Go to Music",                subtitle: "", keys: [] },
                { type: "cmd", cmdId: "shuffle-music",  icon: "shuffle",   title: "Shuffle All Music",          subtitle: "", keys: [] },
                { type: "cmd", cmdId: "nav-settings",   icon: "settings",  title: "Open Settings",              subtitle: "", keys: ["Ctrl", ","] }
            )

            var recent = mediaLib.quickSearch("", 6)
            if (recent && recent.length > 0) {
                out.push({ separator: true })
                for (var r = 0; r < recent.length; ++r) {
                    out.push(recent[r])
                }
            }
            rows = out
            selectedIndex = firstSelectableIndex()
            return
        }

        // 4. Live Search Mode (State 3: Library Media + Matching Commands)
        var mediaHits = mediaLib.quickSearch(trimmed, 24)
        for (var m = 0; m < mediaHits.length; ++m) {
            out.push(mediaHits[m])
        }

        var lower = trimmed.toLowerCase()
        var matchedCmds = []
        var allC = allCommands()
        for (var k = 0; k < allC.length; ++k) {
            if (allC[k].title.toLowerCase().indexOf(lower) >= 0) {
                var copy = Object.assign({}, allC[k])
                copy.badge = "Command"
                matchedCmds.push(copy)
            }
        }
        if (matchedCmds.length > 0) {
            if (out.length > 0) out.push({ separator: true })
            for (var j = 0; j < Math.min(6, matchedCmds.length); ++j) {
                out.push(matchedCmds[j])
            }
        }

        rows = out
        selectedIndex = firstSelectableIndex()
    }

    function escapeHtml(str) {
        return (str || "")
            .replace(/&/g, "&amp;")
            .replace(/</g, "&lt;")
            .replace(/>/g, "&gt;")
    }

    function highlightTitle(title, isSelected) {
        var raw = searchInput.text.trim()
        if (raw.startsWith(">")) raw = raw.slice(1).trim()
        var safeTitle = escapeHtml(title)
        if (raw.length === 0 || looksLikeUrl(raw)) return safeTitle

        var loTitle = title.toLowerCase()
        var loQuery = raw.toLowerCase()
        var idx = loTitle.indexOf(loQuery)
        var hiColor = isSelected ? Theme.onAccent.toString() : Theme.accent.toString()
        if (idx >= 0) {
            var before = escapeHtml(title.slice(0, idx))
            var match = escapeHtml(title.slice(idx, idx + raw.length))
            var after = escapeHtml(title.slice(idx + raw.length))
            return before + "<font color=\"" + hiColor + "\"><b>" + match + "</b></font>" + after
        }
        return safeTitle
    }

    function iconForRow(item) {
        if (item.icon) return item.icon
        switch (item.type) {
        case "video":    return "videos"
        case "music":    return "music"
        case "album":    return "music"
        case "artist":   return "audio-track"
        case "playlist": return "playlists"
        case "stream":   return "network"
        default:         return "search"
        }
    }

    function executeRow(item) {
        if (!item || item.separator) return

        if (item.type === "enter-commands") {
            searchInput.text = ">"
            searchInput.cursorPosition = 1
            rebuildRows()
            searchInput.forceActiveFocus()
            return
        }

        close()

        if (item.type === "open-direct-url" || item.type === "stream") {
            root.playUrl(item.path)
            return
        }
        if (item.type === "video") {
            root.playMedia(item.path, item.resumePos || 0)
            return
        }
        if (item.type === "music") {
            var allMusic = mediaLib.allMusicPaths()
            var startIdx = allMusic.indexOf(item.path)
            if (startIdx >= 0 && allMusic.length > 1) {
                root.playTracks(allMusic, startIdx, true)
            } else {
                root.playMedia(item.path, item.resumePos || 0)
            }
            return
        }
        if (item.type === "album") {
            var aTracks = mediaLib.getTracksForAlbum(item.albumName)
            var aPaths = []
            for (var i = 0; i < aTracks.length; ++i) aPaths.push(aTracks[i].path)
            if (aPaths.length > 0) root.playTracks(aPaths, 0, true)
            return
        }
        if (item.type === "artist") {
            var arTracks = mediaLib.getTracksForArtist(item.artistName)
            var arPaths = []
            for (var a = 0; a < arTracks.length; ++a) arPaths.push(arTracks[a].path)
            if (arPaths.length > 0) root.playTracks(arPaths, 0, true)
            return
        }
        if (item.type === "playlist") {
            var entries = mediaLib.getPlaylistEntries(item.playlistId)
            var pPaths = []
            for (var p = 0; p < entries.length; ++p) pPaths.push(entries[p].path)
            if (pPaths.length > 0) root.playTracks(pPaths, 0, true)
            return
        }
        if (item.type === "cmd") {
            runCommand(item.cmdId)
        }
    }

    function runCommand(cmdId) {
        switch (cmdId) {
        case "open-file":      root.openFileRequested(); break
        case "open-url":       root.openUrlRequested(); break
        case "nav-home":       root.navigateSection("home"); break
        case "nav-videos":     root.navigateSection("videos"); break
        case "nav-music":      root.navigateSection("music"); break
        case "nav-network":    root.navigateSection("network"); break
        case "nav-queue":      root.navigateSection("queue"); break
        case "nav-playlists":  root.navigateSection("playlists"); break
        case "nav-settings":   root.navigateSection("settings"); break
        case "shuffle-music":  root.shuffleAllMusicRequested(); break
        case "rescan":         mediaLib.rescan(); break
        case "toggle-sidebar": root.toggleSidebarRequested(); break
        case "toggle-fs":      root.toggleFullscreenRequested(); break
        case "theme-dark":     appSettings.themeMode = "dark"; break
        case "theme-light":    appSettings.themeMode = "light"; break
        case "theme-system":   appSettings.themeMode = "system"; break
        case "clear-lyrics":   lyricsMgr.clearCache(); break
        case "play-pause":     mpv.togglePause(); break
        case "toggle-theater": root.toggleTheaterRequested(); break
        case "next-track":     mpv.next(); break
        case "prev-track":     mpv.previous(); break
        case "toggle-mute":    mpv.toggleMute(); break
        case "toggle-shuffle": mpv.toggleShuffle(); break
        case "cycle-repeat":   mpv.cycleLoopMode(); break
        case "screenshot":     mpv.takeScreenshot(true); break
        case "show-lyrics":
            root.setAudioRightPaneRequested("lyrics")
            root.toggleTheaterRequested()
            break
        case "show-queue":
            root.setAudioRightPaneRequested("queue")
            root.toggleTheaterRequested()
            break
        case "copy-lyrics":    lyricsMgr.copyToClipboard(); break
        case "clear-queue":    mpv.clearPlaylist(); break
        }
    }

    // Click-outside dismissal scrim (blocks hover, clicks & wheel scroll from reaching the app underneath)
    Rectangle {
        anchors.fill: parent
        radius: Theme.activeWindowRadius
        color: Theme.isDark ? "#40000000" : "#1C0F172A"
        opacity: root.openProgress

        HoverHandler {
            blocking: true
            cursorShape: Qt.ArrowCursor
        }
        WheelHandler {
            orientation: Qt.Vertical | Qt.Horizontal
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: (event) => { event.accepted = true }
        }

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.AllButtons
            preventStealing: true
            cursorShape: Qt.ArrowCursor
            onPressed: (mouse) => {
                mouse.accepted = true
                root.close()
            }
            onWheel: (wheel) => { wheel.accepted = true }
        }
    }

    // Floating macOS Tahoe Spotlight / Command Palette glass sheet
    Item {
        id: paletteFrame
        anchors.horizontalCenter: parent.horizontalCenter
        y: 8 + (1.0 - root.openProgress) * -8
        width: Math.min(parent.width - 48, 616)
        height: Math.min(parent.height - 64, paletteCol.implicitHeight + 20)
        opacity: root.openProgress
        scale: 0.97 + 0.03 * root.openProgress
        transformOrigin: Item.Top

        // Deep diffused Spotlight floating drop shadow
        MultiEffect {
            anchors.fill: shadowBase
            source: shadowBase
            shadowEnabled: true
            shadowColor: Theme.isDark ? "#D6000000" : "#360F172A"
            shadowBlur: 0.92
            shadowHorizontalOffset: 0
            shadowVerticalOffset: 16
            shadowOpacity: Theme.isDark ? 0.85 : 0.40
        }

        Rectangle {
            id: shadowBase
            anchors.fill: parent
            radius: 18
            color: Theme.glassFillStrong
            visible: false
            layer.enabled: true
        }

        Rectangle {
            anchors.fill: parent
            radius: 18
            color: Theme.glassFillStrong
            border.width: 1
            border.color: Theme.glassRim
            clip: true

            // Top specular glass highlight
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                anchors.topMargin: 1
                height: 1
                color: Theme.isDark ? "#2AFFFFFF" : "#DDFFFFFF"
                z: 5
            }

            // Swallow hover, clicks & wheel scroll inside the palette card
            HoverHandler {
                blocking: true
            }
            WheelHandler {
                orientation: Qt.Vertical | Qt.Horizontal
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: (event) => { event.accepted = true }
            }

            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.AllButtons
                preventStealing: true
                onWheel: (wheel) => { wheel.accepted = true }
            }

            ColumnLayout {
                id: paletteCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 10
                spacing: 8

                // macOS Spotlight capsule search / command input bar
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 40
                    radius: 12
                    color: Theme.isDark ? "#14FFFFFF" : "#90FFFFFF"
                    border.width: 1.5
                    border.color: searchInput.activeFocus ? Theme.accent : Theme.capsuleBorder

                    HoverHandler { cursorShape: Qt.IBeamCursor }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.IBeamCursor
                        onPressed: {
                            searchInput.forceActiveFocus()
                            searchInput.cursorPosition = searchInput.text.length
                        }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 10
                        spacing: 9

                        IconGlyph {
                            name: "search"
                            duotone: true
                            width: 16
                            height: 16
                            color: searchInput.activeFocus ? Theme.accent : Theme.muted
                        }

                        TextInput {
                            id: searchInput
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            leftPadding: 1
                            rightPadding: 1
                            selectByMouse: true
                            color: Theme.ink
                            selectionColor: Theme.accent
                            selectedTextColor: Theme.onAccent
                            font.family: Theme.fontBody
                            font.pixelSize: 14
                            verticalAlignment: TextInput.AlignVCenter
                            clip: true

                            HoverHandler { cursorShape: Qt.IBeamCursor }

                            onTextEdited: root.rebuildRows()

                            Keys.onUpPressed: (e) => { root.moveSelection(-1); e.accepted = true }
                            Keys.onDownPressed: (e) => { root.moveSelection(1); e.accepted = true }
                            Keys.onReturnPressed: (e) => {
                                if (root.selectedIndex >= 0 && root.selectedIndex < root.rows.length) {
                                    root.executeRow(root.rows[root.selectedIndex])
                                }
                                e.accepted = true
                            }
                            Keys.onEnterPressed: (e) => {
                                if (root.selectedIndex >= 0 && root.selectedIndex < root.rows.length) {
                                    root.executeRow(root.rows[root.selectedIndex])
                                }
                                e.accepted = true
                            }
                            Keys.onEscapePressed: (e) => { root.close(); e.accepted = true }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                x: 1
                                width: parent.width - 4
                                text: "Search videos, music, albums, playlists (type > for commands), or paste a URL"
                                color: Theme.subtle
                                font: searchInput.font
                                elide: Text.ElideRight
                                visible: searchInput.text.length === 0
                            }
                        }

                        Rectangle {
                            visible: searchInput.text.length > 0
                            Layout.preferredWidth: 20
                            Layout.preferredHeight: 20
                            radius: 10
                            color: clrBtnArea.containsMouse ? Theme.panelHover : "transparent"

                            IconGlyph {
                                anchors.centerIn: parent
                                name: "close"
                                width: 10
                                height: 10
                                color: Theme.muted
                            }

                            MouseArea {
                                id: clrBtnArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    searchInput.text = ""
                                    root.rebuildRows()
                                    searchInput.forceActiveFocus()
                                }
                            }
                        }
                    }
                }

                // Results list (compact VS Code rows, max height 396px, isolated smooth scrolling)
                ListView {
                    id: resultsList
                    Layout.fillWidth: true
                    readonly property int desiredH: Math.min(396, Math.max(44, contentHeight))
                    readonly property real maxY: Math.max(0, contentHeight - height)
                    Layout.preferredHeight: root.rows.length > 0 ? desiredH : 54
                    interactive: false
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    model: root.rows
                    spacing: 1

                    property real wheelTargetY: 0
                    property bool wheelAnimating: false
                    property real momentumVel: 0
                    property real _touchVel: 0
                    property double _lastTouchMs: 0
                    property bool _internalScroll: false

                    function _setContentY(val) {
                        var clamped = Math.max(0, Math.min(resultsList.maxY, val))
                        resultsList._internalScroll = true
                        resultsList.contentY = clamped
                        resultsList._internalScroll = false
                        return clamped
                    }

                    onContentYChanged: {
                        if (!_internalScroll) {
                            wheelAnimating = false
                            momentumVel = 0
                            wheelTargetY = contentY
                        }
                    }

                    FrameAnimation {
                        id: listScrollFrame
                        running: resultsList.wheelAnimating || Math.abs(resultsList.momentumVel) > 12.0
                        onTriggered: {
                            var dt = Math.min(Math.max(frameTime, 0.001), 0.05)
                            if (resultsList.wheelAnimating) {
                                var diff = resultsList.wheelTargetY - resultsList.contentY
                                if (Math.abs(diff) < 0.35) {
                                    resultsList._setContentY(resultsList.wheelTargetY)
                                    resultsList.wheelAnimating = false
                                } else {
                                    var alpha = 1.0 - Math.exp(-15.0 * dt)
                                    resultsList._setContentY(resultsList.contentY + diff * alpha)
                                }
                            } else if (Math.abs(resultsList.momentumVel) > 12.0) {
                                var nextY = resultsList.contentY + resultsList.momentumVel * dt
                                if (nextY <= 0 || nextY >= resultsList.maxY) {
                                    resultsList.wheelTargetY = resultsList._setContentY(nextY)
                                    resultsList.momentumVel = 0
                                } else {
                                    resultsList.wheelTargetY = resultsList._setContentY(nextY)
                                    resultsList.momentumVel *= Math.exp(-5.0 * dt)
                                    if (Math.abs(resultsList.momentumVel) <= 12.0) {
                                        resultsList.momentumVel = 0
                                    }
                                }
                            }
                        }
                    }

                    WheelHandler {
                        orientation: Qt.Vertical
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                        onWheel: (event) => {
                            event.accepted = true
                            if (resultsList.maxY <= 0) return

                            if (event.phase === Qt.ScrollBegin) {
                                resultsList.wheelAnimating = false
                                resultsList.momentumVel = 0
                                resultsList._touchVel = 0
                                resultsList._lastTouchMs = 0
                            } else if (event.phase === Qt.ScrollEnd) {
                                var idleMs = Date.now() - resultsList._lastTouchMs
                                if (idleMs < 85 && Math.abs(resultsList._touchVel) > 100) {
                                    resultsList.wheelAnimating = false
                                    resultsList.momentumVel = Math.max(-4200, Math.min(4200, resultsList._touchVel))
                                }
                                resultsList._touchVel = 0
                                return
                            }

                            if (event.pixelDelta.y !== 0) {
                                resultsList.wheelAnimating = false
                                resultsList.momentumVel = 0
                                resultsList.wheelTargetY = resultsList._setContentY(resultsList.contentY - event.pixelDelta.y)
                                if (event.phase !== Qt.ScrollMomentum) {
                                    var now = Date.now()
                                    var dtSec = (resultsList._lastTouchMs > 0) ? Math.max(0.004, (now - resultsList._lastTouchMs) / 1000.0) : 0.016
                                    if (dtSec > 0.12) {
                                        resultsList._touchVel = 0
                                    } else {
                                        var instVel = (-event.pixelDelta.y) / dtSec
                                        resultsList._touchVel = resultsList._touchVel * 0.55 + instVel * 0.45
                                    }
                                    resultsList._lastTouchMs = now
                                } else {
                                    resultsList._touchVel = 0
                                }
                            } else if (event.angleDelta.y !== 0) {
                                resultsList.momentumVel = 0
                                resultsList._touchVel = 0
                                var lines = (Qt.styleHints && Qt.styleHints.wheelScrollLines > 0)
                                    ? Qt.styleHints.wheelScrollLines : 3
                                var stepPx = lines * 32.0
                                var delta = -(event.angleDelta.y / 120.0) * stepPx
                                var reversing = resultsList.wheelAnimating
                                    && ((delta > 0 && resultsList.wheelTargetY < resultsList.contentY)
                                        || (delta < 0 && resultsList.wheelTargetY > resultsList.contentY))
                                var base = (resultsList.wheelAnimating && !reversing) ? resultsList.wheelTargetY : resultsList.contentY
                                var nextY = Math.max(0, Math.min(resultsList.maxY, base + delta))
                                resultsList.wheelTargetY = nextY
                                if (Math.abs(nextY - resultsList.contentY) > 0.35) {
                                    resultsList.wheelAnimating = true
                                } else {
                                    resultsList._setContentY(nextY)
                                    resultsList.wheelAnimating = false
                                }
                            }
                        }
                    }

                    ScrollBar.vertical: ScrollBar {
                        policy: ScrollBar.AsNeeded
                    }

                    delegate: Item {
                        id: rowWrap
                        readonly property var item: modelData
                        readonly property bool isSep: item.separator === true
                        readonly property bool isSel: !isSep && (index === root.selectedIndex)
                        readonly property bool isPlayableMedia: !isSep && (item.type === "video" || item.type === "music")

                        width: resultsList.width
                        height: isSep ? 10 : 35

                        // Hairline divider between sections
                        Rectangle {
                            visible: rowWrap.isSep
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            height: 1
                            color: Theme.hairline
                        }

                        // Selectable macOS Spotlight pill row
                        Rectangle {
                            visible: !rowWrap.isSep
                            anchors.fill: parent
                            radius: 9
                            color: rowWrap.isSel
                                ? Theme.accent
                                : (rowMouse.containsMouse ? Theme.capsuleHover : "transparent")

                            MouseArea {
                                id: rowMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onEntered: root.selectedIndex = index
                                onClicked: root.executeRow(rowWrap.item)
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                spacing: 8

                                // Mini thumbnail (when media has art) or crisp icon
                                Item {
                                    Layout.preferredWidth: 20
                                    Layout.preferredHeight: 20

                                    Rectangle {
                                        id: rowThumbMask
                                        anchors.fill: parent
                                        radius: 5
                                        color: "#FFFFFF"
                                        antialiasing: true
                                        visible: false
                                        layer.enabled: true
                                        layer.smooth: true
                                    }

                                    Item {
                                        visible: !rowWrap.isSep && Boolean(rowWrap.item.thumbUrl && rowWrap.item.thumbUrl.length > 0)
                                            && rowThumb.status === Image.Ready
                                        anchors.fill: parent
                                        layer.enabled: true
                                        layer.smooth: true
                                        layer.effect: MultiEffect {
                                            maskEnabled: true
                                            maskSource: rowThumbMask
                                            maskThresholdMin: 0.5
                                            maskSpreadAtMin: 1.0
                                        }

                                        Rectangle {
                                            anchors.fill: parent
                                            color: Theme.panelActive
                                        }

                                        Image {
                                            id: rowThumb
                                            anchors.fill: parent
                                            source: (!rowWrap.isSep && rowWrap.item.thumbUrl) ? rowWrap.item.thumbUrl : ""
                                            sourceSize.width: 64
                                            sourceSize.height: 64
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true
                                            cache: true
                                            smooth: true
                                            mipmap: true
                                        }
                                    }

                                    IconGlyph {
                                        anchors.centerIn: parent
                                        visible: !(rowWrap.item.thumbUrl && rowWrap.item.thumbUrl.length > 0 && rowThumb.status === Image.Ready)
                                        name: root.iconForRow(rowWrap.item)
                                        duotone: true
                                        width: 16
                                        height: 16
                                        color: rowWrap.isSel ? Theme.onAccent : Theme.inkSoft
                                    }
                                }

                                // Title with match highlighting
                                Text {
                                    textFormat: Text.StyledText
                                    text: root.highlightTitle(rowWrap.item.title || "", rowWrap.isSel)
                                    color: rowWrap.isSel ? Theme.onAccent : Theme.ink
                                    font.family: Theme.fontBody
                                    font.pixelSize: 13
                                    font.weight: rowWrap.isSel ? Font.Medium : Font.Normal
                                    elide: Text.ElideRight
                                    Layout.maximumWidth: resultsList.width * 0.62
                                }

                                // Muted inline subtitle right beside title (exact VS Code compact style)
                                Text {
                                    visible: Boolean(rowWrap.item.subtitle && rowWrap.item.subtitle.length > 0)
                                    text: rowWrap.item.subtitle || ""
                                    color: rowWrap.isSel ? Qt.rgba(Theme.onAccent.r, Theme.onAccent.g, Theme.onAccent.b, 0.78) : Theme.muted
                                    font.family: Theme.fontBody
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }

                                Item {
                                    visible: !Boolean(rowWrap.item.subtitle && rowWrap.item.subtitle.length > 0)
                                    Layout.fillWidth: true
                                }

                                // Duration (subtle monospace)
                                Text {
                                    visible: Boolean(rowWrap.item.durationText && rowWrap.item.durationText.length > 0)
                                    text: rowWrap.item.durationText || ""
                                    color: rowWrap.isSel ? Qt.rgba(Theme.onAccent.r, Theme.onAccent.g, Theme.onAccent.b, 0.80) : Theme.subtle
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                }

                                // Category / "recently played" tag
                                Text {
                                    visible: Boolean(rowWrap.item.badge && rowWrap.item.badge.length > 0)
                                    text: rowWrap.item.badge || ""
                                    color: rowWrap.isSel ? Qt.rgba(Theme.onAccent.r, Theme.onAccent.g, Theme.onAccent.b, 0.82) : Theme.subtle
                                    font.family: Theme.fontBody
                                    font.pixelSize: 11
                                }

                                // Quick enqueue "+" button on hover/selection for videos & music
                                Rectangle {
                                    visible: rowWrap.isPlayableMedia && (rowMouse.containsMouse || rowWrap.isSel)
                                    Layout.preferredWidth: 22
                                    Layout.preferredHeight: 22
                                    radius: 4
                                    color: addQArea.containsMouse
                                        ? (rowWrap.isSel ? "#30FFFFFF" : Theme.panelActive)
                                        : "transparent"

                                    IconGlyph {
                                        anchors.centerIn: parent
                                        name: "plus"
                                        width: 12
                                        height: 12
                                        color: rowWrap.isSel ? Theme.onAccent : Theme.inkSoft
                                    }

                                    MouseArea {
                                        id: addQArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: (mouse) => {
                                            mouse.accepted = true
                                            root.enqueueMedia(rowWrap.item.path)
                                            root.close()
                                        }
                                    }
                                }

                                // VS Code-style keyboard shortcut keycaps (e.g. [Ctrl] + [O])
                                Row {
                                    visible: Boolean(rowWrap.item.keys && rowWrap.item.keys.length > 0)
                                    spacing: 3
                                    Repeater {
                                        model: rowWrap.item.keys || []
                                        delegate: Row {
                                            spacing: 3
                                            Text {
                                                visible: index > 0
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "+"
                                                color: rowWrap.isSel ? Qt.rgba(Theme.onAccent.r, Theme.onAccent.g, Theme.onAccent.b, 0.72) : Theme.subtle
                                                font.pixelSize: 10
                                            }
                                            Rectangle {
                                                width: keyLbl.implicitWidth + 12
                                                height: 20
                                                radius: 6
                                                color: rowWrap.isSel ? "#30FFFFFF" : Theme.capsuleBg
                                                border.width: 1
                                                border.color: rowWrap.isSel ? "#3AFFFFFF" : Theme.capsuleBorder
                                                Text {
                                                    id: keyLbl
                                                    anchors.centerIn: parent
                                                    text: modelData
                                                    color: rowWrap.isSel ? Theme.onAccent : Theme.inkSoft
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 10
                                                    font.weight: Font.Medium
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Empty no-matches message
                    Text {
                        visible: root.rows.length === 0
                        anchors.centerIn: parent
                        text: "No matching media or commands"
                        color: Theme.muted
                        font.family: Theme.fontBody
                        font.pixelSize: 13
                    }
                }
            }
        }
    }
}
