import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts

// Native-feel macOS Liquid Glass Right-Click Context Menu + Playlist Submenu + Delete Dialog
Item {
    id: root
    anchors.fill: parent
    visible: openProgress > 0.005 || newPlaylistOpen || deleteConfirmOpen

    property bool opened: false
    property real openProgress: opened ? 1.0 : 0.0
    Behavior on openProgress { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

    property string targetKind: ""       // "video" | "song" | "album" | "artist" | "folder"
    property var targetItem: ({})
    property var contextPaths: []        // optional sibling track paths for playing songs in queue context
    property int contextIndex: 0
    property bool fromRecent: false

    property real anchorX: 0
    property real anchorY: 0
    property bool playlistSubmenuOpen: false
    property real playlistSubmenuY: 0

    // New Playlist Prompt state
    property bool newPlaylistOpen: false
    property var pendingPlaylistItem: ({})

    // Delete Confirmation Modal state
    property bool deleteConfirmOpen: false
    property var deleteTargetItem: ({})
    property string deleteTargetKind: ""
    property bool deletePermanent: false
    property string deleteError: ""

    signal playMedia(string path, real resumePos)
    signal playFromStart(string path)
    signal playTracks(var paths, int startIndex, bool openTheater)
    signal shuffleTracks(var paths)
    signal openAlbumRequested(string album, string artist, string thumbUrl)
    signal openArtistRequested(string artist, string thumbUrl)
    signal openFolderRequested(string dirPath, string name)
    signal propertiesRequested(var item)
    signal toastRequested(string message)

    readonly property bool isAnyModalOpen: opened || newPlaylistOpen || deleteConfirmOpen

    function openMenu(kind, item, winX, winY, opts) {
        targetKind = kind || ""
        targetItem = item || ({})
        contextPaths = (opts && opts.paths) ? opts.paths : []
        contextIndex = (opts && opts.index !== undefined) ? opts.index : 0
        fromRecent = !!(opts && opts.fromRecent)
        anchorX = winX
        anchorY = winY
        playlistSubmenuOpen = false
        opened = true
    }

    function closeMenu() {
        opened = false
        playlistSubmenuOpen = false
    }

    function closeAll() {
        closeMenu()
        newPlaylistOpen = false
        newPlInput.focus = false
        deleteConfirmOpen = false
        deleteError = ""
    }

    function handleEscape() {
        if (deleteConfirmOpen) {
            deleteConfirmOpen = false
            deleteError = ""
            return true
        }
        if (newPlaylistOpen) {
            newPlaylistOpen = false
            newPlInput.focus = false
            return true
        }
        if (opened) {
            closeMenu()
            return true
        }
        return false
    }

    function openDeleteDialog(kind, item) {
        var fresh = (item && item.path) ? mediaLib.mediaInfoFor(item.path) : null
        deleteTargetItem = (fresh && fresh.path) ? fresh : (item || ({}))
        deleteTargetKind = kind || ((deleteTargetItem.kind === "music") ? "song" : "video")
        deletePermanent = false
        deleteError = ""
        closeMenu()
        deleteConfirmOpen = true
    }

    function confirmDelete() {
        var p = deleteTargetItem.path || ""
        if (p.length === 0) {
            deleteConfirmOpen = false
            return
        }
        var res = mediaLib.deleteMediaFile(p, deletePermanent)
        if (res && res.ok) {
            mpv.handleFileDeleted(p)
            deleteConfirmOpen = false
            deleteError = ""
            if (res.fileMissing) {
                root.toastRequested("Removed missing file from library")
            } else if (res.trashed) {
                root.toastRequested("Moved to Trash")
            } else {
                root.toastRequested("Deleted permanently")
            }
        } else {
            deleteError = (res && res.error) ? res.error : "Could not delete file."
        }
    }

    function openProperties(item) {
        closeMenu()
        root.propertiesRequested(item || ({}))
    }

    function openNewPlaylistDialog(item) {
        pendingPlaylistItem = item || ({})
        closeMenu()
        newPlInput.text = ""
        newPlaylistOpen = true
        Qt.callLater(function() { newPlInput.forceActiveFocus() })
    }

    function submitNewPlaylist() {
        var name = newPlInput.text.trim()
        if (name.length === 0) return
        var plId = mediaLib.createPlaylist(name)
        if (plId > 0 && pendingPlaylistItem && pendingPlaylistItem.path) {
            mediaLib.addToPlaylist(plId, pendingPlaylistItem.path, pendingPlaylistItem.title || "")
            root.toastRequested("Added to \"" + name + "\"")
        } else if (plId > 0) {
            root.toastRequested("Created playlist \"" + name + "\"")
        }
        newPlaylistOpen = false
        newPlInput.focus = false
    }

    function albumPaths() {
        var tracks = mediaLib.getTracksForAlbum(targetItem.album || "")
        var p = []
        for (var i = 0; i < tracks.length; ++i) p.push(tracks[i].path)
        return p
    }

    function artistPaths() {
        var tracks = mediaLib.getTracksForArtist(targetItem.artist || "")
        var p = []
        for (var i = 0; i < tracks.length; ++i) p.push(tracks[i].path)
        return p
    }

    function folderPaths() {
        var vids = mediaLib.getVideosInFolder(targetItem.dirPath || "")
        var p = []
        for (var i = 0; i < vids.length; ++i) p.push(vids[i].path)
        return p
    }

    readonly property bool isLikedCurrent: (targetKind === "song" && targetItem && targetItem.path && mediaLib.statsRevision >= 0)
        ? mediaLib.isLiked(targetItem.path) : false

    readonly property bool hasResumeProgress: targetKind === "video"
        && targetItem && (targetItem.progress || 0) > 0.01

    // =========================================================================
    // LAYER 1: CONTEXT MENU OVERLAY
    // =========================================================================
    Item {
        anchors.fill: parent
        visible: root.opened

        HoverHandler {
            blocking: true
            cursorShape: Qt.ArrowCursor
        }
        WheelHandler {
            orientation: Qt.Vertical | Qt.Horizontal
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: (event) => {
                event.accepted = true
                root.closeMenu()
            }
        }
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.AllButtons
            preventStealing: true
            cursorShape: Qt.ArrowCursor
            onPressed: (mouse) => {
                mouse.accepted = true
                root.closeMenu()
            }
            onWheel: (w) => {
                w.accepted = true
                root.closeMenu()
            }
        }
    }

    Item {
        id: menuBox
        visible: root.openProgress > 0.005
        width: 232
        height: menuCol.implicitHeight + 12
        x: Math.max(12, Math.min(root.width - width - 12, root.anchorX))
        y: Math.max(Theme.titleBarHeight + 6, Math.min(root.height - height - 12, root.anchorY))
        opacity: root.openProgress
        transformOrigin: Item.TopLeft
        scale: 0.95 + 0.05 * root.openProgress

        MultiEffect {
            anchors.fill: menuShadowSrc
            source: menuShadowSrc
            shadowEnabled: true
            shadowColor: Theme.isDark ? "#CC000000" : "#380F172A"
            shadowBlur: 0.85
            shadowHorizontalOffset: 0
            shadowVerticalOffset: 10
            shadowOpacity: Theme.isDark ? 0.80 : 0.36
        }

        Rectangle {
            id: menuShadowSrc
            anchors.fill: parent
            radius: 13
            color: Theme.glassFillStrong
            visible: false
            layer.enabled: true
        }

        Rectangle {
            anchors.fill: parent
            radius: 13
            color: Theme.glassFillStrong
            border.width: 1
            border.color: Theme.glassRim

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                anchors.topMargin: 1
                height: 1
                color: Theme.isDark ? "#26FFFFFF" : "#EEFFFFFF"
            }

            ColumnLayout {
                id: menuCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 6
                spacing: 2

                // -------------------------------------------------------------
                // VIDEO CONTEXT MENU ITEMS
                // -------------------------------------------------------------
                MenuRow {
                    visible: root.targetKind === "video"
                    iconName: "play"
                    label: root.hasResumeProgress
                        ? ("Resume (" + (root.targetItem.lastPositionText || "0:00") + ")")
                        : "Play"
                    onHoveredChanged: if (hovered) root.playlistSubmenuOpen = false
                    onTriggered: {
                        var paths = root.contextPaths
                        var idx = root.contextIndex
                        var p = root.targetItem.path
                        root.closeMenu()
                        if (paths && paths.length > 1) {
                            root.playTracks(paths, idx, true)
                        } else {
                            root.playMedia(p, 0)
                        }
                    }
                }
                MenuRow {
                    visible: root.hasResumeProgress
                    iconName: "rotate"
                    label: "Play from beginning"
                    onHoveredChanged: if (hovered) root.playlistSubmenuOpen = false
                    onTriggered: {
                        var p = root.targetItem.path
                        root.closeMenu()
                        root.playFromStart(p)
                    }
                }
                MenuRow {
                    visible: root.targetKind === "video"
                    iconName: "next"
                    label: "Play next"
                    onHoveredChanged: if (hovered) root.playlistSubmenuOpen = false
                    onTriggered: {
                        var p = root.targetItem.path
                        root.closeMenu()
                        mpv.playNext(p)
                        root.toastRequested("Playing next")
                    }
                }
                MenuRow {
                    visible: root.targetKind === "video"
                    iconName: "queue"
                    label: "Add to queue"
                    onHoveredChanged: if (hovered) root.playlistSubmenuOpen = false
                    onTriggered: {
                        var p = root.targetItem.path
                        root.closeMenu()
                        mpv.openFile(p, true, 0)
                        root.toastRequested("Added to play queue")
                    }
                }

                // -------------------------------------------------------------
                // SONG CONTEXT MENU ITEMS
                // -------------------------------------------------------------
                MenuRow {
                    visible: root.targetKind === "song"
                    iconName: "play"
                    label: "Play"
                    onHoveredChanged: if (hovered) root.playlistSubmenuOpen = false
                    onTriggered: {
                        var paths = root.contextPaths
                        var idx = root.contextIndex
                        var p = root.targetItem.path
                        root.closeMenu()
                        if (paths && paths.length > 0) {
                            root.playTracks(paths, idx, false)
                        } else if (p) {
                            root.playMedia(p, 0)
                        }
                    }
                }
                MenuRow {
                    visible: root.targetKind === "song"
                    iconName: "next"
                    label: "Play next"
                    onHoveredChanged: if (hovered) root.playlistSubmenuOpen = false
                    onTriggered: {
                        var p = root.targetItem.path
                        root.closeMenu()
                        mpv.playNext(p)
                        root.toastRequested("Playing next")
                    }
                }
                MenuRow {
                    visible: root.targetKind === "song"
                    iconName: "queue"
                    label: "Add to queue"
                    onHoveredChanged: if (hovered) root.playlistSubmenuOpen = false
                    onTriggered: {
                        var p = root.targetItem.path
                        root.closeMenu()
                        mpv.openFile(p, true, 0)
                        root.toastRequested("Added to play queue")
                    }
                }

                // Shared "Add to playlist ›" submenu row (Video & Song)
                MenuRow {
                    id: addToPlMenuRow
                    visible: root.targetKind === "video" || root.targetKind === "song"
                    iconName: "playlists"
                    label: "Add to playlist"
                    hasSubmenu: true
                    forceHighlight: root.playlistSubmenuOpen
                    onHoveredChanged: {
                        if (hovered) {
                            root.playlistSubmenuY = menuBox.y + 6 + y
                            root.playlistSubmenuOpen = true
                        }
                    }
                    onTriggered: {
                        root.playlistSubmenuY = menuBox.y + 6 + y
                        root.playlistSubmenuOpen = !root.playlistSubmenuOpen
                    }
                }

                // Song-specific social & navigation actions
                MenuDivider { visible: root.targetKind === "song" }

                MenuRow {
                    visible: root.targetKind === "song"
                    iconName: root.isLikedCurrent ? "heart-filled" : "heart"
                    iconTint: root.isLikedCurrent ? "#FF375F" : "transparent"
                    label: root.isLikedCurrent ? "Remove from Liked" : "Like song"
                    onHoveredChanged: if (hovered) root.playlistSubmenuOpen = false
                    onTriggered: {
                        var p = root.targetItem.path
                        var wasLiked = root.isLikedCurrent
                        root.closeMenu()
                        mediaLib.toggleLike(p)
                        root.toastRequested(wasLiked ? "Removed from Liked songs" : "Added to Liked songs")
                    }
                }
                MenuRow {
                    visible: root.targetKind === "song" && (root.targetItem.album || "").length > 0
                    iconName: "music"
                    label: "Go to album"
                    onHoveredChanged: if (hovered) root.playlistSubmenuOpen = false
                    onTriggered: {
                        var alb = root.targetItem.album
                        var art = root.targetItem.artist || ""
                        var th = root.targetItem.thumbUrl || ""
                        root.closeMenu()
                        root.openAlbumRequested(alb, art, th)
                    }
                }
                MenuRow {
                    visible: root.targetKind === "song" && (root.targetItem.artist || "").length > 0
                    iconName: "music"
                    label: "Go to artist"
                    onHoveredChanged: if (hovered) root.playlistSubmenuOpen = false
                    onTriggered: {
                        var art = root.targetItem.artist
                        var th = root.targetItem.thumbUrl || ""
                        root.closeMenu()
                        root.openArtistRequested(art, th)
                    }
                }

                // Shared File & History utilities (Video & Song)
                MenuDivider { visible: root.targetKind === "video" || root.targetKind === "song" }

                MenuRow {
                    visible: root.hasResumeProgress
                    iconName: "rotate"
                    label: "Reset resume position"
                    onHoveredChanged: if (hovered) root.playlistSubmenuOpen = false
                    onTriggered: {
                        var p = root.targetItem.path
                        root.closeMenu()
                        mediaLib.resetProgress(p)
                        root.toastRequested("Resume position reset")
                    }
                }
                MenuRow {
                    visible: root.fromRecent && (root.targetKind === "video" || root.targetKind === "song")
                    iconName: "close"
                    label: "Remove from recent"
                    onHoveredChanged: if (hovered) root.playlistSubmenuOpen = false
                    onTriggered: {
                        var p = root.targetItem.path
                        root.closeMenu()
                        mediaLib.removeFromRecent(p)
                        root.toastRequested("Removed from recent")
                    }
                }
                MenuRow {
                    visible: root.targetKind === "video" || root.targetKind === "song"
                    iconName: "folder"
                    label: "Show in file manager"
                    onHoveredChanged: if (hovered) root.playlistSubmenuOpen = false
                    onTriggered: {
                        var p = root.targetItem.path
                        root.closeMenu()
                        mediaLib.revealInFileManager(p)
                    }
                }
                MenuRow {
                    visible: root.targetKind === "video" || root.targetKind === "song"
                    iconName: "copy"
                    label: "Copy file path"
                    onHoveredChanged: if (hovered) root.playlistSubmenuOpen = false
                    onTriggered: {
                        var p = root.targetItem.path
                        root.closeMenu()
                        mediaLib.copyTextToClipboard(p)
                        root.toastRequested("File path copied")
                    }
                }
                MenuRow {
                    visible: root.targetKind === "video" || root.targetKind === "song"
                    iconName: "info"
                    label: "Properties…"
                    onHoveredChanged: if (hovered) root.playlistSubmenuOpen = false
                    onTriggered: root.openProperties(root.targetItem)
                }

                MenuDivider { visible: root.targetKind === "video" || root.targetKind === "song" }

                MenuRow {
                    visible: root.targetKind === "video" || root.targetKind === "song"
                    iconName: "trash"
                    label: "Delete…"
                    destructive: true
                    onHoveredChanged: if (hovered) root.playlistSubmenuOpen = false
                    onTriggered: root.openDeleteDialog(root.targetKind, root.targetItem)
                }

                // -------------------------------------------------------------
                // ALBUM CONTEXT MENU ITEMS
                // -------------------------------------------------------------
                MenuRow {
                    visible: root.targetKind === "album"
                    iconName: "play"
                    label: "Play album"
                    onTriggered: {
                        var p = root.albumPaths()
                        root.closeMenu()
                        if (p.length > 0) root.playTracks(p, 0, false)
                    }
                }
                MenuRow {
                    visible: root.targetKind === "album"
                    iconName: "shuffle"
                    label: "Shuffle album"
                    onTriggered: {
                        var p = root.albumPaths()
                        root.closeMenu()
                        if (p.length > 0) root.shuffleTracks(p)
                    }
                }
                MenuRow {
                    visible: root.targetKind === "album"
                    iconName: "queue"
                    label: "Add album to queue"
                    onTriggered: {
                        var p = root.albumPaths()
                        root.closeMenu()
                        for (var i = 0; i < p.length; ++i) mpv.openFile(p[i], true, 0)
                        if (p.length > 0) root.toastRequested("Added album to queue")
                    }
                }
                MenuDivider { visible: root.targetKind === "album" }
                MenuRow {
                    visible: root.targetKind === "album"
                    iconName: "music"
                    label: "Open album"
                    onTriggered: {
                        var it = root.targetItem
                        root.closeMenu()
                        root.openAlbumRequested(it.album || "", it.artist || "", it.thumbUrl || "")
                    }
                }
                MenuRow {
                    visible: root.targetKind === "album" && (root.targetItem.artist || "").length > 0
                    iconName: "music"
                    label: "Go to artist"
                    onTriggered: {
                        var it = root.targetItem
                        root.closeMenu()
                        root.openArtistRequested(it.artist || "", it.thumbUrl || "")
                    }
                }

                // -------------------------------------------------------------
                // ARTIST CONTEXT MENU ITEMS
                // -------------------------------------------------------------
                MenuRow {
                    visible: root.targetKind === "artist"
                    iconName: "play"
                    label: "Play all songs"
                    onTriggered: {
                        var p = root.artistPaths()
                        root.closeMenu()
                        if (p.length > 0) root.playTracks(p, 0, false)
                    }
                }
                MenuRow {
                    visible: root.targetKind === "artist"
                    iconName: "shuffle"
                    label: "Shuffle songs"
                    onTriggered: {
                        var p = root.artistPaths()
                        root.closeMenu()
                        if (p.length > 0) root.shuffleTracks(p)
                    }
                }
                MenuRow {
                    visible: root.targetKind === "artist"
                    iconName: "queue"
                    label: "Add all to queue"
                    onTriggered: {
                        var p = root.artistPaths()
                        root.closeMenu()
                        for (var i = 0; i < p.length; ++i) mpv.openFile(p[i], true, 0)
                        if (p.length > 0) root.toastRequested("Added artist songs to queue")
                    }
                }
                MenuDivider { visible: root.targetKind === "artist" }
                MenuRow {
                    visible: root.targetKind === "artist"
                    iconName: "music"
                    label: "Open artist"
                    onTriggered: {
                        var it = root.targetItem
                        root.closeMenu()
                        root.openArtistRequested(it.artist || "", it.thumbUrl || "")
                    }
                }

                // -------------------------------------------------------------
                // VIDEO FOLDER CONTEXT MENU ITEMS
                // -------------------------------------------------------------
                MenuRow {
                    visible: root.targetKind === "folder"
                    iconName: "play"
                    label: "Play folder"
                    onTriggered: {
                        var p = root.folderPaths()
                        root.closeMenu()
                        if (p.length > 0) root.playTracks(p, 0, true)
                    }
                }
                MenuRow {
                    visible: root.targetKind === "folder"
                    iconName: "queue"
                    label: "Add folder to queue"
                    onTriggered: {
                        var p = root.folderPaths()
                        root.closeMenu()
                        for (var i = 0; i < p.length; ++i) mpv.openFile(p[i], true, 0)
                        if (p.length > 0) root.toastRequested("Added folder videos to queue")
                    }
                }
                MenuDivider { visible: root.targetKind === "folder" }
                MenuRow {
                    visible: root.targetKind === "folder"
                    iconName: "folder"
                    label: "Open folder"
                    onTriggered: {
                        var it = root.targetItem
                        root.closeMenu()
                        root.openFolderRequested(it.dirPath || "", it.name || "")
                    }
                }
                MenuRow {
                    visible: root.targetKind === "folder"
                    iconName: "folder"
                    label: "Show in file manager"
                    onTriggered: {
                        var dir = root.targetItem.dirPath || ""
                        root.closeMenu()
                        mediaLib.revealInFileManager(dir)
                    }
                }
            }
        }
    }

    // =========================================================================
    // LAYER 1B: "ADD TO PLAYLIST" SUBMENU (Auto-flips left if near right edge)
    // =========================================================================
    Item {
        id: submenuBox
        visible: root.opened && root.playlistSubmenuOpen
        width: 212
        height: subCol.implicitHeight + 12
        readonly property bool openLeft: (menuBox.x + menuBox.width + width + 14) > root.width
        x: openLeft ? Math.max(12, menuBox.x - width - 6) : (menuBox.x + menuBox.width + 6)
        y: Math.max(Theme.titleBarHeight + 6, Math.min(root.height - height - 12, root.playlistSubmenuY - 6))

        MultiEffect {
            anchors.fill: subShadowSrc
            source: subShadowSrc
            shadowEnabled: true
            shadowColor: Theme.isDark ? "#CC000000" : "#380F172A"
            shadowBlur: 0.85
            shadowHorizontalOffset: 0
            shadowVerticalOffset: 10
            shadowOpacity: Theme.isDark ? 0.80 : 0.36
        }

        Rectangle {
            id: subShadowSrc
            anchors.fill: parent
            radius: 13
            color: Theme.glassFillStrong
            visible: false
            layer.enabled: true
        }

        Rectangle {
            anchors.fill: parent
            radius: 13
            color: Theme.glassFillStrong
            border.width: 1
            border.color: Theme.glassRim

            ColumnLayout {
                id: subCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 6
                spacing: 2

                MenuRow {
                    iconName: "plus"
                    label: "New playlist…"
                    onTriggered: root.openNewPlaylistDialog(root.targetItem)
                }

                MenuDivider { visible: mediaLib.userPlaylists.length > 0 }

                Repeater {
                    model: mediaLib.userPlaylists
                    delegate: MenuRow {
                        iconName: "playlists"
                        label: modelData.name
                        onTriggered: {
                            var plId = modelData.id
                            var plName = modelData.name
                            var item = root.targetItem
                            root.closeMenu()
                            mediaLib.addToPlaylist(plId, item.path || "", item.title || "")
                            root.toastRequested("Added to \"" + plName + "\"")
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // LAYER 2: NEW PLAYLIST PROMPT
    // =========================================================================
    Item {
        anchors.fill: parent
        visible: root.newPlaylistOpen

        Rectangle {
            anchors.fill: parent
            radius: Theme.activeWindowRadius
            color: Theme.dialogBackdrop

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
                onPressed: (mouse) => { mouse.accepted = true }
                onClicked: (mouse) => { mouse.accepted = true }
                onWheel: (w) => { w.accepted = true }
            }
        }

        Rectangle {
            width: Math.min(parent.width - 48, 400)
            height: npCol.implicitHeight + 44
            anchors.centerIn: parent
            radius: 18
            color: Theme.glassFillStrong
            border.width: 1
            border.color: Theme.glassRim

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
                onWheel: (w) => { w.accepted = true }
            }

            ColumnLayout {
                id: npCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 22
                spacing: 14

                Text {
                    text: "New playlist"
                    color: Theme.ink
                    font.family: Theme.fontDisplay
                    font.pixelSize: 17
                    font.weight: Font.Bold
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 40
                    radius: 11
                    color: Theme.isDark ? "#12FFFFFF" : "#A0FFFFFF"
                    border.width: 1.5
                    border.color: newPlInput.activeFocus ? Theme.accent : Theme.capsuleBorder

                    HoverHandler { cursorShape: Qt.IBeamCursor }

                    TextInput {
                        id: newPlInput
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        verticalAlignment: TextInput.AlignVCenter
                        selectByMouse: true
                        color: Theme.ink
                        selectionColor: Theme.accent
                        selectedTextColor: Theme.onAccent
                        font.family: Theme.fontBody
                        font.pixelSize: 14
                        clip: true

                        HoverHandler { cursorShape: Qt.IBeamCursor }
                        onAccepted: root.submitNewPlaylist()
                        Keys.onEscapePressed: (e) => {
                            root.newPlaylistOpen = false
                            focus = false
                            e.accepted = true
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Playlist name..."
                            color: Theme.muted
                            font: newPlInput.font
                            visible: newPlInput.text.length === 0
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    Item { Layout.fillWidth: true }

                    DialogBtn {
                        label: "Cancel"
                        onClicked: { root.newPlaylistOpen = false; newPlInput.focus = false }
                    }
                    DialogBtn {
                        label: "Create & add"
                        primary: true
                        onClicked: root.submitNewPlaylist()
                    }
                }
            }
        }
    }

    // =========================================================================
    // LAYER 4: DELETE CONFIRMATION MODAL (Strict Modal — Move to Trash / Permanent)
    // =========================================================================
    Item {
        anchors.fill: parent
        visible: root.deleteConfirmOpen

        Rectangle {
            anchors.fill: parent
            radius: Theme.activeWindowRadius
            color: Theme.dialogBackdrop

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
                onPressed: (mouse) => { mouse.accepted = true }
                onClicked: (mouse) => { mouse.accepted = true }
                onWheel: (w) => { w.accepted = true }
            }
        }

        Rectangle {
            width: Math.min(parent.width - 48, 448)
            height: delCol.implicitHeight + 44
            anchors.centerIn: parent
            radius: 18
            color: Theme.glassFillStrong
            border.width: 1
            border.color: Theme.glassRim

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
                onWheel: (w) => { w.accepted = true }
            }

            ColumnLayout {
                id: delCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 22
                spacing: 16

                // Header with destructive trash badge + title + close
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    Rectangle {
                        Layout.preferredWidth: 38
                        Layout.preferredHeight: 38
                        radius: 19
                        color: Theme.isDark ? "#28EF4444" : "#1CEF4444"
                        border.width: 1
                        border.color: Theme.isDark ? "#44EF4444" : "#34DC2626"

                        IconGlyph {
                            anchors.centerIn: parent
                            name: "trash"
                            width: 18; height: 18
                            strokeWidth: 1.9
                            color: Theme.isDark ? "#FF6B6B" : "#DC2626"
                        }
                    }

                    Column {
                        Layout.fillWidth: true
                        spacing: 2
                        Text {
                            width: parent.width
                            text: root.deleteTargetKind === "song" ? "Delete song?" : "Delete video?"
                            color: Theme.ink
                            font.family: Theme.fontDisplay
                            font.pixelSize: 16
                            font.weight: Font.Bold
                        }
                        Text {
                            width: parent.width
                            text: root.deletePermanent
                                ? "This file will be permanently removed from disk and cannot be undone."
                                : "This file will be moved to Trash and removed from your library."
                            color: Theme.muted
                            font.family: Theme.fontBody
                            font.pixelSize: 12
                            wrapMode: Text.WordWrap
                        }
                    }

                    Rectangle {
                        Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 15
                        Layout.alignment: Qt.AlignTop
                        color: dClArea.containsMouse ? Theme.capsuleHover : "transparent"
                        IconGlyph { anchors.centerIn: parent; name: "close"; width: 13; height: 13; color: Theme.muted }
                        MouseArea {
                            id: dClArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: { root.deleteConfirmOpen = false; root.deleteError = "" }
                        }
                    }
                }

                // Target file card
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: delInfoCol.implicitHeight + 22
                    radius: 12
                    color: Theme.isDark ? "#0DFFFFFF" : "#A8FFFFFF"
                    border.width: 1
                    border.color: Theme.hairline

                    Column {
                        id: delInfoCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 11
                        spacing: 4

                        Text {
                            width: parent.width
                            text: root.deleteTargetItem.title || root.deleteTargetItem.fileName || "Untitled"
                            color: Theme.ink
                            font.family: Theme.fontBody
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        Text {
                            width: parent.width
                            visible: (root.deleteTargetItem.fileSizeText || "").length > 0 || (root.deleteTargetItem.fileExt || "").length > 0
                            text: {
                                var parts = []
                                if (root.deleteTargetItem.fileExt) parts.push(root.deleteTargetItem.fileExt)
                                if (root.deleteTargetItem.fileSizeText && root.deleteTargetItem.fileSizeText !== "—") parts.push(root.deleteTargetItem.fileSizeText)
                                if (root.deleteTargetItem.durationText) parts.push(root.deleteTargetItem.durationText)
                                return parts.join(" · ")
                            }
                            color: Theme.muted
                            font.family: Theme.fontBody
                            font.pixelSize: 11
                        }
                        Text {
                            width: parent.width
                            text: root.deleteTargetItem.path || ""
                            color: Theme.subtle
                            font.family: Theme.fontMono
                            font.pixelSize: 11
                            elide: Text.ElideMiddle
                        }
                    }
                }

                // Optional permanent delete toggle
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Rectangle {
                        Layout.preferredWidth: 38
                        Layout.preferredHeight: 22
                        radius: 11
                        color: root.deletePermanent ? "#EF4444" : (Theme.isDark ? "#28FFFFFF" : "#220F172A")
                        Behavior on color { ColorAnimation { duration: 140 } }

                        Rectangle {
                            width: 18; height: 18; radius: 9
                            y: 2
                            x: root.deletePermanent ? 18 : 2
                            color: "#FFFFFF"
                            Behavior on x { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                        }

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.deletePermanent = !root.deletePermanent
                                root.deleteError = ""
                            }
                        }
                    }

                    Text {
                        text: "Delete permanently (skip Trash)"
                        color: root.deletePermanent ? (Theme.isDark ? "#FF8080" : "#DC2626") : Theme.inkSoft
                        font.family: Theme.fontBody
                        font.pixelSize: 12
                        font.weight: root.deletePermanent ? Font.Medium : Font.Normal
                        Layout.fillWidth: true

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.deletePermanent = !root.deletePermanent
                                root.deleteError = ""
                            }
                        }
                    }
                }

                // Inline error message (if Trash / delete failed)
                Rectangle {
                    visible: root.deleteError.length > 0
                    Layout.fillWidth: true
                    Layout.preferredHeight: delErrLbl.implicitHeight + 16
                    radius: 10
                    color: Theme.isDark ? "#28EF4444" : "#18EF4444"
                    border.width: 1
                    border.color: Theme.isDark ? "#55EF4444" : "#44DC2626"

                    Text {
                        id: delErrLbl
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        text: root.deleteError
                        color: Theme.isDark ? "#FCA5A5" : "#B91C1C"
                        font.family: Theme.fontBody
                        font.pixelSize: 12
                        wrapMode: Text.WordWrap
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    Item { Layout.fillWidth: true }

                    DialogBtn {
                        label: "Cancel"
                        onClicked: { root.deleteConfirmOpen = false; root.deleteError = "" }
                    }
                    DialogBtn {
                        label: root.deletePermanent ? "Delete permanently" : "Move to Trash"
                        danger: true
                        onClicked: root.confirmDelete()
                    }
                }
            }
        }
    }

    // =========================================================================
    // REUSABLE MENU SUB-COMPONENTS
    // =========================================================================
    component MenuRow: Rectangle {
        id: mr
        property string iconName: ""
        property color iconTint: "transparent"
        property string label: ""
        property bool hasSubmenu: false
        property bool forceHighlight: false
        property bool destructive: false
        readonly property bool hovered: mrArea.containsMouse
        signal triggered()

        Layout.fillWidth: true
        Layout.preferredHeight: 34
        radius: 8
        color: (hovered || forceHighlight)
            ? (destructive ? "#DC2626" : Theme.accent)
            : "transparent"
        Behavior on color { ColorAnimation { duration: 80 } }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            spacing: 10

            IconGlyph {
                visible: mr.iconName.length > 0
                name: mr.iconName
                width: 15; height: 15
                strokeWidth: 1.85
                color: (mr.hovered || mr.forceHighlight)
                    ? (mr.destructive ? "#FFFFFF" : Theme.onAccent)
                    : (mr.destructive
                        ? (Theme.isDark ? "#FF6B6B" : "#DC2626")
                        : (mr.iconTint.a > 0.01 ? mr.iconTint : Theme.inkSoft))
            }

            Text {
                text: mr.label
                color: (mr.hovered || mr.forceHighlight)
                    ? (mr.destructive ? "#FFFFFF" : Theme.onAccent)
                    : (mr.destructive ? (Theme.isDark ? "#FF6B6B" : "#DC2626") : Theme.ink)
                font.family: Theme.fontBody
                font.pixelSize: 13
                font.weight: (mr.hovered || mr.forceHighlight) ? Font.Medium : Font.Normal
                elide: Text.ElideRight
                Layout.fillWidth: true
            }

            IconGlyph {
                visible: mr.hasSubmenu
                name: "chevron-right"
                width: 12; height: 12
                strokeWidth: 2.0
                color: (mr.hovered || mr.forceHighlight) ? Theme.onAccent : Theme.muted
            }
        }

        MouseArea {
            id: mrArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: mr.triggered()
        }
    }

    component MenuDivider: Rectangle {
        Layout.fillWidth: true
        Layout.leftMargin: 8
        Layout.rightMargin: 8
        Layout.topMargin: 3
        Layout.bottomMargin: 3
        height: 1
        color: Theme.hairline
    }

    component DialogBtn: Rectangle {
        property string label: ""
        property bool primary: false
        property bool danger: false
        signal clicked()

        Layout.preferredWidth: dbLbl.implicitWidth + 28
        Layout.preferredHeight: 34
        radius: 17
        color: danger
            ? (dbArea.pressed ? "#B91C1C" : (dbArea.containsMouse ? "#DC2626" : "#EF4444"))
            : (primary
                ? (dbArea.containsMouse ? Theme.accentHover : Theme.accent)
                : (dbArea.pressed ? Theme.capsulePressed : (dbArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg)))
        border.width: 1
        border.color: (primary || danger) ? "#2CFFFFFF" : Theme.capsuleBorder
        scale: dbArea.pressed ? 0.96 : 1.0
        Behavior on color { ColorAnimation { duration: 100 } }
        Behavior on scale { NumberAnimation { duration: 85 } }

        Text {
            id: dbLbl
            anchors.centerIn: parent
            text: parent.label
            color: parent.danger ? "#FFFFFF" : (parent.primary ? Theme.onAccent : Theme.ink)
            font.family: Theme.fontBody
            font.pixelSize: 13
            font.weight: Font.Medium
        }

        MouseArea {
            id: dbArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: parent.clicked()
        }
    }
}
