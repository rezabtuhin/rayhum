import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts

// Native-feel macOS Liquid Glass Color Picker Modal (replaces default OS ColorDialog)
Item {
    id: root
    anchors.fill: parent
    visible: openProgress > 0.005

    property bool opened: false
    property real openProgress: opened ? 1.0 : 0.0
    Behavior on openProgress { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

    property string modalTitle: "Choose accent color"
    property color initialColor: Theme.accent
    property real hue: 0.60      // [0, 1)
    property real sat: 0.70      // [0, 1]
    property real val: 1.00      // [0, 1]

    readonly property color pickedColor: Qt.hsva(hue, sat, val, 1.0)
    readonly property color pureHueColor: Qt.hsva(hue, 1.0, 1.0, 1.0)
    readonly property color onPickedColor: (0.299 * pickedColor.r + 0.587 * pickedColor.g + 0.114 * pickedColor.b) > 0.66
        ? "#111318" : "#FFFFFF"

    readonly property var quickSwatches: [
        "#4C8BFF", "#FF9500", "#FF3B5C", "#34C759", "#30D5C8",
        "#5E5CE6", "#AF52DE", "#FF2D55", "#FFD60A", "#A2AAAD"
    ]

    signal accepted(string hexColor)
    signal resetRequested()

    function toHex6(c) {
        var r = Math.max(0, Math.min(255, Math.round(c.r * 255))).toString(16).padStart(2, "0")
        var g = Math.max(0, Math.min(255, Math.round(c.g * 255))).toString(16).padStart(2, "0")
        var b = Math.max(0, Math.min(255, Math.round(c.b * 255))).toString(16).padStart(2, "0")
        return ("#" + r + g + b).toUpperCase()
    }

    function setFromColor(c) {
        var col = Qt.color(c)
        var r = col.r, g = col.g, b = col.b
        var max = Math.max(r, g, b)
        var min = Math.min(r, g, b)
        var d = max - min
        var h = root.hue
        if (d > 0.0001) {
            if (max === r) h = ((g - b) / d + (g < b ? 6 : 0)) / 6
            else if (max === g) h = ((b - r) / d + 2) / 6
            else h = ((r - g) / d + 4) / 6
        }
        root.hue = Math.max(0.0, Math.min(0.9999, h))
        root.sat = max > 0.0001 ? (d / max) : 0.0
        root.val = max
        syncHexText()
    }

    function syncHexText() {
        if (!hexField.activeFocus) {
            hexField.text = toHex6(pickedColor).slice(1)
        }
    }

    function openPicker(currentColor, title) {
        modalTitle = (title && title.length > 0) ? title : "Choose accent color"
        initialColor = Qt.color(currentColor || Theme.accent)
        setFromColor(initialColor)
        hexField.text = toHex6(pickedColor).slice(1)
        opened = true
        pickerScope.forceActiveFocus()
    }

    function close() {
        if (!opened) return
        opened = false
        hexField.focus = false
    }

    function handleEscape() {
        if (!opened) return false
        if (hexField.activeFocus) {
            hexField.focus = false
            syncHexText()
            pickerScope.forceActiveFocus()
            return true
        }
        close()
        return true
    }

    function applySelection() {
        var hex = toHex6(pickedColor)
        accepted(hex)
        close()
    }

    onHueChanged: syncHexText()
    onSatChanged: syncHexText()
    onValChanged: syncHexText()

    // Strict full-window backdrop blocker
    Rectangle {
        anchors.fill: parent
        radius: Theme.activeWindowRadius
        color: Theme.isDark ? "#9E06070A" : "#5610141C"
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
        id: pickerScope
        anchors.centerIn: parent
        width: Math.min(parent.width - 48, 396)
        height: contentCol.implicitHeight + 36
        opacity: root.openProgress
        scale: 0.94 + 0.06 * root.openProgress

        Keys.onReturnPressed: root.applySelection()
        Keys.onEnterPressed: root.applySelection()

        Rectangle {
            id: card
            anchors.fill: parent
            radius: Theme.radiusWindow
            color: Theme.isDark ? "#F21C1D22" : "#F5F6F8FB"
            border.width: 1
            border.color: Theme.glassRim
            clip: true

            // Top glass specular edge highlight
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: 1
                color: Theme.capsuleSheen
                opacity: 0.8
            }

            // Swallow all pointer/wheel interactions inside the modal
            HoverHandler { blocking: true }
            WheelHandler { onWheel: (event) => { event.accepted = true } }
            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.AllButtons
                preventStealing: true
                onClicked: {
                    if (hexField.activeFocus) {
                        hexField.focus = false
                        root.syncHexText()
                        pickerScope.forceActiveFocus()
                    }
                }
            }

            ColumnLayout {
                id: contentCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 18
                spacing: 14

                // =============================================================
                // HEADER
                // =============================================================
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Rectangle {
                        Layout.preferredWidth: 28
                        Layout.preferredHeight: 28
                        radius: 14
                        color: root.pickedColor
                        border.width: 1.5
                        border.color: Theme.isDark ? "#44FFFFFF" : "#30000000"
                    }

                    Text {
                        Layout.fillWidth: true
                        text: root.modalTitle
                        color: Theme.ink
                        font.family: Theme.fontDisplay
                        font.pixelSize: 15
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }

                    Rectangle {
                        Layout.preferredWidth: 30
                        Layout.preferredHeight: 30
                        radius: 15
                        color: closeBtnMa.pressed ? Theme.capsulePressed
                            : (closeBtnMa.containsMouse ? Theme.capsuleHover : Theme.capsuleBg)
                        border.width: 1
                        border.color: Theme.capsuleBorder
                        Behavior on color { ColorAnimation { duration: 110 } }

                        IconGlyph {
                            anchors.centerIn: parent
                            name: "close"
                            width: 12
                            height: 12
                            color: closeBtnMa.containsMouse ? Theme.ink : Theme.muted
                        }

                        MouseArea {
                            id: closeBtnMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.close()
                        }
                    }
                }

                // =============================================================
                // 2D SATURATION x BRIGHTNESS (HSV) SPECTRUM CANVAS
                // =============================================================
                Item {
                    id: svField
                    Layout.fillWidth: true
                    Layout.preferredHeight: 214

                    Rectangle {
                        id: svMask
                        anchors.fill: parent
                        radius: 12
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
                            maskSource: svMask
                            maskThresholdMin: 0.5
                            maskSpreadAtMin: 1.0
                        }

                        // Horizontal: white -> pure hue
                        Rectangle {
                            anchors.fill: parent
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0.0; color: "#FFFFFF" }
                                GradientStop { position: 1.0; color: root.pureHueColor }
                            }
                        }

                        // Vertical: transparent -> pure black
                        Rectangle {
                            anchors.fill: parent
                            gradient: Gradient {
                                orientation: Gradient.Vertical
                                GradientStop { position: 0.0; color: "#00000000" }
                                GradientStop { position: 1.0; color: "#FF000000" }
                            }
                        }
                    }

                    // Crisp outer glass rim
                    Rectangle {
                        anchors.fill: parent
                        radius: 12
                        color: "transparent"
                        border.width: 1
                        border.color: Theme.isDark ? "#28FFFFFF" : "#22000000"
                    }

                    // Floating Loupe Reticle
                    Rectangle {
                        id: svHandle
                        width: svMa.pressed ? 22 : 18
                        height: width
                        radius: width / 2
                        x: Math.max(-width / 2 + 1, Math.min(svField.width - width / 2 - 1, root.sat * svField.width - width / 2))
                        y: Math.max(-height / 2 + 1, Math.min(svField.height - height / 2 - 1, (1.0 - root.val) * svField.height - height / 2))
                        color: root.pickedColor
                        border.width: 2.5
                        border.color: "#FFFFFF"
                        Behavior on width { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: -1
                            radius: width / 2
                            color: "transparent"
                            border.width: 1
                            border.color: "#70000000"
                        }
                    }

                    MouseArea {
                        id: svMa
                        anchors.fill: parent
                        preventStealing: true
                        cursorShape: Qt.CrossCursor

                        function updateFromMouse(mx, my) {
                            if (hexField.activeFocus) hexField.focus = false
                            root.sat = Math.max(0.0, Math.min(1.0, mx / width))
                            root.val = Math.max(0.0, Math.min(1.0, 1.0 - (my / height)))
                        }
                        onPressed: (mouse) => updateFromMouse(mouse.x, mouse.y)
                        onPositionChanged: (mouse) => { if (pressed) updateFromMouse(mouse.x, mouse.y) }
                    }
                }

                // =============================================================
                // FULL-SPECTRUM HUE RAINBOW SLIDER
                // =============================================================
                Item {
                    id: hueBar
                    Layout.fillWidth: true
                    Layout.preferredHeight: 24

                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        height: 12
                        radius: 6
                        border.width: 1
                        border.color: Theme.isDark ? "#28FFFFFF" : "#1E000000"
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.000; color: "#FF0000" }
                            GradientStop { position: 0.167; color: "#FFFF00" }
                            GradientStop { position: 0.333; color: "#00FF00" }
                            GradientStop { position: 0.500; color: "#00FFFF" }
                            GradientStop { position: 0.667; color: "#0000FF" }
                            GradientStop { position: 0.833; color: "#FF00FF" }
                            GradientStop { position: 1.000; color: "#FF0000" }
                        }
                    }

                    Rectangle {
                        width: hueMa.pressed ? 20 : 18
                        height: width
                        radius: width / 2
                        anchors.verticalCenter: parent.verticalCenter
                        x: Math.max(0, Math.min(hueBar.width - width, root.hue * (hueBar.width - width)))
                        color: root.pureHueColor
                        border.width: 2.5
                        border.color: "#FFFFFF"
                        Behavior on width { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: -1
                            radius: width / 2
                            color: "transparent"
                            border.width: 1
                            border.color: "#55000000"
                        }
                    }

                    MouseArea {
                        id: hueMa
                        anchors.fill: parent
                        preventStealing: true
                        cursorShape: Qt.PointingHandCursor

                        function updateHue(mx) {
                            if (hexField.activeFocus) hexField.focus = false
                            root.hue = Math.max(0.0, Math.min(0.9999, mx / width))
                        }
                        onPressed: (mouse) => updateHue(mouse.x)
                        onPositionChanged: (mouse) => { if (pressed) updateHue(mouse.x) }
                    }
                }

                // =============================================================
                // QUICK SWATCHES ROW
                // =============================================================
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    Repeater {
                        model: root.quickSwatches
                        delegate: Item {
                            required property string modelData
                            readonly property bool isCurrent: root.toHex6(root.pickedColor) === modelData.toUpperCase()
                            Layout.fillWidth: true
                            Layout.preferredHeight: 28

                            Rectangle {
                                anchors.centerIn: parent
                                width: isCurrent ? 24 : 20
                                height: width
                                radius: width / 2
                                color: modelData
                                border.width: isCurrent ? 2 : 1
                                border.color: isCurrent ? "#FFFFFF" : (Theme.isDark ? "#33FFFFFF" : "#22000000")
                                scale: swMa.pressed ? 0.88 : (swMa.containsMouse ? 1.12 : 1.0)
                                Behavior on width { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                                Behavior on scale { NumberAnimation { duration: 95; easing.type: Easing.OutCubic } }

                                MouseArea {
                                    id: swMa
                                    anchors.fill: parent
                                    anchors.margins: -4
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        hexField.focus = false
                                        root.setFromColor(modelData)
                                    }
                                }
                            }
                        }
                    }
                }

                // =============================================================
                // COMPARISON SWATCH + HEX INPUT + RGB READOUT
                // =============================================================
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    // Split Before / After pill (click left half to revert to original color)
                    Rectangle {
                        Layout.preferredWidth: 58
                        Layout.preferredHeight: 34
                        radius: 10
                        color: "transparent"
                        border.width: 1
                        border.color: Theme.capsuleBorder
                        clip: true

                        Row {
                            anchors.fill: parent
                            Rectangle {
                                width: parent.width / 2
                                height: parent.height
                                color: root.initialColor
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        hexField.focus = false
                                        root.setFromColor(root.initialColor)
                                    }
                                }
                            }
                            Rectangle {
                                width: parent.width / 2
                                height: parent.height
                                color: root.pickedColor
                            }
                        }
                    }

                    // Editable Hex field (#RRGGBB)
                    Rectangle {
                        Layout.preferredWidth: 112
                        Layout.preferredHeight: 34
                        radius: 10
                        color: Theme.isDark ? "#14FFFFFF" : "#A6FFFFFF"
                        border.width: 1.2
                        border.color: hexField.activeFocus ? root.pickedColor : Theme.capsuleBorder
                        Behavior on border.color { ColorAnimation { duration: 110 } }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 4

                            Text {
                                text: "#"
                                color: Theme.muted
                                font.family: Theme.fontMono
                                font.pixelSize: 13
                                font.weight: Font.Medium
                            }

                            Item {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true

                                TextInput {
                                    id: hexField
                                    anchors.fill: parent
                                    verticalAlignment: TextInput.AlignVCenter
                                    color: Theme.ink
                                    selectionColor: root.pickedColor
                                    selectedTextColor: root.onPickedColor
                                    font.family: Theme.fontMono
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                    maximumLength: 6
                                    selectByMouse: true
                                    validator: RegularExpressionValidator { regularExpression: /[0-9A-Fa-f]{0,6}/ }
                                    onTextEdited: {
                                        if (text.length === 6) {
                                            root.setFromColor("#" + text)
                                        }
                                    }
                                    Keys.onReturnPressed: root.applySelection()
                                    Keys.onEnterPressed: root.applySelection()
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    acceptedButtons: Qt.NoButton
                                    cursorShape: Qt.IBeamCursor
                                }
                            }
                        }
                    }

                    // Compact live RGB numeric badges
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 5

                        Repeater {
                            model: [
                                { lbl: "R", val: Math.round(root.pickedColor.r * 255) },
                                { lbl: "G", val: Math.round(root.pickedColor.g * 255) },
                                { lbl: "B", val: Math.round(root.pickedColor.b * 255) }
                            ]
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.preferredHeight: 34
                                radius: 9
                                color: Theme.panel
                                border.width: 1
                                border.color: Theme.hairline

                                Column {
                                    anchors.centerIn: parent
                                    spacing: 0

                                    Text {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: modelData.lbl
                                        color: Theme.subtle
                                        font.family: Theme.fontBody
                                        font.pixelSize: 9
                                        font.weight: Font.DemiBold
                                    }
                                    Text {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: modelData.val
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

                // =============================================================
                // FOOTER ACTIONS (Reset + Cancel + Apply in Live Accent Color)
                // =============================================================
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 2
                    spacing: 8

                    Rectangle {
                        Layout.preferredHeight: 34
                        Layout.preferredWidth: resetLbl.implicitWidth + 20
                        radius: 17
                        color: resetMa.pressed ? Theme.capsulePressed
                            : (resetMa.containsMouse ? Theme.capsuleHover : "transparent")
                        Behavior on color { ColorAnimation { duration: 110 } }

                        Text {
                            id: resetLbl
                            anchors.centerIn: parent
                            text: "Reset"
                            color: resetMa.containsMouse ? Theme.ink : Theme.muted
                            font.family: Theme.fontBody
                            font.pixelSize: 12
                            font.weight: Font.Medium
                        }

                        MouseArea {
                            id: resetMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.resetRequested()
                                root.close()
                            }
                        }
                    }

                    Item { Layout.fillWidth: true }

                    Rectangle {
                        Layout.preferredHeight: 34
                        Layout.preferredWidth: cancelLbl.implicitWidth + 26
                        radius: 17
                        color: cancelMa.pressed ? Theme.capsulePressed
                            : (cancelMa.containsMouse ? Theme.capsuleHover : Theme.capsuleBg)
                        border.width: 1
                        border.color: Theme.capsuleBorder
                        Behavior on color { ColorAnimation { duration: 110 } }

                        Text {
                            id: cancelLbl
                            anchors.centerIn: parent
                            text: "Cancel"
                            color: Theme.ink
                            font.family: Theme.fontBody
                            font.pixelSize: 13
                            font.weight: Font.Medium
                        }

                        MouseArea {
                            id: cancelMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.close()
                        }
                    }

                    Rectangle {
                        Layout.preferredHeight: 34
                        Layout.preferredWidth: applyLbl.implicitWidth + 32
                        radius: 17
                        color: applyMa.pressed ? Qt.darker(root.pickedColor, 1.12)
                            : (applyMa.containsMouse ? Qt.lighter(root.pickedColor, 1.08) : root.pickedColor)
                        scale: applyMa.pressed ? 0.96 : 1.0
                        Behavior on scale { NumberAnimation { duration: 90 } }

                        Text {
                            id: applyLbl
                            anchors.centerIn: parent
                            text: "Apply"
                            color: root.onPickedColor
                            font.family: Theme.fontBody
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                        }

                        MouseArea {
                            id: applyMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.applySelection()
                        }
                    }
                }
            }
        }
    }
}
