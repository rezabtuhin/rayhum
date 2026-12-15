import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Native-feel macOS Liquid Glass Screenshot Preview Modal (Copy to Clipboard / Save to Device)
Item {
    id: root
    anchors.fill: parent
    visible: openProgress > 0.005

    property bool opened: false
    property bool resumeOnClose: false
    property bool copiedFeedback: false
    property bool savedFeedback: false
    property real openProgress: opened ? 1.0 : 0.0
    Behavior on openProgress { NumberAnimation { duration: 155; easing.type: Easing.OutCubic } }

    signal chooseFolderRequested(string currentDir)
    signal recaptureRequested(bool includeSubtitles)
    signal closedWithResume(bool shouldResume)
    signal toastRequested(string msg)

    onEnabledChanged: {
        if (enabled && opened) {
            modalScope.forceActiveFocus()
        }
    }

    function open(wasPlaying) {
        resumeOnClose = wasPlaying
        copiedFeedback = false
        savedFeedback = false
        nameInput.text = screenshotMgr.suggestedBaseName
        opened = true
        modalScope.forceActiveFocus()
    }

    function close() {
        if (!opened) return
        var shouldResume = resumeOnClose
        resumeOnClose = false
        opened = false
        copiedFeedback = false
        savedFeedback = false
        nameInput.focus = false
        screenshotMgr.clear()
        closedWithResume(shouldResume)
    }

    function handleEscape() {
        if (!opened) return false
        if (nameInput.activeFocus) {
            nameInput.focus = false
            modalScope.forceActiveFocus()
            return true
        }
        close()
        return true
    }

    function doCopy() {
        if (!screenshotMgr.hasImage || screenshotMgr.capturing) return
        if (screenshotMgr.copyToClipboard()) {
            copiedFeedback = true
            copiedTimer.restart()
        }
    }

    function doSave() {
        if (!screenshotMgr.hasImage || screenshotMgr.capturing) return
        var saved = screenshotMgr.saveToDevice(nameInput.text, screenshotMgr.format, screenshotMgr.saveDir)
        if (saved && saved.length > 0) {
            savedFeedback = true
            savedTimer.restart()
        }
    }

    Timer {
        id: copiedTimer
        interval: 2200
        onTriggered: root.copiedFeedback = false
    }

    Timer {
        id: savedTimer
        interval: 2400
        onTriggered: root.savedFeedback = false
    }

    Connections {
        target: screenshotMgr
        function onMetadataChanged() {
            if (root.opened && nameInput.text.trim().length === 0) {
                nameInput.text = screenshotMgr.suggestedBaseName
            }
        }
    }

    // Strict full-window backdrop blocker (blocks hover, clicks, right-clicks, wheel to background)
    Rectangle {
        anchors.fill: parent
        radius: Theme.activeWindowRadius
        color: Theme.isDark ? "#A806070A" : "#6610141C"
        opacity: root.openProgress

        HoverHandler { blocking: true }
        WheelHandler { onWheel: (event) => { event.accepted = true } }
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.AllButtons
            preventStealing: true
            onClicked: (mouse) => {
                if (mouse.button === Qt.LeftButton) root.close()
            }
        }
    }

    FocusScope {
        id: modalScope
        anchors.centerIn: parent
        width: Math.min(parent.width - 56, 820)
        height: Math.min(parent.height - 56, 640)
        opacity: root.openProgress
        scale: 0.94 + 0.06 * root.openProgress

        Keys.onPressed: (event) => {
            if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_C) {
                // Allow normal Ctrl+C text copy if user actively selected filename text
                if (!(nameInput.activeFocus && nameInput.selectedText.length > 0)) {
                    root.doCopy()
                    event.accepted = true
                }
            } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_S) {
                root.doSave()
                event.accepted = true
            }
        }

        // Liquid Glass Modal Surface
        Rectangle {
            id: card
            anchors.fill: parent
            radius: Theme.radiusWindow
            color: Theme.isDark ? "#F01C1D21" : "#F4F5F7FA"
            border.width: 1
            border.color: Theme.glassRim
            clip: true

            // Subtle top specular sheen
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: 1
                color: Theme.capsuleSheen
                opacity: 0.75
            }

            // Swallow all pointer/wheel interactions inside the modal card
            HoverHandler { blocking: true }
            WheelHandler { onWheel: (event) => { event.accepted = true } }
            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.AllButtons
                preventStealing: true
                onClicked: {
                    if (nameInput.activeFocus) {
                        nameInput.focus = false
                        modalScope.forceActiveFocus()
                    }
                }
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 20
                spacing: 14

                // =============================================================
                // HEADER BAR
                // =============================================================
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    Rectangle {
                        Layout.preferredWidth: 36
                        Layout.preferredHeight: 36
                        radius: 10
                        color: Theme.accentMuted
                        border.width: 1
                        border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.35)

                        IconGlyph {
                            anchors.centerIn: parent
                            name: "camera"
                            width: 18
                            height: 18
                            color: Theme.accent
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1

                        Text {
                            text: "Screenshot"
                            color: Theme.ink
                            font.family: Theme.fontDisplay
                            font.pixelSize: 16
                            font.weight: Font.DemiBold
                        }

                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: {
                                var parts = []
                                if (screenshotMgr.resolutionText.length > 0) parts.push(screenshotMgr.resolutionText)
                                if (screenshotMgr.timestampText.length > 0) parts.push(screenshotMgr.timestampText)
                                if (screenshotMgr.mediaTitle.length > 0) parts.push(screenshotMgr.mediaTitle)
                                return parts.length > 0 ? parts.join("  •  ") : "Capturing current video frame…"
                            }
                            color: Theme.muted
                            font.family: Theme.fontBody
                            font.pixelSize: 12
                        }
                    }

                    // Subtitle inclusion toggle pill (shown when video has subtitle tracks)
                    Rectangle {
                        visible: mpv.subtitleTracks.length > 0
                        Layout.preferredHeight: 32
                        Layout.preferredWidth: subToggleRow.implicitWidth + 20
                        radius: 16
                        color: screenshotMgr.includeSubtitles
                            ? Theme.accentMuted
                            : (subToggleMa.containsMouse ? Theme.capsuleHover : Theme.capsuleBg)
                        border.width: 1
                        border.color: screenshotMgr.includeSubtitles
                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45)
                            : Theme.capsuleBorder
                        Behavior on color { ColorAnimation { duration: 120 } }

                        Row {
                            id: subToggleRow
                            anchors.centerIn: parent
                            spacing: 6

                            IconGlyph {
                                anchors.verticalCenter: parent.verticalCenter
                                name: "subtitles"
                                width: 14
                                height: 14
                                color: screenshotMgr.includeSubtitles ? Theme.accent : Theme.muted
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: screenshotMgr.includeSubtitles ? "Subtitles: On" : "Subtitles: Off"
                                color: screenshotMgr.includeSubtitles ? Theme.accent : Theme.inkSoft
                                font.family: Theme.fontBody
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }
                        }

                        MouseArea {
                            id: subToggleMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            enabled: !screenshotMgr.capturing
                            onClicked: {
                                var next = !screenshotMgr.includeSubtitles
                                screenshotMgr.includeSubtitles = next
                                root.recaptureRequested(next)
                            }
                        }
                    }

                    // Circular Close Button
                    Rectangle {
                        Layout.preferredWidth: 32
                        Layout.preferredHeight: 32
                        radius: 16
                        color: closeMa.pressed ? Theme.capsulePressed
                            : (closeMa.containsMouse ? Theme.capsuleHover : Theme.capsuleBg)
                        border.width: 1
                        border.color: Theme.capsuleBorder
                        Behavior on color { ColorAnimation { duration: 110 } }

                        IconGlyph {
                            anchors.centerIn: parent
                            name: "close"
                            width: 13
                            height: 13
                            color: closeMa.containsMouse ? Theme.ink : Theme.muted
                        }

                        MouseArea {
                            id: closeMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.close()
                        }
                    }
                }

                // =============================================================
                // PREVIEW STAGE
                // =============================================================
                Rectangle {
                    id: previewFrame
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: 220
                    radius: 12
                    color: "#090A0E"
                    border.width: 1
                    border.color: Theme.isDark ? "#24FFFFFF" : "#22000000"
                    clip: true

                    Image {
                        id: previewImg
                        anchors.fill: parent
                        anchors.margins: 8
                        source: screenshotMgr.imageUrl
                        fillMode: Image.PreserveAspectFit
                        smooth: true
                        mipmap: true
                        cache: false
                        asynchronous: false
                        opacity: (screenshotMgr.hasImage && !screenshotMgr.capturing) ? 1.0 : 0.0
                        Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                    }

                    // Capturing state indicator
                    Column {
                        anchors.centerIn: parent
                        spacing: 10
                        visible: screenshotMgr.capturing

                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 34
                            height: 34
                            radius: 17
                            color: "transparent"
                            border.width: 2.5
                            border.color: Theme.accent
                            opacity: 0.85

                            RotationAnimation on rotation {
                                running: screenshotMgr.capturing
                                from: 0
                                to: 360
                                duration: 900
                                loops: Animation.Infinite
                            }

                            Rectangle {
                                width: 8
                                height: 8
                                radius: 4
                                color: "#090A0E"
                                anchors.top: parent.top
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.topMargin: -2
                            }
                        }

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "Capturing frame…"
                            color: "#C4CAD4"
                            font.family: Theme.fontBody
                            font.pixelSize: 13
                        }
                    }

                    // Error state with Retry button
                    Column {
                        anchors.centerIn: parent
                        spacing: 10
                        visible: !screenshotMgr.capturing && !screenshotMgr.hasImage && screenshotMgr.errorText.length > 0

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: screenshotMgr.errorText
                            color: "#FF6961"
                            font.family: Theme.fontBody
                            font.pixelSize: 13
                            font.weight: Font.Medium
                        }

                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 96
                            height: 32
                            radius: 16
                            color: retryMa.containsMouse ? Theme.capsuleHover : Theme.capsuleBg
                            border.width: 1
                            border.color: Theme.capsuleBorder

                            Text {
                                anchors.centerIn: parent
                                text: "Retry"
                                color: Theme.ink
                                font.family: Theme.fontBody
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }

                            MouseArea {
                                id: retryMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.recaptureRequested(screenshotMgr.includeSubtitles)
                                }
                            }
                        }
                    }
                }

                // =============================================================
                // EXPORT OPTIONS STRIP (Filename + Format + Target Folder)
                // =============================================================
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: exportCol.implicitHeight + 20
                    radius: 12
                    color: Theme.panel
                    border.width: 1
                    border.color: Theme.hairline

                    ColumnLayout {
                        id: exportCol
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 8

                        // Row 1: Filename input + Format selector
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            Text {
                                text: "File name"
                                color: Theme.muted
                                font.family: Theme.fontBody
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                Layout.preferredWidth: 62
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 34
                                radius: 9
                                color: Theme.isDark ? "#18FFFFFF" : "#A6FFFFFF"
                                border.width: 1
                                border.color: nameInput.activeFocus ? Theme.accent : Theme.capsuleBorder
                                Behavior on border.color { ColorAnimation { duration: 120 } }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    spacing: 6

                                    Item {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        clip: true

                                        TextInput {
                                            id: nameInput
                                            anchors.fill: parent
                                            verticalAlignment: TextInput.AlignVCenter
                                            color: Theme.ink
                                            selectionColor: Theme.accent
                                            selectedTextColor: Theme.onAccent
                                            font.family: Theme.fontBody
                                            font.pixelSize: 13
                                            selectByMouse: true
                                            Keys.onReturnPressed: root.doSave()
                                            Keys.onEnterPressed: root.doSave()
                                        }

                                        // Ensure native I-beam cursor when hovering text input
                                        MouseArea {
                                            anchors.fill: parent
                                            acceptedButtons: Qt.NoButton
                                            cursorShape: Qt.IBeamCursor
                                        }
                                    }

                                    Text {
                                        text: "." + screenshotMgr.format
                                        color: Theme.muted
                                        font.family: Theme.fontMono
                                        font.pixelSize: 12
                                        font.weight: Font.Medium
                                    }
                                }
                            }

                            // Format segmented selector (PNG / JPG / WebP)
                            Rectangle {
                                Layout.preferredHeight: 34
                                Layout.preferredWidth: fmtRow.implicitWidth + 8
                                radius: 9
                                color: Theme.isDark ? "#12FFFFFF" : "#66FFFFFF"
                                border.width: 1
                                border.color: Theme.capsuleBorder

                                Row {
                                    id: fmtRow
                                    anchors.centerIn: parent
                                    spacing: 3

                                    Repeater {
                                        model: screenshotMgr.availableFormats
                                        delegate: Rectangle {
                                            required property string modelData
                                            readonly property bool selected: screenshotMgr.format === modelData
                                            width: 48
                                            height: 26
                                            radius: 7
                                            color: selected ? Theme.accent : (fmtMa.containsMouse ? Theme.capsuleHover : "transparent")
                                            Behavior on color { ColorAnimation { duration: 110 } }

                                            Text {
                                                anchors.centerIn: parent
                                                text: modelData.toUpperCase()
                                                color: selected ? Theme.onAccent : Theme.inkSoft
                                                font.family: Theme.fontMono
                                                font.pixelSize: 11
                                                font.weight: Font.DemiBold
                                            }

                                            MouseArea {
                                                id: fmtMa
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: screenshotMgr.format = modelData
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Row 2: Save destination folder + Change button
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            Text {
                                text: "Save to"
                                color: Theme.muted
                                font.family: Theme.fontBody
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                Layout.preferredWidth: 62
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 32
                                radius: 9
                                color: Theme.isDark ? "#10FFFFFF" : "#70FFFFFF"
                                border.width: 1
                                border.color: Theme.hairline

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    spacing: 7

                                    IconGlyph {
                                        name: "folder"
                                        duotone: true
                                        width: 15
                                        height: 15
                                        color: Theme.muted
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        elide: Text.ElideMiddle
                                        text: screenshotMgr.saveDirDisplay
                                        color: Theme.inkSoft
                                        font.family: Theme.fontBody
                                        font.pixelSize: 12
                                    }
                                }
                            }

                            Rectangle {
                                Layout.preferredHeight: 32
                                Layout.preferredWidth: changeDirLbl.implicitWidth + 24
                                radius: 9
                                color: changeDirMa.pressed ? Theme.capsulePressed
                                    : (changeDirMa.containsMouse ? Theme.capsuleHover : Theme.capsuleBg)
                                border.width: 1
                                border.color: Theme.capsuleBorder
                                Behavior on color { ColorAnimation { duration: 110 } }

                                Text {
                                    id: changeDirLbl
                                    anchors.centerIn: parent
                                    text: "Change…"
                                    color: Theme.ink
                                    font.family: Theme.fontBody
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                }

                                MouseArea {
                                    id: changeDirMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.chooseFolderRequested(screenshotMgr.saveDir)
                                }
                            }
                        }
                    }
                }

                // =============================================================
                // FOOTER ACTION BAR (Status + Copy to Clipboard + Save to Device)
                // =============================================================
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    // Status / Show-in-folder pill on the left
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        // Saved confirmation + Show in folder button
                        Row {
                            visible: screenshotMgr.savedPath.length > 0
                            spacing: 8

                            Row {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 5

                                IconGlyph {
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: "check"
                                    width: 15
                                    height: 15
                                    color: "#34C759"
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "Saved"
                                    color: "#34C759"
                                    font.family: Theme.fontBody
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                }
                            }

                            Rectangle {
                                height: 28
                                width: revealLbl.implicitWidth + 20
                                radius: 14
                                color: revealMa.containsMouse ? Theme.capsuleHover : Theme.capsuleBg
                                border.width: 1
                                border.color: Theme.capsuleBorder

                                Text {
                                    id: revealLbl
                                    anchors.centerIn: parent
                                    text: "Show in folder"
                                    color: Theme.ink
                                    font.family: Theme.fontBody
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                }

                                MouseArea {
                                    id: revealMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: mediaLib.revealInFileManager(screenshotMgr.savedPath)
                                }
                            }
                        }

                        // Subtle shortcut hint / error message when not yet saved
                        Text {
                            visible: screenshotMgr.savedPath.length === 0
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: screenshotMgr.errorText.length > 0
                                ? screenshotMgr.errorText
                                : (root.copiedFeedback ? "Copied image to clipboard" : "Ctrl+C to copy  •  Ctrl+S to save  •  Esc to close")
                            color: screenshotMgr.errorText.length > 0
                                ? "#FF6961"
                                : (root.copiedFeedback ? Theme.accent : Theme.muted)
                            font.family: Theme.fontBody
                            font.pixelSize: 12
                        }
                    }

                    // Copy to Clipboard button
                    Rectangle {
                        Layout.preferredHeight: 38
                        Layout.preferredWidth: copyRow.implicitWidth + 30
                        radius: 19
                        opacity: (screenshotMgr.hasImage && !screenshotMgr.capturing) ? 1.0 : 0.45
                        color: root.copiedFeedback
                            ? Theme.accentMuted
                            : (copyMa.pressed ? Theme.capsulePressed
                                : (copyMa.containsMouse ? Theme.capsuleHover : Theme.capsuleBg))
                        border.width: 1
                        border.color: root.copiedFeedback
                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55)
                            : Theme.capsuleBorder
                        scale: copyMa.pressed ? 0.96 : 1.0
                        Behavior on color { ColorAnimation { duration: 120 } }
                        Behavior on scale { NumberAnimation { duration: 90 } }

                        Row {
                            id: copyRow
                            anchors.centerIn: parent
                            spacing: 7

                            IconGlyph {
                                anchors.verticalCenter: parent.verticalCenter
                                name: root.copiedFeedback ? "check" : "copy"
                                width: 15
                                height: 15
                                color: root.copiedFeedback ? Theme.accent : Theme.ink
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: root.copiedFeedback ? "Copied!" : "Copy to clipboard"
                                color: root.copiedFeedback ? Theme.accent : Theme.ink
                                font.family: Theme.fontBody
                                font.pixelSize: 13
                                font.weight: Font.Medium
                            }
                        }

                        MouseArea {
                            id: copyMa
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: screenshotMgr.hasImage && !screenshotMgr.capturing
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.doCopy()
                        }
                    }

                    // Save to Device primary Accent CTA button
                    Rectangle {
                        Layout.preferredHeight: 38
                        Layout.preferredWidth: saveRow.implicitWidth + 32
                        radius: 19
                        opacity: (screenshotMgr.hasImage && !screenshotMgr.capturing) ? 1.0 : 0.45
                        color: saveMa.pressed ? Qt.darker(Theme.accent, 1.12)
                            : (saveMa.containsMouse ? Theme.accentHover : Theme.accent)
                        scale: saveMa.pressed ? 0.96 : 1.0
                        Behavior on color { ColorAnimation { duration: 120 } }
                        Behavior on scale { NumberAnimation { duration: 90 } }

                        Row {
                            id: saveRow
                            anchors.centerIn: parent
                            spacing: 7

                            IconGlyph {
                                anchors.verticalCenter: parent.verticalCenter
                                name: root.savedFeedback ? "check" : "download"
                                width: 15
                                height: 15
                                color: Theme.onAccent
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: root.savedFeedback ? "Saved!" : "Save to device"
                                color: Theme.onAccent
                                font.family: Theme.fontBody
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                            }
                        }

                        MouseArea {
                            id: saveMa
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: screenshotMgr.hasImage && !screenshotMgr.capturing
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.doSave()
                        }
                    }
                }
            }
        }
    }
}
