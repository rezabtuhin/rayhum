import QtQuick
import QtQuick.Layouts
import QtQuick.Window

Rectangle {
    id: root
    property Window targetWindow: null
    property string titleText: "Rayhum"
    property bool showBackButton: false
    property bool showSidebarToggle: true
    property bool sidebarCollapsed: false
    property real sidebarWidth: Theme.sidebarWidth
    property bool showSearchBar: true
    property bool searchOpen: false
    property bool transparentMode: false
    property bool isMaximized: targetWindow ? (targetWindow.visibility === Window.Maximized) : false

    signal backClicked()
    signal sidebarToggleClicked()
    signal searchClicked()

    height: Theme.titleBarHeight
    color: "transparent"

    // Drag (after 5px threshold) & double-click maximize/restore region
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        property point pressPos: Qt.point(0, 0)
        property bool dragStarted: false

        onPressed: (mouse) => {
            pressPos = Qt.point(mouse.x, mouse.y)
            dragStarted = false
        }
        onPositionChanged: (mouse) => {
            if (!pressed || dragStarted) return
            if (Math.abs(mouse.x - pressPos.x) > 5 || Math.abs(mouse.y - pressPos.y) > 5) {
                dragStarted = true
                if (targetWindow && targetWindow.visibility !== Window.FullScreen) {
                    targetWindow.startSystemMove()
                }
            }
        }
        onDoubleClicked: {
            dragStarted = true
            if (targetWindow) windowHelper.toggleMaximize(targetWindow)
        }
    }

    // Centered macOS Liquid Glass capsule search bar — stays cleanly inside the right content pane
    // so it NEVER crosses the vertical sidebar split line or collides with window controls on narrow windows
    Rectangle {
        id: searchPill
        visible: root.showSearchBar && !root.transparentMode
        z: 2
        readonly property real leftBound: (root.showSidebarToggle ? root.sidebarWidth : 58) + 16
        readonly property real rightBound: root.width - 126
        readonly property real availWidth: Math.max(120, rightBound - leftBound)
        width: Math.min(440, availWidth)
        x: Math.round(Math.max(leftBound, Math.min(rightBound - width, (root.width - width) / 2)))
        anchors.verticalCenter: parent.verticalCenter
        height: 30
        radius: 15
        color: searchPillArea.pressed
            ? Theme.capsulePressed
            : (searchPillArea.containsMouse || root.searchOpen ? Theme.capsuleHover : Theme.capsuleBg)
        border.width: 1
        border.color: root.searchOpen
            ? Theme.accent
            : (searchPillArea.containsMouse ? Theme.hairlineStrong : Theme.capsuleBorder)
        opacity: root.searchOpen ? 0.0 : 1.0
        scale: searchPillArea.pressed ? 0.99 : 1.0
        Behavior on color { ColorAnimation { duration: 110 } }
        Behavior on border.color { ColorAnimation { duration: 110 } }
        Behavior on opacity { NumberAnimation { duration: 90 } }
        Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }

        // Delicate top specular highlight
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            anchors.topMargin: 1
            height: 1
            color: Theme.capsuleSheen
            opacity: Theme.isDark ? 0.45 : 0.85
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 10
            spacing: 7

            IconGlyph {
                name: "search"
                duotone: true
                width: 14
                height: 14
                color: searchPillArea.containsMouse ? Theme.ink : Theme.muted
                Behavior on color { ColorAnimation { duration: 110 } }
            }

            Text {
                Layout.fillWidth: true
                text: root.titleText
                color: (targetWindow && !targetWindow.active)
                    ? Theme.subtle
                    : (searchPillArea.containsMouse ? Theme.ink : Theme.inkSoft)
                font.family: Theme.fontBody
                font.pixelSize: 13
                font.weight: Font.Medium
                elide: Text.ElideRight
                Behavior on color { ColorAnimation { duration: 110 } }
            }

            Rectangle {
                visible: searchPill.width >= 260
                Layout.preferredWidth: kbdHint.implicitWidth + 10
                Layout.preferredHeight: 18
                radius: 9
                color: Theme.isDark ? "#12FFFFFF" : "#0B000000"
                opacity: searchPillArea.containsMouse ? 1.0 : 0.70
                Behavior on opacity { NumberAnimation { duration: 110 } }

                Text {
                    id: kbdHint
                    anchors.centerIn: parent
                    text: "Ctrl K"
                    color: searchPillArea.containsMouse ? Theme.inkSoft : Theme.muted
                    font.family: Theme.fontMono
                    font.pixelSize: 10
                    font.weight: Font.Medium
                }
            }
        }

        MouseArea {
            id: searchPillArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.searchClicked()
        }
    }

    // Fallback plain centered title if search bar is hidden (e.g., Theater HUD)
    Text {
        visible: !root.showSearchBar || root.transparentMode
        anchors.centerIn: parent
        width: Math.min(implicitWidth, Math.max(80, parent.width - 280))
        horizontalAlignment: Text.AlignHCenter
        text: root.titleText
        color: targetWindow && !targetWindow.active && !root.transparentMode ? Theme.muted : Theme.ink
        font.family: Theme.fontDisplay
        font.pixelSize: 14
        font.weight: Font.DemiBold
        elide: Text.ElideRight
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 0
        anchors.rightMargin: 0
        spacing: 0

        // Sidebar toggle button: visual circle centered at x=34px, hit zone flush to top-left corner (0, 0)
        Item {
            visible: root.showSidebarToggle
            Layout.preferredWidth: 52
            Layout.fillHeight: true

            Rectangle {
                x: 18
                anchors.verticalCenter: parent.verticalCenter
                width: 32
                height: 32
                radius: 16
                color: sbToggleArea.pressed
                    ? Theme.chromeBtnPressed
                    : (sbToggleArea.containsMouse ? Theme.chromeBtnHover : "transparent")
                border.width: sbToggleArea.containsMouse ? 1 : 0
                border.color: Theme.capsuleBorder
                scale: sbToggleArea.pressed ? 0.90 : 1.0
                Behavior on color { ColorAnimation { duration: 120 } }
                Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }

                IconGlyph {
                    anchors.centerIn: parent
                    name: root.sidebarCollapsed ? "sidebar-closed" : "sidebar-open"
                    duotone: true
                    width: 18
                    height: 18
                    color: sbToggleArea.containsMouse ? Theme.ink : Theme.inkSoft
                    Behavior on color { ColorAnimation { duration: 120 } }
                }
            }

            MouseArea {
                id: sbToggleArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.sidebarToggleClicked()
            }
        }

        // Back button (optional): flush to top-left edge when sidebar toggle is hidden
        Item {
            visible: root.showBackButton
            Layout.preferredWidth: root.showSidebarToggle ? 40 : 52
            Layout.fillHeight: true

            Rectangle {
                x: root.showSidebarToggle ? 4 : 18
                anchors.verticalCenter: parent.verticalCenter
                width: 32
                height: 32
                radius: 16
                color: backArea.containsMouse ? Theme.chromeBtnHover : "transparent"

                IconGlyph {
                    anchors.centerIn: parent
                    name: "back"
                    width: 16
                    height: 16
                    color: Theme.ink
                }
            }

            MouseArea {
                id: backArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.backClicked()
            }
        }

        Item { Layout.fillWidth: true }

        // Window control buttons: Fitts's Law full-height edge/corner hit zones with crisp centered circular hover
        Row {
            spacing: 0
            Layout.fillHeight: true

            // Minimize (hit: width-116..width-80, y=0..44; visual circle centered at width-98)
            Item {
                width: 36
                height: parent.height

                Rectangle {
                    x: 2
                    anchors.verticalCenter: parent.verticalCenter
                    width: 32
                    height: 32
                    radius: 16
                    color: minArea.pressed ? Theme.chromeBtnPressed : (minArea.containsMouse ? Theme.chromeBtnHover : "transparent")
                    scale: minArea.pressed ? 0.90 : 1.0
                    Behavior on color { ColorAnimation { duration: 120 } }
                    Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }

                    IconGlyph {
                        anchors.centerIn: parent
                        name: "minimize"
                        width: 18
                        height: 18
                        strokeWidth: 2.35
                        sharp: true
                        color: minArea.containsMouse ? Theme.ink : Theme.inkSoft
                        Behavior on color { ColorAnimation { duration: 120 } }
                    }
                }
                MouseArea {
                    id: minArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: if (targetWindow) targetWindow.showMinimized()
                }
            }

            // Maximize / Restore (hit: width-80..width-44, y=0..44; visual circle centered at width-62)
            Item {
                width: 36
                height: parent.height

                Rectangle {
                    x: 2
                    anchors.verticalCenter: parent.verticalCenter
                    width: 32
                    height: 32
                    radius: 16
                    color: maxArea.pressed ? Theme.chromeBtnPressed : (maxArea.containsMouse ? Theme.chromeBtnHover : "transparent")
                    scale: maxArea.pressed ? 0.90 : 1.0
                    Behavior on color { ColorAnimation { duration: 120 } }
                    Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }

                    IconGlyph {
                        anchors.centerIn: parent
                        name: root.isMaximized ? "restore" : "maximize"
                        width: 18
                        height: 18
                        strokeWidth: 2.35
                        sharp: true
                        color: maxArea.containsMouse ? Theme.ink : Theme.inkSoft
                        Behavior on color { ColorAnimation { duration: 120 } }
                    }
                }
                MouseArea {
                    id: maxArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (!targetWindow) return
                        if (windowHelper.isFullscreen(targetWindow)) {
                            windowHelper.exitFullscreen(targetWindow)
                        } else {
                            windowHelper.toggleMaximize(targetWindow)
                        }
                    }
                }
            }

            // Close (hit: width-44..width, y=0..44 — flush into very top-right corner!; visual circle centered at width-26)
            Item {
                width: 44
                height: parent.height

                Rectangle {
                    x: 2
                    anchors.verticalCenter: parent.verticalCenter
                    width: 32
                    height: 32
                    radius: 16
                    color: closeArea.pressed ? Theme.closePressed : (closeArea.containsMouse ? Theme.closeHover : "transparent")
                    scale: closeArea.pressed ? 0.90 : 1.0
                    Behavior on color { ColorAnimation { duration: 120 } }
                    Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }

                    IconGlyph {
                        anchors.centerIn: parent
                        name: "close"
                        width: 18
                        height: 18
                        strokeWidth: 2.35
                        sharp: true
                        color: closeArea.containsMouse ? "#FFFFFF" : Theme.inkSoft
                        Behavior on color { ColorAnimation { duration: 120 } }
                    }
                }
                MouseArea {
                    id: closeArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: if (targetWindow) targetWindow.close()
                }
            }
        }
    }
}
