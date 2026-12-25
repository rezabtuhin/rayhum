import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts

// Native-feel macOS Liquid Glass File & Folder Picker Modal (replaces OS file/folder popups)
Item {
    id: root
    anchors.fill: parent
    visible: openProgress > 0.005

    property bool opened: false
    property real openProgress: opened ? 1.0 : 0.0
    Behavior on openProgress { NumberAnimation { duration: 155; easing.type: Easing.OutCubic } }

    // Picker configuration set by openBrowser(...)
    property string purpose: ""          // "open-media" | "append-queue" | "subtitle" | "import-m3u" | "playlist-files" | "add-folder"
    property string selectionMode: "files" // "folder" | "file" | "files"
    property string modalTitle: "Select files"
    property string modalSubtitle: ""
    property string confirmLabel: "Open"
    property string filterLabel: "Media files"

    // Selection state
    property var selectedPaths: []
    property string selectedFolderName: ""
    property int lastClickedIdx: -1
    property bool editingPath: false

    signal accepted(string purpose, var paths)

    readonly property bool isFolderMode: selectionMode === "folder"
    readonly property bool isMultiFile: selectionMode === "files"

    function openBrowser(opts) {
        purpose = (opts && opts.purpose) ? opts.purpose : "open-media"
        selectionMode = (opts && opts.mode) ? opts.mode : "files"
        modalTitle = (opts && opts.title) ? opts.title : "Open files"
        modalSubtitle = (opts && opts.subtitle) ? opts.subtitle : ""
        confirmLabel = (opts && opts.confirmLabel) ? opts.confirmLabel : "Open"
        var fMode = (opts && opts.filterMode) ? opts.filterMode : (selectionMode === "folder" ? "folders" : "media")
        if (fMode === "subtitles") filterLabel = "Subtitles"
        else if (fMode === "playlists") filterLabel = "Playlists"
        else if (fMode === "media") filterLabel = "Media files"
        else filterLabel = "All files"

        var startDir = (opts && opts.initialPath && opts.initialPath.length > 0) ? opts.initialPath : ""
        if (startDir.length === 0) {
            if (selectionMode === "folder") {
                startDir = appSettings.lastFolderBrowseDir
            } else {
                startDir = appSettings.lastFileBrowseDir
            }
        }
        if (startDir.length === 0) {
            startDir = fileBrowser.defaultDirFor((opts && opts.defaultHint) ? opts.defaultHint : "")
        }

        clearSelection()
        editingPath = false
        filterInput.text = ""
        fileBrowser.openIn(startDir, fMode)
        resetListScroll()
        opened = true
    }

    function close() {
        if (!opened) return
        opened = false
        editingPath = false
        pathInput.focus = false
        filterInput.focus = false
    }

    function handleEscape() {
        if (!opened) return false
        if (editingPath) {
            editingPath = false
            pathInput.focus = false
            return true
        }
        if (filterInput.text.length > 0) {
            filterInput.text = ""
            fileBrowser.searchText = ""
            filterInput.focus = false
            return true
        }
        close()
        return true
    }

    function clearSelection() {
        selectedPaths = []
        selectedFolderName = ""
        lastClickedIdx = -1
    }

    function isPathSelected(path) {
        return selectedPaths.indexOf(path) >= 0
    }

    function resetListScroll() {
        entryList.wheelAnimating = false
        entryList.momentumVel = 0
        entryList.contentY = 0
        entryList.wheelTargetY = 0
    }

    function navigateTo(dirPath) {
        editingPath = false
        pathInput.focus = false
        filterInput.text = ""
        clearSelection()
        fileBrowser.navigate(dirPath)
        resetListScroll()
    }

    function beginPathEdit() {
        pathInput.text = fileBrowser.currentPath
        editingPath = true
        Qt.callLater(function() {
            pathInput.forceActiveFocus()
            pathInput.selectAll()
        })
    }

    function submitPathEdit() {
        var target = pathInput.text.trim()
        editingPath = false
        pathInput.focus = false
        if (target.length > 0 && target !== fileBrowser.currentPath) {
            clearSelection()
            fileBrowser.navigate(target)
            resetListScroll()
        }
    }

    function toggleFileSelection(path, idx) {
        var copy = selectedPaths.slice()
        var pos = copy.indexOf(path)
        if (pos >= 0) copy.splice(pos, 1)
        else copy.push(path)
        selectedPaths = copy
        lastClickedIdx = idx
    }

    function handleRowClick(entry, idx, modifiers) {
        if (editingPath) {
            editingPath = false
            pathInput.focus = false
        }
        if (isFolderMode) {
            if (entry.isDir) {
                if (selectedPaths.length === 1 && selectedPaths[0] === entry.path) {
                    clearSelection()
                } else {
                    selectedPaths = [entry.path]
                    selectedFolderName = entry.name
                    lastClickedIdx = idx
                }
            }
            return
        }

        // File / Multi-file mode
        if (entry.isDir) {
            selectedPaths = []
            selectedFolderName = entry.name
            lastClickedIdx = idx
            return
        }

        if (!isMultiFile) {
            selectedPaths = [entry.path]
            selectedFolderName = ""
            lastClickedIdx = idx
            return
        }

        var ctrl = (modifiers & Qt.ControlModifier) !== 0 || (modifiers & Qt.MetaModifier) !== 0
        var shift = (modifiers & Qt.ShiftModifier) !== 0
        if (shift && lastClickedIdx >= 0) {
            var lo = Math.min(lastClickedIdx, idx)
            var hi = Math.max(lastClickedIdx, idx)
            var range = ctrl ? selectedPaths.slice() : []
            var list = fileBrowser.entries
            for (var i = lo; i <= hi && i < list.length; ++i) {
                if (!list[i].isDir && range.indexOf(list[i].path) < 0) {
                    range.push(list[i].path)
                }
            }
            selectedPaths = range
        } else if (ctrl) {
            toggleFileSelection(entry.path, idx)
        } else {
            selectedPaths = [entry.path]
            selectedFolderName = ""
            lastClickedIdx = idx
        }
    }

    function handleRowDoubleClick(entry) {
        if (entry.isDir) {
            navigateTo(entry.path)
            return
        }
        if (isFolderMode) return
        if (!isPathSelected(entry.path)) {
            selectedPaths = [entry.path]
        }
        confirmSelection()
    }

    readonly property bool canConfirm: {
        if (isFolderMode) {
            return fileBrowser.currentPath.length > 0 && fileBrowser.errorText.length === 0
        }
        return selectedPaths.length > 0
    }

    readonly property string effectiveConfirmText: {
        if (isFolderMode) {
            if (selectedPaths.length === 1 && selectedFolderName.length > 0) {
                var shortSub = selectedFolderName.length > 18 ? (selectedFolderName.slice(0, 17) + "…") : selectedFolderName
                return confirmLabel + " \"" + shortSub + "\""
            }
            var curName = fileBrowser.currentDirName
            var shortCur = curName.length > 18 ? (curName.slice(0, 17) + "…") : curName
            return confirmLabel + " \"" + shortCur + "\""
        }
        if (isMultiFile && selectedPaths.length > 1) {
            return confirmLabel + " (" + selectedPaths.length + ")"
        }
        return confirmLabel
    }

    function confirmSelection() {
        if (!canConfirm) return
        var result = []
        if (isFolderMode) {
            var chosenDir = (selectedPaths.length === 1) ? selectedPaths[0] : fileBrowser.currentPath
            appSettings.lastFolderBrowseDir = fileBrowser.currentPath
            result = [chosenDir]
        } else {
            appSettings.lastFileBrowseDir = fileBrowser.currentPath
            result = selectedPaths.slice()
        }
        var p = purpose
        close()
        root.accepted(p, result)
    }

    function iconForEntry(entry) {
        if (entry.isDir) return "folder"
        switch (entry.fileKind) {
        case "video":    return "videos"
        case "audio":    return "music"
        case "subtitle": return "subtitles"
        case "playlist": return "playlists"
        default:         return "file"
        }
    }

    function isDuotoneEntry(entry) {
        return entry.isDir || entry.fileKind === "video" || entry.fileKind === "audio" || entry.fileKind === "playlist"
    }

    function badgeTintFor(entry) {
        switch (entry.fileKind) {
        case "video":    return Theme.isDark ? "#82C8FF" : "#0284C7"
        case "audio":    return Theme.isDark ? "#C4A0FF" : "#7C3AED"
        case "subtitle": return Theme.isDark ? "#FFCD6E" : "#B45309"
        case "playlist": return Theme.isDark ? "#7EE8B8" : "#059669"
        default:         return Theme.muted
        }
    }

    // Backspace goes up a directory when no text input has focus
    Shortcut {
        sequence: "Backspace"
        enabled: root.opened && !pathInput.activeFocus && !filterInput.activeFocus
        onActivated: {
            if (fileBrowser.canGoUp) {
                root.clearSelection()
                fileBrowser.goUp()
                root.resetListScroll()
            }
        }
    }

    // Ctrl+L focuses editable path bar (standard Linux/macOS file browser shortcut)
    Shortcut {
        sequence: "Ctrl+L"
        enabled: root.opened
        onActivated: root.beginPathEdit()
    }

    // Ctrl+H toggles hidden files
    Shortcut {
        sequence: "Ctrl+H"
        enabled: root.opened
        onActivated: fileBrowser.showHidden = !fileBrowser.showHidden
    }

    // Ctrl+F focuses in-folder search filter
    Shortcut {
        sequence: "Ctrl+F"
        enabled: root.opened
        onActivated: filterInput.forceActiveFocus()
    }

    Connections {
        target: fileBrowser
        function onCurrentPathChanged() {
            // Auto-scroll breadcrumbs to the right so deepest folder is always visible
            Qt.callLater(function() {
                if (crumbFlick.contentWidth > crumbFlick.width) {
                    crumbFlick.contentX = crumbFlick.contentWidth - crumbFlick.width
                } else {
                    crumbFlick.contentX = 0
                }
            })
        }
    }

    // =========================================================================
    // STRICTLY BLOCKING DIMMED BACKDROP (Zero background hover/click/scroll leak)
    // =========================================================================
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
            onClicked: (mouse) => { mouse.accepted = true }
            onWheel: (wheel) => { wheel.accepted = true }
        }
    }

    // =========================================================================
    // CENTERED ELEVATED MACOS LIQUID GLASS FILE BROWSER SHELL
    // =========================================================================
    Item {
        id: browserBox
        width: Math.min(parent.width - 48, 920)
        height: Math.min(parent.height - 48, 636)
        anchors.centerIn: parent
        opacity: root.openProgress
        scale: 0.96 + 0.04 * root.openProgress

        // Deep diffused elevation shadow
        MultiEffect {
            anchors.fill: shadowSource
            source: shadowSource
            shadowEnabled: true
            shadowColor: Theme.isDark ? "#D8000000" : "#3E0F172A"
            shadowBlur: 0.95
            shadowHorizontalOffset: 0
            shadowVerticalOffset: 18
            shadowOpacity: Theme.isDark ? 0.85 : 0.45
        }

        Rectangle {
            id: shadowSource
            anchors.fill: parent
            radius: 18
            color: Theme.glassFillStrong
            visible: false
            layer.enabled: true
        }

        // Sibling anti-aliased rounded alpha mask
        Rectangle {
            id: browserMask
            anchors.fill: parent
            radius: 18
            color: "#FFFFFF"
            antialiasing: true
            visible: false
            layer.enabled: true
            layer.smooth: true
        }

        // Clipped Two-Pane Modal Surface
        Item {
            anchors.fill: parent
            layer.enabled: true
            layer.smooth: true
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: browserMask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1.0
            }

            // Swallow all hover, clicks & wheel inside the card so nothing escapes behind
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
                onPressed: {
                    if (pathInput.activeFocus) { root.editingPath = false; pathInput.focus = false }
                    if (filterInput.activeFocus) filterInput.focus = false
                }
            }

            RowLayout {
                anchors.fill: parent
                spacing: 0

                // =============================================================
                // LEFT PANE: PLACES, LIBRARY & DRIVES SIDEBAR
                // =============================================================
                Rectangle {
                    Layout.preferredWidth: 214
                    Layout.fillHeight: true

                    gradient: Gradient {
                        GradientStop { position: 0.0; color: Theme.isDark ? "#F418191D" : "#F6F1F3F8" }
                        GradientStop { position: 1.0; color: Theme.isDark ? "#F4121316" : "#F6E9ECF3" }
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 0

                        // Header label matching modal title style
                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 54

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 16
                                anchors.rightMargin: 14
                                spacing: 9

                                IconGlyph {
                                    name: root.isFolderMode ? "folder-plus" : "folder"
                                    duotone: true
                                    width: 17; height: 17
                                    color: Theme.accent
                                }

                                Text {
                                    text: root.isFolderMode ? "Folders" : "Browse"
                                    color: Theme.ink
                                    font.family: Theme.fontDisplay
                                    font.pixelSize: 14
                                    font.weight: Font.Bold
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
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

                        // Scrollable Places + Library + Drives list
                        SmoothScrollView {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            floatingPlayerPadding: false
                            contentWidth: width
                            contentHeight: sideCol.implicitHeight + 24

                            ColumnLayout {
                                id: sideCol
                                width: parent.width - 18
                                x: 9
                                y: 10
                                spacing: 2

                                // PLACES SECTION
                                SidebarHeading { label: "Places" }

                                Repeater {
                                    model: fileBrowser.places
                                    delegate: SidebarPlaceItem {
                                        label: modelData.name
                                        iconName: modelData.icon
                                        active: fileBrowser.currentPath === modelData.path
                                        onTriggered: root.navigateTo(modelData.path)
                                    }
                                }

                                // LIBRARY FOLDERS SECTION (when configured)
                                SidebarHeading {
                                    visible: mediaLib.libraryFolders.length > 0
                                    label: "Library"
                                    Layout.topMargin: 12
                                }

                                Repeater {
                                    model: mediaLib.libraryFolders
                                    delegate: SidebarPlaceItem {
                                        label: {
                                            var p = modelData.path || ""
                                            var parts = p.split("/")
                                            var last = parts.length > 0 ? parts[parts.length - 1] : p
                                            return last.length > 0 ? last : p
                                        }
                                        iconName: modelData.kind === "music" ? "music" : "videos"
                                        active: fileBrowser.currentPath === modelData.path
                                        onTriggered: root.navigateTo(modelData.path)
                                    }
                                }

                                // DRIVES / VOLUMES SECTION
                                SidebarHeading {
                                    visible: fileBrowser.drives.length > 0
                                    label: "Locations"
                                    Layout.topMargin: 12
                                }

                                Repeater {
                                    model: fileBrowser.drives
                                    delegate: SidebarPlaceItem {
                                        label: modelData.name
                                        subLabel: modelData.spaceText || ""
                                        iconName: modelData.icon || "drive"
                                        active: fileBrowser.currentPath === modelData.path
                                        onTriggered: root.navigateTo(modelData.path)
                                    }
                                }
                            }
                        }
                    }
                }

                // Crisp vertical glass seam
                Rectangle {
                    Layout.preferredWidth: 1
                    Layout.fillHeight: true
                    color: Theme.hairline
                }

                // =============================================================
                // RIGHT PANE: NAVIGATION BAR, SEARCH, FILE LIST & FOOTER
                // =============================================================
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    gradient: Gradient {
                        GradientStop { position: 0.0; color: Theme.isDark ? "#F41E2026" : "#F8FFFFFF" }
                        GradientStop { position: 1.0; color: Theme.isDark ? "#F4191B20" : "#F8F6F8FC" }
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 0

                        // -----------------------------------------------------
                        // ROW 1: NAVIGATION CONTROLS + BREADCRUMB / PATH BAR + CLOSE
                        // -----------------------------------------------------
                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 54

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 14
                                anchors.rightMargin: 14
                                spacing: 8

                                // Back / Forward / Up capsule group
                                Row {
                                    spacing: 4

                                    NavBtn {
                                        iconName: "back"
                                        enabledState: fileBrowser.canGoBack
                                        tip: "Back"
                                        onClicked: {
                                            root.clearSelection()
                                            fileBrowser.goBack()
                                            root.resetListScroll()
                                        }
                                    }
                                    NavBtn {
                                        iconName: "chevron-right"
                                        enabledState: fileBrowser.canGoForward
                                        tip: "Forward"
                                        onClicked: {
                                            root.clearSelection()
                                            fileBrowser.goForward()
                                            root.resetListScroll()
                                        }
                                    }
                                    NavBtn {
                                        iconName: "arrow-up"
                                        enabledState: fileBrowser.canGoUp
                                        tip: "Parent folder"
                                        onClicked: {
                                            root.clearSelection()
                                            fileBrowser.goUp()
                                            root.resetListScroll()
                                        }
                                    }
                                }

                                // Breadcrumb Path Bar / Editable Path Input
                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 34
                                    radius: 10
                                    color: Theme.isDark ? "#12FFFFFF" : "#A0FFFFFF"
                                    border.width: root.editingPath ? 1.5 : 1
                                    border.color: root.editingPath ? Theme.accent : Theme.capsuleBorder

                                    // Breadcrumbs view (click any segment to jump; click empty space to type path)
                                    Item {
                                        anchors.fill: parent
                                        anchors.leftMargin: 6
                                        anchors.rightMargin: 6
                                        visible: !root.editingPath

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.IBeamCursor
                                            onClicked: root.beginPathEdit()
                                        }

                                        Flickable {
                                            id: crumbFlick
                                            anchors.fill: parent
                                            contentWidth: crumbRow.implicitWidth
                                            contentHeight: height
                                            clip: true
                                            flickableDirection: Flickable.HorizontalFlick
                                            boundsBehavior: Flickable.StopAtBounds

                                            Row {
                                                id: crumbRow
                                                anchors.verticalCenter: parent.verticalCenter
                                                spacing: 2

                                                Repeater {
                                                    model: fileBrowser.breadcrumbs
                                                    delegate: Row {
                                                        id: crumbItem
                                                        spacing: 2
                                                        readonly property bool isLast: index === fileBrowser.breadcrumbs.length - 1

                                                        IconGlyph {
                                                            visible: index > 0
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            name: "chevron-right"
                                                            width: 11; height: 11
                                                            strokeWidth: 2.0
                                                            color: Theme.subtle
                                                        }

                                                        Rectangle {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            width: cLbl.implicitWidth + 14
                                                            height: 24
                                                            radius: 6
                                                            color: cArea.containsMouse ? Theme.capsuleHover : "transparent"
                                                            Behavior on color { ColorAnimation { duration: 90 } }

                                                            Text {
                                                                id: cLbl
                                                                anchors.centerIn: parent
                                                                text: modelData.name
                                                                color: crumbItem.isLast ? Theme.ink : Theme.muted
                                                                font.family: Theme.fontBody
                                                                font.pixelSize: 12
                                                                font.weight: crumbItem.isLast ? Font.DemiBold : Font.Medium
                                                            }

                                                            MouseArea {
                                                                id: cArea
                                                                anchors.fill: parent
                                                                hoverEnabled: true
                                                                cursorShape: Qt.PointingHandCursor
                                                                onClicked: {
                                                                    if (crumbItem.isLast) {
                                                                        root.beginPathEdit()
                                                                    } else {
                                                                        root.navigateTo(modelData.path)
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // Direct editable path input
                                    Item {
                                        anchors.fill: parent
                                        visible: root.editingPath

                                        HoverHandler { cursorShape: Qt.IBeamCursor }

                                        TextInput {
                                            id: pathInput
                                            anchors.fill: parent
                                            anchors.leftMargin: 10
                                            anchors.rightMargin: 10
                                            verticalAlignment: TextInput.AlignVCenter
                                            selectByMouse: true
                                            color: Theme.ink
                                            selectionColor: Theme.accent
                                            selectedTextColor: Theme.onAccent
                                            font.family: Theme.fontMono
                                            font.pixelSize: 12
                                            clip: true

                                            HoverHandler { cursorShape: Qt.IBeamCursor }
                                            onAccepted: root.submitPathEdit()
                                            Keys.onEscapePressed: (e) => {
                                                root.editingPath = false
                                                focus = false
                                                e.accepted = true
                                            }
                                        }
                                    }
                                }

                                // Show/Hide hidden dotfiles toggle
                                NavBtn {
                                    iconName: fileBrowser.showHidden ? "eye" : "eye-off"
                                    activeState: fileBrowser.showHidden
                                    tip: fileBrowser.showHidden ? "Hide hidden files (Ctrl+H)" : "Show hidden files (Ctrl+H)"
                                    onClicked: fileBrowser.showHidden = !fileBrowser.showHidden
                                }

                                // Modal Close button
                                Rectangle {
                                    Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 15
                                    color: fbCloseArea.containsMouse ? Theme.capsuleHover : "transparent"
                                    Behavior on color { ColorAnimation { duration: 100 } }
                                    IconGlyph {
                                        anchors.centerIn: parent
                                        name: "close"
                                        width: 13; height: 13
                                        color: fbCloseArea.containsMouse ? Theme.ink : Theme.muted
                                    }
                                    MouseArea {
                                        id: fbCloseArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.close()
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

                        // -----------------------------------------------------
                        // ROW 2: DIALOG TITLE + IN-FOLDER SEARCH FILTER
                        // -----------------------------------------------------
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: 18
                            Layout.rightMargin: 16
                            Layout.topMargin: 12
                            Layout.bottomMargin: 8
                            spacing: 12

                            Column {
                                Layout.fillWidth: true
                                spacing: 2
                                Text {
                                    width: parent.width
                                    text: root.modalTitle
                                    color: Theme.ink
                                    font.family: Theme.fontDisplay
                                    font.pixelSize: 15
                                    font.weight: Font.Bold
                                    elide: Text.ElideRight
                                }
                                Text {
                                    visible: root.modalSubtitle.length > 0
                                    width: parent.width
                                    text: root.modalSubtitle
                                    color: Theme.muted
                                    font.family: Theme.fontBody
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                }
                            }

                            // Compact filter search capsule
                            Rectangle {
                                Layout.preferredWidth: 210
                                Layout.preferredHeight: 32
                                radius: 16
                                color: Theme.isDark ? "#12FFFFFF" : "#A0FFFFFF"
                                border.width: filterInput.activeFocus ? 1.5 : 1
                                border.color: filterInput.activeFocus ? Theme.accent : Theme.capsuleBorder

                                HoverHandler { cursorShape: Qt.IBeamCursor }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 11
                                    anchors.rightMargin: 8
                                    spacing: 6

                                    IconGlyph {
                                        name: "search"
                                        width: 13; height: 13
                                        color: filterInput.activeFocus ? Theme.accent : Theme.muted
                                    }

                                    Item {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true

                                        TextInput {
                                            id: filterInput
                                            anchors.fill: parent
                                            verticalAlignment: TextInput.AlignVCenter
                                            selectByMouse: true
                                            color: Theme.ink
                                            selectionColor: Theme.accent
                                            selectedTextColor: Theme.onAccent
                                            font.family: Theme.fontBody
                                            font.pixelSize: 12
                                            clip: true

                                            HoverHandler { cursorShape: Qt.IBeamCursor }
                                            onTextChanged: fileBrowser.searchText = text
                                            Keys.onEscapePressed: (e) => {
                                                if (text.length > 0) {
                                                    text = ""
                                                    fileBrowser.searchText = ""
                                                } else {
                                                    focus = false
                                                }
                                                e.accepted = true
                                            }

                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "Filter folder…"
                                                color: Theme.subtle
                                                font: filterInput.font
                                                visible: filterInput.text.length === 0
                                            }
                                        }
                                    }

                                    Rectangle {
                                        visible: filterInput.text.length > 0
                                        Layout.preferredWidth: 18; Layout.preferredHeight: 18; radius: 9
                                        color: fltClrArea.containsMouse ? Theme.capsuleHover : "transparent"
                                        IconGlyph { anchors.centerIn: parent; name: "close"; width: 10; height: 10; color: Theme.muted }
                                        MouseArea {
                                            id: fltClrArea
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                filterInput.text = ""
                                                fileBrowser.searchText = ""
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // -----------------------------------------------------
                        // ROW 3: SORTABLE TABLE HEADER
                        // -----------------------------------------------------
                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 30
                            Layout.leftMargin: 12
                            Layout.rightMargin: 12

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 14
                                spacing: 10

                                // Checkbox spacer in multi-file mode
                                Item {
                                    visible: root.isMultiFile
                                    Layout.preferredWidth: 20
                                }

                                SortColHeader {
                                    colId: "name"
                                    label: "Name"
                                    alignment: Qt.AlignLeft
                                    Layout.fillWidth: true
                                }

                                SortColHeader {
                                    visible: !root.isFolderMode
                                    colId: "size"
                                    label: "Size"
                                    alignment: Qt.AlignRight
                                    Layout.preferredWidth: 82
                                }

                                SortColHeader {
                                    colId: "modified"
                                    label: "Modified"
                                    alignment: Qt.AlignRight
                                    Layout.preferredWidth: 112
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

                        // -----------------------------------------------------
                        // ROW 4: DIRECTORY ENTRIES LIST (Smooth wheel + overlay bar)
                        // -----------------------------------------------------
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true

                            // Empty / Error State
                            Column {
                                visible: fileBrowser.entries.length === 0
                                anchors.centerIn: parent
                                spacing: 10

                                IconGlyph {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    name: fileBrowser.errorText.length > 0 ? "info" : "folder"
                                    duotone: fileBrowser.errorText.length === 0
                                    width: 34; height: 34
                                    color: Theme.muted
                                }

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: {
                                        if (fileBrowser.errorText.length > 0) return fileBrowser.errorText
                                        if (fileBrowser.searchText.trim().length > 0) return "No items match \"" + fileBrowser.searchText.trim() + "\""
                                        if (root.isFolderMode) return "No subfolders here. You can select this folder."
                                        return fileBrowser.onlyMatchingFiles
                                            ? ("No " + root.filterLabel.toLowerCase() + " in this folder")
                                            : "This folder is empty"
                                    }
                                    color: Theme.muted
                                    font.family: Theme.fontBody
                                    font.pixelSize: 13
                                }

                                Rectangle {
                                    visible: !root.isFolderMode && fileBrowser.onlyMatchingFiles && fileBrowser.filterMode !== "all" && fileBrowser.errorText.length === 0
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: showAllLbl.implicitWidth + 24
                                    height: 30
                                    radius: 15
                                    color: showAllArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg
                                    border.width: 1; border.color: Theme.capsuleBorder

                                    Text {
                                        id: showAllLbl
                                        anchors.centerIn: parent
                                        text: "Show all files"
                                        color: Theme.ink
                                        font.family: Theme.fontBody
                                        font.pixelSize: 12
                                        font.weight: Font.Medium
                                    }

                                    MouseArea {
                                        id: showAllArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: fileBrowser.onlyMatchingFiles = false
                                    }
                                }
                            }

                            ListView {
                                id: entryList
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 14
                                anchors.topMargin: 6
                                anchors.bottomMargin: 6
                                clip: true
                                spacing: 2
                                interactive: false
                                boundsBehavior: Flickable.StopAtBounds
                                model: fileBrowser.entries

                                property real wheelTargetY: 0
                                property bool wheelAnimating: false
                                property real momentumVel: 0
                                property real _touchVel: 0
                                property double _lastTouchMs: 0
                                property bool _internalScroll: false
                                readonly property real maxScrollY: Math.max(0, contentHeight - height)

                                function _setContentY(val) {
                                    var clamped = Math.max(0, Math.min(entryList.maxScrollY, val))
                                    entryList._internalScroll = true
                                    entryList.contentY = clamped
                                    entryList._internalScroll = false
                                    return clamped
                                }

                                FrameAnimation {
                                    id: listScrollFrame
                                    running: entryList.wheelAnimating || Math.abs(entryList.momentumVel) > 12.0
                                    onTriggered: {
                                        var dt = Math.min(Math.max(frameTime, 0.001), 0.05)
                                        if (entryList.wheelAnimating) {
                                            var diff = entryList.wheelTargetY - entryList.contentY
                                            if (Math.abs(diff) < 0.35) {
                                                entryList._setContentY(entryList.wheelTargetY)
                                                entryList.wheelAnimating = false
                                            } else {
                                                var alpha = 1.0 - Math.exp(-14.5 * dt)
                                                entryList._setContentY(entryList.contentY + diff * alpha)
                                            }
                                        } else if (Math.abs(entryList.momentumVel) > 12.0) {
                                            var nextY = entryList.contentY + entryList.momentumVel * dt
                                            if (nextY <= 0 || nextY >= entryList.maxScrollY) {
                                                entryList.wheelTargetY = entryList._setContentY(nextY)
                                                entryList.momentumVel = 0
                                            } else {
                                                entryList.wheelTargetY = entryList._setContentY(nextY)
                                                entryList.momentumVel *= Math.exp(-5.0 * dt)
                                                if (Math.abs(entryList.momentumVel) <= 12.0) {
                                                    entryList.momentumVel = 0
                                                }
                                            }
                                        }
                                    }
                                }

                                onContentYChanged: {
                                    if (!_internalScroll) {
                                        wheelAnimating = false
                                        momentumVel = 0
                                        wheelTargetY = contentY
                                    }
                                }

                                WheelHandler {
                                    orientation: Qt.Vertical
                                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                                    onWheel: (event) => {
                                        event.accepted = true
                                        if (entryList.maxScrollY <= 0) return

                                        if (event.phase === Qt.ScrollBegin) {
                                            entryList.wheelAnimating = false
                                            entryList.momentumVel = 0
                                            entryList._touchVel = 0
                                            entryList._lastTouchMs = 0
                                        } else if (event.phase === Qt.ScrollEnd) {
                                            var idleMs = Date.now() - entryList._lastTouchMs
                                            if (idleMs < 85 && Math.abs(entryList._touchVel) > 100) {
                                                entryList.wheelAnimating = false
                                                entryList.momentumVel = Math.max(-4200, Math.min(4200, entryList._touchVel))
                                            }
                                            entryList._touchVel = 0
                                            return
                                        }

                                        if (event.pixelDelta.y !== 0) {
                                            entryList.wheelAnimating = false
                                            entryList.momentumVel = 0
                                            entryList.wheelTargetY = entryList._setContentY(entryList.contentY - event.pixelDelta.y)
                                            if (event.phase !== Qt.ScrollMomentum) {
                                                var now = Date.now()
                                                var dtSec = (entryList._lastTouchMs > 0) ? Math.max(0.004, (now - entryList._lastTouchMs) / 1000.0) : 0.016
                                                if (dtSec > 0.12) {
                                                    entryList._touchVel = 0
                                                } else {
                                                    var instVel = (-event.pixelDelta.y) / dtSec
                                                    entryList._touchVel = entryList._touchVel * 0.55 + instVel * 0.45
                                                }
                                                entryList._lastTouchMs = now
                                            } else {
                                                entryList._touchVel = 0
                                            }
                                        } else if (event.angleDelta.y !== 0) {
                                            entryList.momentumVel = 0
                                            entryList._touchVel = 0
                                            var lines = (Qt.styleHints && Qt.styleHints.wheelScrollLines > 0) ? Qt.styleHints.wheelScrollLines : 3
                                            var delta = -(event.angleDelta.y / 120.0) * (lines * 36.0)
                                            var reversing = entryList.wheelAnimating
                                                && ((delta > 0 && entryList.wheelTargetY < entryList.contentY)
                                                    || (delta < 0 && entryList.wheelTargetY > entryList.contentY))
                                            var base = (entryList.wheelAnimating && !reversing) ? entryList.wheelTargetY : entryList.contentY
                                            var nextY = Math.max(0, Math.min(entryList.maxScrollY, base + delta))
                                            entryList.wheelTargetY = nextY
                                            if (Math.abs(nextY - entryList.contentY) > 0.35) {
                                                entryList.wheelAnimating = true
                                            } else {
                                                entryList._setContentY(nextY)
                                                entryList.wheelAnimating = false
                                            }
                                        }
                                    }
                                }

                                delegate: Rectangle {
                                    id: entryRow
                                    required property var modelData
                                    required property int index

                                    readonly property bool selected: root.selectedPaths.indexOf(modelData.path) >= 0

                                    width: entryList.width
                                    height: 40
                                    radius: 9
                                    color: selected
                                        ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, Theme.isDark ? 0.22 : 0.14)
                                        : (rowArea.containsMouse ? Theme.panelHover : (index % 2 === 1 ? Theme.rowAlt : "transparent"))
                                    border.width: selected ? 1 : 0
                                    border.color: selected ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45) : "transparent"
                                    Behavior on color { ColorAnimation { duration: 90 } }

                                    MouseArea {
                                        id: rowArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: (mouse) => root.handleRowClick(entryRow.modelData, entryRow.index, mouse.modifiers)
                                        onDoubleClicked: root.handleRowDoubleClick(entryRow.modelData)
                                    }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 10
                                        spacing: 10

                                        // Multi-select checkbox (files only)
                                        Item {
                                            visible: root.isMultiFile
                                            Layout.preferredWidth: 20
                                            Layout.preferredHeight: 20

                                            Rectangle {
                                                visible: !entryRow.modelData.isDir
                                                anchors.centerIn: parent
                                                width: 17; height: 17; radius: 5
                                                color: entryRow.selected ? Theme.accent : "transparent"
                                                border.width: 1.5
                                                border.color: entryRow.selected ? Theme.accent : (chkArea.containsMouse ? Theme.inkSoft : Theme.subtle)
                                                Behavior on color { ColorAnimation { duration: 90 } }

                                                IconGlyph {
                                                    visible: entryRow.selected
                                                    anchors.centerIn: parent
                                                    name: "check"
                                                    width: 11; height: 11
                                                    strokeWidth: 2.4
                                                    color: Theme.onAccent
                                                }
                                            }

                                            MouseArea {
                                                id: chkArea
                                                anchors.fill: parent
                                                enabled: !entryRow.modelData.isDir
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: root.toggleFileSelection(entryRow.modelData.path, entryRow.index)
                                            }
                                        }

                                        // Entry type icon
                                        IconGlyph {
                                            name: root.iconForEntry(entryRow.modelData)
                                            duotone: root.isDuotoneEntry(entryRow.modelData)
                                            width: 18; height: 18
                                            color: entryRow.selected
                                                ? Theme.accent
                                                : (entryRow.modelData.isDir
                                                    ? Theme.accent
                                                    : (entryRow.modelData.fileKind === "file" ? Theme.muted : Theme.inkSoft))
                                        }

                                        // Entry Name + Format Badge
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8

                                            Text {
                                                text: entryRow.modelData.name
                                                color: entryRow.selected ? Theme.ink : Theme.inkSoft
                                                font.family: Theme.fontBody
                                                font.pixelSize: 13
                                                font.weight: (entryRow.selected || entryRow.modelData.isDir) ? Font.Medium : Font.Normal
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true
                                            }

                                            Rectangle {
                                                visible: !entryRow.modelData.isDir && (entryRow.modelData.ext || "").length > 0
                                                Layout.preferredWidth: extBadgeLbl.implicitWidth + 10
                                                Layout.preferredHeight: 19
                                                radius: 5
                                                color: Theme.capsuleBg
                                                border.width: 1; border.color: Theme.hairline

                                                Text {
                                                    id: extBadgeLbl
                                                    anchors.centerIn: parent
                                                    text: entryRow.modelData.ext || ""
                                                    color: root.badgeTintFor(entryRow.modelData)
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 10
                                                    font.weight: Font.DemiBold
                                                }
                                            }

                                            // Quick 1-click enter button on hovered folder rows
                                            Rectangle {
                                                visible: entryRow.modelData.isDir && (rowArea.containsMouse || openDirArea.containsMouse)
                                                Layout.preferredWidth: 24; Layout.preferredHeight: 24; radius: 12
                                                color: openDirArea.containsMouse ? Theme.capsuleHover : "transparent"

                                                IconGlyph {
                                                    anchors.centerIn: parent
                                                    name: "chevron-right"
                                                    width: 12; height: 12
                                                    strokeWidth: 2.0
                                                    color: Theme.inkSoft
                                                }

                                                MouseArea {
                                                    id: openDirArea
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: root.navigateTo(entryRow.modelData.path)
                                                }
                                            }
                                        }

                                        // Size column (hidden in folder-only mode)
                                        Text {
                                            visible: !root.isFolderMode
                                            text: entryRow.modelData.sizeText || "—"
                                            color: Theme.muted
                                            font.family: Theme.fontMono
                                            font.pixelSize: 11
                                            horizontalAlignment: Text.AlignRight
                                            Layout.preferredWidth: 82
                                        }

                                        // Modified column
                                        Text {
                                            text: entryRow.modelData.modifiedText || "—"
                                            color: Theme.muted
                                            font.family: Theme.fontBody
                                            font.pixelSize: 11
                                            horizontalAlignment: Text.AlignRight
                                            Layout.preferredWidth: 112
                                        }
                                    }
                                }
                            }

                            // Slim draggable overlay scrollbar for file list
                            Item {
                                id: fbScrollBar
                                visible: entryList.contentHeight > entryList.height + 1
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                anchors.right: parent.right
                                anchors.topMargin: 8
                                anchors.bottomMargin: 8
                                anchors.rightMargin: 3
                                width: 10

                                readonly property real ratio: entryList.contentHeight > 0 ? Math.min(1.0, entryList.height / entryList.contentHeight) : 1.0
                                readonly property real thumbH: Math.max(32, height * ratio)
                                readonly property real maxThumbY: Math.max(0, height - thumbH)
                                readonly property real thumbY: entryList.maxScrollY > 0 ? (entryList.contentY / entryList.maxScrollY) * maxThumbY : 0

                                Rectangle {
                                    anchors.right: parent.right
                                    anchors.rightMargin: 1
                                    y: fbScrollBar.thumbY
                                    width: (fbBarMouse.containsMouse || fbBarMouse.pressed) ? 7 : 4
                                    height: fbScrollBar.thumbH
                                    radius: width / 2
                                    color: fbBarMouse.pressed ? Theme.scrollThumbPressed : (fbBarMouse.containsMouse ? Theme.scrollThumbHover : Theme.scrollThumb)
                                    Behavior on width { NumberAnimation { duration: 110 } }
                                }

                                MouseArea {
                                    id: fbBarMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    preventStealing: true
                                    cursorShape: Qt.PointingHandCursor
                                    property real dragStartY: 0
                                    property real dragStartContentY: 0

                                    onPressed: (mouse) => {
                                        entryList.wheelAnimating = false
                                        entryList.momentumVel = 0
                                        if (mouse.y >= fbScrollBar.thumbY && mouse.y <= fbScrollBar.thumbY + fbScrollBar.thumbH) {
                                            dragStartY = mouse.y
                                            dragStartContentY = entryList.contentY
                                        } else {
                                            var frac = fbScrollBar.maxThumbY > 0
                                                ? Math.max(0, Math.min(1, (mouse.y - fbScrollBar.thumbH / 2) / fbScrollBar.maxThumbY))
                                                : 0
                                            entryList.contentY = frac * entryList.maxScrollY
                                            entryList.wheelTargetY = entryList.contentY
                                            dragStartY = mouse.y
                                            dragStartContentY = entryList.contentY
                                        }
                                    }
                                    onPositionChanged: (mouse) => {
                                        if (!pressed || fbScrollBar.maxThumbY <= 0) return
                                        var dy = mouse.y - dragStartY
                                        var nextY = dragStartContentY + (dy / fbScrollBar.maxThumbY) * entryList.maxScrollY
                                        entryList.contentY = Math.max(0, Math.min(entryList.maxScrollY, nextY))
                                        entryList.wheelTargetY = entryList.contentY
                                    }
                                }
                            }
                        }

                        // -----------------------------------------------------
                        // ROW 5: FOOTER BAR (Filter Toggle + Selection Status + Cancel / Confirm)
                        // -----------------------------------------------------
                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 58

                            Rectangle {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                height: 1
                                color: Theme.hairline
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 16
                                anchors.rightMargin: 16
                                spacing: 10

                                // File type filter toggle pill (e.g., "Media files" vs "All files")
                                Rectangle {
                                    visible: !root.isFolderMode && fileBrowser.filterMode !== "all"
                                    Layout.preferredWidth: ftRow.implicitWidth + 20
                                    Layout.preferredHeight: 30
                                    radius: 15
                                    color: ftArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg
                                    border.width: 1; border.color: Theme.capsuleBorder

                                    RowLayout {
                                        id: ftRow
                                        anchors.centerIn: parent
                                        spacing: 6
                                        IconGlyph { name: "sliders"; width: 12; height: 12; color: Theme.accent }
                                        Text {
                                            text: fileBrowser.onlyMatchingFiles ? root.filterLabel : "All files"
                                            color: Theme.inkSoft
                                            font.family: Theme.fontBody
                                            font.pixelSize: 12
                                            font.weight: Font.Medium
                                        }
                                    }

                                    MouseArea {
                                        id: ftArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: fileBrowser.onlyMatchingFiles = !fileBrowser.onlyMatchingFiles
                                    }
                                }

                                // Selection status summary + Clear pill
                                Text {
                                    Layout.fillWidth: true
                                    elide: Text.ElideMiddle
                                    color: Theme.muted
                                    font.family: Theme.fontBody
                                    font.pixelSize: 12
                                    text: {
                                        if (root.isFolderMode) {
                                            return root.selectedPaths.length === 1
                                                ? root.selectedPaths[0]
                                                : fileBrowser.currentPath
                                        }
                                        if (root.selectedPaths.length === 0) {
                                            return root.isMultiFile ? "Click or check files to select (double-click folder to open)" : "Select a file"
                                        }
                                        if (root.selectedPaths.length === 1) {
                                            var p = root.selectedPaths[0]
                                            var idx = p.lastIndexOf("/")
                                            return idx >= 0 ? p.slice(idx + 1) : p
                                        }
                                        return root.selectedPaths.length + " files selected"
                                    }
                                }

                                Rectangle {
                                    visible: !root.isFolderMode && root.selectedPaths.length > 1
                                    Layout.preferredWidth: clrSelLbl.implicitWidth + 16
                                    Layout.preferredHeight: 28
                                    radius: 14
                                    color: clrSelArea.containsMouse ? Theme.capsuleHover : "transparent"
                                    Text {
                                        id: clrSelLbl
                                        anchors.centerIn: parent
                                        text: "Clear"
                                        color: Theme.muted
                                        font.family: Theme.fontBody
                                        font.pixelSize: 12
                                        font.weight: Font.Medium
                                    }
                                    MouseArea {
                                        id: clrSelArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.clearSelection()
                                    }
                                }

                                // Cancel button
                                Rectangle {
                                    Layout.preferredWidth: 84
                                    Layout.preferredHeight: 34
                                    radius: 17
                                    color: canArea.pressed ? Theme.capsulePressed : (canArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg)
                                    border.width: 1; border.color: Theme.capsuleBorder
                                    scale: canArea.pressed ? 0.96 : 1.0
                                    Behavior on color { ColorAnimation { duration: 100 } }
                                    Behavior on scale { NumberAnimation { duration: 85 } }

                                    Text {
                                        anchors.centerIn: parent
                                        text: "Cancel"
                                        color: Theme.ink
                                        font.family: Theme.fontBody
                                        font.pixelSize: 13
                                        font.weight: Font.Medium
                                    }
                                    MouseArea {
                                        id: canArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.close()
                                    }
                                }

                                // Primary Confirm button
                                Rectangle {
                                    Layout.preferredWidth: Math.max(96, okLbl.implicitWidth + 30)
                                    Layout.preferredHeight: 34
                                    radius: 17
                                    color: root.canConfirm
                                        ? (okArea.containsMouse ? Theme.accentHover : Theme.accent)
                                        : Theme.panelActive
                                    border.width: root.canConfirm ? 1 : 0
                                    border.color: "#2CFFFFFF"
                                    scale: (root.canConfirm && okArea.pressed) ? 0.96 : 1.0
                                    Behavior on color { ColorAnimation { duration: 100 } }
                                    Behavior on scale { NumberAnimation { duration: 85 } }

                                    Text {
                                        id: okLbl
                                        anchors.centerIn: parent
                                        text: root.effectiveConfirmText
                                        color: root.canConfirm ? Theme.onAccent : Theme.subtle
                                        font.family: Theme.fontBody
                                        font.pixelSize: 13
                                        font.weight: Font.DemiBold
                                    }
                                    MouseArea {
                                        id: okArea
                                        anchors.fill: parent
                                        enabled: root.canConfirm
                                        hoverEnabled: true
                                        cursorShape: root.canConfirm ? Qt.PointingHandCursor : Qt.ArrowCursor
                                        onClicked: root.confirmSelection()
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // Crisp outer specular glass rim
        Rectangle {
            anchors.fill: parent
            radius: 18
            color: "transparent"
            border.width: 1
            border.color: Theme.glassRim
        }
    }

    // =========================================================================
    // REUSABLE SUB-COMPONENTS
    // =========================================================================
    component SidebarHeading: Text {
        property string label: ""
        text: label
        color: Theme.subtle
        font.family: Theme.fontBody
        font.pixelSize: 11
        font.weight: Font.DemiBold
        leftPadding: 10
        topPadding: 4
        bottomPadding: 4
        Layout.fillWidth: true
    }

    component SidebarPlaceItem: Rectangle {
        id: spItem
        property string label: ""
        property string subLabel: ""
        property string iconName: "folder"
        property bool active: false
        signal triggered()

        Layout.fillWidth: true
        Layout.preferredHeight: subLabel.length > 0 ? 44 : 34
        radius: 9
        color: active
            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, Theme.isDark ? 0.20 : 0.14)
            : (spArea.containsMouse ? Theme.panelHover : "transparent")
        border.width: active ? 1 : 0
        border.color: active ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.36) : "transparent"
        Behavior on color { ColorAnimation { duration: 100 } }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            spacing: 9

            IconGlyph {
                name: spItem.iconName
                duotone: true
                width: 16; height: 16
                color: spItem.active ? Theme.accent : (spArea.containsMouse ? Theme.ink : Theme.inkSoft)
            }

            Column {
                Layout.fillWidth: true
                spacing: 1
                Text {
                    width: parent.width
                    text: spItem.label
                    color: spItem.active ? Theme.ink : (spArea.containsMouse ? Theme.ink : Theme.inkSoft)
                    font.family: Theme.fontBody
                    font.pixelSize: 13
                    font.weight: spItem.active ? Font.DemiBold : Font.Normal
                    elide: Text.ElideRight
                }
                Text {
                    visible: spItem.subLabel.length > 0
                    width: parent.width
                    text: spItem.subLabel
                    color: Theme.subtle
                    font.family: Theme.fontMono
                    font.pixelSize: 10
                    elide: Text.ElideRight
                }
            }
        }

        MouseArea {
            id: spArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: spItem.triggered()
        }
    }

    component NavBtn: Rectangle {
        id: nb
        property string iconName: ""
        property bool enabledState: true
        property bool activeState: false
        property string tip: ""
        signal clicked()

        width: 30; height: 30; radius: 15
        color: activeState
            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, Theme.isDark ? 0.24 : 0.16)
            : (enabledState && nbArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg)
        border.width: 1
        border.color: activeState ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45) : Theme.capsuleBorder
        opacity: enabledState ? 1.0 : 0.40
        Behavior on color { ColorAnimation { duration: 100 } }

        IconGlyph {
            anchors.centerIn: parent
            name: nb.iconName
            width: 14; height: 14
            strokeWidth: 1.9
            color: nb.activeState ? Theme.accent : Theme.ink
        }

        ToolTip {
            visible: nb.tip.length > 0 && nbArea.containsMouse
            delay: 480
            text: nb.tip
            y: parent.height + 6
            contentItem: Text {
                text: nb.tip
                color: Theme.ink
                font.family: Theme.fontBody
                font.pixelSize: 11
                font.weight: Font.Medium
            }
            background: Rectangle {
                radius: 7
                color: Theme.glassFillStrong
                border.width: 1
                border.color: Theme.glassRim
            }
        }

        MouseArea {
            id: nbArea
            anchors.fill: parent
            enabled: nb.enabledState
            hoverEnabled: true
            cursorShape: nb.enabledState ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: nb.clicked()
        }
    }

    component SortColHeader: Item {
        id: sc
        property string colId: ""
        property string label: ""
        property int alignment: Qt.AlignLeft
        readonly property bool isActive: fileBrowser.sortBy === colId
        readonly property bool isAsc: fileBrowser.sortAsc

        Layout.preferredHeight: 26

        Row {
            anchors.verticalCenter: parent.verticalCenter
            x: sc.alignment === Qt.AlignLeft ? 0 : (parent.width - width)
            spacing: 4

            IconGlyph {
                visible: sc.alignment === Qt.AlignRight
                anchors.verticalCenter: parent.verticalCenter
                name: "chevron-up"
                width: 10; height: 10; strokeWidth: 2.2
                color: sc.isActive ? Theme.accent : Theme.muted
                opacity: sc.isActive ? 1.0 : (scArea.containsMouse ? 0.55 : 0.0)
                rotation: sc.isActive ? (sc.isAsc ? 0 : 180) : 180
                Behavior on rotation { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: 120 } }
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: sc.label
                color: sc.isActive ? Theme.accent : (scArea.containsMouse ? Theme.ink : Theme.muted)
                font.family: Theme.fontBody
                font.pixelSize: 11
                font.weight: sc.isActive ? Font.DemiBold : Font.Medium
            }

            IconGlyph {
                visible: sc.alignment === Qt.AlignLeft
                anchors.verticalCenter: parent.verticalCenter
                name: "chevron-up"
                width: 10; height: 10; strokeWidth: 2.2
                color: sc.isActive ? Theme.accent : Theme.muted
                opacity: sc.isActive ? 1.0 : (scArea.containsMouse ? 0.55 : 0.0)
                rotation: sc.isActive ? (sc.isAsc ? 0 : 180) : 0
                Behavior on rotation { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: 120 } }
            }
        }

        MouseArea {
            id: scArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: fileBrowser.toggleSort(sc.colId)
        }
    }
}
