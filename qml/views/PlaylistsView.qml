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
    property int selectedPlaylistId: -1
    property string selectedPlaylistName: ""
    property var entries: []

    readonly property bool inDetailView: selectedPlaylistId !== -1
    readonly property bool isLikedPlaylist: selectedPlaylistId === mediaLib.likedSongsPlaylistId

    signal playTracks(var paths, int startIndex)
    signal importPlaylistRequested()
    signal addFilesToPlaylistRequested(int playlistId)

    function openPlaylist(id, name) {
        selectedPlaylistId = id
        selectedPlaylistName = name
        entries = mediaLib.getPlaylistEntries(id)
    }

    function refreshSelected() {
        if (!inDetailView) return
        entries = mediaLib.getPlaylistEntries(selectedPlaylistId)
        // If Liked Songs becomes empty (user unliked the last song), exit detail view so the playlist hides cleanly
        if (isLikedPlaylist && entries.length === 0) {
            selectedPlaylistId = -1
            selectedPlaylistName = ""
        }
    }

    function playAllShuffled() {
        if (root.entries.length === 0) return
        var paths = []
        for (var i = 0; i < root.entries.length; ++i) paths.push(root.entries[i].path)
        for (var j = paths.length - 1; j > 0; --j) {
            var k = Math.floor(Math.random() * (j + 1))
            var tmp = paths[j]; paths[j] = paths[k]; paths[k] = tmp
        }
        root.playTracks(paths, 0)
    }

    Connections {
        target: mediaLib
        function onPlaylistsChanged() { root.refreshSelected() }
    }

    ColumnLayout {
        id: mainCol
        width: root.width - Theme.pagePadding * 2
        x: Theme.pagePadding
        y: 22
        spacing: 22

        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            Text {
                text: "Playlists"
                color: Theme.ink
                font.family: Theme.fontDisplay
                font.pixelSize: 28
                font.weight: Font.Bold
                font.letterSpacing: -0.4
                Layout.fillWidth: true
            }

            Rectangle {
                Layout.preferredWidth: impRow.implicitWidth + 26
                Layout.preferredHeight: 34
                radius: 17
                color: impArea.pressed ? Theme.capsulePressed : (impArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg)
                border.width: 1; border.color: Theme.capsuleBorder
                scale: impArea.pressed ? 0.96 : 1.0
                Behavior on color { ColorAnimation { duration: 110 } }
                Behavior on scale { NumberAnimation { duration: 90 } }
                RowLayout {
                    id: impRow; anchors.centerIn: parent; spacing: 8
                    IconGlyph { name: "folder"; duotone: true; width: 15; height: 15; color: Theme.inkSoft }
                    Text { text: "Import M3U"; color: Theme.ink; font.family: Theme.fontBody; font.pixelSize: 13; font.weight: Font.Medium }
                }
                MouseArea { id: impArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.importPlaylistRequested() }
            }
        }

        // Inline New Playlist creator
        RowLayout {
            visible: !root.inDetailView
            Layout.fillWidth: true
            spacing: 10

            Rectangle {
                Layout.fillWidth: true
                Layout.maximumWidth: 360
                Layout.preferredHeight: 36
                radius: 11
                color: Theme.isDark ? "#12FFFFFF" : "#98FFFFFF"
                border.width: 1.5
                border.color: newPlInput.activeFocus ? Theme.accent : Theme.capsuleBorder

                HoverHandler { cursorShape: Qt.IBeamCursor }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.IBeamCursor
                    onPressed: {
                        newPlInput.forceActiveFocus()
                        newPlInput.cursorPosition = newPlInput.text.length
                    }
                }

                TextInput {
                    id: newPlInput
                    anchors.fill: parent
                    anchors.leftMargin: 12; anchors.rightMargin: 12
                    leftPadding: 1
                    rightPadding: 1
                    selectByMouse: true
                    clip: true
                    verticalAlignment: TextInput.AlignVCenter
                    color: Theme.ink
                    selectionColor: Theme.accent
                    selectedTextColor: Theme.onAccent
                    font.family: Theme.fontBody
                    font.pixelSize: 13

                    HoverHandler { cursorShape: Qt.IBeamCursor }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        x: 1
                        text: "New playlist name"
                        color: Theme.subtle
                        font: newPlInput.font
                        visible: newPlInput.text.length === 0
                    }
                    Keys.onReturnPressed: createNewPl()
                }
            }

            Rectangle {
                Layout.preferredWidth: 128
                Layout.preferredHeight: 36
                radius: 18
                color: newPlInput.text.trim().length > 0
                    ? (crArea.containsMouse ? Theme.accentHover : Theme.accent)
                    : Theme.panelActive
                border.width: newPlInput.text.trim().length > 0 ? 1 : 0
                border.color: "#2EFFFFFF"
                scale: crArea.pressed ? 0.96 : 1.0
                Behavior on color { ColorAnimation { duration: 110 } }
                Behavior on scale { NumberAnimation { duration: 90 } }
                Text {
                    anchors.centerIn: parent
                    text: "Create playlist"
                    color: newPlInput.text.trim().length > 0 ? Theme.onAccent : Theme.subtle
                    font.family: Theme.fontBody; font.pixelSize: 13; font.weight: Font.Medium
                }
                MouseArea { id: crArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: createNewPl() }
            }

            Item { Layout.fillWidth: true }
        }

        // Playlist detail view (supports both automatic Liked Songs and user playlists)
        ColumnLayout {
            visible: root.inDetailView
            Layout.fillWidth: true
            spacing: 14

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Rectangle {
                    Layout.preferredWidth: 32; Layout.preferredHeight: 32; radius: 16
                    color: pbArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg
                    border.width: 1; border.color: Theme.capsuleBorder
                    IconGlyph { anchors.centerIn: parent; name: "back"; width: 14; height: 14; color: Theme.ink }
                    MouseArea { id: pbArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.selectedPlaylistId = -1 }
                }

                // Distinctive heart emblem for automatic Liked Songs playlist
                Rectangle {
                    visible: root.isLikedPlaylist
                    Layout.preferredWidth: 32; Layout.preferredHeight: 32; radius: 10
                    color: "#26FF3B5C"
                    border.width: 1; border.color: "#44FF3B5C"
                    IconGlyph { anchors.centerIn: parent; name: "heart-filled"; width: 16; height: 16; color: "#FF3B5C" }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1
                    Text {
                        text: root.selectedPlaylistName
                        color: Theme.ink
                        font.family: Theme.fontDisplay
                        font.pixelSize: 20
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                    Text {
                        visible: root.isLikedPlaylist
                        text: root.entries.length === 1 ? "1 liked song  •  Auto-updated" : (root.entries.length + " liked songs  •  Auto-updated")
                        color: Theme.muted
                        font.family: Theme.fontBody
                        font.pixelSize: 12
                    }
                }

                Rectangle {
                    visible: root.entries.length > 0
                    Layout.preferredWidth: 98; Layout.preferredHeight: 34; radius: 17
                    color: paArea.containsMouse ? Theme.accentHover : Theme.accent
                    border.width: 1; border.color: "#2EFFFFFF"
                    scale: paArea.pressed ? 0.96 : 1.0
                    Behavior on color { ColorAnimation { duration: 110 } }
                    Behavior on scale { NumberAnimation { duration: 90 } }
                    RowLayout {
                        anchors.centerIn: parent; spacing: 6
                        IconGlyph { name: "play"; width: 13; height: 13; color: Theme.onAccent }
                        Text { text: "Play all"; color: Theme.onAccent; font.family: Theme.fontBody; font.pixelSize: 13; font.weight: Font.DemiBold }
                    }
                    MouseArea {
                        id: paArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            var paths = []
                            for (var i = 0; i < root.entries.length; ++i) paths.push(root.entries[i].path)
                            root.playTracks(paths, 0)
                        }
                    }
                }

                // Shuffle button (handy for Liked Songs and multi-item playlists)
                Rectangle {
                    visible: root.entries.length > 1
                    Layout.preferredWidth: 98; Layout.preferredHeight: 34; radius: 17
                    color: shfArea.pressed ? Theme.capsulePressed : (shfArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg)
                    border.width: 1; border.color: Theme.capsuleBorder
                    scale: shfArea.pressed ? 0.96 : 1.0
                    Behavior on color { ColorAnimation { duration: 110 } }
                    Behavior on scale { NumberAnimation { duration: 90 } }
                    RowLayout {
                        anchors.centerIn: parent; spacing: 6
                        IconGlyph { name: "shuffle"; width: 13; height: 13; color: Theme.inkSoft }
                        Text { text: "Shuffle"; color: Theme.ink; font.family: Theme.fontBody; font.pixelSize: 13; font.weight: Font.Medium }
                    }
                    MouseArea {
                        id: shfArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: root.playAllShuffled()
                    }
                }

                // Add files (user playlists only)
                Rectangle {
                    visible: !root.isLikedPlaylist
                    Layout.preferredWidth: 104; Layout.preferredHeight: 34; radius: 17
                    color: afpArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg
                    border.width: 1; border.color: Theme.capsuleBorder
                    Text { anchors.centerIn: parent; text: "Add files"; color: Theme.ink; font.family: Theme.fontBody; font.pixelSize: 13; font.weight: Font.Medium }
                    MouseArea { id: afpArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.addFilesToPlaylistRequested(root.selectedPlaylistId) }
                }

                // Delete playlist (user playlists only — Liked Songs cannot be deleted)
                Rectangle {
                    visible: !root.isLikedPlaylist
                    Layout.preferredWidth: 34; Layout.preferredHeight: 34; radius: 17
                    color: dpArea.containsMouse ? Theme.closeHover : Theme.capsuleBg
                    border.width: 1; border.color: dpArea.containsMouse ? Theme.closeHover : Theme.capsuleBorder
                    IconGlyph { anchors.centerIn: parent; name: "trash"; width: 14; height: 14; color: dpArea.containsMouse ? "#FFFFFF" : Theme.muted }
                    MouseArea {
                        id: dpArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            mediaLib.deletePlaylist(root.selectedPlaylistId)
                            root.selectedPlaylistId = -1
                        }
                    }
                }
            }

            Text {
                visible: root.entries.length === 0 && !root.isLikedPlaylist
                text: "No items in this playlist yet. Click Add files to populate it."
                color: Theme.muted; font.family: Theme.fontBody; font.pixelSize: 13
            }

            Repeater {
                model: root.entries
                delegate: Rectangle {
                    id: plRow
                    readonly property bool isCurrent: mpv.currentPath === modelData.path
                    Layout.fillWidth: true
                    Layout.preferredHeight: 54
                    radius: Theme.radiusControl
                    color: isCurrent
                        ? Theme.panelActive
                        : (peArea.containsMouse ? Theme.panelHover : Theme.panel)
                    border.width: 1; border.color: Theme.hairline
                    Behavior on color { ColorAnimation { duration: 110 } }

                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 12; spacing: 12

                        Item {
                            Layout.preferredWidth: 22; Layout.preferredHeight: 22
                            IconGlyph {
                                visible: plRow.isCurrent || peArea.containsMouse
                                anchors.centerIn: parent
                                name: (plRow.isCurrent && !mpv.paused) ? "pause" : "play"
                                width: 13; height: 13
                                color: plRow.isCurrent ? Theme.accent : Theme.ink
                            }
                            Text {
                                visible: !plRow.isCurrent && !peArea.containsMouse
                                anchors.centerIn: parent
                                text: String(index + 1)
                                color: Theme.subtle
                                font.family: Theme.fontMono
                                font.pixelSize: 12
                            }
                        }

                        // Crisp rounded album/video thumbnail
                        Item {
                            Layout.preferredWidth: 36; Layout.preferredHeight: 36

                            Rectangle {
                                id: plThumbMask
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
                                    maskSource: plThumbMask
                                    maskThresholdMin: 0.5
                                    maskSpreadAtMin: 1.0
                                }

                                Rectangle {
                                    anchors.fill: parent
                                    color: Theme.panelActive
                                }

                                Image {
                                    anchors.fill: parent
                                    source: modelData.thumbUrl || ""
                                    sourceSize.width: 128
                                    sourceSize.height: 128
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    smooth: true
                                    mipmap: true
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            Text {
                                text: modelData.title
                                color: plRow.isCurrent ? Theme.accent : Theme.ink
                                font.family: Theme.fontBody
                                font.pixelSize: 14
                                font.weight: plRow.isCurrent ? Font.DemiBold : Font.Medium
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Text {
                                visible: Boolean((modelData.artist && modelData.artist.length > 0) || (modelData.album && modelData.album.length > 0))
                                text: {
                                    var parts = []
                                    if (modelData.artist && modelData.artist.length > 0) parts.push(modelData.artist)
                                    if (modelData.album && modelData.album.length > 0) parts.push(modelData.album)
                                    return parts.join("  •  ")
                                }
                                color: Theme.muted
                                font.family: Theme.fontBody
                                font.pixelSize: 12
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }

                        // Play count on Liked Songs rows
                        Text {
                            visible: root.isLikedPlaylist && (modelData.playCount || 0) > 0
                            text: String(modelData.playCount)
                            color: Theme.subtle
                            font.family: Theme.fontMono
                            font.pixelSize: 12
                            horizontalAlignment: Text.AlignRight
                            Layout.preferredWidth: 36
                        }

                        // Interactive Heart (unlikes & removes from Liked Songs) OR Remove X (user playlists)
                        Rectangle {
                            visible: root.isLikedPlaylist
                            Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 15
                            color: plHeartMa.containsMouse ? Theme.panelActive : "transparent"
                            scale: plHeartMa.pressed ? 0.86 : (plHeartMa.containsMouse ? 1.08 : 1.0)
                            Behavior on scale { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }
                            IconGlyph { anchors.centerIn: parent; name: "heart-filled"; width: 15; height: 15; color: "#FF3B5C" }
                            MouseArea {
                                id: plHeartMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: (m) => { m.accepted = true; mediaLib.toggleLike(modelData.path) }
                            }
                        }

                        Text {
                            text: modelData.durationText
                            color: Theme.muted
                            font.family: Theme.fontMono
                            font.pixelSize: 12
                            horizontalAlignment: Text.AlignRight
                            Layout.preferredWidth: 44
                        }

                        Rectangle {
                            visible: !root.isLikedPlaylist
                            Layout.preferredWidth: 28; Layout.preferredHeight: 28; radius: Theme.radiusControl
                            color: preDel.containsMouse ? Theme.panelActive : "transparent"
                            IconGlyph { anchors.centerIn: parent; name: "close"; width: 12; height: 12; color: Theme.muted }
                            MouseArea {
                                id: preDel; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: (m) => { m.accepted = true; mediaLib.removeFromPlaylist(modelData.id) }
                            }
                        }
                    }

                    MouseArea {
                        id: peArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; z: -1
                        onClicked: {
                            var paths = []
                            for (var i = 0; i < root.entries.length; ++i) paths.push(root.entries[i].path)
                            root.playTracks(paths, index)
                        }
                    }
                }
            }
        }

        // Saved playlists grid (includes automatic Liked Songs card at index 0 whenever >= 1 liked song exists)
        Flow {
            visible: !root.inDetailView && mediaLib.savedPlaylists.length > 0
            Layout.fillWidth: true
            spacing: 16

            Repeater {
                model: (root.isActiveView && !root.inDetailView) ? mediaLib.savedPlaylists : []
                delegate: MediaCard {
                    readonly property int cols: Math.max(3, Math.floor((mainCol.width + 16) / 210))
                    width: Math.floor((mainCol.width - (cols - 1) * 16) / cols)
                    square: true
                    separatePlayButton: true
                    title: modelData.name
                    subtitle: modelData.isLiked
                        ? (modelData.count === 1 ? "1 liked song" : (modelData.count + " liked songs"))
                        : (modelData.count === 1 ? "1 item" : (modelData.count + " items"))
                    badge: String(modelData.count)
                    thumbSource: modelData.thumbUrl
                    onClicked: root.openPlaylist(modelData.id, modelData.name)
                    onPlayClicked: {
                        var items = mediaLib.getPlaylistEntries(modelData.id)
                        var paths = []
                        for (var i = 0; i < items.length; ++i) paths.push(items[i].path)
                        if (paths.length > 0) root.playTracks(paths, 0)
                    }
                }
            }
        }

        Rectangle {
            visible: !root.inDetailView && mediaLib.savedPlaylists.length === 0
            Layout.fillWidth: true
            Layout.preferredHeight: 160
            radius: Theme.radiusHero
            color: Theme.panel
            border.width: 1; border.color: Theme.hairline
            ColumnLayout {
                anchors.centerIn: parent; spacing: 8
                IconGlyph { Layout.alignment: Qt.AlignHCenter; name: "playlists"; duotone: true; width: 32; height: 32; color: Theme.muted }
                Text { Layout.alignment: Qt.AlignHCenter; text: "Create a playlist, import an M3U file, or like songs"; color: Theme.muted; font.family: Theme.fontBody; font.pixelSize: 14 }
            }
        }
    }

    function createNewPl() {
        const name = newPlInput.text.trim()
        if (name.length === 0) return
        const id = mediaLib.createPlaylist(name)
        newPlInput.text = ""
        if (id > 0) openPlaylist(id, name)
    }
}
