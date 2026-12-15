import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../components"

SmoothScrollView {
    id: root
    contentWidth: width
    contentHeight: mainCol.implicitHeight + 48

    signal addFilesRequested()
    signal openTheaterRequested()

    ColumnLayout {
        id: mainCol
        width: root.width - Theme.pagePadding * 2
        x: Theme.pagePadding
        y: 22
        spacing: 20

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Text {
                    text: "Play queue"
                    color: Theme.ink
                    font.family: Theme.fontDisplay
                    font.pixelSize: 28
                    font.weight: Font.Bold
                    font.letterSpacing: -0.4
                    Layout.fillWidth: true
                }

                Row {
                    visible: mainCol.width >= 660
                    spacing: 8
                    QueueBtn {
                        iconName: "shuffle"
                        label: mpv.shuffled ? "Shuffled" : "Shuffle"
                        active: mpv.shuffled
                        onClicked: mpv.toggleShuffle()
                    }
                    QueueBtn {
                        iconName: mpv.loopMode === "one" ? "repeat-one" : "repeat"
                        label: "Repeat: " + mpv.loopMode
                        active: mpv.loopMode !== "off"
                        onClicked: mpv.cycleLoopMode()
                    }
                    QueueBtn {
                        iconName: "plus"
                        label: "Add files"
                        onClicked: root.addFilesRequested()
                    }
                    QueueBtn {
                        visible: mpv.playlistCount > 1
                        iconName: "trash"
                        label: "Clear upcoming"
                        onClicked: mpv.clearPlaylist()
                    }
                }
            }

            Flow {
                visible: mainCol.width < 660
                Layout.fillWidth: true
                spacing: 8
                QueueBtn {
                    iconName: "shuffle"
                    label: mpv.shuffled ? "Shuffled" : "Shuffle"
                    active: mpv.shuffled
                    onClicked: mpv.toggleShuffle()
                }
                QueueBtn {
                    iconName: mpv.loopMode === "one" ? "repeat-one" : "repeat"
                    label: "Repeat: " + mpv.loopMode
                    active: mpv.loopMode !== "off"
                    onClicked: mpv.cycleLoopMode()
                }
                QueueBtn {
                    iconName: "plus"
                    label: "Add files"
                    onClicked: root.addFilesRequested()
                }
                QueueBtn {
                    visible: mpv.playlistCount > 1
                    iconName: "trash"
                    label: "Clear upcoming"
                    onClicked: mpv.clearPlaylist()
                }
            }
        }

        // Empty state
        Rectangle {
            visible: mpv.playlistCount === 0
            Layout.fillWidth: true
            Layout.preferredHeight: 190
            radius: Theme.radiusHero
            color: Theme.panel
            border.width: 1
            border.color: Theme.hairline

            ColumnLayout {
                anchors.centerIn: parent
                spacing: 10
                IconGlyph { Layout.alignment: Qt.AlignHCenter; name: "queue"; duotone: true; width: 34; height: 34; color: Theme.muted }
                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: "Your queue is empty"
                    color: Theme.ink
                    font.family: Theme.fontDisplay
                    font.pixelSize: 17
                    font.weight: Font.DemiBold
                }
                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: "Play a video, album, or playlist to build an up-next queue."
                    color: Theme.muted
                    font.family: Theme.fontBody
                    font.pixelSize: 13
                }
            }
        }

        ColumnLayout {
            visible: mpv.playlistCount > 0
            Layout.fillWidth: true
            spacing: 4

            Repeater {
                model: mpv.playlistItems
                delegate: Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 52
                    radius: Theme.radiusCard
                    color: modelData.current
                        ? Theme.panelActive
                        : (qiArea.containsMouse ? Theme.panelHover : Theme.panel)
                    border.width: 1
                    border.color: modelData.current ? Theme.hairlineStrong : Theme.hairline
                    Behavior on color { ColorAnimation { duration: 110 } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 12
                        spacing: 12

                        Item {
                            Layout.preferredWidth: 22
                            Layout.preferredHeight: 22
                            IconGlyph {
                                visible: modelData.current || qiArea.containsMouse
                                anchors.centerIn: parent
                                name: modelData.current && !mpv.paused ? "pause" : "play"
                                width: 14; height: 14
                                color: modelData.current ? Theme.accent : Theme.ink
                            }
                            Text {
                                visible: !modelData.current && !qiArea.containsMouse
                                anchors.centerIn: parent
                                text: String(index + 1)
                                color: Theme.subtle
                                font.family: Theme.fontMono
                                font.pixelSize: 12
                            }
                        }

                        Column {
                            Layout.fillWidth: true
                            spacing: 2
                            Text {
                                width: parent.width
                                text: modelData.title
                                color: modelData.current ? Theme.ink : Theme.inkSoft
                                font.family: Theme.fontBody
                                font.pixelSize: 14
                                font.weight: modelData.current ? Font.Medium : Font.Normal
                                elide: Text.ElideRight
                            }
                            Text {
                                width: parent.width
                                text: modelData.path
                                color: Theme.muted
                                font.family: Theme.fontBody
                                font.pixelSize: 12
                                elide: Text.ElideMiddle
                            }
                        }

                        Rectangle {
                            Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 15
                            color: rmArea.containsMouse ? Theme.capsuleHover : "transparent"
                            IconGlyph { anchors.centerIn: parent; name: "close"; width: 12; height: 12; color: Theme.muted }
                            MouseArea {
                                id: rmArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: (mouse) => {
                                    mouse.accepted = true
                                    mpv.removePlaylistIndex(modelData.index)
                                }
                            }
                        }
                    }

                    MouseArea {
                        id: qiArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        z: -1
                        onClicked: {
                            if (modelData.current) {
                                root.openTheaterRequested()
                            } else {
                                mpv.playPlaylistIndex(modelData.index)
                            }
                        }
                    }
                }
            }
        }
    }

    component QueueBtn: Rectangle {
        property string iconName: ""
        property string label: ""
        property bool active: false
        signal clicked()

        implicitWidth: qbRow.implicitWidth + 26
        implicitHeight: 34
        width: implicitWidth
        height: implicitHeight
        Layout.preferredWidth: implicitWidth
        Layout.preferredHeight: implicitHeight
        radius: 17
        color: active ? Theme.accent : (qbArea.pressed ? Theme.capsulePressed : (qbArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg))
        border.width: 1
        border.color: active ? "#2EFFFFFF" : Theme.capsuleBorder
        scale: qbArea.pressed ? 0.96 : 1.0
        Behavior on color { ColorAnimation { duration: 110 } }
        Behavior on scale { NumberAnimation { duration: 90 } }

        RowLayout {
            id: qbRow
            anchors.centerIn: parent
            spacing: 7
            IconGlyph { name: parent.parent.iconName; width: 14; height: 14; color: parent.parent.active ? Theme.onAccent : Theme.inkSoft }
            Text { text: parent.parent.label; color: parent.parent.active ? Theme.onAccent : Theme.ink; font.family: Theme.fontBody; font.pixelSize: 13; font.weight: parent.parent.active ? Font.DemiBold : Font.Medium }
        }
        MouseArea { id: qbArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: parent.clicked() }
    }
}
