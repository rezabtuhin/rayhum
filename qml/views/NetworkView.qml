import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../components"

SmoothScrollView {
    id: root
    contentWidth: width
    contentHeight: mainCol.implicitHeight + 48

    signal playUrl(string url)

    ColumnLayout {
        id: mainCol
        width: root.width - Theme.pagePadding * 2
        x: Theme.pagePadding
        y: 22
        spacing: 24

        Text {
            text: "Network"
            color: Theme.ink
            font.family: Theme.fontDisplay
            font.pixelSize: 28
            font.weight: Font.Bold
            font.letterSpacing: -0.4
        }

        // Direct URL / yt-dlp Stream Bar
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 146
            radius: Theme.radiusHero
            color: Theme.panel
            border.width: 1
            border.color: Theme.hairline

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 22
                spacing: 12

                Text {
                    text: "Stream from URL"
                    color: Theme.ink
                    font.family: Theme.fontDisplay
                    font.pixelSize: 17
                    font.weight: Font.DemiBold
                }

                Text {
                    text: "Supports HTTP/HTTPS (HTTP/2 & HTTP/3), HLS, DASH, YouTube & 1000+ sites via yt-dlp, RTSP, SRT, and SMB."
                    color: Theme.muted
                    font.family: Theme.fontBody
                    font.pixelSize: 13
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 38
                        radius: 11
                        color: Theme.isDark ? "#12FFFFFF" : "#A8FFFFFF"
                        border.width: 1.5
                        border.color: netInput.activeFocus ? Theme.accent : Theme.capsuleBorder

                        HoverHandler { cursorShape: Qt.IBeamCursor }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.IBeamCursor
                            onPressed: {
                                netInput.forceActiveFocus()
                                netInput.cursorPosition = netInput.text.length
                            }
                        }

                        TextInput {
                            id: netInput
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            leftPadding: 1
                            rightPadding: 1
                            selectByMouse: true
                            verticalAlignment: TextInput.AlignVCenter
                            color: Theme.ink
                            selectionColor: Theme.accent
                            selectedTextColor: Theme.onAccent
                            font.family: Theme.fontBody
                            font.pixelSize: 14
                            clip: true

                            HoverHandler { cursorShape: Qt.IBeamCursor }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                x: 1
                                text: "https://youtube.com/watch?v=... or https://example.com/stream.m3u8"
                                color: Theme.subtle
                                font: netInput.font
                                visible: netInput.text.length === 0
                            }
                            Keys.onReturnPressed: playFromBar()
                            Keys.onEnterPressed: playFromBar()
                        }
                    }

                    Rectangle {
                        Layout.preferredWidth: 124
                        Layout.preferredHeight: 38
                        radius: 19
                        color: netInput.text.trim().length > 0
                            ? (netBtnArea.containsMouse ? Theme.accentHover : Theme.accent)
                            : Theme.panelActive
                        border.width: netInput.text.trim().length > 0 ? 1 : 0
                        border.color: "#2EFFFFFF"
                        scale: netBtnArea.pressed ? 0.96 : 1.0
                        Behavior on color { ColorAnimation { duration: 110 } }
                        Behavior on scale { NumberAnimation { duration: 90 } }

                        Text {
                            anchors.centerIn: parent
                            text: "Play stream"
                            color: netInput.text.trim().length > 0 ? Theme.onAccent : Theme.subtle
                            font.family: Theme.fontBody
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                        }
                        MouseArea {
                            id: netBtnArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: playFromBar()
                        }
                    }
                }
            }
        }

        // Recent Network Streams
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 12

            Text {
                text: "Recent streams"
                color: Theme.ink
                font.family: Theme.fontDisplay
                font.pixelSize: 18
                font.weight: Font.DemiBold
            }

            Text {
                visible: mediaLib.networkHistory.length === 0
                text: "Streams you play appear here for quick replay."
                color: Theme.muted
                font.family: Theme.fontBody
                font.pixelSize: 13
            }

            Repeater {
                model: mediaLib.networkHistory
                delegate: Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 54
                    radius: Theme.radiusCard
                    color: histArea.containsMouse ? Theme.panelHover : Theme.panel
                    border.width: 1
                    border.color: Theme.hairline
                    Behavior on color { ColorAnimation { duration: 110 } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 12
                        spacing: 12

                        IconGlyph { name: "network"; duotone: true; width: 18; height: 18; color: Theme.inkSoft }

                        Column {
                            Layout.fillWidth: true
                            spacing: 2
                            Text {
                                width: parent.width
                                text: modelData.title
                                color: Theme.ink
                                font.family: Theme.fontBody
                                font.pixelSize: 14
                                font.weight: Font.Medium
                                elide: Text.ElideRight
                            }
                            Text {
                                width: parent.width
                                text: modelData.url
                                color: Theme.muted
                                font.family: Theme.fontBody
                                font.pixelSize: 12
                                elide: Text.ElideRight
                            }
                        }

                        Rectangle {
                            Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 15
                            color: delArea.containsMouse ? Theme.capsuleHover : "transparent"
                            IconGlyph { anchors.centerIn: parent; name: "trash"; width: 14; height: 14; color: Theme.muted }
                            MouseArea {
                                id: delArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: (mouse) => {
                                    mouse.accepted = true
                                    mediaLib.removeNetworkStream(modelData.url)
                                }
                            }
                        }
                    }

                    MouseArea {
                        id: histArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        z: -1
                        onClicked: root.playUrl(modelData.url)
                    }
                }
            }
        }
    }

    function playFromBar() {
        const u = netInput.text.trim()
        if (u.length === 0) return
        mediaLib.recordNetworkStream(u, "")
        root.playUrl(u)
        netInput.text = ""
    }
}
