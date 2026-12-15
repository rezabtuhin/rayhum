import QtQuick
import QtQuick.Controls

// macOS Finder-inspired 4-mode segmented view switcher (Grid | List | Compact | Details)
Rectangle {
    id: root
    property string currentMode: "grid" // "grid" | "list" | "compact" | "details"
    signal selected(string mode)

    readonly property var modes: [
        { id: "grid",    icon: "view-grid",    label: "Grid" },
        { id: "list",    icon: "view-list",    label: "List" },
        { id: "compact", icon: "view-compact", label: "Compact" },
        { id: "details", icon: "view-details", label: "Details" }
    ]

    readonly property int activeIndex: {
        for (var i = 0; i < modes.length; ++i) {
            if (modes[i].id === currentMode) return i
        }
        return 0
    }

    implicitWidth: modes.length * 32 + (modes.length - 1) * 2 + 6
    implicitHeight: 32
    width: implicitWidth
    height: implicitHeight
    radius: 16
    color: Theme.capsuleBg
    border.width: 1
    border.color: Theme.capsuleBorder

    // Sliding accent capsule indicator
    Rectangle {
        id: activePill
        x: 3 + root.activeIndex * 34
        y: 3
        width: 32
        height: 26
        radius: 13
        color: Theme.accent
        border.width: 1
        border.color: "#2EFFFFFF"

        Behavior on x {
            NumberAnimation { duration: 190; easing.type: Easing.OutCubic }
        }
    }

    Row {
        anchors.fill: parent
        anchors.margins: 3
        spacing: 2

        Repeater {
            model: root.modes
            delegate: Rectangle {
                id: modeBtn
                readonly property bool isSel: root.currentMode === modelData.id
                width: 32
                height: 26
                radius: 13
                color: isSel ? "transparent" : (mArea.containsMouse ? Theme.capsuleHover : "transparent")
                scale: mArea.pressed ? 0.90 : 1.0
                Behavior on color { ColorAnimation { duration: 100 } }
                Behavior on scale { NumberAnimation { duration: 85; easing.type: Easing.OutCubic } }

                IconGlyph {
                    anchors.centerIn: parent
                    name: modelData.icon
                    width: 14
                    height: 14
                    strokeWidth: 1.85
                    color: modeBtn.isSel ? Theme.onAccent : (mArea.containsMouse ? Theme.ink : Theme.muted)
                    Behavior on color { ColorAnimation { duration: 120 } }
                }

                ToolTip {
                    visible: mArea.containsMouse
                    delay: 420
                    text: modelData.label
                    y: -height - 6
                    contentItem: Text {
                        text: modelData.label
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
                    id: mArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.selected(modelData.id)
                }
            }
        }
    }
}
