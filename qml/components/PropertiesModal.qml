import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts

// Comprehensive Tabbed File Properties & Lossless Metadata Editor Modal
// Tabs: General (Full File Manager info + Rayhum Activity) | Details (Codecs/Streams/Chapters/Tags) | Edit (Editable fields only)
Item {
    id: root
    anchors.fill: parent
    visible: openProgress > 0.005

    property bool opened: false
    property real openProgress: opened ? 1.0 : 0.0
    Behavior on openProgress { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

    property string currentPath: ""
    property var props: ({})
    property string activeTab: "general" // "general" | "details" | "edit"
    property int tabSlideDir: 1
    property bool loadingDetails: false
    property bool saving: false
    property string saveError: ""
    property bool userTouchedEdit: false

    // Editable draft fields (initialized from props)
    property string draftBaseName: ""
    property string draftTitle: ""
    property string draftArtist: ""
    property string draftAlbum: ""
    property string draftAlbumArtist: ""
    property string draftGenre: ""
    property string draftDate: ""
    property string draftTrack: ""
    property string draftDisc: ""
    property string draftComposer: ""
    property string draftComment: ""

    // Editable permission drafts (POSIX owner only)
    property bool draftOwnerWrite: true
    property bool draftGroupRead: true
    property bool draftGroupWrite: false
    property bool draftOtherRead: true
    property bool draftOtherWrite: false

    signal toastRequested(string message)
    signal fileUpdated(string oldPath, string newPath, string title, string artist, string album)

    readonly property bool isMusic: (props.kind || "") === "music"
    readonly property bool fileExists: props.exists === true
    readonly property bool isOwner: props.isOwner === true
    readonly property bool effectiveWritable: isOwner ? draftOwnerWrite : (props.isWritable === true)
    readonly property bool canEditTagsNow: fileExists && effectiveWritable && (props.supportsTagEdit === true)

    readonly property bool isLikedLive: (isMusic && currentPath.length > 0 && mediaLib.statsRevision >= 0)
        ? mediaLib.isLiked(currentPath) : (props.liked === true)

    readonly property bool renameDirty: draftBaseName.trim() !== (props.baseName || "")
    readonly property bool permsDirty: isOwner && (
        draftOwnerWrite !== (props.ownerWrite === true)
        || draftGroupRead !== (props.groupRead === true)
        || draftGroupWrite !== (props.groupWrite === true)
        || draftOtherRead !== (props.otherRead === true)
        || draftOtherWrite !== (props.otherWrite === true)
    )
    readonly property bool tagsDirty: {
        if (draftTitle.trim() !== (props.tagTitle || "")) return true
        if (draftArtist.trim() !== (props.tagArtist || "")) return true
        if (draftAlbum.trim() !== (props.tagAlbum || "")) return true
        if (draftGenre.trim() !== (props.tagGenre || "")) return true
        if (draftDate.trim() !== (props.tagDate || "")) return true
        if (draftComment.trim() !== (props.tagComment || "")) return true
        if (isMusic) {
            if (draftAlbumArtist.trim() !== (props.tagAlbumArtist || "")) return true
            if (draftTrack.trim() !== (props.tagTrack || "")) return true
            if (draftDisc.trim() !== (props.tagDisc || "")) return true
            if (draftComposer.trim() !== (props.tagComposer || "")) return true
        }
        return false
    }
    readonly property bool hasUnsavedChanges: fileExists && (renameDirty || tagsDirty || permsDirty)

    readonly property string draftPermSymbolic: {
        var s = (props.isSymlink === true) ? "l" : "-"
        s += (props.ownerRead !== false) ? "r" : "-"
        s += draftOwnerWrite ? "w" : "-"
        s += (props.ownerExec === true) ? "x" : "-"
        s += draftGroupRead ? "r" : "-"
        s += draftGroupWrite ? "w" : "-"
        s += (props.groupExec === true) ? "x" : "-"
        s += draftOtherRead ? "r" : "-"
        s += draftOtherWrite ? "w" : "-"
        s += (props.otherExec === true) ? "x" : "-"
        return s
    }

    readonly property string draftPermOctal: {
        var u = ((props.ownerRead !== false) ? 4 : 0) + (draftOwnerWrite ? 2 : 0) + ((props.ownerExec === true) ? 1 : 0)
        var g = (draftGroupRead ? 4 : 0) + (draftGroupWrite ? 2 : 0) + ((props.groupExec === true) ? 1 : 0)
        var o = (draftOtherRead ? 4 : 0) + (draftOtherWrite ? 2 : 0) + ((props.otherExec === true) ? 1 : 0)
        return "0" + u + g + o
    }

    function tabOrder(id) {
        if (id === "details") return 1
        if (id === "edit") return 2
        return 0
    }

    function switchTab(nextTab) {
        if (nextTab === activeTab) return
        tabSlideDir = tabOrder(nextTab) >= tabOrder(activeTab) ? 1 : -1
        activeTab = nextTab
        bodyScroll.contentY = 0
        tabSwitchAnim.restart()
    }

    function syncDraftsFromProps(p) {
        draftBaseName = p.baseName || ""
        draftTitle = p.tagTitle || ""
        draftArtist = p.tagArtist || ""
        draftAlbum = p.tagAlbum || ""
        draftAlbumArtist = p.tagAlbumArtist || ""
        draftGenre = p.tagGenre || ""
        draftDate = p.tagDate || ""
        draftTrack = p.tagTrack || ""
        draftDisc = p.tagDisc || ""
        draftComposer = p.tagComposer || ""
        draftComment = p.tagComment || ""
        draftOwnerWrite = p.ownerWrite === true
        draftGroupRead = p.groupRead === true
        draftGroupWrite = p.groupWrite === true
        draftOtherRead = p.otherRead === true
        draftOtherWrite = p.otherWrite === true
        userTouchedEdit = false
        saveError = ""
    }

    function openFor(itemOrPath) {
        var path = (typeof itemOrPath === "string") ? itemOrPath : ((itemOrPath && itemOrPath.path) ? itemOrPath.path : "")
        if (!path || path.length === 0) return

        currentPath = path
        activeTab = "general"
        saving = false
        saveError = ""
        userTouchedEdit = false
        loadingDetails = true

        var quick = mediaLib.quickFileProperties(path)
        props = quick
        syncDraftsFromProps(quick)
        bodyScroll.contentY = 0
        opened = true

        mediaLib.requestFullProperties(path)
    }

    function close() {
        if (saving) return
        opened = false
        saveError = ""
        windowHelper.clearTextFocus()
    }

    function handleEscape() {
        if (!opened) return false
        if (!saving) close()
        return true
    }

    function saveChanges() {
        if (saving || !hasUnsavedChanges) return
        saveError = ""

        var cleanBase = draftBaseName.trim()
        if (cleanBase.length === 0) {
            saveError = "File name cannot be empty."
            if (activeTab !== "edit") switchTab("edit")
            return
        }
        if (cleanBase.indexOf("/") >= 0 || cleanBase.indexOf("\\") >= 0 || cleanBase === "." || cleanBase === "..") {
            saveError = "File name cannot contain slashes or be '.' / '..'."
            if (activeTab !== "edit") switchTab("edit")
            return
        }

        // Send only changed tag keys so untouched container tags stay 100% intact
        var changedTags = {}
        function checkTag(key, draftVal, origVal) {
            var dv = (draftVal || "").trim()
            var ov = (origVal || "").trim()
            if (dv !== ov) changedTags[key] = dv
        }
        checkTag("title", draftTitle, props.tagTitle)
        checkTag("artist", draftArtist, props.tagArtist)
        checkTag("album", draftAlbum, props.tagAlbum)
        checkTag("genre", draftGenre, props.tagGenre)
        checkTag("date", draftDate, props.tagDate)
        checkTag("comment", draftComment, props.tagComment)
        if (isMusic) {
            checkTag("album_artist", draftAlbumArtist, props.tagAlbumArtist)
            checkTag("track", draftTrack, props.tagTrack)
            checkTag("disc", draftDisc, props.tagDisc)
            checkTag("composer", draftComposer, props.tagComposer)
        }

        var anyTagChange = Object.keys(changedTags).length > 0
        saving = true
        windowHelper.clearTextFocus()

        mediaLib.saveFileProperties(currentPath, {
            baseName: cleanBase,
            tagsChanged: anyTagChange,
            tags: changedTags,
            permissionsChanged: permsDirty,
            ownerWrite: draftOwnerWrite,
            groupRead: draftGroupRead,
            groupWrite: draftGroupWrite,
            otherRead: draftOtherRead,
            otherWrite: draftOtherWrite
        })
    }

    Connections {
        target: mediaLib

        function onFullPropertiesReady(path, fullProps) {
            if (!root.opened || path !== root.currentPath) return
            root.props = fullProps
            root.loadingDetails = false
            if (!root.userTouchedEdit) {
                root.syncDraftsFromProps(fullProps)
            }
        }

        function onFilePropertiesSaved(res) {
            if (!root.opened) return
            if (res.oldPath && res.oldPath !== root.currentPath && res.newPath !== root.currentPath) return
            root.saving = false

            if (!res.ok) {
                root.saveError = res.error || "Could not save changes."
                if (root.activeTab !== "edit") root.switchTab("edit")
                return
            }

            var newPath = res.newPath || root.currentPath
            root.currentPath = newPath
            if (res.properties) {
                root.props = res.properties
                root.syncDraftsFromProps(res.properties)
            }

            root.fileUpdated(res.oldPath || newPath, newPath, res.title || "", res.artist || "", res.album || "")

            var parts = []
            if (res.renamed) parts.push("renamed")
            if (res.tagsWritten) parts.push("metadata updated")
            if (res.permissionsUpdated) parts.push("permissions updated")
            root.toastRequested(parts.length > 0 ? ("Saved — " + parts.join(", ")) : "Properties saved")
        }
    }

    ParallelAnimation {
        id: tabSwitchAnim
        NumberAnimation {
            target: tabBodyContainer
            property: "opacity"
            from: 0.25
            to: 1.0
            duration: 170
            easing.type: Easing.OutCubic
        }
        NumberAnimation {
            target: tabShift
            property: "x"
            from: root.tabSlideDir * 16
            to: 0
            duration: 185
            easing.type: Easing.OutCubic
        }
    }

    // Strict modal backdrop (blocks hover, scroll, and click behind modal)
    Rectangle {
        anchors.fill: parent
        radius: Theme.activeWindowRadius
        color: Theme.dialogBackdrop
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
            onPressed: (mouse) => { mouse.accepted = true }
            onClicked: (mouse) => {
                mouse.accepted = true
                if (!root.hasUnsavedChanges && !root.saving) {
                    root.close()
                }
            }
            onWheel: (w) => { w.accepted = true }
        }
    }

    // Centered Liquid Glass Properties Dialog
    Item {
        id: dialogFrame
        width: Math.min(parent.width - 44, 628)
        height: Math.min(parent.height - 52, 660)
        anchors.centerIn: parent
        opacity: root.openProgress
        scale: 0.96 + 0.04 * root.openProgress

        Shortcut {
            enabled: root.opened && root.hasUnsavedChanges && !root.saving
            sequences: [StandardKey.Save]
            onActivated: root.saveChanges()
        }

        MultiEffect {
            anchors.fill: shadowSource
            source: shadowSource
            shadowEnabled: true
            shadowColor: Theme.isDark ? "#D4000000" : "#440F172A"
            shadowBlur: 0.92
            shadowHorizontalOffset: 0
            shadowVerticalOffset: 16
            shadowOpacity: Theme.isDark ? 0.84 : 0.38
        }

        Rectangle {
            id: shadowSource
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
                anchors.leftMargin: 18
                anchors.rightMargin: 18
                anchors.topMargin: 1
                height: 1
                color: Theme.isDark ? "#2AFFFFFF" : "#EEFFFFFF"
                z: 5
            }

            // Swallow background pointer events inside modal
            HoverHandler { blocking: true }
            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.AllButtons
                onPressed: (m) => { m.accepted = true }
                onClicked: (m) => { m.accepted = true }
            }

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

                // =============================================================
                // HEADER: Artwork + Title + Quick Spec Badges + Close
                // =============================================================
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 92

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 22
                        anchors.rightMargin: 18
                        anchors.topMargin: 16
                        anchors.bottomMargin: 12
                        spacing: 14

                        // Rounded Thumbnail / Album Art
                        Item {
                            Layout.preferredWidth: root.isMusic ? 60 : 98
                            Layout.preferredHeight: 60

                            Rectangle {
                                id: headerThumbMask
                                anchors.fill: parent
                                radius: 11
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
                                    maskSource: headerThumbMask
                                    maskThresholdMin: 0.5
                                    maskSpreadAtMin: 1.0
                                }
                                Rectangle { anchors.fill: parent; color: Theme.panelActive }
                                Image {
                                    anchors.fill: parent
                                    source: root.props.thumbUrl || ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    smooth: true
                                    mipmap: true
                                }
                                IconGlyph {
                                    visible: !(root.props.thumbUrl && root.props.thumbUrl.length > 0)
                                    anchors.centerIn: parent
                                    name: root.isMusic ? "music" : "videos"
                                    duotone: true
                                    width: 24; height: 24
                                    color: Theme.muted
                                }
                            }
                            Rectangle {
                                anchors.fill: parent
                                radius: 11
                                color: "transparent"
                                border.width: 1
                                border.color: Theme.isDark ? "#24FFFFFF" : "#66FFFFFF"
                            }
                        }

                        // Title, Subtitle, Quick Chips
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4

                            Text {
                                text: root.props.title || root.props.fileName || "Properties"
                                color: Theme.ink
                                font.family: Theme.fontDisplay
                                font.pixelSize: 16
                                font.weight: Font.Bold
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            Text {
                                text: root.isMusic
                                    ? ((root.props.artist || "Unknown artist") + (root.props.album ? ("  ·  " + root.props.album) : ""))
                                    : (root.props.folderName || root.props.dirPath || "")
                                color: Theme.muted
                                font.family: Theme.fontBody
                                font.pixelSize: 12
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6

                                SpecPill {
                                    visible: (root.props.fileExt || "").length > 0
                                    text: root.props.fileExt || ""
                                    accented: true
                                }
                                SpecPill {
                                    visible: !root.isMusic && (root.props.resolutionText || "").length > 0
                                    text: root.props.resolutionText || ""
                                }
                                SpecPill {
                                    visible: !!(root.isMusic && root.props.audioStreams && root.props.audioStreams.length > 0)
                                    text: {
                                        var a = (root.props.audioStreams && root.props.audioStreams.length > 0) ? root.props.audioStreams[0] : null
                                        if (!a) return ""
                                        var p = []
                                        if (a.sampleRate) p.push(a.sampleRate)
                                        if (a.bitDepth) p.push(a.bitDepth)
                                        else if (a.bitrate) p.push(a.bitrate)
                                        return p.join(" · ")
                                    }
                                }
                                SpecPill {
                                    visible: (root.props.durationText || "").length > 0
                                    text: root.props.durationText || ""
                                }
                                SpecPill {
                                    visible: (root.props.fileSizeText || "").length > 0 && root.props.fileSizeText !== "—"
                                    text: root.props.fileSizeText || ""
                                }

                                Item { Layout.fillWidth: true }
                            }
                        }

                        // Close button
                        Rectangle {
                            Layout.preferredWidth: 32; Layout.preferredHeight: 32; radius: 16
                            Layout.alignment: Qt.AlignTop
                            color: closeArea.pressed ? Theme.capsulePressed : (closeArea.containsMouse ? Theme.capsuleHover : "transparent")
                            opacity: root.saving ? 0.35 : 1.0
                            IconGlyph { anchors.centerIn: parent; name: "close"; width: 13; height: 13; color: Theme.muted }
                            MouseArea {
                                id: closeArea
                                anchors.fill: parent
                                hoverEnabled: true
                                enabled: !root.saving
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.close()
                            }
                        }
                    }
                }

                // =============================================================
                // TAB BAR: General | Details | Edit + Unsaved Indicator
                // =============================================================
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 46

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 22
                        anchors.rightMargin: 22
                        spacing: 12

                        SegmentedTabs {
                            currentId: root.activeTab
                            tabs: [
                                { id: "general", label: "General" },
                                { id: "details", label: "Details" },
                                { id: "edit", label: "Edit" }
                            ]
                            onSelected: (tabId) => root.switchTab(tabId)
                        }

                        Item { Layout.fillWidth: true }

                        // Subtle loading indicator while ffprobe finishes
                        Text {
                            visible: root.loadingDetails
                            text: "Inspecting…"
                            color: Theme.muted
                            font.family: Theme.fontBody
                            font.pixelSize: 11
                            font.weight: Font.Medium
                        }

                        // Unsaved changes indicator pill
                        Rectangle {
                            visible: root.hasUnsavedChanges && !root.saving
                            Layout.preferredWidth: unsavedRow.implicitWidth + 16
                            Layout.preferredHeight: 24
                            radius: 12
                            color: Theme.accentMuted
                            border.width: 1
                            border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.38)

                            RowLayout {
                                id: unsavedRow
                                anchors.centerIn: parent
                                spacing: 6
                                Rectangle { width: 6; height: 6; radius: 3; color: Theme.accent }
                                Text {
                                    text: "Unsaved changes"
                                    color: Theme.ink
                                    font.family: Theme.fontBody
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                }
                            }
                        }
                    }

                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: 1
                        color: Theme.hairline
                    }
                }

                // =============================================================
                // SCROLLABLE TAB BODY
                // =============================================================
                SmoothScrollView {
                    id: bodyScroll
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    floatingPlayerPadding: false
                    contentWidth: width
                    contentHeight: activeCol.implicitHeight + 32

                    Item {
                        id: tabBodyContainer
                        width: bodyScroll.width
                        implicitHeight: activeCol.implicitHeight
                        transform: Translate { id: tabShift; x: 0 }

                        ColumnLayout {
                            id: activeCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.leftMargin: 22
                            anchors.rightMargin: 22
                            anchors.topMargin: 16
                            spacing: 14

                            // =================================================
                            // TAB 1: GENERAL (File Manager Info + Activity)
                            // =================================================
                            ColumnLayout {
                                visible: root.activeTab === "general"
                                Layout.fillWidth: true
                                spacing: 14

                                SectionCard {
                                    title: "File"

                                    InfoRow { k: "File name"; v: root.props.fileName || "—"; mono: true; copyable: true }
                                    InfoRow {
                                        k: "Type"
                                        v: (root.props.mimeComment || "Unknown")
                                            + (root.props.mimeType ? ("  (" + root.props.mimeType + ")") : "")
                                    }
                                    InfoRow {
                                        visible: (root.props.formatLongName || "").length > 0
                                        k: "Container"
                                        v: root.props.formatLongName || ""
                                    }
                                    InfoRow {
                                        k: "Size"
                                        v: (root.props.fileSizeText || "—")
                                            + ((root.props.fileSize || 0) > 0 ? ("  (" + (root.props.exactBytesText || "") + ")") : "")
                                    }
                                    InfoRow {
                                        visible: (root.props.diskSizeBytes || 0) > 0
                                        k: "Size on disk"
                                        v: root.props.diskSizeText || "—"
                                    }
                                    InfoRow {
                                        k: "Location"
                                        v: root.props.dirPath || "—"
                                        mono: true
                                        copyable: true
                                    }
                                    InfoRow {
                                        visible: root.props.isSymlink === true
                                        k: "Symlink target"
                                        v: root.props.symlinkTarget || "—"
                                        mono: true
                                        copyable: true
                                    }
                                    InfoRow {
                                        visible: (root.props.storageSummary || "").length > 0 && root.props.storageSummary !== "—"
                                        k: "Volume"
                                        v: root.props.storageSummary || "—"
                                    }
                                }

                                SectionCard {
                                    title: "Dates"

                                    InfoRow { k: "Created"; v: root.props.createdText || "—" }
                                    InfoRow { k: "Modified"; v: root.props.modifiedText || "—" }
                                    InfoRow { k: "Accessed"; v: root.props.accessedText || "—" }
                                }

                                SectionCard {
                                    title: "Permissions & Ownership"

                                    InfoRow {
                                        k: "Owner"
                                        v: (root.props.owner || "—") + "  :  " + (root.props.group || "—")
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 12

                                        Text {
                                            text: "Mode"
                                            color: Theme.muted
                                            font.family: Theme.fontBody
                                            font.pixelSize: 12
                                            font.weight: Font.Medium
                                            Layout.preferredWidth: 112
                                        }
                                        Text {
                                            text: (root.props.permissionsSymbolic || "—")
                                                + (root.props.permissionsOctal ? ("  (" + root.props.permissionsOctal + ")") : "")
                                            color: Theme.ink
                                            font.family: Theme.fontMono
                                            font.pixelSize: 12
                                        }
                                        SpecPill {
                                            visible: root.props.isReadable === true
                                            text: "Readable"
                                        }
                                        SpecPill {
                                            visible: root.props.exists === true
                                            text: (root.props.isWritable === true) ? "Writable" : "Read-only"
                                            accented: root.props.isWritable === true
                                        }
                                        Item { Layout.fillWidth: true }
                                    }
                                    InfoRow {
                                        visible: (root.props.inode || 0) > 0
                                        k: "Filesystem"
                                        v: "Inode " + String(root.props.inode)
                                            + "  ·  " + String(root.props.hardLinks || 1)
                                            + ((root.props.hardLinks || 1) === 1 ? " hard link" : " hard links")
                                        mono: true
                                    }
                                }

                                SectionCard {
                                    title: "Rayhum Library"

                                    // Music activity rows
                                    InfoRow {
                                        visible: root.isMusic
                                        k: "Play count"
                                        v: String(root.props.playCount || 0)
                                    }
                                    RowLayout {
                                        visible: root.isMusic
                                        Layout.fillWidth: true
                                        spacing: 12

                                        Text {
                                            text: "Liked"
                                            color: Theme.muted
                                            font.family: Theme.fontBody
                                            font.pixelSize: 12
                                            font.weight: Font.Medium
                                            Layout.preferredWidth: 112
                                        }

                                        Rectangle {
                                            Layout.preferredWidth: likeToggleRow.implicitWidth + 18
                                            Layout.preferredHeight: 26
                                            radius: 13
                                            color: root.isLikedLive
                                                ? "#24FF3B5C"
                                                : (likeTogArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg)
                                            border.width: 1
                                            border.color: root.isLikedLive ? "#55FF3B5C" : Theme.capsuleBorder

                                            RowLayout {
                                                id: likeToggleRow
                                                anchors.centerIn: parent
                                                spacing: 6
                                                IconGlyph {
                                                    name: root.isLikedLive ? "heart-filled" : "heart"
                                                    width: 13; height: 13
                                                    color: root.isLikedLive ? "#FF3B5C" : Theme.muted
                                                }
                                                Text {
                                                    text: root.isLikedLive ? "In Liked Songs" : "Add to Liked Songs"
                                                    color: root.isLikedLive ? (Theme.isDark ? "#FF8DA1" : "#BE123C") : Theme.inkSoft
                                                    font.family: Theme.fontBody
                                                    font.pixelSize: 11
                                                    font.weight: Font.Medium
                                                }
                                            }
                                            MouseArea {
                                                id: likeTogArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    var likedNow = mediaLib.toggleLike(root.currentPath)
                                                    root.toastRequested(likedNow ? "Added to Liked Songs" : "Removed from Liked Songs")
                                                }
                                            }
                                        }
                                        Item { Layout.fillWidth: true }
                                    }

                                    // Video watch progress row
                                    RowLayout {
                                        visible: !root.isMusic
                                        Layout.fillWidth: true
                                        spacing: 12

                                        Text {
                                            text: "Watch progress"
                                            color: Theme.muted
                                            font.family: Theme.fontBody
                                            font.pixelSize: 12
                                            font.weight: Font.Medium
                                            Layout.preferredWidth: 112
                                        }
                                        Text {
                                            text: (root.props.progress || 0) > 0.01
                                                ? ((root.props.lastPositionText || "0:00") + " / " + (root.props.durationText || "—")
                                                   + "  (" + Math.round((root.props.progress || 0) * 100) + "%)")
                                                : "Not started"
                                            color: Theme.ink
                                            font.family: Theme.fontBody
                                            font.pixelSize: 12
                                        }
                                        Rectangle {
                                            visible: (root.props.progress || 0) > 0.01
                                            Layout.preferredWidth: 54
                                            Layout.preferredHeight: 22
                                            radius: 11
                                            color: rstProgArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg
                                            border.width: 1
                                            border.color: Theme.capsuleBorder
                                            Text {
                                                anchors.centerIn: parent
                                                text: "Reset"
                                                color: Theme.inkSoft
                                                font.family: Theme.fontBody
                                                font.pixelSize: 11
                                                font.weight: Font.Medium
                                            }
                                            MouseArea {
                                                id: rstProgArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    mediaLib.resetProgress(root.currentPath)
                                                    var copy = Object.assign({}, root.props)
                                                    copy.progress = 0
                                                    copy.lastPosition = 0
                                                    copy.lastPositionText = ""
                                                    root.props = copy
                                                    root.toastRequested("Watch progress reset")
                                                }
                                            }
                                        }
                                        Item { Layout.fillWidth: true }
                                    }

                                    InfoRow {
                                        k: root.isMusic ? "Last played" : "Last watched"
                                        v: root.props.lastPlayedText || "Never"
                                    }
                                }
                            }

                            // =================================================
                            // TAB 2: DETAILS (Deep Media / Stream Inspector)
                            // =================================================
                            ColumnLayout {
                                visible: root.activeTab === "details"
                                Layout.fillWidth: true
                                spacing: 14

                                SectionCard {
                                    title: "Container & Summary"

                                    InfoRow { k: "Format"; v: root.props.formatLongName || root.props.fileExt || "—" }
                                    InfoRow { k: "Duration"; v: root.props.durationExactText || root.props.durationText || "—"; mono: true }
                                    InfoRow {
                                        visible: (root.props.overallBitrateText || "").length > 0 && root.props.overallBitrateText !== "—"
                                        k: "Overall bitrate"
                                        v: root.props.overallBitrateText || "—"
                                    }
                                    InfoRow {
                                        visible: (root.props.streamSummary || "").length > 0 && root.props.streamSummary !== "—"
                                        k: "Streams"
                                        v: root.props.streamSummary || "—"
                                    }
                                    InfoRow {
                                        visible: (root.props.chapterCount || 0) > 0
                                        k: "Chapters"
                                        v: String(root.props.chapterCount) + ((root.props.chapterCount || 0) === 1 ? " chapter" : " chapters")
                                    }
                                    InfoRow {
                                        visible: (root.props.encoder || "").length > 0
                                        k: "Encoder"
                                        v: root.props.encoder || ""
                                    }
                                    InfoRow {
                                        visible: !!(root.props.coverArt && root.props.coverArt.present === true)
                                        k: "Cover art"
                                        v: (root.props.coverArt && root.props.coverArt.summary) ? root.props.coverArt.summary : ""
                                    }
                                }

                                // Video Streams
                                Repeater {
                                    model: root.props.videoStreams || []
                                    delegate: SectionCard {
                                        title: {
                                            var t = (root.props.videoStreams.length > 1)
                                                ? ("Video Stream #" + modelData.index)
                                                : "Video Stream"
                                            if (modelData.language) t += "  ·  " + modelData.language
                                            if (modelData.title) t += "  —  " + modelData.title
                                            return t
                                        }
                                        badgeText: modelData.isDefault ? "Default" : ""

                                        InfoRow { k: "Codec"; v: modelData.codec || "—" }
                                        InfoRow { visible: (modelData.resolution || "").length > 0; k: "Resolution"; v: modelData.resolution || "" }
                                        InfoRow { visible: (modelData.fps || "").length > 0; k: "Frame rate"; v: modelData.fps || "" }
                                        InfoRow { visible: (modelData.bitrate || "").length > 0; k: "Bitrate"; v: modelData.bitrate || "" }
                                        InfoRow { visible: (modelData.pixelFormat || "").length > 0; k: "Pixel format"; v: modelData.pixelFormat || ""; mono: true }
                                        InfoRow { visible: (modelData.color || "").length > 0; k: "Color & HDR"; v: modelData.color || "" }
                                        InfoRow {
                                            visible: (modelData.rotation || 0) !== 0
                                            k: "Rotation"
                                            v: String(modelData.rotation) + "°"
                                        }
                                    }
                                }

                                // Audio Streams
                                Repeater {
                                    model: root.props.audioStreams || []
                                    delegate: SectionCard {
                                        title: {
                                            var t = (root.props.audioStreams.length > 1)
                                                ? ("Audio Stream #" + modelData.index)
                                                : "Audio Stream"
                                            if (modelData.language) t += "  ·  " + modelData.language
                                            if (modelData.title) t += "  —  " + modelData.title
                                            return t
                                        }
                                        badgeText: modelData.isDefault ? "Default" : ""

                                        InfoRow { k: "Codec"; v: modelData.codec || "—" }
                                        InfoRow { visible: (modelData.bitrate || "").length > 0; k: "Bitrate"; v: modelData.bitrate || "" }
                                        InfoRow { visible: (modelData.sampleRate || "").length > 0; k: "Sample rate"; v: modelData.sampleRate || "" }
                                        InfoRow { visible: (modelData.bitDepth || "").length > 0; k: "Bit depth"; v: modelData.bitDepth || "" }
                                        InfoRow { visible: (modelData.channels || "").length > 0; k: "Channels"; v: modelData.channels || "" }
                                    }
                                }

                                // Subtitle Streams
                                SectionCard {
                                    visible: (root.props.subtitleStreams || []).length > 0
                                    title: "Subtitle Streams (" + (root.props.subtitleStreams ? root.props.subtitleStreams.length : 0) + ")"

                                    Repeater {
                                        model: root.props.subtitleStreams || []
                                        delegate: RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 10

                                            Text {
                                                text: "#" + modelData.index
                                                color: Theme.subtle
                                                font.family: Theme.fontMono
                                                font.pixelSize: 11
                                                Layout.preferredWidth: 26
                                            }
                                            Text {
                                                text: {
                                                    var p = []
                                                    if (modelData.language) p.push(modelData.language)
                                                    if (modelData.title) p.push(modelData.title)
                                                    return p.length > 0 ? p.join(" · ") : "Undetermined"
                                                }
                                                color: Theme.ink
                                                font.family: Theme.fontBody
                                                font.pixelSize: 12
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true
                                            }
                                            SpecPill { text: modelData.codec || "Subtitle" }
                                            SpecPill { visible: modelData.isDefault === true; text: "Default"; accented: true }
                                            SpecPill { visible: modelData.isForced === true; text: "Forced" }
                                        }
                                    }
                                }

                                // Chapters
                                SectionCard {
                                    visible: (root.props.chapters || []).length > 0
                                    title: "Chapters (" + (root.props.chapters ? root.props.chapters.length : 0) + ")"

                                    Repeater {
                                        model: root.props.chapters || []
                                        delegate: RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 10
                                            Text {
                                                text: modelData.startText || "0:00"
                                                color: Theme.muted
                                                font.family: Theme.fontMono
                                                font.pixelSize: 11
                                                Layout.preferredWidth: 58
                                            }
                                            Text {
                                                text: modelData.title || ("Chapter " + modelData.index)
                                                color: Theme.ink
                                                font.family: Theme.fontBody
                                                font.pixelSize: 12
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true
                                            }
                                        }
                                    }
                                }

                                // Additional Embedded Tags (read-only raw metadata)
                                SectionCard {
                                    visible: (root.props.extraTags || []).length > 0
                                    title: "Additional Embedded Tags"

                                    Repeater {
                                        model: root.props.extraTags || []
                                        delegate: InfoRow {
                                            k: modelData.key || ""
                                            v: modelData.value || ""
                                            keyWidth: 175
                                            mono: true
                                        }
                                    }
                                }
                            }

                            // =================================================
                            // TAB 3: EDIT (Editable Information Only!)
                            // =================================================
                            ColumnLayout {
                                visible: root.activeTab === "edit"
                                Layout.fillWidth: true
                                spacing: 14

                                // Inline error banner
                                Rectangle {
                                    visible: root.saveError.length > 0
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: errTxt.implicitHeight + 16
                                    radius: 11
                                    color: Theme.isDark ? "#28EF4444" : "#18EF4444"
                                    border.width: 1
                                    border.color: Theme.isDark ? "#55EF4444" : "#44DC2626"

                                    Text {
                                        id: errTxt
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 12
                                        text: root.saveError
                                        color: Theme.isDark ? "#FCA5A5" : "#B91C1C"
                                        font.family: Theme.fontBody
                                        font.pixelSize: 12
                                        wrapMode: Text.WordWrap
                                    }
                                }

                                // Format / read-only / large video advisory banner
                                Rectangle {
                                    visible: (root.props.tagEditNote || "").length > 0 && root.saveError.length === 0
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: noteTxt.implicitHeight + 16
                                    radius: 11
                                    color: Theme.isDark ? "#18FFFFFF" : "#80FFFFFF"
                                    border.width: 1
                                    border.color: Theme.hairlineStrong

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 12
                                        spacing: 8
                                        IconGlyph {
                                            name: "info"
                                            width: 14; height: 14
                                            color: Theme.accent
                                            Layout.alignment: Qt.AlignVCenter
                                        }
                                        Text {
                                            id: noteTxt
                                            text: root.props.tagEditNote || ""
                                            color: Theme.inkSoft
                                            font.family: Theme.fontBody
                                            font.pixelSize: 11
                                            wrapMode: Text.WordWrap
                                            Layout.fillWidth: true
                                        }
                                    }
                                }

                                // 1. Editable File Name (locked extension pill)
                                SectionCard {
                                    title: "File Name"

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8

                                        EditField {
                                            Layout.fillWidth: true
                                            label: "Name"
                                            placeholder: "File name"
                                            text: root.draftBaseName
                                            enabled: root.fileExists && root.effectiveWritable && !root.saving
                                            onTextEdited: (val) => {
                                                root.userTouchedEdit = true
                                                root.draftBaseName = val
                                                root.saveError = ""
                                            }
                                        }

                                        ColumnLayout {
                                            visible: (root.props.extension || "").length > 0
                                            spacing: 5
                                            Text {
                                                text: "Ext"
                                                color: Theme.muted
                                                font.family: Theme.fontBody
                                                font.pixelSize: 11
                                                font.weight: Font.Medium
                                            }
                                            Rectangle {
                                                Layout.preferredWidth: extLockLbl.implicitWidth + 20
                                                Layout.preferredHeight: 36
                                                radius: 10
                                                color: Theme.isDark ? "#0CFFFFFF" : "#64FFFFFF"
                                                border.width: 1
                                                border.color: Theme.hairline

                                                Text {
                                                    id: extLockLbl
                                                    anchors.centerIn: parent
                                                    text: "." + (root.props.extension || "")
                                                    color: Theme.muted
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 12
                                                    font.weight: Font.Medium
                                                }
                                            }
                                        }
                                    }
                                }

                                // 2. Editable Embedded Metadata Tags
                                SectionCard {
                                    title: root.isMusic ? "Song Metadata (Embedded Tags)" : "Video Metadata (Embedded Tags)"
                                    badgeText: root.canEditTagsNow ? "Lossless" : "Locked"

                                    EditField {
                                        Layout.fillWidth: true
                                        label: "Title"
                                        placeholder: root.isMusic ? "Track title" : "Video title"
                                        text: root.draftTitle
                                        enabled: root.canEditTagsNow && !root.saving
                                        onTextEdited: (val) => {
                                            root.userTouchedEdit = true
                                            root.draftTitle = val
                                            root.saveError = ""
                                        }
                                    }

                                    // Songs: Artist + Album
                                    RowLayout {
                                        visible: root.isMusic
                                        Layout.fillWidth: true
                                        spacing: 10

                                        EditField {
                                            Layout.fillWidth: true
                                            label: "Artist"
                                            placeholder: "Performing artist"
                                            text: root.draftArtist
                                            enabled: root.canEditTagsNow && !root.saving
                                            onTextEdited: (val) => { root.userTouchedEdit = true; root.draftArtist = val; root.saveError = "" }
                                        }
                                        EditField {
                                            Layout.fillWidth: true
                                            label: "Album"
                                            placeholder: "Album title"
                                            text: root.draftAlbum
                                            enabled: root.canEditTagsNow && !root.saving
                                            onTextEdited: (val) => { root.userTouchedEdit = true; root.draftAlbum = val; root.saveError = "" }
                                        }
                                    }

                                    // Songs: Album Artist + Genre
                                    RowLayout {
                                        visible: root.isMusic
                                        Layout.fillWidth: true
                                        spacing: 10

                                        EditField {
                                            Layout.fillWidth: true
                                            label: "Album artist"
                                            placeholder: "Album artist"
                                            text: root.draftAlbumArtist
                                            enabled: root.canEditTagsNow && !root.saving
                                            onTextEdited: (val) => { root.userTouchedEdit = true; root.draftAlbumArtist = val; root.saveError = "" }
                                        }
                                        EditField {
                                            Layout.fillWidth: true
                                            label: "Genre"
                                            placeholder: "Genre"
                                            text: root.draftGenre
                                            enabled: root.canEditTagsNow && !root.saving
                                            onTextEdited: (val) => { root.userTouchedEdit = true; root.draftGenre = val; root.saveError = "" }
                                        }
                                    }

                                    // Songs: Year + Track # + Disc #
                                    RowLayout {
                                        visible: root.isMusic
                                        Layout.fillWidth: true
                                        spacing: 10

                                        EditField {
                                            Layout.fillWidth: true
                                            label: "Year / Date"
                                            placeholder: "e.g. 2026"
                                            text: root.draftDate
                                            enabled: root.canEditTagsNow && !root.saving
                                            onTextEdited: (val) => { root.userTouchedEdit = true; root.draftDate = val; root.saveError = "" }
                                        }
                                        EditField {
                                            Layout.fillWidth: true
                                            label: "Track #"
                                            placeholder: "e.g. 1/12"
                                            text: root.draftTrack
                                            enabled: root.canEditTagsNow && !root.saving
                                            onTextEdited: (val) => { root.userTouchedEdit = true; root.draftTrack = val; root.saveError = "" }
                                        }
                                        EditField {
                                            Layout.fillWidth: true
                                            label: "Disc #"
                                            placeholder: "e.g. 1/1"
                                            text: root.draftDisc
                                            enabled: root.canEditTagsNow && !root.saving
                                            onTextEdited: (val) => { root.userTouchedEdit = true; root.draftDisc = val; root.saveError = "" }
                                        }
                                    }

                                    // Songs: Composer
                                    EditField {
                                        visible: root.isMusic
                                        Layout.fillWidth: true
                                        label: "Composer"
                                        placeholder: "Composer"
                                        text: root.draftComposer
                                        enabled: root.canEditTagsNow && !root.saving
                                        onTextEdited: (val) => { root.userTouchedEdit = true; root.draftComposer = val; root.saveError = "" }
                                    }

                                    // Videos: Year + Genre
                                    RowLayout {
                                        visible: !root.isMusic
                                        Layout.fillWidth: true
                                        spacing: 10

                                        EditField {
                                            Layout.fillWidth: true
                                            label: "Year / Date"
                                            placeholder: "e.g. 2026"
                                            text: root.draftDate
                                            enabled: root.canEditTagsNow && !root.saving
                                            onTextEdited: (val) => { root.userTouchedEdit = true; root.draftDate = val; root.saveError = "" }
                                        }
                                        EditField {
                                            Layout.fillWidth: true
                                            label: "Genre"
                                            placeholder: "e.g. Sci-Fi, Drama"
                                            text: root.draftGenre
                                            enabled: root.canEditTagsNow && !root.saving
                                            onTextEdited: (val) => { root.userTouchedEdit = true; root.draftGenre = val; root.saveError = "" }
                                        }
                                    }

                                    // Videos: Director/Artist + Series/Collection
                                    RowLayout {
                                        visible: !root.isMusic
                                        Layout.fillWidth: true
                                        spacing: 10

                                        EditField {
                                            Layout.fillWidth: true
                                            label: "Director / Creator"
                                            placeholder: "Director or author"
                                            text: root.draftArtist
                                            enabled: root.canEditTagsNow && !root.saving
                                            onTextEdited: (val) => { root.userTouchedEdit = true; root.draftArtist = val; root.saveError = "" }
                                        }
                                        EditField {
                                            Layout.fillWidth: true
                                            label: "Series / Collection"
                                            placeholder: "Show or collection name"
                                            text: root.draftAlbum
                                            enabled: root.canEditTagsNow && !root.saving
                                            onTextEdited: (val) => { root.userTouchedEdit = true; root.draftAlbum = val; root.saveError = "" }
                                        }
                                    }

                                    // Shared: Comment / Description
                                    EditField {
                                        Layout.fillWidth: true
                                        label: root.isMusic ? "Comment" : "Comment / Description"
                                        placeholder: root.isMusic ? "Notes or comments" : "Description or notes"
                                        text: root.draftComment
                                        enabled: root.canEditTagsNow && !root.saving
                                        onTextEdited: (val) => { root.userTouchedEdit = true; root.draftComment = val; root.saveError = "" }
                                    }
                                }

                                // 3. Editable File Permissions (Owner only, matching File Manager)
                                SectionCard {
                                    visible: root.isOwner && root.fileExists
                                    title: "Access Permissions"
                                    badgeText: root.draftPermSymbolic + "  (" + root.draftPermOctal + ")"

                                    PermRow {
                                        roleLabel: "Owner (" + (root.props.owner || "you") + ")"
                                        readChecked: true
                                        readLocked: true
                                        writeChecked: root.draftOwnerWrite
                                        writeEnabled: !root.saving
                                        onWriteToggled: { root.userTouchedEdit = true; root.draftOwnerWrite = !root.draftOwnerWrite; root.saveError = "" }
                                    }
                                    PermRow {
                                        roleLabel: "Group (" + (root.props.group || "group") + ")"
                                        readChecked: root.draftGroupRead
                                        readLocked: false
                                        readEnabled: !root.saving
                                        writeChecked: root.draftGroupWrite
                                        writeEnabled: !root.saving
                                        onReadToggled: { root.userTouchedEdit = true; root.draftGroupRead = !root.draftGroupRead; root.saveError = "" }
                                        onWriteToggled: { root.userTouchedEdit = true; root.draftGroupWrite = !root.draftGroupWrite; root.saveError = "" }
                                    }
                                    PermRow {
                                        roleLabel: "Others"
                                        readChecked: root.draftOtherRead
                                        readLocked: false
                                        readEnabled: !root.saving
                                        writeChecked: root.draftOtherWrite
                                        writeEnabled: !root.saving
                                        onReadToggled: { root.userTouchedEdit = true; root.draftOtherRead = !root.draftOtherRead; root.saveError = "" }
                                        onWriteToggled: { root.userTouchedEdit = true; root.draftOtherWrite = !root.draftOtherWrite; root.saveError = "" }
                                    }
                                }
                            }
                        }
                    }
                }

                // =============================================================
                // FOOTER BAR
                // =============================================================
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 62

                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        height: 1
                        color: Theme.hairline
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 22
                        anchors.rightMargin: 22
                        spacing: 10

                        ModalBtn {
                            label: root.activeTab === "details" ? "Copy details" : "Copy path"
                            enabled: !root.saving
                            onClicked: {
                                if (root.activeTab === "details" && root.props.technicalSummary) {
                                    mediaLib.copyTextToClipboard(root.props.technicalSummary)
                                    root.toastRequested("Technical details copied")
                                } else {
                                    mediaLib.copyTextToClipboard(root.currentPath)
                                    root.toastRequested("File path copied")
                                }
                            }
                        }

                        ModalBtn {
                            label: "Show in folder"
                            enabled: !root.saving && root.fileExists
                            onClicked: mediaLib.revealInFileManager(root.currentPath)
                        }

                        Item { Layout.fillWidth: true }

                        ModalBtn {
                            visible: root.hasUnsavedChanges
                            label: "Reset"
                            enabled: !root.saving
                            onClicked: root.syncDraftsFromProps(root.props)
                        }

                        ModalBtn {
                            visible: !root.hasUnsavedChanges && root.activeTab !== "edit" && root.fileExists
                            label: "Edit info"
                            enabled: !root.saving
                            onClicked: root.switchTab("edit")
                        }

                        ModalBtn {
                            visible: root.hasUnsavedChanges || root.saving
                            label: root.saving ? "Saving…" : "Save changes"
                            primary: true
                            enabled: !root.saving && root.hasUnsavedChanges
                            onClicked: root.saveChanges()
                        }

                        ModalBtn {
                            visible: !root.hasUnsavedChanges && !root.saving
                            label: "Done"
                            primary: true
                            onClicked: root.close()
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // SUB-COMPONENTS
    // =========================================================================
    component SpecPill: Rectangle {
        property string text: ""
        property bool accented: false
        visible: text.length > 0
        Layout.preferredWidth: spLbl.implicitWidth + 14
        Layout.preferredHeight: 20
        radius: 6
        color: accented
            ? Theme.accentMuted
            : (Theme.isDark ? "#14FFFFFF" : "#78FFFFFF")
        border.width: 1
        border.color: accented
            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.40)
            : Theme.hairline

        Text {
            id: spLbl
            anchors.centerIn: parent
            text: parent.text
            color: parent.accented ? Theme.ink : Theme.inkSoft
            font.family: Theme.fontBody
            font.pixelSize: 10
            font.weight: parent.accented ? Font.DemiBold : Font.Medium
        }
    }

    component SectionCard: Rectangle {
        id: sc
        property string title: ""
        property string badgeText: ""
        default property alias content: innerCol.data

        Layout.fillWidth: true
        Layout.preferredHeight: cardCol.implicitHeight + 24
        radius: 13
        color: Theme.isDark ? "#0DFFFFFF" : "#96FFFFFF"
        border.width: 1
        border.color: Theme.hairline

        ColumnLayout {
            id: cardCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 13
            spacing: 9

            RowLayout {
                visible: sc.title.length > 0
                Layout.fillWidth: true
                spacing: 8

                Text {
                    text: sc.title
                    color: Theme.inkSoft
                    font.family: Theme.fontDisplay
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    font.letterSpacing: 0.1
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                }

                Rectangle {
                    visible: sc.badgeText.length > 0
                    Layout.preferredWidth: scBadgeLbl.implicitWidth + 12
                    Layout.preferredHeight: 19
                    radius: 6
                    color: Theme.isDark ? "#14FFFFFF" : "#78FFFFFF"
                    border.width: 1
                    border.color: Theme.hairline
                    Text {
                        id: scBadgeLbl
                        anchors.centerIn: parent
                        text: sc.badgeText
                        color: Theme.muted
                        font.family: Theme.fontMono
                        font.pixelSize: 10
                        font.weight: Font.Medium
                    }
                }
            }

            ColumnLayout {
                id: innerCol
                Layout.fillWidth: true
                spacing: 7
            }
        }
    }

    component InfoRow: RowLayout {
        id: ir
        property string k: ""
        property string v: ""
        property bool mono: false
        property bool copyable: false
        property int keyWidth: 112

        Layout.fillWidth: true
        spacing: 12

        Text {
            text: ir.k
            color: Theme.muted
            font.family: Theme.fontBody
            font.pixelSize: 12
            font.weight: Font.Medium
            Layout.preferredWidth: ir.keyWidth
            Layout.alignment: Qt.AlignTop
            elide: Text.ElideRight
        }

        Text {
            text: ir.v
            color: Theme.ink
            font.family: ir.mono ? Theme.fontMono : Theme.fontBody
            font.pixelSize: ir.mono ? 11 : 12
            wrapMode: ir.mono ? Text.WrapAnywhere : Text.WordWrap
            Layout.fillWidth: true
        }

        Rectangle {
            visible: ir.copyable && ir.v.length > 0 && ir.v !== "—"
            Layout.preferredWidth: 24
            Layout.preferredHeight: 24
            Layout.alignment: Qt.AlignTop
            radius: 7
            color: cpArea.containsMouse ? Theme.capsuleHover : "transparent"

            IconGlyph {
                anchors.centerIn: parent
                name: "copy"
                width: 12; height: 12
                color: cpArea.containsMouse ? Theme.ink : Theme.muted
            }
            MouseArea {
                id: cpArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    mediaLib.copyTextToClipboard(ir.v)
                    root.toastRequested("Copied " + ir.k.toLowerCase())
                }
            }
        }
    }

    component EditField: ColumnLayout {
        id: ef
        property string label: ""
        property string placeholder: ""
        property string text: ""
        signal textEdited(string value)

        spacing: 5

        Text {
            text: ef.label
            color: Theme.muted
            font.family: Theme.fontBody
            font.pixelSize: 11
            font.weight: Font.Medium
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 36
            radius: 10
            color: ef.enabled
                ? (Theme.isDark ? "#12FFFFFF" : "#A6FFFFFF")
                : (Theme.isDark ? "#08FFFFFF" : "#44FFFFFF")
            border.width: efInput.activeFocus ? 1.5 : 1
            border.color: efInput.activeFocus ? Theme.accent : Theme.capsuleBorder
            opacity: ef.enabled ? 1.0 : 0.6

            HoverHandler { cursorShape: ef.enabled ? Qt.IBeamCursor : Qt.ForbiddenCursor }

            MouseArea {
                anchors.fill: parent
                enabled: ef.enabled
                cursorShape: Qt.IBeamCursor
                onPressed: (m) => {
                    efInput.forceActiveFocus()
                    m.accepted = false
                }
            }

            TextInput {
                id: efInput
                anchors.fill: parent
                anchors.leftMargin: 11
                anchors.rightMargin: 11
                verticalAlignment: TextInput.AlignVCenter
                selectByMouse: true
                clip: true
                readOnly: !ef.enabled
                text: ef.text
                color: Theme.ink
                selectionColor: Theme.accent
                selectedTextColor: Theme.onAccent
                font.family: Theme.fontBody
                font.pixelSize: 13

                HoverHandler { cursorShape: ef.enabled ? Qt.IBeamCursor : Qt.ForbiddenCursor }
                onTextEdited: ef.textEdited(text)
                Keys.onEscapePressed: (e) => {
                    focus = false
                    e.accepted = true
                }

                Connections {
                    target: ef
                    function onTextChanged() {
                        if (efInput.text !== ef.text) efInput.text = ef.text
                    }
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: ef.placeholder
                    color: Theme.subtle
                    font: efInput.font
                    visible: efInput.text.length === 0
                }
            }
        }
    }

    component PermRow: RowLayout {
        id: pr
        property string roleLabel: ""
        property bool readChecked: false
        property bool readLocked: false
        property bool readEnabled: true
        property bool writeChecked: false
        property bool writeEnabled: true
        signal readToggled()
        signal writeToggled()

        Layout.fillWidth: true
        spacing: 10

        Text {
            text: pr.roleLabel
            color: Theme.inkSoft
            font.family: Theme.fontBody
            font.pixelSize: 12
            font.weight: Font.Medium
            Layout.fillWidth: true
            elide: Text.ElideRight
        }

        PermChip {
            label: "Read"
            checked: pr.readChecked
            locked: pr.readLocked
            enabled: pr.readEnabled && !pr.readLocked
            onClicked: pr.readToggled()
        }

        PermChip {
            label: "Write"
            checked: pr.writeChecked
            locked: false
            enabled: pr.writeEnabled
            onClicked: pr.writeToggled()
        }
    }

    component PermChip: Rectangle {
        id: pc
        property string label: ""
        property bool checked: false
        property bool locked: false
        signal clicked()

        Layout.preferredWidth: 74
        Layout.preferredHeight: 28
        radius: 9
        color: pc.checked
            ? Theme.accentMuted
            : (pcArea.containsMouse && pc.enabled ? Theme.capsuleHover : Theme.capsuleBg)
        border.width: 1
        border.color: pc.checked
            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55)
            : Theme.capsuleBorder
        opacity: pc.locked ? 0.65 : 1.0
        Behavior on color { ColorAnimation { duration: 110 } }

        RowLayout {
            anchors.centerIn: parent
            spacing: 5
            Rectangle {
                width: 7; height: 7; radius: 3.5
                color: pc.checked ? Theme.accent : Theme.subtle
            }
            Text {
                text: pc.label
                color: pc.checked ? Theme.ink : Theme.muted
                font.family: Theme.fontBody
                font.pixelSize: 11
                font.weight: pc.checked ? Font.DemiBold : Font.Medium
            }
        }

        MouseArea {
            id: pcArea
            anchors.fill: parent
            hoverEnabled: true
            enabled: pc.enabled
            cursorShape: pc.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: pc.clicked()
        }
    }

    component ModalBtn: Rectangle {
        id: mb
        property string label: ""
        property bool primary: false
        signal clicked()

        Layout.preferredWidth: mbLbl.implicitWidth + 26
        Layout.preferredHeight: 34
        radius: 17
        color: primary
            ? (mbArea.containsMouse && mb.enabled ? Theme.accentHover : Theme.accent)
            : (mbArea.pressed && mb.enabled ? Theme.capsulePressed : (mbArea.containsMouse && mb.enabled ? Theme.capsuleHover : Theme.capsuleBg))
        border.width: 1
        border.color: primary ? "#2CFFFFFF" : Theme.capsuleBorder
        opacity: mb.enabled ? 1.0 : 0.45
        scale: (mbArea.pressed && mb.enabled) ? 0.96 : 1.0
        Behavior on color { ColorAnimation { duration: 100 } }
        Behavior on scale { NumberAnimation { duration: 85 } }

        Text {
            id: mbLbl
            anchors.centerIn: parent
            text: mb.label
            color: mb.primary ? Theme.onAccent : Theme.ink
            font.family: Theme.fontBody
            font.pixelSize: 13
            font.weight: mb.primary ? Font.DemiBold : Font.Medium
        }

        MouseArea {
            id: mbArea
            anchors.fill: parent
            hoverEnabled: true
            enabled: mb.enabled
            cursorShape: mb.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: mb.clicked()
        }
    }
}
