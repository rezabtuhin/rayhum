import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: root
    property string activeSection: "home"
    property bool settingsOpen: false
    property bool collapsed: false
    property int queueCount: 0

    signal sectionSelected(string section)
    signal openFileClicked()

    implicitWidth: collapsed ? Theme.sidebarCollapsedWidth : Theme.sidebarWidth
    width: implicitWidth

    Behavior on implicitWidth {
        NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        anchors.topMargin: 8
        anchors.bottomMargin: 14
        spacing: 3

        // Subtle macOS Finder-style section label ("Library")
        Text {
            visible: !root.collapsed
            text: "Library"
            color: Theme.muted
            font.family: Theme.fontBody
            font.pixelSize: 11
            font.weight: Font.Medium
            Layout.leftMargin: 10
            Layout.bottomMargin: 4
            opacity: 0.85
        }

        // Primary navigation (monochrome Duotone icons + glassmorphic rimmed selection pill)
        Repeater {
            model: [
                { id: "home",    label: "Home",    icon: "home" },
                { id: "videos",  label: "Videos",  icon: "videos" },
                { id: "music",   label: "Music",   icon: "music" },
                { id: "network", label: "Network", icon: "network" }
            ]

            delegate: NavItem {
                itemId: modelData.id
                label: modelData.label
                iconName: modelData.icon
                selected: root.activeSection === modelData.id
                compact: root.collapsed
                onClicked: root.sectionSelected(modelData.id)
            }
        }

        // Section spacing + "Collections" label (mirrors Favourites / Locations rhythm)
        Item { Layout.preferredHeight: root.collapsed ? 8 : 14 }

        Rectangle {
            visible: root.collapsed
            Layout.fillWidth: true
            Layout.leftMargin: 6
            Layout.rightMargin: 6
            Layout.bottomMargin: 6
            height: 1
            color: Theme.hairline
        }

        Text {
            visible: !root.collapsed
            text: "Collections"
            color: Theme.muted
            font.family: Theme.fontBody
            font.pixelSize: 11
            font.weight: Font.Medium
            Layout.leftMargin: 10
            Layout.bottomMargin: 4
            opacity: 0.85
        }

        // Queue & Playlists
        NavItem {
            itemId: "queue"
            label: "Play queue"
            iconName: "queue"
            badgeText: root.queueCount > 0 ? String(root.queueCount) : ""
            selected: root.activeSection === "queue"
            compact: root.collapsed
            onClicked: root.sectionSelected("queue")
        }

        NavItem {
            itemId: "playlists"
            label: "Playlists"
            iconName: "playlists"
            selected: root.activeSection === "playlists"
            compact: root.collapsed
            onClicked: root.sectionSelected("playlists")
        }

        Item { Layout.fillHeight: true }

        // Settings anchored cleanly at bottom (opens Settings modal)
        NavItem {
            itemId: "settings"
            label: "Settings"
            iconName: "settings"
            selected: root.settingsOpen
            compact: root.collapsed
            onClicked: root.sectionSelected("settings")
        }
    }

    component NavItem: Rectangle {
        id: nav
        property string itemId: ""
        property string label: ""
        property string iconName: ""
        property string badgeText: ""
        property bool selected: false
        property bool compact: false
        signal clicked()

        Layout.fillWidth: true
        Layout.preferredHeight: 36
        radius: 10
        color: selected
            ? Theme.sidebarActiveFill
            : (navArea.pressed ? Theme.capsulePressed : (navArea.containsMouse ? Theme.sidebarHoverFill : "transparent"))
        border.width: 1
        border.color: selected
            ? Theme.sidebarActiveRim
            : (navArea.containsMouse ? Theme.sidebarHoverRim : "transparent")
        scale: navArea.pressed ? 0.98 : 1.0
        Behavior on color { ColorAnimation { duration: 120 } }
        Behavior on border.color { ColorAnimation { duration: 120 } }
        Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }

        // Delicate top inner specular edge sheen on active frosted glass pill
        Rectangle {
            visible: nav.selected
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            anchors.topMargin: 1
            height: 1
            color: Theme.isDark ? "#28FFFFFF" : "#FFFFFFFF"
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: nav.compact ? 0 : 4
            anchors.rightMargin: nav.compact ? 0 : 10
            spacing: 6

            // Monochrome Duotone icon centered at x=34px in both expanded & collapsed states
            Item {
                Layout.fillWidth: nav.compact
                Layout.preferredWidth: nav.compact ? -1 : 36
                Layout.fillHeight: true

                IconGlyph {
                    anchors.centerIn: parent
                    name: nav.iconName
                    duotone: true
                    secondaryOpacity: nav.selected ? 0.48 : 0.40
                    width: 18
                    height: 18
                    color: nav.selected
                        ? Theme.ink
                        : (navArea.containsMouse ? Theme.ink : (Theme.isDark ? "#A4A4AC" : "#4A4D56"))
                    Behavior on color { ColorAnimation { duration: 120 } }
                }
            }

            Text {
                visible: !nav.compact
                text: nav.label
                color: nav.selected ? Theme.ink : (navArea.containsMouse ? Theme.ink : Theme.inkSoft)
                font.family: Theme.fontBody
                font.pixelSize: 13
                font.weight: nav.selected ? Font.Medium : Font.Normal
                elide: Text.ElideRight
                Layout.fillWidth: true
                Behavior on color { ColorAnimation { duration: 120 } }
            }

            // Frosted glass queue count pill
            Rectangle {
                visible: !nav.compact && nav.badgeText.length > 0
                Layout.preferredWidth: Math.max(20, badgeLbl.implicitWidth + 10)
                Layout.preferredHeight: 19
                radius: 9.5
                color: nav.selected ? (Theme.isDark ? "#1EFFFFFF" : "#C8FFFFFF") : Theme.capsuleBg
                border.width: 1
                border.color: nav.selected ? Theme.sidebarActiveRim : Theme.capsuleBorder

                Text {
                    id: badgeLbl
                    anchors.centerIn: parent
                    text: nav.badgeText
                    color: nav.selected ? Theme.ink : Theme.muted
                    font.family: Theme.fontBody
                    font.pixelSize: 11
                    font.weight: Font.Medium
                }
            }
        }

        MouseArea {
            id: navArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: nav.clicked()
        }
    }
}
