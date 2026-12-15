import QtQuick

Rectangle {
    id: root
    property var tabs: [] // Array of { id: string, label: string }
    property string currentId: ""
    signal selected(string tabId)

    property bool animReady: false

    readonly property int activeIndex: {
        for (var i = 0; i < tabs.length; ++i) {
            if (tabs[i].id === currentId) return i
        }
        return 0
    }

    implicitWidth: tabRow.implicitWidth + 6
    implicitHeight: 36
    radius: height / 2
    color: Theme.capsuleBg
    border.width: 1
    border.color: Theme.capsuleBorder
    Behavior on color { ColorAnimation { duration: 150 } }
    Behavior on border.color { ColorAnimation { duration: 150 } }

    Component.onCompleted: Qt.callLater(function() { root.animReady = true })

    // Smoothly sliding concentric macOS Tahoe capsule pill (follows Accent color)
    Rectangle {
        id: activePill
        readonly property Item activeItem: tabRepeater.count > root.activeIndex
            ? tabRepeater.itemAt(root.activeIndex) : null
        visible: activeItem !== null
        y: 3
        height: root.height - 6
        radius: height / 2
        x: activeItem ? (tabRow.x + activeItem.x) : 3
        width: activeItem ? activeItem.width : 0
        color: Theme.accent
        border.width: 1
        border.color: "#2CFFFFFF"

        Behavior on x {
            enabled: root.animReady
            NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
        }
        Behavior on width {
            enabled: root.animReady
            NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
        }
        Behavior on color { ColorAnimation { duration: 150 } }
    }

    Row {
        id: tabRow
        x: 3
        y: 3
        height: root.height - 6
        spacing: 2

        Repeater {
            id: tabRepeater
            model: root.tabs
            delegate: Item {
                id: tabDelegate
                readonly property bool isSel: modelData.id === root.currentId
                width: Math.max(70, tabLabel.implicitWidth + 30)
                height: tabRow.height

                Text {
                    id: tabLabel
                    anchors.centerIn: parent
                    text: modelData.label
                    color: tabDelegate.isSel
                        ? Theme.onAccent
                        : (tabArea.containsMouse ? Theme.ink : Theme.muted)
                    font.family: Theme.fontBody
                    font.pixelSize: 13
                    font.weight: tabDelegate.isSel ? Font.DemiBold : Font.Medium
                    Behavior on color { ColorAnimation { duration: 130 } }
                }

                MouseArea {
                    id: tabArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.selected(modelData.id)
                }
            }
        }
    }
}
