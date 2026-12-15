import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../components"

SmoothScrollView {
    id: root
    contentWidth: width
    contentHeight: mainCol.implicitHeight + 56

    signal addFolderRequested(string kind)
    signal customColorRequested(color currentColor)

    readonly property bool twoColumns: mainCol.width >= 920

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

    ColumnLayout {
        id: mainCol
        width: Math.max(320, root.width - Theme.pagePadding * 2)
        x: Theme.pagePadding
        y: 22
        spacing: 22

        RowLayout {
            Layout.fillWidth: true
            Text {
                text: "Settings"
                color: Theme.ink
                font.family: Theme.fontDisplay
                font.pixelSize: 28
                font.weight: Font.Bold
                font.letterSpacing: -0.4
                Layout.fillWidth: true
            }
            Rectangle {
                Layout.preferredWidth: verLbl.implicitWidth + 18
                Layout.preferredHeight: 26
                radius: 13
                color: Theme.capsuleBg
                border.width: 1
                border.color: Theme.capsuleBorder
                Text {
                    id: verLbl
                    anchors.centerIn: parent
                    text: mpv.mpvVersion
                    color: Theme.muted
                    font.family: Theme.fontMono
                    font.pixelSize: 11
                    font.weight: Font.Medium
                }
            }
        }

        // Responsive Grid: 2 balanced columns on wide screens (>= 920px), 1 full-width column on narrow screens
        GridLayout {
            id: cardsGrid
            Layout.fillWidth: true
            columns: root.twoColumns ? 2 : 1
            columnSpacing: 22
            rowSpacing: 22

            // LEFT COLUMN: Appearance, Playback, Video & GPU Engine, Audio & Subtitles, About
            ColumnLayout {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.alignment: Qt.AlignTop
                spacing: 22

        // 0. Appearance (Device theme default, Dark mode, Light mode)
        SettingsCard {
            heading: "Appearance"

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 10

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
                    spacing: 12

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
                            radius: 13
                            color: isSel ? Theme.accentMuted : (tcArea.containsMouse ? Theme.panelHover : (Theme.isDark ? "#0DFFFFFF" : "#80FFFFFF"))
                            border.width: isSel ? 2 : 1
                            border.color: isSel ? Theme.accent : (tcArea.containsMouse ? Theme.hairlineStrong : Theme.hairline)
                            scale: tcArea.pressed ? 0.97 : 1.0
                            Behavior on color { ColorAnimation { duration: 130 } }
                            Behavior on border.color { ColorAnimation { duration: 130 } }
                            Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 12
                                spacing: 8

                                // Mini glassmorphic Finder split-window preview swatch
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Rectangle {
                                        Layout.preferredWidth: 48
                                        Layout.preferredHeight: 32
                                        radius: 7
                                        clip: true
                                        border.width: 1
                                        border.color: Theme.hairlineStrong
                                        color: modelData.value === "light" ? "#E8ECF2" : "#232325"

                                        // Right half light for split Device swatch
                                        Rectangle {
                                            visible: modelData.value === "system"
                                            anchors.top: parent.top
                                            anchors.bottom: parent.bottom
                                            anchors.right: parent.right
                                            width: parent.width / 2
                                            color: "#E8ECF2"
                                        }

                                        // Mini full-height split frosted glass sidebar
                                        Rectangle {
                                            anchors.left: parent.left
                                            anchors.top: parent.top
                                            anchors.bottom: parent.bottom
                                            width: 15
                                            color: modelData.value === "light" ? "#F3F6FA" : "#151517"

                                            // Tiny rimmed glass selection pill inside sidebar preview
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

                                        // Vertical split divider inside preview
                                        Rectangle {
                                            x: 15
                                            anchors.top: parent.top
                                            anchors.bottom: parent.bottom
                                            width: 1
                                            color: modelData.value === "light" ? "#B8FFFFFF" : "#24FFFFFF"
                                        }

                                        // Mini accent play pill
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
                                        width: 18
                                        height: 18
                                        color: themeCard.isSel ? Theme.accent : Theme.inkSoft
                                    }
                                }

                                // Label + live caption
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

            Rectangle {
                Layout.fillWidth: true
                height: 1
                color: Theme.hairline
            }

            // Custom Accent Color Selector (presets + Liquid Glass ColorPickerModal + hex input + reset)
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
                            text: "Customize buttons, highlights, active indicators, and the video seekbar."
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

                // Curated circular swatches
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

                            // Outer selection ring
                            Rectangle {
                                anchors.fill: parent
                                radius: 17
                                color: "transparent"
                                border.width: swItem.isSel ? 2 : 0
                                border.color: swItem.swCol
                            }

                            // Inner color circle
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

                // Custom Color Picker Dialog trigger + Direct Hex Input
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Rectangle {
                        Layout.preferredWidth: customPickRow.implicitWidth + 28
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

                    // Inline #RRGGBB hex editor
                    Rectangle {
                        Layout.preferredWidth: 124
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
                                    if (clean.length === 6) {
                                        appSettings.accentColor = "#" + clean
                                    }
                                }
                                onAccepted: {
                                    var clean = text.replace(/[^0-9a-fA-F]/g, "").toUpperCase()
                                    if (clean.length === 6) {
                                        appSettings.accentColor = "#" + clean
                                    } else {
                                        text = Theme.accent.toString().replace("#", "").toUpperCase()
                                    }
                                    focus = false
                                }
                                onActiveFocusChanged: {
                                    if (!activeFocus) {
                                        text = Theme.accent.toString().replace("#", "").toUpperCase()
                                    }
                                }
                            }
                        }
                    }

                    Item { Layout.fillWidth: true }
                }
            }
        }

        // 1. Playback & Experience
        SettingsCard {
            heading: "Playback"

            ToggleRow {
                title: "Resume playback"
                description: "Restore exact position, audio/subtitle tracks, speed, and picture settings where you left off."
                checked: appSettings.resumePlayback
                onToggled: (v) => appSettings.resumePlayback = v
            }

            ToggleRow {
                title: "Open theater on play"
                description: "Switch to full-window cinema view when starting a video."
                checked: appSettings.autoOpenTheater
                onToggled: (v) => appSettings.autoOpenTheater = v
            }

            ToggleRow {
                title: "System media controls"
                description: "Show artwork and playback controls in the taskbar preview, media widget, and hardware media keys."
                checked: appSettings.mediaControls
                onToggled: (v) => appSettings.mediaControls = v
            }
        }

        // 2. Picture & GPU Engine (exposing real libmpv power cleanly!)
        SettingsCard {
            heading: "Video & GPU engine"

            ChoiceRow {
                title: "Quality profile"
                description: "Selects mpv scaling, antiringing, and HDR processing presets."
                currentValue: appSettings.qualityProfile
                choices: [
                    { value: "high-quality", label: "High quality" },
                    { value: "default", label: "Balanced" },
                    { value: "fast", label: "Fast" },
                    { value: "low-latency", label: "Low latency" }
                ]
                onSelected: (v) => appSettings.qualityProfile = v
            }

            ChoiceRow {
                title: "Hardware decoding"
                description: "Offload H.264/HEVC/AV1/VP9 decoding to your GPU (VA-API, NVDEC, Vulkan)."
                currentValue: appSettings.hwdec
                choices: [
                    { value: "auto-safe", label: "Auto (safe)" },
                    { value: "auto-copy", label: "Auto (copy-back)" },
                    { value: "vaapi", label: "VA-API" },
                    { value: "no", label: "Software" }
                ]
                onSelected: (v) => appSettings.hwdec = v
            }

            ChoiceRow {
                title: "HDR tone mapping"
                description: "Maps HDR10, HLG, and Dolby Vision content to your display."
                currentValue: appSettings.toneMapping
                choices: [
                    { value: "auto", label: "Auto" },
                    { value: "spline", label: "Spline" },
                    { value: "bt.2390", label: "BT.2390" },
                    { value: "reinhard", label: "Reinhard" },
                    { value: "clip", label: "Clip" }
                ]
                onSelected: (v) => appSettings.toneMapping = v
            }

            ToggleRow {
                title: "Debanding filter"
                description: "Smooths color banding artifacts in compressed 8-bit videos."
                checked: appSettings.deband
                onToggled: (v) => appSettings.deband = v
            }
        }

        // 3. Audio & Subtitles
        SettingsCard {
            heading: "Audio & Subtitles"

            ToggleRow {
                title: "Preserve audio pitch"
                description: "Keep voices natural when changing playback speed (scaletempo2)."
                checked: appSettings.pitchCorrection
                onToggled: (v) => appSettings.pitchCorrection = v
            }

            ChoiceRow {
                title: "ReplayGain loudness normalization"
                description: "Normalize volume levels across music tracks or albums."
                currentValue: appSettings.replayGain
                choices: [
                    { value: "no", label: "Off" },
                    { value: "track", label: "Track" },
                    { value: "album", label: "Album" }
                ]
                onSelected: (v) => appSettings.replayGain = v
            }

            ToggleRow {
                title: "Hide hearing-impaired (SDH) cues"
                description: "Automatically strip speaker tags and sound descriptions like [music playing]."
                checked: appSettings.filterSdh
                onToggled: (v) => appSettings.filterSdh = v
            }

            ChoiceRow {
                title: "Online stream max resolution (yt-dlp)"
                description: "Preferred quality ceiling when streaming web URLs."
                currentValue: appSettings.ytdlMaxRes
                choices: [
                    { value: "best", label: "Best available" },
                    { value: "1080", label: "1080p" },
                    { value: "720", label: "720p" }
                ]
                onSelected: (v) => appSettings.ytdlMaxRes = v
            }
        }

        // 4. About & Reset
        SettingsCard {
            heading: "About"

            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                Image {
                    Layout.preferredWidth: 38
                    Layout.preferredHeight: 38
                    source: "qrc:/qt/qml/Rayhum/assets/app-icon-tight.png"
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                    mipmap: true
                }

                Column {
                    Layout.fillWidth: true
                    spacing: 2
                    Text {
                        text: "Rayhum"
                        color: Theme.ink
                        font.family: Theme.fontDisplay
                        font.pixelSize: 15
                        font.weight: Font.DemiBold
                    }
                    Text {
                        text: "Powered by libmpv (" + mpv.mpvVersion + ")"
                        color: Theme.muted
                        font.family: Theme.fontBody
                        font.pixelSize: 12
                    }
                }

                SmallBtn {
                    label: "Reset defaults"
                    onClicked: appSettings.resetDefaults()
                }
            }
        }
            } // end Left Column

            // RIGHT COLUMN: Dedicated Lyrics (ytm-rs style), Lyrics Sources, Library Folders
            ColumnLayout {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.alignment: Qt.AlignTop
                spacing: 22

        // 5. Dedicated Lyrics Section (Display, Timing, Active Track, Cache — modeled after ytm-rs)
        SettingsCard {
            heading: "Lyrics"

            // Active track controls (shown whenever an audio track has lyrics loaded)
            Rectangle {
                id: activeTrackCard
                visible: lyricsMgr.hasLyrics
                Layout.fillWidth: true
                Layout.preferredHeight: activeTrackCol.implicitHeight + 24
                radius: Theme.radiusCard
                color: Theme.isDark ? "#0DFFFFFF" : "#88FFFFFF"
                border.width: 1
                border.color: Theme.hairline

                property bool copiedFeedback: false
                Timer {
                    id: copiedFeedbackTimer
                    interval: 1500
                    onTriggered: activeTrackCard.copiedFeedback = false
                }

                ColumnLayout {
                    id: activeTrackCol
                    anchors.fill: parent
                    anchors.margins: 12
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

                    // Per-track source selector (only when multiple enabled sources matched this song)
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
                                        width: 7
                                        height: 7
                                        radius: 3.5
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

                    // Per-song timing offset (shown for synced tracks)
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
            }

            // Display controls
            StepperRow {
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
                title: "Background vocals"
                description: "Show secondary backing vocal lines from Apple TTML and enhanced LRC."
                checked: lyricsMgr.showBgVocals
                onToggled: (v) => lyricsMgr.showBgVocals = v
            }

            ToggleRow {
                title: "Romanization & translations"
                description: "Display pronunciation or translation sub-lines when shipped with lyrics."
                checked: lyricsMgr.showSubLines
                onToggled: (v) => lyricsMgr.showSubLines = v
            }

            ToggleRow {
                title: "Quick line transitions"
                description: "Scroll more snappily when moving to the next lyric line."
                checked: lyricsMgr.quickScroll
                onToggled: (v) => lyricsMgr.quickScroll = v
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: Theme.hairline }

            Text {
                text: "Timing"
                color: Theme.muted
                font.family: Theme.fontDisplay
                font.pixelSize: 12
                font.weight: Font.DemiBold
                font.letterSpacing: 0.4
            }

            StepperRow {
                title: "Timing offset"
                description: "Shift all lyrics earlier (−) or later (+), e.g. for Bluetooth audio delay."
                valueText: root.formatSecOffset(lyricsMgr.globalOffset)
                modified: Math.abs(lyricsMgr.globalOffset) >= 0.05
                onDecrement: lyricsMgr.adjustGlobalOffset(-0.1)
                onIncrement: lyricsMgr.adjustGlobalOffset(0.1)
                onReset: lyricsMgr.resetGlobalOffset()
            }

            StepperRow {
                title: "Word-synced trim"
                description: "Fine-tune timing specifically for syllable and word-synced lyrics."
                valueText: root.formatSecOffset(lyricsMgr.wordTrim)
                modified: Math.abs(lyricsMgr.wordTrim) >= 0.05
                onDecrement: lyricsMgr.adjustWordTrim(-0.1)
                onIncrement: lyricsMgr.adjustWordTrim(0.1)
                onReset: lyricsMgr.resetWordTrim()
            }

            StepperRow {
                title: "Line-synced trim"
                description: "Fine-tune timing specifically for line-synced LRC lyrics."
                valueText: root.formatSecOffset(lyricsMgr.lineTrim)
                modified: Math.abs(lyricsMgr.lineTrim) >= 0.05
                onDecrement: lyricsMgr.adjustLineTrim(-0.1)
                onIncrement: lyricsMgr.adjustLineTrim(0.1)
                onReset: lyricsMgr.resetLineTrim()
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: Theme.hairline }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Text {
                    Layout.fillWidth: true
                    text: lyricsMgr.cachedTrackCount === 1
                        ? "1 cached track"
                        : (lyricsMgr.cachedTrackCount + " cached tracks")
                    color: Theme.muted
                    font.family: Theme.fontBody
                    font.pixelSize: 12
                }

                SmallBtn {
                    label: "Clear cache"
                    onClicked: lyricsMgr.clearCache()
                }

                SmallBtn {
                    label: "Reset lyrics"
                    onClicked: lyricsMgr.resetLyricsDefaults()
                }
            }
        }

        // 6. Lyrics Sources Priority & Enable/Disable (modeled directly on ytm-rs Settings > Lyrics > Sources)
        SettingsCard {
            heading: "Lyrics sources"

            Text {
                Layout.fillWidth: true
                text: "The first enabled source with lyrics for a song is shown. Toggle sources on or off and reorder priority."
                color: Theme.muted
                font.family: Theme.fontBody
                font.pixelSize: 12
                wrapMode: Text.WordWrap
            }

            Column {
                Layout.fillWidth: true
                spacing: 4

                Repeater {
                    id: providerRepeater
                    model: lyricsMgr.providerOrder

                    delegate: Rectangle {
                        id: provRow
                        readonly property bool isOn: modelData.enabled === true
                        readonly property color kindCol: root.syncBadgeColor(modelData.syncKind)
                        width: parent.width
                        height: 38
                        radius: 11
                        color: provArea.containsMouse ? Theme.panelHover : (Theme.isDark ? "#0CFFFFFF" : "#80FFFFFF")
                        border.width: 1
                        border.color: Theme.hairline
                        Behavior on color { ColorAnimation { duration: 100 } }

                        MouseArea {
                            id: provArea
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.NoButton
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 8
                            spacing: 10

                            // Compact toggle switch
                            Rectangle {
                                Layout.preferredWidth: 34
                                Layout.preferredHeight: 20
                                radius: 10
                                color: provRow.isOn ? Theme.accent : Theme.panelActive
                                border.width: 1
                                border.color: provRow.isOn ? Theme.accent : Theme.hairlineStrong
                                Behavior on color { ColorAnimation { duration: 120 } }

                                Rectangle {
                                    width: 14; height: 14; radius: 7
                                    color: "#FFFFFF"
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: provRow.isOn ? parent.width - width - 3 : 3
                                    Behavior on x { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: lyricsMgr.setProviderEnabled(modelData.key, !provRow.isOn)
                                }
                            }

                            // Provider name
                            Text {
                                text: modelData.name
                                color: provRow.isOn ? Theme.ink : Theme.muted
                                font.family: Theme.fontBody
                                font.pixelSize: 13
                                font.weight: provRow.isOn ? Font.Medium : Font.Normal
                                elide: Text.ElideRight
                            }

                            // Colored sync-quality badge
                            Rectangle {
                                Layout.preferredWidth: kindLbl.implicitWidth + 12
                                Layout.preferredHeight: 20
                                radius: 10
                                color: Qt.rgba(provRow.kindCol.r, provRow.kindCol.g, provRow.kindCol.b, Theme.isDark ? 0.16 : 0.12)
                                opacity: provRow.isOn ? 1.0 : 0.50

                                Text {
                                    id: kindLbl
                                    anchors.centerIn: parent
                                    text: root.syncBadgeLabel(modelData.syncKind)
                                    color: provRow.kindCol
                                    font.family: Theme.fontBody
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                }
                            }

                            Item { Layout.fillWidth: true }

                            // Move Up
                            Rectangle {
                                readonly property bool canUp: index > 0
                                Layout.preferredWidth: 26
                                Layout.preferredHeight: 24
                                radius: 6
                                color: canUp && upArea.containsMouse ? Theme.panelActive : "transparent"
                                opacity: canUp ? 1.0 : 0.30

                                Text {
                                    anchors.centerIn: parent
                                    text: "↑"
                                    color: Theme.ink
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                }

                                MouseArea {
                                    id: upArea
                                    anchors.fill: parent
                                    enabled: parent.canUp
                                    hoverEnabled: true
                                    cursorShape: parent.canUp ? Qt.PointingHandCursor : Qt.ArrowCursor
                                    onClicked: lyricsMgr.moveProvider(index, index - 1)
                                }
                            }

                            // Move Down
                            Rectangle {
                                readonly property bool canDown: index + 1 < providerRepeater.count
                                Layout.preferredWidth: 26
                                Layout.preferredHeight: 24
                                radius: 6
                                color: canDown && downArea.containsMouse ? Theme.panelActive : "transparent"
                                opacity: canDown ? 1.0 : 0.30

                                Text {
                                    anchors.centerIn: parent
                                    text: "↓"
                                    color: Theme.ink
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                }

                                MouseArea {
                                    id: downArea
                                    anchors.fill: parent
                                    enabled: parent.canDown
                                    hoverEnabled: true
                                    cursorShape: parent.canDown ? Qt.PointingHandCursor : Qt.ArrowCursor
                                    onClicked: lyricsMgr.moveProvider(index, index + 1)
                                }
                            }
                        }
                    }
                }
            }
        }

        // 7. Library Folders
        SettingsCard {
            heading: "Library folders"

            Flow {
                Layout.fillWidth: true
                spacing: 8

                SmallBtn { label: "Add video folder"; onClicked: root.addFolderRequested("video") }
                SmallBtn { label: "Add music folder"; onClicked: root.addFolderRequested("music") }
                SmallBtn { label: mediaLib.scanning ? "Scanning..." : "Rescan now"; onClicked: mediaLib.rescan() }
                SmallBtn { label: "Clear watch history"; onClicked: mediaLib.clearHistory() }
            }

            Repeater {
                model: mediaLib.libraryFolders
                delegate: Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 42
                    radius: 11
                    color: Theme.isDark ? "#0CFFFFFF" : "#80FFFFFF"
                    border.width: 1; border.color: Theme.hairline

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12; anchors.rightMargin: 10
                        spacing: 10

                        IconGlyph {
                            name: modelData.kind === "music" ? "music" : "videos"
                            duotone: true
                            width: 16; height: 16; color: Theme.inkSoft
                        }
                        Text {
                            text: modelData.path
                            color: Theme.inkSoft
                            font.family: Theme.fontBody
                            font.pixelSize: 13
                            elide: Text.ElideMiddle
                            Layout.fillWidth: true
                        }
                        Text {
                            text: modelData.kind === "music" ? "Music" : "Videos"
                            color: Theme.muted
                            font.family: Theme.fontBody
                            font.pixelSize: 12
                        }
                        Rectangle {
                            Layout.preferredWidth: 26; Layout.preferredHeight: 26; radius: 13
                            color: rfArea.containsMouse ? Theme.capsuleHover : "transparent"
                            IconGlyph { anchors.centerIn: parent; name: "close"; width: 11; height: 11; color: Theme.muted }
                            MouseArea {
                                id: rfArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: mediaLib.removeFolder(modelData.path)
                            }
                        }
                    }
                }
            }
        }
            } // end Right Column
        } // end cardsGrid
    }

    component SettingsCard: Rectangle {
        property string heading: ""
        default property alias body: innerCol.data

        Layout.fillWidth: true
        Layout.preferredHeight: cardCol.implicitHeight + 36
        radius: 16
        color: Theme.panel
        border.width: 1
        border.color: Theme.hairline

        // Subtle macOS glass inner top highlight in Dark Mode
        Rectangle {
            visible: Theme.isDark
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 16
            anchors.rightMargin: 16
            anchors.topMargin: 1
            height: 1
            color: "#14FFFFFF"
        }

        ColumnLayout {
            id: cardCol
            anchors.fill: parent
            anchors.margins: 18
            spacing: 14

            Text {
                text: parent.parent.heading
                color: Theme.ink
                font.family: Theme.fontDisplay
                font.pixelSize: 16
                font.weight: Font.DemiBold
                font.letterSpacing: -0.2
            }

            ColumnLayout {
                id: innerCol
                Layout.fillWidth: true
                spacing: 14
            }
        }
    }

    component ToggleRow: RowLayout {
        property string title: ""
        property string description: ""
        property bool checked: false
        signal toggled(bool value)

        Layout.fillWidth: true
        spacing: 16

        Column {
            Layout.fillWidth: true
            spacing: 2
            Text { text: parent.parent.title; color: Theme.ink; font.family: Theme.fontBody; font.pixelSize: 14; font.weight: Font.Medium }
            Text { text: parent.parent.description; color: Theme.muted; font.family: Theme.fontBody; font.pixelSize: 12; wrapMode: Text.WordWrap; width: parent.width }
        }

        // Authentic macOS pill toggle switch
        Rectangle {
            Layout.preferredWidth: 44
            Layout.preferredHeight: 24
            radius: 12
            color: parent.checked ? Theme.accent : (Theme.isDark ? "#28FFFFFF" : "#22000000")
            border.width: 1
            border.color: parent.checked ? "#28FFFFFF" : Theme.hairline
            Behavior on color { ColorAnimation { duration: 140 } }

            Rectangle {
                width: 20; height: 20; radius: 10
                color: "#FFFFFF"
                border.width: Theme.isDark ? 0 : 1
                border.color: "#18000000"
                anchors.verticalCenter: parent.verticalCenter
                x: parent.parent.checked ? parent.width - width - 2 : 2
                Behavior on x { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: parent.parent.toggled(!parent.parent.checked)
            }
        }
    }

    component ChoiceRow: ColumnLayout {
        property string title: ""
        property string description: ""
        property string currentValue: ""
        property var choices: []
        signal selected(string value)

        Layout.fillWidth: true
        spacing: 8

        Column {
            Layout.fillWidth: true
            spacing: 2
            Text { text: parent.parent.title; color: Theme.ink; font.family: Theme.fontBody; font.pixelSize: 14; font.weight: Font.Medium }
            Text { text: parent.parent.description; color: Theme.muted; font.family: Theme.fontBody; font.pixelSize: 12; wrapMode: Text.WordWrap; width: parent.width }
        }

        Flow {
            Layout.fillWidth: true
            spacing: 8
            Repeater {
                model: parent.parent.choices
                delegate: Rectangle {
                    readonly property bool isSel: parent.parent.currentValue === modelData.value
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
                        onClicked: parent.parent.parent.selected(modelData.value)
                    }
                }
            }
        }
    }

    component SmallBtn: Rectangle {
        property string label: ""
        signal clicked()
        implicitWidth: sbLbl.implicitWidth + 24
        implicitHeight: 32
        Layout.preferredWidth: implicitWidth
        Layout.preferredHeight: implicitHeight
        radius: 16
        color: sbArea.pressed ? Theme.capsulePressed : (sbArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg)
        border.width: 1; border.color: Theme.capsuleBorder
        scale: sbArea.pressed ? 0.96 : 1.0
        Behavior on color { ColorAnimation { duration: 110 } }
        Behavior on scale { NumberAnimation { duration: 90 } }
        Text { id: sbLbl; anchors.centerIn: parent; text: parent.label; color: Theme.ink; font.family: Theme.fontBody; font.pixelSize: 12; font.weight: Font.Medium }
        MouseArea { id: sbArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: parent.clicked() }
    }

    component StepperRow: RowLayout {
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

        Layout.fillWidth: true
        spacing: 16

        Column {
            Layout.fillWidth: true
            spacing: 2
            Text { text: stepRoot.title; color: Theme.ink; font.family: Theme.fontBody; font.pixelSize: 14; font.weight: Font.Medium }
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

        Rectangle {
            Layout.preferredWidth: stepCtrlRow.implicitWidth + 8
            Layout.preferredHeight: 32
            radius: 16
            color: Theme.capsuleBg
            border.width: 1
            border.color: stepRoot.modified ? Theme.accent : Theme.capsuleBorder

            Row {
                id: stepCtrlRow
                anchors.centerIn: parent
                spacing: 2

                Rectangle {
                    width: 24; height: 24; radius: 12
                    color: stepRoot.canDecrement && stDecArea.containsMouse ? Theme.capsuleHover : "transparent"
                    opacity: stepRoot.canDecrement ? 1.0 : 0.35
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
                    width: Math.max(54, stValLbl.implicitWidth + 12); height: 24; radius: 12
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
                    width: 24; height: 24; radius: 12
                    color: stepRoot.canIncrement && stIncArea.containsMouse ? Theme.capsuleHover : "transparent"
                    opacity: stepRoot.canIncrement ? 1.0 : 0.35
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
}
