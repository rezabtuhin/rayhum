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
    Behavior on openProgress { NumberAnimation { duration: 165; easing.type: Easing.OutCubic } }

    property string activeSection: "appearance"
    property string searchQuery: ""
    readonly property bool isSearching: searchQuery.trim().length > 0

    signal addFolderRequested(string kind)
    signal customColorRequested(color currentColor)
    signal subtitleColorRequested(string targetKey, color currentColor, string title)

    readonly property var navGroups: [
        {
            heading: "Look",
            items: [
                { id: "appearance", label: "Appearance", icon: "sun" }
            ]
        },
        {
            heading: "Listening & Video",
            items: [
                { id: "playback",       label: "Playback",       icon: "play" },
                { id: "video",          label: "Video & GPU",    icon: "videos" },
                { id: "audio",          label: "Audio",          icon: "volume" },
                { id: "subtitles",      label: "Subtitles",      icon: "subtitles" },
                { id: "lyrics",         label: "Lyrics",         icon: "lyrics" },
                { id: "lyrics-sources", label: "Lyrics sources", icon: "sliders" }
            ]
        },
        {
            heading: "App",
            items: [
                { id: "library",   label: "Library folders",    icon: "folder" },
                { id: "shortcuts", label: "Keyboard shortcuts", icon: "chapters" },
                { id: "about",     label: "About",              icon: "settings" }
            ]
        }
    ]

    function sectionTitle(id) {
        for (var g = 0; g < navGroups.length; ++g) {
            var items = navGroups[g].items
            for (var i = 0; i < items.length; ++i) {
                if (items[i].id === id) return items[i].label
            }
        }
        return "Appearance"
    }

    function open(sectionId) {
        if (sectionId && sectionId.length > 0) {
            activeSection = sectionId
        }
        searchQuery = ""
        searchInput.text = ""
        contentScroll.contentY = 0
        opened = true
    }

    function close() {
        if (!opened) return
        opened = false
        searchInput.focus = false
        hexInput.focus = false
    }

    function handleEscape() {
        if (searchInput.text.length > 0) {
            searchInput.text = ""
            searchQuery = ""
            searchInput.focus = false
            return
        }
        close()
    }

    function selectSection(secId) {
        var changed = (activeSection !== secId || isSearching)
        activeSection = secId
        if (searchInput.text.length > 0) {
            searchInput.text = ""
            searchQuery = ""
        }
        if (changed) {
            contentScroll.contentY = 0
            sectionRevealAnim.restart()
        }
    }

    function matchesSearch(keywords) {
        if (!isSearching) return true
        var q = searchQuery.trim().toLowerCase()
        return (keywords || "").toLowerCase().indexOf(q) >= 0
    }

    readonly property var sectionKeywords: ({
        "appearance":     "appearance theme dark light device system smoked glass milky frost accent color hex swatch custom picker reset",
        "playback":       "playback resume position tracks speed picture restore open theater play cinema video window system media controls taskbar preview widget hardware keys mpris",
        "video":          "video gpu quality profile scaling antiringing high balanced fast latency hardware decoding hwdec vaapi nvdec vulkan software av1 hevc hdr tone mapping spline bt2390 reinhard clip dolby vision hlg deband debanding filter color banding 8-bit",
        "audio":          "audio preserve pitch voices speed scaletempo replaygain loudness normalization volume music track album online stream max resolution yt-dlp url quality 1080p 720p",
        "subtitles":      "subtitles subtitle captions preview font family inter sans serif monospace size weight bold semibold medium italic color opacity edge outline shadow raised depressed background box padding corner radius spacing line height letter sdh hearing impaired position bottom margin alignment left center right max width keep inside video frame pgs letterbox pillarbox delay sync offset milliseconds ass ssa override styled reset defaults",
        "lyrics":         "lyrics karaoke now playing copy source offset song track display text size scale line weight font bold semibold medium background vocals backing ttml lrc romanization translations pronunciation sub-lines quick line transitions scroll animation timing bluetooth delay word-synced trim syllable line-synced cache clear reset tracks",
        "lyrics-sources": "lyrics sources providers priority order enable disable ttml lrc musixmatch lrclib apple synced",
        "library":        "library folders media add video music folder rescan watch history clear",
        "shortcuts":      "keyboard shortcuts keys hotkeys ctrl space seek volume fullscreen screenshot mute subtitle speed frame loop play pause next prev command palette search settings",
        "about":          "about version libmpv rayhum reset settings defaults factory"
    })

    function sectionVisible(secId) {
        if (!isSearching) return activeSection === secId
        return matchesSearch(sectionKeywords[secId] || "")
    }

    readonly property bool anySearchMatch: {
        if (!isSearching) return true
        var keys = Object.keys(sectionKeywords)
        for (var i = 0; i < keys.length; ++i) {
            if (matchesSearch(sectionKeywords[keys[i]])) return true
        }
        return false
    }

    function syncBadgeColor(kind) {
        switch (kind) {
        case "syllable": return Theme.isDark ? "#C4A0FF" : "#7C3AED"
        case "word":     return Theme.isDark ? "#82C8FF" : "#0284C7"
        case "line":     return Theme.isDark ? "#FFCD6E" : "#B45309"
        default:         return Theme.isDark ? "#9CA3AF" : "#64748B"
        }
    }

    function syncBadgeLabel(kind) {
        switch (kind) {
        case "syllable": return "syllable"
        case "word":     return "word"
        case "line":     return "line"
        default:         return "plain"
        }
    }

    function formatSecOffset(sec) {
        if (Math.abs(sec) < 0.05) return "0.0 s"
        return (sec > 0 ? "+" : "−") + Math.abs(sec).toFixed(1) + " s"
    }

    // Press "/" inside modal to jump straight to Search settings (matching the "/" keycap badge)
    Shortcut {
        sequence: "/"
        enabled: root.opened && !searchInput.activeFocus && !hexInput.activeFocus
        onActivated: searchInput.forceActiveFocus()
    }

    ParallelAnimation {
        id: sectionRevealAnim
        NumberAnimation {
            target: rightContentCol
            property: "opacity"
            from: 0.35
            to: 1.0
            duration: 170
            easing.type: Easing.OutCubic
        }
        NumberAnimation {
            target: rightContentShift
            property: "y"
            from: 8
            to: 0
            duration: 185
            easing.type: Easing.OutCubic
        }
    }

    // Dimmed translucent backdrop (strictly blocks underlying hover, clicks & scroll; left-click outside closes modal)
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
            onWheel: (wheel) => { wheel.accepted = true }
            onClicked: (mouse) => {
                mouse.accepted = true
                if (mouse.button === Qt.LeftButton) root.close()
            }
        }
    }

    // Centered Elevated Two-Pane Modal Shell
    Item {
        id: modalBox
        width: Math.min(parent.width - 56, 940)
        height: Math.min(parent.height - 56, 660)
        anchors.centerIn: parent
        opacity: root.openProgress
        scale: 0.96 + 0.04 * root.openProgress

        // Deep diffused macOS elevation shadow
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

        // Sibling anti-aliased rounded alpha mask (keeps left sidebar & scrolled content strictly inside radius: 18)
        Rectangle {
            id: modalMask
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
                maskSource: modalMask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1.0
            }

            // Swallow hover, clicks & scroll inside modal so they never dismiss or interact behind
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
                    if (searchInput.activeFocus) searchInput.focus = false
                    if (hexInput.activeFocus) hexInput.focus = false
                }
            }

            RowLayout {
                anchors.fill: parent
                spacing: 0

                // =============================================================
                // LEFT PANE: Search Settings + Grouped Section Navigation
                // =============================================================
                Rectangle {
                    id: leftPane
                    Layout.fillHeight: true
                    Layout.preferredWidth: modalBox.width >= 720 ? 228 : 196
                    color: Theme.isDark ? "#F5151518" : "#F5E7ECF3"
                    Behavior on color { ColorAnimation { duration: 150 } }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.topMargin: 14
                        anchors.bottomMargin: 12
                        spacing: 10

                        // Search Settings Input with "/" shortcut keycap
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.leftMargin: 12
                            Layout.rightMargin: 12
                            Layout.preferredHeight: 34
                            radius: 9
                            color: Theme.isDark ? "#12FFFFFF" : "#A6FFFFFF"
                            border.width: 1
                            border.color: searchInput.activeFocus ? Theme.accent : Theme.hairline
                            Behavior on border.color { ColorAnimation { duration: 120 } }

                            HoverHandler { cursorShape: Qt.IBeamCursor }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.IBeamCursor
                                onPressed: searchInput.forceActiveFocus()
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 8
                                spacing: 7

                                IconGlyph {
                                    name: "search"
                                    width: 14
                                    height: 14
                                    strokeWidth: 1.8
                                    color: searchInput.activeFocus ? Theme.accent : Theme.muted
                                }

                                TextInput {
                                    id: searchInput
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    verticalAlignment: TextInput.AlignVCenter
                                    selectByMouse: true
                                    color: Theme.ink
                                    selectionColor: Theme.accent
                                    selectedTextColor: Theme.onAccent
                                    font.family: Theme.fontBody
                                    font.pixelSize: 13
                                    clip: true

                                    HoverHandler { cursorShape: Qt.IBeamCursor }

                                    onTextChanged: root.searchQuery = text
                                    Keys.onEscapePressed: (event) => {
                                        root.handleEscape()
                                        event.accepted = true
                                    }

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "Search settings"
                                        color: Theme.muted
                                        font: searchInput.font
                                        visible: searchInput.text.length === 0
                                    }
                                }

                                // Clear "×" button while typing
                                Rectangle {
                                    visible: searchInput.text.length > 0
                                    Layout.preferredWidth: 18
                                    Layout.preferredHeight: 18
                                    radius: 9
                                    color: clrSearchArea.containsMouse ? Theme.capsuleHover : "transparent"
                                    IconGlyph {
                                        anchors.centerIn: parent
                                        name: "close"
                                        width: 10
                                        height: 10
                                        color: Theme.muted
                                    }
                                    MouseArea {
                                        id: clrSearchArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            searchInput.text = ""
                                            root.searchQuery = ""
                                        }
                                    }
                                }

                                // "/" shortcut keycap when empty
                                Rectangle {
                                    visible: searchInput.text.length === 0
                                    Layout.preferredWidth: 20
                                    Layout.preferredHeight: 20
                                    radius: 5
                                    color: Theme.isDark ? "#14FFFFFF" : "#80FFFFFF"
                                    border.width: 1
                                    border.color: Theme.hairline
                                    Text {
                                        anchors.centerIn: parent
                                        text: "/"
                                        color: Theme.muted
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                        font.weight: Font.Medium
                                    }
                                }
                            }
                        }

                        // Scrollable Grouped Navigation List
                        SmoothScrollView {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            floatingPlayerPadding: false
                            contentWidth: width
                            contentHeight: navListCol.implicitHeight + 12

                            ColumnLayout {
                                id: navListCol
                                width: parent.width
                                spacing: 2

                                Repeater {
                                    model: root.navGroups
                                    delegate: ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.topMargin: index === 0 ? 4 : 12
                                        spacing: 2

                                        Text {
                                            text: modelData.heading
                                            color: Theme.subtle
                                            font.family: Theme.fontBody
                                            font.pixelSize: 11
                                            font.weight: Font.Medium
                                            Layout.leftMargin: 20
                                            Layout.bottomMargin: 4
                                        }

                                        Repeater {
                                            model: modelData.items
                                            delegate: Rectangle {
                                                id: sNavItem
                                                readonly property bool isSel: !root.isSearching && root.activeSection === modelData.id
                                                Layout.fillWidth: true
                                                Layout.leftMargin: 10
                                                Layout.rightMargin: 10
                                                Layout.preferredHeight: 34
                                                radius: 9
                                                color: isSel
                                                    ? Theme.sidebarActiveFill
                                                    : (sNavArea.pressed ? Theme.capsulePressed : (sNavArea.containsMouse ? Theme.sidebarHoverFill : "transparent"))
                                                border.width: 1
                                                border.color: isSel
                                                    ? Theme.sidebarActiveRim
                                                    : (sNavArea.containsMouse ? Theme.sidebarHoverRim : "transparent")
                                                scale: sNavArea.pressed ? 0.98 : 1.0
                                                Behavior on color { ColorAnimation { duration: 110 } }
                                                Behavior on border.color { ColorAnimation { duration: 110 } }
                                                Behavior on scale { NumberAnimation { duration: 85; easing.type: Easing.OutCubic } }

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 11
                                                    anchors.rightMargin: 10
                                                    spacing: 10

                                                    IconGlyph {
                                                        name: modelData.icon
                                                        duotone: modelData.icon !== "play" && modelData.icon !== "volume" && modelData.icon !== "sliders" && modelData.icon !== "chapters"
                                                        width: 15
                                                        height: 15
                                                        strokeWidth: 1.8
                                                        color: sNavItem.isSel
                                                            ? Theme.accent
                                                            : (sNavArea.containsMouse ? Theme.ink : Theme.muted)
                                                        Behavior on color { ColorAnimation { duration: 120 } }
                                                    }

                                                    Text {
                                                        text: modelData.label
                                                        color: sNavItem.isSel ? Theme.ink : (sNavArea.containsMouse ? Theme.ink : Theme.inkSoft)
                                                        font.family: Theme.fontBody
                                                        font.pixelSize: 13
                                                        font.weight: sNavItem.isSel ? Font.DemiBold : Font.Normal
                                                        elide: Text.ElideRight
                                                        Layout.fillWidth: true
                                                    }
                                                }

                                                MouseArea {
                                                    id: sNavArea
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: root.selectSection(modelData.id)
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Vertical Pane Divider Hairline
                Rectangle {
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1
                    color: Theme.hairline
                }

                // =============================================================
                // RIGHT PANE: Breadcrumb Header + Grouped Glass Settings Cards
                // =============================================================
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    color: Theme.isDark ? "#F71D1D20" : "#FAF3F6FA"
                    Behavior on color { ColorAnimation { duration: 150 } }

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 0

                        // Top Header Bar ("Settings  ›  Appearance" + Close button)
                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 52

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 22
                                anchors.rightMargin: 14
                                spacing: 8

                                Text {
                                    text: "Settings"
                                    color: Theme.muted
                                    font.family: Theme.fontBody
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                }

                                IconGlyph {
                                    name: "chevron-right"
                                    width: 12
                                    height: 12
                                    strokeWidth: 1.9
                                    color: Theme.subtle
                                }

                                Text {
                                    text: root.isSearching
                                        ? ("Search: \"" + root.searchQuery.trim() + "\"")
                                        : root.sectionTitle(root.activeSection)
                                    color: Theme.ink
                                    font.family: Theme.fontBody
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }

                                // Clean circular close button
                                Rectangle {
                                    Layout.preferredWidth: 30
                                    Layout.preferredHeight: 30
                                    radius: 15
                                    color: closeModalArea.pressed
                                        ? Theme.capsulePressed
                                        : (closeModalArea.containsMouse ? Theme.capsuleHover : "transparent")
                                    scale: closeModalArea.pressed ? 0.90 : 1.0
                                    Behavior on color { ColorAnimation { duration: 100 } }
                                    Behavior on scale { NumberAnimation { duration: 85 } }

                                    IconGlyph {
                                        anchors.centerIn: parent
                                        name: "close"
                                        width: 13
                                        height: 13
                                        strokeWidth: 1.9
                                        color: closeModalArea.containsMouse ? Theme.ink : Theme.muted
                                    }

                                    MouseArea {
                                        id: closeModalArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.close()
                                    }
                                }
                            }
                        }

                        // Header Bottom Hairline
                        Rectangle {
                            Layout.fillWidth: true
                            height: 1
                            color: Theme.hairline
                        }

                        // Scrollable Settings Body
                        SmoothScrollView {
                            id: contentScroll
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            floatingPlayerPadding: false
                            contentWidth: width
                            contentHeight: rightContentCol.implicitHeight + 48

                            ColumnLayout {
                                id: rightContentCol
                                width: Math.min(contentScroll.width - 48, 600)
                                x: Math.round((contentScroll.width - width) / 2)
                                y: 22
                                spacing: 18
                                transform: Translate { id: rightContentShift; y: 0 }

                                // Empty search results state
                                Rectangle {
                                    visible: root.isSearching && !root.anySearchMatch
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 160
                                    radius: 14
                                    color: Theme.isDark ? "#0DFFFFFF" : "#B8FFFFFF"
                                    border.width: 1
                                    border.color: Theme.hairline

                                    ColumnLayout {
                                        anchors.centerIn: parent
                                        spacing: 8
                                        IconGlyph {
                                            Layout.alignment: Qt.AlignHCenter
                                            name: "search"
                                            width: 26; height: 26
                                            color: Theme.muted
                                        }
                                        Text {
                                            Layout.alignment: Qt.AlignHCenter
                                            text: "No settings found"
                                            color: Theme.ink
                                            font.family: Theme.fontDisplay
                                            font.pixelSize: 15
                                            font.weight: Font.DemiBold
                                        }
                                        Text {
                                            Layout.alignment: Qt.AlignHCenter
                                            text: "Try searching for theme, accent, hardware, lyrics, or folders."
                                            color: Theme.muted
                                            font.family: Theme.fontBody
                                            font.pixelSize: 12
                                        }
                                    }
                                }

                                // =============================================
                                // SECTION: APPEARANCE (Theme & Accent Color)
                                // =============================================
                                ColumnLayout {
                                    visible: root.sectionVisible("appearance")
                                    Layout.fillWidth: true
                                    spacing: 10

                                    SearchGroupLabel {
                                        visible: root.isSearching
                                        text: "Appearance"
                                    }

                                    SettingsGroupCard {
                                        // Theme Selector Row
                                        RowContainer {
                                            visible: root.matchesSearch("appearance theme dark light device system smoked glass milky frost")

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 12

                                                Column {
                                                    Layout.fillWidth: true
                                                    spacing: 2
                                                    Text {
                                                        text: "Theme"
                                                        color: Theme.ink
                                                        font.family: Theme.fontBody
                                                        font.pixelSize: 14
                                                        font.weight: Font.Medium
                                                    }
                                                    Text {
                                                        text: "Match your device theme automatically, or pick Dark or Light mode."
                                                        color: Theme.muted
                                                        font.family: Theme.fontBody
                                                        font.pixelSize: 12
                                                        wrapMode: Text.WordWrap
                                                        width: parent.width
                                                    }
                                                }

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 10

                                                    Repeater {
                                                        model: [
                                                            { value: "system", label: "Device", icon: "monitor", subtitle: "" },
                                                            { value: "dark",   label: "Dark",   icon: "moon",    subtitle: "Smoked glass" },
                                                            { value: "light",  label: "Light",  icon: "sun",     subtitle: "Milky frost" }
                                                        ]

                                                        delegate: Rectangle {
                                                            id: themeCard
                                                            readonly property bool isSel: appSettings.themeMode === modelData.value
                                                            Layout.fillWidth: true
                                                            Layout.preferredHeight: 92
                                                            radius: 12
                                                            color: isSel ? Theme.accentMuted : (tcArea.containsMouse ? Theme.panelHover : (Theme.isDark ? "#0DFFFFFF" : "#90FFFFFF"))
                                                            border.width: isSel ? 2 : 1
                                                            border.color: isSel ? Theme.accent : (tcArea.containsMouse ? Theme.hairlineStrong : Theme.hairline)
                                                            scale: tcArea.pressed ? 0.97 : 1.0
                                                            Behavior on color { ColorAnimation { duration: 130 } }
                                                            Behavior on border.color { ColorAnimation { duration: 130 } }
                                                            Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }

                                                            ColumnLayout {
                                                                anchors.fill: parent
                                                                anchors.margins: 11
                                                                spacing: 8

                                                                RowLayout {
                                                                    Layout.fillWidth: true
                                                                    spacing: 8

                                                                    Rectangle {
                                                                        Layout.preferredWidth: 46
                                                                        Layout.preferredHeight: 30
                                                                        radius: 7
                                                                        clip: true
                                                                        border.width: 1
                                                                        border.color: Theme.hairlineStrong
                                                                        color: modelData.value === "light" ? "#E8ECF2" : "#232325"

                                                                        Rectangle {
                                                                            visible: modelData.value === "system"
                                                                            anchors.top: parent.top
                                                                            anchors.bottom: parent.bottom
                                                                            anchors.right: parent.right
                                                                            width: parent.width / 2
                                                                            color: "#E8ECF2"
                                                                        }

                                                                        Rectangle {
                                                                            anchors.left: parent.left
                                                                            anchors.top: parent.top
                                                                            anchors.bottom: parent.bottom
                                                                            width: 14
                                                                            color: modelData.value === "light" ? "#F3F6FA" : "#151517"

                                                                            Rectangle {
                                                                                anchors.left: parent.left
                                                                                anchors.right: parent.right
                                                                                anchors.top: parent.top
                                                                                anchors.margins: 3
                                                                                height: 5
                                                                                radius: 2.5
                                                                                color: modelData.value === "light" ? "#CCFFFFFF" : "#22FFFFFF"
                                                                                border.width: 1
                                                                                border.color: modelData.value === "light" ? "#FFFFFF" : "#48FFFFFF"
                                                                            }
                                                                        }

                                                                        Rectangle {
                                                                            x: 14
                                                                            anchors.top: parent.top
                                                                            anchors.bottom: parent.bottom
                                                                            width: 1
                                                                            color: modelData.value === "light" ? "#B8FFFFFF" : "#24FFFFFF"
                                                                        }

                                                                        Rectangle {
                                                                            width: 10
                                                                            height: 4
                                                                            radius: 2
                                                                            color: Theme.accent
                                                                            anchors.right: parent.right
                                                                            anchors.bottom: parent.bottom
                                                                            anchors.margins: 5
                                                                        }
                                                                    }

                                                                    Item { Layout.fillWidth: true }

                                                                    IconGlyph {
                                                                        name: modelData.icon
                                                                        duotone: true
                                                                        width: 17
                                                                        height: 17
                                                                        color: themeCard.isSel ? Theme.accent : Theme.inkSoft
                                                                    }
                                                                }

                                                                RowLayout {
                                                                    Layout.fillWidth: true
                                                                    spacing: 6

                                                                    Column {
                                                                        Layout.fillWidth: true
                                                                        spacing: 1
                                                                        Text {
                                                                            text: modelData.label
                                                                            color: Theme.ink
                                                                            font.family: Theme.fontBody
                                                                            font.pixelSize: 13
                                                                            font.weight: themeCard.isSel ? Font.DemiBold : Font.Medium
                                                                        }
                                                                        Text {
                                                                            text: modelData.value === "system"
                                                                                ? (appSettings.systemIsDark ? "System (Dark)" : "System (Light)")
                                                                                : modelData.subtitle
                                                                            color: Theme.muted
                                                                            font.family: Theme.fontBody
                                                                            font.pixelSize: 11
                                                                            elide: Text.ElideRight
                                                                            width: parent.width
                                                                        }
                                                                    }

                                                                    Rectangle {
                                                                        visible: themeCard.isSel
                                                                        Layout.preferredWidth: 18
                                                                        Layout.preferredHeight: 18
                                                                        radius: 9
                                                                        color: Theme.accent
                                                                        IconGlyph {
                                                                            anchors.centerIn: parent
                                                                            name: "check"
                                                                            width: 11
                                                                            height: 11
                                                                            strokeWidth: 2.2
                                                                            color: Theme.onAccent
                                                                        }
                                                                    }
                                                                }
                                                            }

                                                            MouseArea {
                                                                id: tcArea
                                                                anchors.fill: parent
                                                                hoverEnabled: true
                                                                cursorShape: Qt.PointingHandCursor
                                                                onClicked: appSettings.themeMode = modelData.value
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        // Accent Color Row
                                        RowContainer {
                                            visible: root.matchesSearch("appearance accent color hex swatch custom picker reset")

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 12

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 12

                                                    Column {
                                                        Layout.fillWidth: true
                                                        spacing: 2
                                                        Text {
                                                            text: "Accent color"
                                                            color: Theme.ink
                                                            font.family: Theme.fontBody
                                                            font.pixelSize: 14
                                                            font.weight: Font.Medium
                                                        }
                                                        Text {
                                                            text: "Customize switches, active highlights, buttons, and the video seekbar."
                                                            color: Theme.muted
                                                            font.family: Theme.fontBody
                                                            font.pixelSize: 12
                                                            wrapMode: Text.WordWrap
                                                            width: parent.width
                                                        }
                                                    }

                                                    SmallBtn {
                                                        visible: appSettings.accentColor.length > 0
                                                        label: "Reset"
                                                        onClicked: appSettings.accentColor = ""
                                                    }
                                                }

                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 10

                                                    Repeater {
                                                        model: [
                                                            { hex: "",        swatch: Theme.isDark ? "#4C8BFF" : "#2E73FF", name: "Default" },
                                                            { hex: "#FF3B30", swatch: "#FF3B30", name: "Red" },
                                                            { hex: "#FF9500", swatch: "#FF9500", name: "Orange" },
                                                            { hex: "#FFCC00", swatch: "#FFCC00", name: "Yellow" },
                                                            { hex: "#34C759", swatch: "#34C759", name: "Green" },
                                                            { hex: "#30B0C7", swatch: "#30B0C7", name: "Teal" },
                                                            { hex: "#5856D6", swatch: "#5856D6", name: "Indigo" },
                                                            { hex: "#AF52DE", swatch: "#AF52DE", name: "Purple" },
                                                            { hex: "#FF2D55", swatch: "#FF2D55", name: "Pink" }
                                                        ]

                                                        delegate: Item {
                                                            id: swItem
                                                            readonly property bool isSel: appSettings.accentColor.toUpperCase() === modelData.hex
                                                            readonly property color swCol: Qt.color(modelData.swatch)
                                                            readonly property color checkCol: (0.299 * swCol.r + 0.587 * swCol.g + 0.114 * swCol.b) > 0.64 ? "#111318" : "#FFFFFF"
                                                            width: 34
                                                            height: 34

                                                            Rectangle {
                                                                anchors.fill: parent
                                                                radius: 17
                                                                color: "transparent"
                                                                border.width: swItem.isSel ? 2 : 0
                                                                border.color: swItem.swCol
                                                            }

                                                            Rectangle {
                                                                anchors.centerIn: parent
                                                                width: swItem.isSel ? 24 : 28
                                                                height: width
                                                                radius: width / 2
                                                                color: swItem.swCol
                                                                scale: swArea.pressed ? 0.90 : (swArea.containsMouse ? 1.08 : 1.0)
                                                                Behavior on width { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                                                                Behavior on scale { NumberAnimation { duration: 95; easing.type: Easing.OutCubic } }

                                                                IconGlyph {
                                                                    anchors.centerIn: parent
                                                                    visible: swItem.isSel
                                                                    name: "check"
                                                                    width: 13
                                                                    height: 13
                                                                    strokeWidth: 2.4
                                                                    color: swItem.checkCol
                                                                }
                                                            }

                                                            MouseArea {
                                                                id: swArea
                                                                anchors.fill: parent
                                                                hoverEnabled: true
                                                                cursorShape: Qt.PointingHandCursor
                                                                onClicked: appSettings.accentColor = modelData.hex
                                                            }
                                                        }
                                                    }
                                                }

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 10

                                                    Rectangle {
                                                        Layout.preferredWidth: customPickRow.implicitWidth + 26
                                                        Layout.preferredHeight: 34
                                                        radius: 17
                                                        color: cpArea.pressed ? Theme.capsulePressed : (cpArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg)
                                                        border.width: 1
                                                        border.color: Theme.capsuleBorder
                                                        scale: cpArea.pressed ? 0.96 : 1.0
                                                        Behavior on color { ColorAnimation { duration: 110 } }
                                                        Behavior on scale { NumberAnimation { duration: 90 } }

                                                        RowLayout {
                                                            id: customPickRow
                                                            anchors.centerIn: parent
                                                            spacing: 8

                                                            Rectangle {
                                                                Layout.preferredWidth: 14
                                                                Layout.preferredHeight: 14
                                                                radius: 7
                                                                color: Theme.accent
                                                                border.width: 1
                                                                border.color: Theme.hairlineStrong
                                                            }

                                                            Text {
                                                                text: "Custom color…"
                                                                color: Theme.ink
                                                                font.family: Theme.fontBody
                                                                font.pixelSize: 13
                                                                font.weight: Font.Medium
                                                            }
                                                        }

                                                        MouseArea {
                                                            id: cpArea
                                                            anchors.fill: parent
                                                            hoverEnabled: true
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: root.customColorRequested(Theme.accent)
                                                        }
                                                    }

                                                    Rectangle {
                                                        Layout.preferredWidth: 122
                                                        Layout.preferredHeight: 34
                                                        radius: 17
                                                        color: Theme.isDark ? "#0EFFFFFF" : "#90FFFFFF"
                                                        border.width: 1.5
                                                        border.color: hexInput.activeFocus ? Theme.accent : Theme.capsuleBorder

                                                        HoverHandler { cursorShape: Qt.IBeamCursor }

                                                        MouseArea {
                                                            anchors.fill: parent
                                                            cursorShape: Qt.IBeamCursor
                                                            onPressed: {
                                                                hexInput.forceActiveFocus()
                                                                hexInput.cursorPosition = hexInput.text.length
                                                            }
                                                        }

                                                        RowLayout {
                                                            anchors.fill: parent
                                                            anchors.leftMargin: 10
                                                            anchors.rightMargin: 10
                                                            spacing: 6

                                                            Text {
                                                                text: "#"
                                                                color: Theme.muted
                                                                font.family: Theme.fontMono
                                                                font.pixelSize: 13
                                                                font.weight: Font.Medium
                                                            }

                                                            TextInput {
                                                                id: hexInput
                                                                Layout.fillWidth: true
                                                                Layout.fillHeight: true
                                                                leftPadding: 1
                                                                rightPadding: 1
                                                                selectByMouse: true
                                                                color: Theme.ink
                                                                selectionColor: Theme.accent
                                                                selectedTextColor: Theme.onAccent
                                                                font.family: Theme.fontMono
                                                                font.pixelSize: 13
                                                                maximumLength: 7
                                                                verticalAlignment: TextInput.AlignVCenter
                                                                clip: true
                                                                text: Theme.accent.toString().replace("#", "").toUpperCase()

                                                                HoverHandler { cursorShape: Qt.IBeamCursor }
                                                                Keys.onEscapePressed: (e) => {
                                                                    focus = false
                                                                    e.accepted = true
                                                                }
                                                                Connections {
                                                                    target: appSettings
                                                                    function onThemeChanged() {
                                                                        if (!hexInput.activeFocus) {
                                                                            hexInput.text = Theme.accent.toString().replace("#", "").toUpperCase()
                                                                        }
                                                                    }
                                                                }
                                                                onTextEdited: {
                                                                    var clean = text.replace(/[^0-9a-fA-F]/g, "").toUpperCase()
                                                                    if (clean.length === 6) appSettings.accentColor = "#" + clean
                                                                }
                                                                onAccepted: {
                                                                    var clean = text.replace(/[^0-9a-fA-F]/g, "").toUpperCase()
                                                                    if (clean.length === 6) appSettings.accentColor = "#" + clean
                                                                    else text = Theme.accent.toString().replace("#", "").toUpperCase()
                                                                    focus = false
                                                                }
                                                                onActiveFocusChanged: {
                                                                    if (!activeFocus) text = Theme.accent.toString().replace("#", "").toUpperCase()
                                                                }
                                                            }
                                                        }
                                                    }

                                                    Item { Layout.fillWidth: true }
                                                }
                                            }
                                        }
                                    }
                                }

                                // =============================================
                                // SECTION: PLAYBACK
                                // =============================================
                                ColumnLayout {
                                    visible: root.sectionVisible("playback")
                                    Layout.fillWidth: true
                                    spacing: 10

                                    SearchGroupLabel {
                                        visible: root.isSearching
                                        text: "Playback"
                                    }

                                    SettingsGroupCard {
                                        ToggleRow {
                                            visible: root.matchesSearch("playback resume position tracks speed picture restore")
                                            title: "Resume playback"
                                            description: "Restore exact position, audio/subtitle tracks, speed, and picture settings where you left off."
                                            checked: appSettings.resumePlayback
                                            onToggled: (v) => appSettings.resumePlayback = v
                                        }

                                        ToggleRow {
                                            visible: root.matchesSearch("playback open theater play cinema video window")
                                            title: "Open theater on play"
                                            description: "Switch to full-window cinema view when starting a video."
                                            checked: appSettings.autoOpenTheater
                                            onToggled: (v) => appSettings.autoOpenTheater = v
                                        }

                                        ToggleRow {
                                            visible: root.matchesSearch("playback system media controls taskbar preview widget hardware keys mpris")
                                            title: "System media controls"
                                            description: "Show artwork and playback controls in the taskbar preview, media widget, and hardware media keys."
                                            checked: appSettings.mediaControls
                                            onToggled: (v) => appSettings.mediaControls = v
                                        }
                                    }
                                }

                                // =============================================
                                // SECTION: VIDEO & GPU ENGINE
                                // =============================================
                                ColumnLayout {
                                    visible: root.sectionVisible("video")
                                    Layout.fillWidth: true
                                    spacing: 10

                                    SearchGroupLabel {
                                        visible: root.isSearching
                                        text: "Video & GPU"
                                    }

                                    SettingsGroupCard {
                                        ChoiceRow {
                                            visible: root.matchesSearch("video gpu quality profile scaling antiringing hdr high balanced fast latency")
                                            title: "Quality profile"
                                            description: "Selects mpv scaling, antiringing, and HDR processing presets."
                                            currentValue: appSettings.qualityProfile
                                            choices: [
                                                { value: "high-quality", label: "High quality" },
                                                { value: "default",      label: "Balanced" },
                                                { value: "fast",         label: "Fast" },
                                                { value: "low-latency",  label: "Low latency" }
                                            ]
                                            onSelected: (v) => appSettings.qualityProfile = v
                                        }

                                        ChoiceRow {
                                            visible: root.matchesSearch("video gpu hardware decoding hwdec vaapi nvdec vulkan software av1 hevc")
                                            title: "Hardware decoding"
                                            description: "Offload H.264/HEVC/AV1/VP9 decoding to your GPU (VA-API, NVDEC, Vulkan)."
                                            currentValue: appSettings.hwdec
                                            choices: [
                                                { value: "auto-safe", label: "Auto (safe)" },
                                                { value: "auto-copy", label: "Auto (copy-back)" },
                                                { value: "vaapi",     label: "VA-API" },
                                                { value: "no",        label: "Software" }
                                            ]
                                            onSelected: (v) => appSettings.hwdec = v
                                        }

                                        ChoiceRow {
                                            visible: root.matchesSearch("video gpu hdr tone mapping spline bt2390 reinhard clip dolby vision hlg")
                                            title: "HDR tone mapping"
                                            description: "Maps HDR10, HLG, and Dolby Vision content to your display."
                                            currentValue: appSettings.toneMapping
                                            choices: [
                                                { value: "auto",     label: "Auto" },
                                                { value: "spline",   label: "Spline" },
                                                { value: "bt.2390",  label: "BT.2390" },
                                                { value: "reinhard", label: "Reinhard" },
                                                { value: "clip",     label: "Clip" }
                                            ]
                                            onSelected: (v) => appSettings.toneMapping = v
                                        }

                                        ToggleRow {
                                            visible: root.matchesSearch("video gpu deband debanding filter color banding 8-bit")
                                            title: "Debanding filter"
                                            description: "Smooths color banding artifacts in compressed 8-bit videos."
                                            checked: appSettings.deband
                                            onToggled: (v) => appSettings.deband = v
                                        }
                                    }
                                }

                                // =============================================
                                // SECTION: AUDIO
                                // =============================================
                                ColumnLayout {
                                    visible: root.sectionVisible("audio")
                                    Layout.fillWidth: true
                                    spacing: 10

                                    SearchGroupLabel {
                                        visible: root.isSearching
                                        text: "Audio"
                                    }

                                    SettingsGroupCard {
                                        ToggleRow {
                                            visible: root.matchesSearch("audio preserve pitch voices speed scaletempo")
                                            title: "Preserve audio pitch"
                                            description: "Keep voices natural when changing playback speed (scaletempo2)."
                                            checked: appSettings.pitchCorrection
                                            onToggled: (v) => appSettings.pitchCorrection = v
                                        }

                                        ChoiceRow {
                                            visible: root.matchesSearch("audio replaygain loudness normalization volume music track album")
                                            title: "ReplayGain loudness normalization"
                                            description: "Normalize volume levels across music tracks or albums."
                                            currentValue: appSettings.replayGain
                                            choices: [
                                                { value: "no",    label: "Off" },
                                                { value: "track", label: "Track" },
                                                { value: "album", label: "Album" }
                                            ]
                                            onSelected: (v) => appSettings.replayGain = v
                                        }

                                        ChoiceRow {
                                            visible: root.matchesSearch("online stream max resolution yt-dlp url quality 1080p 720p")
                                            title: "Online stream max resolution (yt-dlp)"
                                            description: "Preferred quality ceiling when streaming web URLs."
                                            currentValue: appSettings.ytdlMaxRes
                                            choices: [
                                                { value: "best", label: "Best available" },
                                                { value: "1080", label: "1080p" },
                                                { value: "720",  label: "720p" }
                                            ]
                                            onSelected: (v) => appSettings.ytdlMaxRes = v
                                        }
                                    }
                                }

                                // =============================================
                                // SECTION: SUBTITLES
                                // =============================================
                                ColumnLayout {
                                    visible: root.sectionVisible("subtitles")
                                    Layout.fillWidth: true
                                    spacing: 10

                                    SearchGroupLabel {
                                        visible: root.isSearching
                                        text: "Subtitles"
                                    }

                                    SubtitleSettingsPanel {
                                        searchQuery: root.searchQuery
                                        onCustomColorRequested: (targetKey, currentColor, title) =>
                                            root.subtitleColorRequested(targetKey, currentColor, title)
                                    }
                                }

                                // =============================================
                                // SECTION: LYRICS (Display, Timing, Active Track, Cache)
                                // =============================================
                                ColumnLayout {
                                    visible: root.sectionVisible("lyrics")
                                    Layout.fillWidth: true
                                    spacing: 14

                                    SearchGroupLabel {
                                        visible: root.isSearching
                                        text: "Lyrics"
                                    }

                                    // Active track lyrics card (shown whenever current track has lyrics loaded)
                                    SettingsGroupCard {
                                        visible: lyricsMgr.hasLyrics && root.matchesSearch("lyrics now playing copy source offset song track")

                                        RowContainer {
                                            id: activeTrackCard
                                            property bool copiedFeedback: false
                                            Timer {
                                                id: copiedFeedbackTimer
                                                interval: 1500
                                                onTriggered: activeTrackCard.copiedFeedback = false
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 10

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 10

                                                    Column {
                                                        Layout.fillWidth: true
                                                        spacing: 2
                                                        Text {
                                                            text: "Now playing"
                                                            color: Theme.muted
                                                            font.family: Theme.fontBody
                                                            font.pixelSize: 11
                                                            font.weight: Font.Medium
                                                        }
                                                        Text {
                                                            text: lyricsMgr.currentTrackLabel || mpv.mediaTitle || "Current track"
                                                            color: Theme.ink
                                                            font.family: Theme.fontBody
                                                            font.pixelSize: 13
                                                            font.weight: Font.DemiBold
                                                            elide: Text.ElideRight
                                                            width: parent.width
                                                        }
                                                    }

                                                    SmallBtn {
                                                        label: activeTrackCard.copiedFeedback ? "Copied" : "Copy lyrics"
                                                        onClicked: {
                                                            lyricsMgr.copyToClipboard()
                                                            activeTrackCard.copiedFeedback = true
                                                            copiedFeedbackTimer.restart()
                                                        }
                                                    }
                                                }

                                                Flow {
                                                    visible: lyricsMgr.availableSources.length > 0
                                                    Layout.fillWidth: true
                                                    spacing: 6

                                                    Repeater {
                                                        model: lyricsMgr.availableSources
                                                        delegate: Rectangle {
                                                            readonly property bool isAct: modelData.active === true
                                                            readonly property color badgeCol: root.syncBadgeColor(modelData.syncKind)
                                                            width: srcChipRow.implicitWidth + 18
                                                            height: 28
                                                            radius: 14
                                                            color: isAct ? Theme.accentMuted : (scChipArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg)
                                                            border.width: 1
                                                            border.color: isAct ? Theme.accent : Theme.capsuleBorder
                                                            Behavior on color { ColorAnimation { duration: 110 } }

                                                            Row {
                                                                id: srcChipRow
                                                                anchors.centerIn: parent
                                                                spacing: 6

                                                                Rectangle {
                                                                    anchors.verticalCenter: parent.verticalCenter
                                                                    width: 7; height: 7; radius: 3.5
                                                                    color: badgeCol
                                                                }

                                                                Text {
                                                                    anchors.verticalCenter: parent.verticalCenter
                                                                    text: modelData.name + " · " + root.syncBadgeLabel(modelData.syncKind)
                                                                    color: isAct ? Theme.ink : Theme.inkSoft
                                                                    font.family: Theme.fontBody
                                                                    font.pixelSize: 12
                                                                    font.weight: isAct ? Font.DemiBold : Font.Normal
                                                                }
                                                            }

                                                            MouseArea {
                                                                id: scChipArea
                                                                anchors.fill: parent
                                                                hoverEnabled: true
                                                                cursorShape: Qt.PointingHandCursor
                                                                onClicked: lyricsMgr.selectProvider(modelData.key)
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        StepperRow {
                                            visible: lyricsMgr.syncType !== "none"
                                            title: "This song's offset"
                                            description: "Saved for this track and source only."
                                            valueText: root.formatSecOffset(lyricsMgr.timingOffset)
                                            modified: Math.abs(lyricsMgr.timingOffset) >= 0.05
                                            onDecrement: lyricsMgr.adjustTimingOffset(-0.1)
                                            onIncrement: lyricsMgr.adjustTimingOffset(0.1)
                                            onReset: lyricsMgr.resetTimingOffset()
                                        }
                                    }

                                    // Display Settings Card
                                    SettingsGroupCard {
                                        visible: root.matchesSearch("lyrics karaoke display text size scale line weight font background vocals romanization translation quick scroll")

                                        StepperRow {
                                            visible: root.matchesSearch("lyrics text size scale karaoke font")
                                            title: "Text size"
                                            description: "Scale karaoke lyrics text relative to the default size."
                                            valueText: Math.round(lyricsMgr.textScale * 100) + "%"
                                            modified: Math.abs(lyricsMgr.textScale - 1.0) >= 0.01
                                            canDecrement: lyricsMgr.textScale > 0.61
                                            canIncrement: lyricsMgr.textScale < 1.79
                                            onDecrement: lyricsMgr.textScale = Math.max(0.6, Math.round((lyricsMgr.textScale - 0.1) * 10) / 10)
                                            onIncrement: lyricsMgr.textScale = Math.min(1.8, Math.round((lyricsMgr.textScale + 0.1) * 10) / 10)
                                            onReset: lyricsMgr.textScale = 1.0
                                        }

                                        ChoiceRow {
                                            visible: root.matchesSearch("lyrics line weight font bold semibold medium")
                                            title: "Line weight"
                                            description: "Font weight used for synced lyric lines."
                                            currentValue: lyricsMgr.fontWeight
                                            choices: [
                                                { value: "medium",    label: "Medium" },
                                                { value: "semibold",  label: "Semibold" },
                                                { value: "bold",      label: "Bold" },
                                                { value: "extrabold", label: "Extra bold" }
                                            ]
                                            onSelected: (v) => lyricsMgr.fontWeight = v
                                        }

                                        ToggleRow {
                                            visible: root.matchesSearch("lyrics background vocals backing ttml lrc")
                                            title: "Background vocals"
                                            description: "Show secondary backing vocal lines from Apple TTML and enhanced LRC."
                                            checked: lyricsMgr.showBgVocals
                                            onToggled: (v) => lyricsMgr.showBgVocals = v
                                        }

                                        ToggleRow {
                                            visible: root.matchesSearch("lyrics romanization translations pronunciation sub-lines")
                                            title: "Romanization & translations"
                                            description: "Display pronunciation or translation sub-lines when shipped with lyrics."
                                            checked: lyricsMgr.showSubLines
                                            onToggled: (v) => lyricsMgr.showSubLines = v
                                        }

                                        ToggleRow {
                                            visible: root.matchesSearch("lyrics quick line transitions scroll animation")
                                            title: "Quick line transitions"
                                            description: "Scroll more snappily when moving to the next lyric line."
                                            checked: lyricsMgr.quickScroll
                                            onToggled: (v) => lyricsMgr.quickScroll = v
                                        }
                                    }

                                    // Timing & Cache Card
                                    SettingsGroupCard {
                                        visible: root.matchesSearch("lyrics timing offset bluetooth word trim line trim cache clear reset")

                                        StepperRow {
                                            visible: root.matchesSearch("lyrics timing offset global bluetooth delay")
                                            title: "Timing offset"
                                            description: "Shift all lyrics earlier (−) or later (+), e.g. for Bluetooth audio delay."
                                            valueText: root.formatSecOffset(lyricsMgr.globalOffset)
                                            modified: Math.abs(lyricsMgr.globalOffset) >= 0.05
                                            onDecrement: lyricsMgr.adjustGlobalOffset(-0.1)
                                            onIncrement: lyricsMgr.adjustGlobalOffset(0.1)
                                            onReset: lyricsMgr.resetGlobalOffset()
                                        }

                                        StepperRow {
                                            visible: root.matchesSearch("lyrics word-synced trim syllable timing")
                                            title: "Word-synced trim"
                                            description: "Fine-tune timing specifically for syllable and word-synced lyrics."
                                            valueText: root.formatSecOffset(lyricsMgr.wordTrim)
                                            modified: Math.abs(lyricsMgr.wordTrim) >= 0.05
                                            onDecrement: lyricsMgr.adjustWordTrim(-0.1)
                                            onIncrement: lyricsMgr.adjustWordTrim(0.1)
                                            onReset: lyricsMgr.resetWordTrim()
                                        }

                                        StepperRow {
                                            visible: root.matchesSearch("lyrics line-synced trim lrc timing")
                                            title: "Line-synced trim"
                                            description: "Fine-tune timing specifically for line-synced LRC lyrics."
                                            valueText: root.formatSecOffset(lyricsMgr.lineTrim)
                                            modified: Math.abs(lyricsMgr.lineTrim) >= 0.05
                                            onDecrement: lyricsMgr.adjustLineTrim(-0.1)
                                            onIncrement: lyricsMgr.adjustLineTrim(0.1)
                                            onReset: lyricsMgr.resetLineTrim()
                                        }

                                        RowContainer {
                                            visible: root.matchesSearch("lyrics cache clear reset tracks")
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 8

                                                Column {
                                                    Layout.fillWidth: true
                                                    spacing: 2
                                                    Text {
                                                        text: "Lyrics cache"
                                                        color: Theme.ink
                                                        font.family: Theme.fontBody
                                                        font.pixelSize: 14
                                                        font.weight: Font.Medium
                                                    }
                                                    Text {
                                                        text: lyricsMgr.cachedTrackCount === 1
                                                            ? "1 cached track stored locally"
                                                            : (lyricsMgr.cachedTrackCount + " cached tracks stored locally")
                                                        color: Theme.muted
                                                        font.family: Theme.fontBody
                                                        font.pixelSize: 12
                                                    }
                                                }

                                                SmallBtn {
                                                    id: clearLyricsCacheBtn
                                                    label: "Clear cache"
                                                    confirmedLabel: "Cleared"
                                                    onClicked: {
                                                        lyricsMgr.clearCache()
                                                        flashConfirmed()
                                                    }
                                                }

                                                SmallBtn {
                                                    id: resetLyricsBtn
                                                    label: "Reset lyrics"
                                                    confirmedLabel: "Reset"
                                                    onClicked: {
                                                        lyricsMgr.resetLyricsDefaults()
                                                        flashConfirmed()
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // =============================================
                                // SECTION: LYRICS SOURCES
                                // =============================================
                                ColumnLayout {
                                    visible: root.sectionVisible("lyrics-sources")
                                    Layout.fillWidth: true
                                    spacing: 10

                                    SearchGroupLabel {
                                        visible: root.isSearching
                                        text: "Lyrics sources"
                                    }

                                    SettingsGroupCard {
                                        RowContainer {
                                            Text {
                                                Layout.fillWidth: true
                                                text: "The first enabled source with lyrics for a song is shown. Toggle sources on or off and adjust their priority order."
                                                color: Theme.muted
                                                font.family: Theme.fontBody
                                                font.pixelSize: 12
                                                wrapMode: Text.WordWrap
                                            }
                                        }

                                        Repeater {
                                            id: providerRepeater
                                            model: lyricsMgr.providerOrder
                                            delegate: RowContainer {
                                                id: provWrap
                                                readonly property bool isOn: modelData.enabled === true
                                                readonly property color kindCol: root.syncBadgeColor(modelData.syncKind)

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 12

                                                    // Compact accent pill switch
                                                    Rectangle {
                                                        Layout.preferredWidth: 38
                                                        Layout.preferredHeight: 22
                                                        radius: 11
                                                        color: provWrap.isOn ? Theme.accent : (Theme.isDark ? "#26FFFFFF" : "#22000000")
                                                        border.width: 1
                                                        border.color: provWrap.isOn ? "#28FFFFFF" : Theme.hairline
                                                        Behavior on color { ColorAnimation { duration: 130 } }

                                                        Rectangle {
                                                            width: 18; height: 18; radius: 9
                                                            color: "#FFFFFF"
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            x: provWrap.isOn ? parent.width - width - 2 : 2
                                                            Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                                        }

                                                        MouseArea {
                                                            anchors.fill: parent
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: lyricsMgr.setProviderEnabled(modelData.key, !provWrap.isOn)
                                                        }
                                                    }

                                                    Text {
                                                        text: modelData.name
                                                        color: provWrap.isOn ? Theme.ink : Theme.muted
                                                        font.family: Theme.fontBody
                                                        font.pixelSize: 14
                                                        font.weight: provWrap.isOn ? Font.Medium : Font.Normal
                                                        elide: Text.ElideRight
                                                    }

                                                    Rectangle {
                                                        Layout.preferredWidth: kindLbl.implicitWidth + 14
                                                        Layout.preferredHeight: 20
                                                        radius: 10
                                                        color: Qt.rgba(provWrap.kindCol.r, provWrap.kindCol.g, provWrap.kindCol.b, Theme.isDark ? 0.16 : 0.12)
                                                        opacity: provWrap.isOn ? 1.0 : 0.48

                                                        Text {
                                                            id: kindLbl
                                                            anchors.centerIn: parent
                                                            text: root.syncBadgeLabel(modelData.syncKind)
                                                            color: provWrap.kindCol
                                                            font.family: Theme.fontBody
                                                            font.pixelSize: 11
                                                            font.weight: Font.Medium
                                                        }
                                                    }

                                                    Item { Layout.fillWidth: true }

                                                    Row {
                                                        spacing: 6

                                                        Rectangle {
                                                            id: moveUpBtn
                                                            readonly property bool canUp: index > 0
                                                            width: 28
                                                            height: 28
                                                            radius: 14
                                                            color: canUp && upArea.pressed
                                                                ? Theme.capsulePressed
                                                                : (canUp && upArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg)
                                                            border.width: 1
                                                            border.color: canUp && upArea.containsMouse ? Theme.hairlineStrong : Theme.capsuleBorder
                                                            opacity: canUp ? 1.0 : 0.30
                                                            scale: canUp && upArea.pressed ? 0.90 : 1.0
                                                            Behavior on color { ColorAnimation { duration: 100 } }
                                                            Behavior on border.color { ColorAnimation { duration: 100 } }
                                                            Behavior on scale { NumberAnimation { duration: 85; easing.type: Easing.OutCubic } }

                                                            IconGlyph {
                                                                anchors.centerIn: parent
                                                                name: "chevron-up"
                                                                width: 14
                                                                height: 14
                                                                strokeWidth: 2.0
                                                                color: moveUpBtn.canUp && upArea.containsMouse ? Theme.ink : Theme.inkSoft
                                                                Behavior on color { ColorAnimation { duration: 100 } }
                                                            }

                                                            MouseArea {
                                                                id: upArea
                                                                anchors.fill: parent
                                                                enabled: moveUpBtn.canUp
                                                                hoverEnabled: true
                                                                cursorShape: moveUpBtn.canUp ? Qt.PointingHandCursor : Qt.ArrowCursor
                                                                onClicked: lyricsMgr.moveProvider(index, index - 1)
                                                            }
                                                        }

                                                        Rectangle {
                                                            id: moveDownBtn
                                                            readonly property bool canDown: index + 1 < providerRepeater.count
                                                            width: 28
                                                            height: 28
                                                            radius: 14
                                                            color: canDown && downArea.pressed
                                                                ? Theme.capsulePressed
                                                                : (canDown && downArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg)
                                                            border.width: 1
                                                            border.color: canDown && downArea.containsMouse ? Theme.hairlineStrong : Theme.capsuleBorder
                                                            opacity: canDown ? 1.0 : 0.30
                                                            scale: canDown && downArea.pressed ? 0.90 : 1.0
                                                            Behavior on color { ColorAnimation { duration: 100 } }
                                                            Behavior on border.color { ColorAnimation { duration: 100 } }
                                                            Behavior on scale { NumberAnimation { duration: 85; easing.type: Easing.OutCubic } }

                                                            IconGlyph {
                                                                anchors.centerIn: parent
                                                                name: "chevron-down"
                                                                width: 14
                                                                height: 14
                                                                strokeWidth: 2.0
                                                                color: moveDownBtn.canDown && downArea.containsMouse ? Theme.ink : Theme.inkSoft
                                                                Behavior on color { ColorAnimation { duration: 100 } }
                                                            }

                                                            MouseArea {
                                                                id: downArea
                                                                anchors.fill: parent
                                                                enabled: moveDownBtn.canDown
                                                                hoverEnabled: true
                                                                cursorShape: moveDownBtn.canDown ? Qt.PointingHandCursor : Qt.ArrowCursor
                                                                onClicked: lyricsMgr.moveProvider(index, index + 1)
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // =============================================
                                // SECTION: LIBRARY FOLDERS
                                // =============================================
                                ColumnLayout {
                                    visible: root.sectionVisible("library")
                                    Layout.fillWidth: true
                                    spacing: 10

                                    SearchGroupLabel {
                                        visible: root.isSearching
                                        text: "Library folders"
                                    }

                                    SettingsGroupCard {
                                        RowContainer {
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 12

                                                Column {
                                                    Layout.fillWidth: true
                                                    spacing: 2
                                                    Text {
                                                        text: "Media folders"
                                                        color: Theme.ink
                                                        font.family: Theme.fontBody
                                                        font.pixelSize: 14
                                                        font.weight: Font.Medium
                                                    }
                                                    Text {
                                                        text: "Add local folders to index videos and music automatically."
                                                        color: Theme.muted
                                                        font.family: Theme.fontBody
                                                        font.pixelSize: 12
                                                        wrapMode: Text.WordWrap
                                                        width: parent.width
                                                    }
                                                }

                                                Flow {
                                                    Layout.fillWidth: true
                                                    spacing: 8

                                                    SmallBtn { label: "Add video folder"; onClicked: root.addFolderRequested("video") }
                                                    SmallBtn { label: "Add music folder"; onClicked: root.addFolderRequested("music") }
                                                    SmallBtn { label: mediaLib.scanning ? "Scanning..." : "Rescan now"; onClicked: mediaLib.rescan() }
                                                    SmallBtn { label: "Clear watch history"; onClicked: mediaLib.clearHistory() }
                                                }
                                            }
                                        }

                                        RowContainer {
                                            visible: mediaLib.libraryFolders.length === 0
                                            Text {
                                                Layout.fillWidth: true
                                                text: "No folders added yet. Click \"Add video folder\" or \"Add music folder\" above to build your library."
                                                color: Theme.muted
                                                font.family: Theme.fontBody
                                                font.pixelSize: 12
                                                wrapMode: Text.WordWrap
                                            }
                                        }

                                        Repeater {
                                            model: mediaLib.libraryFolders
                                            delegate: RowContainer {
                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 10

                                                    IconGlyph {
                                                        name: modelData.kind === "music" ? "music" : "videos"
                                                        duotone: true
                                                        width: 16; height: 16
                                                        color: Theme.accent
                                                    }
                                                    Text {
                                                        text: modelData.path
                                                        color: Theme.ink
                                                        font.family: Theme.fontBody
                                                        font.pixelSize: 13
                                                        elide: Text.ElideMiddle
                                                        Layout.fillWidth: true
                                                    }
                                                    Rectangle {
                                                        Layout.preferredWidth: kindTag.implicitWidth + 14
                                                        Layout.preferredHeight: 22
                                                        radius: 11
                                                        color: Theme.capsuleBg
                                                        border.width: 1
                                                        border.color: Theme.hairline
                                                        Text {
                                                            id: kindTag
                                                            anchors.centerIn: parent
                                                            text: modelData.kind === "music" ? "Music" : "Videos"
                                                            color: Theme.muted
                                                            font.family: Theme.fontBody
                                                            font.pixelSize: 11
                                                            font.weight: Font.Medium
                                                        }
                                                    }
                                                    Rectangle {
                                                        Layout.preferredWidth: 26; Layout.preferredHeight: 26; radius: 13
                                                        color: rfArea.containsMouse ? Theme.capsuleHover : "transparent"
                                                        IconGlyph { anchors.centerIn: parent; name: "close"; width: 11; height: 11; color: Theme.muted }
                                                        MouseArea {
                                                            id: rfArea
                                                            anchors.fill: parent
                                                            hoverEnabled: true
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: mediaLib.removeFolder(modelData.path)
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // =============================================
                                // SECTION: KEYBOARD SHORTCUTS
                                // =============================================
                                ColumnLayout {
                                    visible: root.sectionVisible("shortcuts")
                                    Layout.fillWidth: true
                                    spacing: 10

                                    SearchGroupLabel {
                                        visible: root.isSearching
                                        text: "Keyboard shortcuts"
                                    }

                                    SettingsGroupCard {
                                        Repeater {
                                            model: [
                                                { action: "Command palette & search", keys: ["Ctrl", "K"] },
                                                { action: "Open settings",            keys: ["Ctrl", ","] },
                                                { action: "Open media file",          keys: ["Ctrl", "O"] },
                                                { action: "Open network stream URL",  keys: ["Ctrl", "U"] },
                                                { action: "Play / Pause",             keys: ["Space"] },
                                                { action: "Seek backward / forward 5s", keys: ["←", "→"] },
                                                { action: "Seek backward / forward 10s", keys: ["J", "L"] },
                                                { action: "Volume up / down",         keys: ["↑", "↓"] },
                                                { action: "Mute / Unmute",            keys: ["M"] },
                                                { action: "Previous / Next track",    keys: ["P", "N"] },
                                                { action: "Toggle fullscreen",        keys: ["F"] },
                                                { action: "Playback speed − / + / reset", keys: ["[", "]", "⌫"] },
                                                { action: "Frame step backward / forward", keys: [",", "."] },
                                                { action: "Toggle subtitles",         keys: ["V"] },
                                                { action: "Audio & subtitles popup",  keys: ["C"] },
                                                { action: "Take video screenshot",    keys: ["S"] },
                                                { action: "A-B loop toggle",          keys: ["A"] },
                                                { action: "Close modal / Leave theater", keys: ["Esc"] }
                                            ]
                                            delegate: RowContainer {
                                                visible: root.matchesSearch("keyboard shortcuts " + modelData.action + " " + modelData.keys.join(" "))
                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 12

                                                    Text {
                                                        text: modelData.action
                                                        color: Theme.ink
                                                        font.family: Theme.fontBody
                                                        font.pixelSize: 13
                                                        font.weight: Font.Normal
                                                        Layout.fillWidth: true
                                                    }

                                                    Row {
                                                        spacing: 5
                                                        Repeater {
                                                            model: modelData.keys
                                                            delegate: Rectangle {
                                                                width: Math.max(26, keyLbl.implicitWidth + 14)
                                                                height: 24
                                                                radius: 6
                                                                color: Theme.isDark ? "#14FFFFFF" : "#96FFFFFF"
                                                                border.width: 1
                                                                border.color: Theme.hairlineStrong
                                                                Text {
                                                                    id: keyLbl
                                                                    anchors.centerIn: parent
                                                                    text: modelData
                                                                    color: Theme.inkSoft
                                                                    font.family: Theme.fontMono
                                                                    font.pixelSize: 11
                                                                    font.weight: Font.Medium
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // =============================================
                                // SECTION: ABOUT & RESET
                                // =============================================
                                ColumnLayout {
                                    visible: root.sectionVisible("about")
                                    Layout.fillWidth: true
                                    spacing: 10

                                    SearchGroupLabel {
                                        visible: root.isSearching
                                        text: "About"
                                    }

                                    SettingsGroupCard {
                                        RowContainer {
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 14

                                                Image {
                                                    Layout.preferredWidth: 44
                                                    Layout.preferredHeight: 44
                                                    source: "qrc:/qt/qml/Rayhum/assets/app-icon-tight.png"
                                                    fillMode: Image.PreserveAspectFit
                                                    smooth: true
                                                    mipmap: true
                                                }

                                                Column {
                                                    Layout.fillWidth: true
                                                    spacing: 3
                                                    Text {
                                                        text: "Rayhum  v" + Qt.application.version
                                                        color: Theme.ink
                                                        font.family: Theme.fontDisplay
                                                        font.pixelSize: 16
                                                        font.weight: Font.Bold
                                                    }
                                                    Text {
                                                        text: "Powered by libmpv (" + mpv.mpvVersion + ")  ·  GPL-3.0-or-later"
                                                        color: Theme.muted
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: 12
                                                    }
                                                }
                                            }
                                        }

                                        RowContainer {
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 14

                                                Column {
                                                    Layout.fillWidth: true
                                                    spacing: 2
                                                    Text {
                                                        text: "Reset settings"
                                                        color: Theme.ink
                                                        font.family: Theme.fontBody
                                                        font.pixelSize: 14
                                                        font.weight: Font.Medium
                                                    }
                                                    Text {
                                                        text: "Restore theme, accent color, playback, video, and audio options to factory defaults."
                                                        color: Theme.muted
                                                        font.family: Theme.fontBody
                                                        font.pixelSize: 12
                                                        wrapMode: Text.WordWrap
                                                        width: parent.width
                                                    }
                                                }

                                                SmallBtn {
                                                    label: "Reset defaults"
                                                    confirmedLabel: "Reset"
                                                    onClicked: {
                                                        appSettings.resetDefaults()
                                                        flashConfirmed()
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
        }

        // Crisp 1px outer glass rim + top specular edge sheen
        Rectangle {
            anchors.fill: parent
            radius: 18
            color: "transparent"
            border.width: 1
            border.color: Theme.glassRim
            z: 2
        }

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 20
            anchors.rightMargin: 20
            anchors.topMargin: 1
            height: 1
            color: Theme.isDark ? "#28FFFFFF" : "#EEFFFFFF"
            z: 3
        }
    }

    // =========================================================================
    // REUSABLE MODAL SETTING COMPONENTS (Unified Grouped Card Visual Language)
    // =========================================================================
    component SearchGroupLabel: Text {
        color: Theme.muted
        font.family: Theme.fontDisplay
        font.pixelSize: 12
        font.weight: Font.DemiBold
        font.letterSpacing: 0.3
        Layout.leftMargin: 4
    }

    component SettingsGroupCard: Rectangle {
        default property alias rows: groupRowsCol.data

        Layout.fillWidth: true
        Layout.preferredHeight: groupRowsCol.implicitHeight
        radius: 14
        color: Theme.isDark ? "#0DFFFFFF" : "#B8FFFFFF"
        border.width: 1
        border.color: Theme.hairline

        ColumnLayout {
            id: groupRowsCol
            anchors.left: parent.left
            anchors.right: parent.right
            spacing: 0
        }
    }

    component RowContainer: Item {
        default property alias content: rowInner.data

        Layout.fillWidth: true
        Layout.preferredHeight: rowInner.implicitHeight + 30

        // Auto top divider: appears cleanly between visible sibling rows, never on the first visible row
        Rectangle {
            visible: parent.y > 1
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            height: 1
            color: Theme.isDark ? "#14FFFFFF" : "#14000000"
        }

        ColumnLayout {
            id: rowInner
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            spacing: 0
        }
    }

    component ToggleRow: RowContainer {
        id: tgWrap
        property string title: ""
        property string description: ""
        property bool checked: false
        signal toggled(bool value)

        RowLayout {
            Layout.fillWidth: true
            spacing: 16

            Column {
                Layout.fillWidth: true
                spacing: 2
                Text {
                    text: tgWrap.title
                    color: Theme.ink
                    font.family: Theme.fontBody
                    font.pixelSize: 14
                    font.weight: Font.Medium
                }
                Text {
                    text: tgWrap.description
                    color: Theme.muted
                    font.family: Theme.fontBody
                    font.pixelSize: 12
                    wrapMode: Text.WordWrap
                    width: parent.width
                }
            }

            // macOS / reference-style Accent Pill Switch
            Rectangle {
                Layout.preferredWidth: 44
                Layout.preferredHeight: 24
                radius: 12
                color: tgWrap.checked ? Theme.accent : (Theme.isDark ? "#28FFFFFF" : "#22000000")
                border.width: 1
                border.color: tgWrap.checked ? "#2CFFFFFF" : Theme.hairline
                Behavior on color { ColorAnimation { duration: 140 } }

                Rectangle {
                    width: 20; height: 20; radius: 10
                    color: "#FFFFFF"
                    border.width: Theme.isDark ? 0 : 1
                    border.color: "#18000000"
                    anchors.verticalCenter: parent.verticalCenter
                    x: tgWrap.checked ? parent.width - width - 2 : 2
                    Behavior on x { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: tgWrap.toggled(!tgWrap.checked)
                }
            }
        }
    }

    component ChoiceRow: RowContainer {
        id: chWrap
        property string title: ""
        property string description: ""
        property string currentValue: ""
        property var choices: []
        signal selected(string value)

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 10

            Column {
                Layout.fillWidth: true
                spacing: 2
                Text {
                    text: chWrap.title
                    color: Theme.ink
                    font.family: Theme.fontBody
                    font.pixelSize: 14
                    font.weight: Font.Medium
                }
                Text {
                    text: chWrap.description
                    color: Theme.muted
                    font.family: Theme.fontBody
                    font.pixelSize: 12
                    wrapMode: Text.WordWrap
                    width: parent.width
                }
            }

            Flow {
                Layout.fillWidth: true
                spacing: 8
                Repeater {
                    model: chWrap.choices
                    delegate: Rectangle {
                        readonly property bool isSel: chWrap.currentValue === modelData.value
                        width: chLbl.implicitWidth + 24
                        height: 30
                        radius: 15
                        color: isSel ? Theme.accent : (chOptArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg)
                        border.width: 1
                        border.color: isSel ? "#2CFFFFFF" : Theme.capsuleBorder
                        scale: chOptArea.pressed ? 0.96 : 1.0
                        Behavior on color { ColorAnimation { duration: 110 } }
                        Behavior on scale { NumberAnimation { duration: 90 } }

                        Text {
                            id: chLbl
                            anchors.centerIn: parent
                            text: modelData.label
                            color: isSel ? Theme.onAccent : Theme.inkSoft
                            font.family: Theme.fontBody
                            font.pixelSize: 12
                            font.weight: isSel ? Font.DemiBold : Font.Medium
                        }
                        MouseArea {
                            id: chOptArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: chWrap.selected(modelData.value)
                        }
                    }
                }
            }
        }
    }

    component StepperRow: RowContainer {
        id: stepRoot
        property string title: ""
        property string description: ""
        property string valueText: ""
        property bool modified: false
        property bool canDecrement: true
        property bool canIncrement: true
        signal decrement()
        signal increment()
        signal reset()

        RowLayout {
            Layout.fillWidth: true
            spacing: 16

            Column {
                Layout.fillWidth: true
                spacing: 2
                Text {
                    text: stepRoot.title
                    color: Theme.ink
                    font.family: Theme.fontBody
                    font.pixelSize: 14
                    font.weight: Font.Medium
                }
                Text {
                    visible: stepRoot.description.length > 0
                    text: stepRoot.description
                    color: Theme.muted
                    font.family: Theme.fontBody
                    font.pixelSize: 12
                    wrapMode: Text.WordWrap
                    width: parent.width
                }
            }

            // Reference-style pill stepper: (−)  100%  (+)
            Row {
                spacing: 6

                Rectangle {
                    width: 28; height: 28; radius: 14
                    color: stepRoot.canDecrement && stDecArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg
                    border.width: 1
                    border.color: Theme.capsuleBorder
                    opacity: stepRoot.canDecrement ? 1.0 : 0.35
                    scale: stDecArea.pressed ? 0.90 : 1.0
                    Behavior on color { ColorAnimation { duration: 100 } }
                    Behavior on scale { NumberAnimation { duration: 85 } }
                    Text { anchors.centerIn: parent; text: "−"; color: Theme.ink; font.pixelSize: 14; font.weight: Font.Bold }
                    MouseArea {
                        id: stDecArea
                        anchors.fill: parent
                        enabled: stepRoot.canDecrement
                        hoverEnabled: true
                        cursorShape: stepRoot.canDecrement ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: stepRoot.decrement()
                    }
                }

                Rectangle {
                    width: Math.max(54, stValLbl.implicitWidth + 14)
                    height: 28
                    radius: 14
                    color: stepRoot.modified && stValArea.containsMouse ? Theme.capsuleHover : "transparent"
                    Text {
                        id: stValLbl
                        anchors.centerIn: parent
                        text: stepRoot.valueText
                        color: stepRoot.modified ? Theme.accent : Theme.ink
                        font.family: Theme.fontMono
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                    }
                    MouseArea {
                        id: stValArea
                        anchors.fill: parent
                        enabled: stepRoot.modified
                        hoverEnabled: true
                        cursorShape: stepRoot.modified ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: stepRoot.reset()
                    }
                }

                Rectangle {
                    width: 28; height: 28; radius: 14
                    color: stepRoot.canIncrement && stIncArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg
                    border.width: 1
                    border.color: Theme.capsuleBorder
                    opacity: stepRoot.canIncrement ? 1.0 : 0.35
                    scale: stIncArea.pressed ? 0.90 : 1.0
                    Behavior on color { ColorAnimation { duration: 100 } }
                    Behavior on scale { NumberAnimation { duration: 85 } }
                    Text { anchors.centerIn: parent; text: "+"; color: Theme.ink; font.pixelSize: 14; font.weight: Font.Bold }
                    MouseArea {
                        id: stIncArea
                        anchors.fill: parent
                        enabled: stepRoot.canIncrement
                        hoverEnabled: true
                        cursorShape: stepRoot.canIncrement ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: stepRoot.increment()
                    }
                }
            }
        }
    }

    component SmallBtn: Rectangle {
        id: sbRoot
        property string label: ""
        property string confirmedLabel: ""
        property bool confirmed: false
        signal clicked()

        function flashConfirmed() {
            if (confirmedLabel.length === 0) return
            confirmed = true
            sbConfirmTimer.restart()
        }

        Timer {
            id: sbConfirmTimer
            interval: 1800
            repeat: false
            onTriggered: sbRoot.confirmed = false
        }

        implicitWidth: Math.max(sbBaseMetrics.implicitWidth + 24, sbRow.implicitWidth + 24)
        implicitHeight: 32
        Layout.preferredWidth: implicitWidth
        Layout.preferredHeight: implicitHeight
        radius: 16
        color: sbRoot.confirmed
            ? Theme.accentMuted
            : (sbArea.pressed ? Theme.capsulePressed : (sbArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg))
        border.width: 1
        border.color: sbRoot.confirmed
            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55)
            : Theme.capsuleBorder
        scale: sbArea.pressed ? 0.96 : 1.0
        Behavior on color { ColorAnimation { duration: 130 } }
        Behavior on border.color { ColorAnimation { duration: 130 } }
        Behavior on scale { NumberAnimation { duration: 90 } }

        // Hidden metric reference so width stays rock-steady when switching to confirmed state
        Text {
            id: sbBaseMetrics
            visible: false
            text: sbRoot.label
            font.family: Theme.fontBody
            font.pixelSize: 12
            font.weight: Font.Medium
        }

        Row {
            id: sbRow
            anchors.centerIn: parent
            spacing: 5

            IconGlyph {
                visible: sbRoot.confirmed
                anchors.verticalCenter: parent.verticalCenter
                name: "check"
                width: 13
                height: 13
                strokeWidth: 2.2
                color: Theme.accent
            }

            Text {
                id: sbLbl
                anchors.verticalCenter: parent.verticalCenter
                text: (sbRoot.confirmed && sbRoot.confirmedLabel.length > 0) ? sbRoot.confirmedLabel : sbRoot.label
                color: sbRoot.confirmed ? Theme.accent : Theme.ink
                font.family: Theme.fontBody
                font.pixelSize: 12
                font.weight: sbRoot.confirmed ? Font.DemiBold : Font.Medium
                Behavior on color { ColorAnimation { duration: 130 } }
            }
        }
        MouseArea {
            id: sbArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: sbRoot.clicked()
        }
    }
}
