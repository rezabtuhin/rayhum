import QtQuick
import QtQuick.Effects
import QtQuick.Layouts

Item {
    id: root
    property string title: ""
    property string subtitle: ""
    property string badge: ""
    property string thumbSource: ""
    property real progress: 0.0
    property bool square: false
    property bool isFolder: false
    property bool isPlaying: false
    property bool separatePlayButton: false

    signal clicked()
    signal playClicked()
    signal queueClicked()
    signal rightClicked(real winX, real winY)

    readonly property real mediaHeight: square ? width : Math.round(width * 9 / 16)
    readonly property bool hovered: cardArea.containsMouse || (separatePlayButton && playBtnArea.containsMouse)
    implicitWidth: square ? 176 : 244
    implicitHeight: mediaHeight + 52

    MouseArea {
        id: cardArea
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: (mouse) => {
            if (mouse.button === Qt.RightButton) {
                var pt = cardArea.mapToItem(null, mouse.x, mouse.y)
                root.rightClicked(pt.x, pt.y)
            } else {
                root.clicked()
            }
        }
    }

    Column {
        anchors.fill: parent
        spacing: 8

        // Media thumbnail container (true GPU-masked rounded corners + crisp inner specular rim)
        Item {
            id: thumbBox
            width: root.width
            height: root.mediaHeight

            // Sibling rounded alpha mask (keeps all zoomed images & overlays strictly inside radius;
            // automatically releases GPU FBOs whenever the card or its parent view is hidden!)
            Rectangle {
                id: thumbMask
                anchors.fill: parent
                radius: Theme.radiusCard
                color: "#FFFFFF"
                antialiasing: true
                visible: false
                layer.enabled: thumbBox.visible
                layer.smooth: true
            }

            // Masked visual stack
            Item {
                id: thumbClipped
                anchors.fill: parent
                layer.enabled: thumbBox.visible
                layer.smooth: true
                layer.effect: MultiEffect {
                    maskEnabled: true
                    maskSource: thumbMask
                    maskThresholdMin: 0.5
                    maskSpreadAtMin: 1.0
                }

                Rectangle {
                    anchors.fill: parent
                    color: Theme.panel
                }

                Image {
                    id: img
                    anchors.fill: parent
                    source: root.thumbSource
                    sourceSize.width: 480
                    sourceSize.height: root.square ? 480 : 270
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: true
                    smooth: true
                    mipmap: true
                    visible: status === Image.Ready && implicitWidth > 0
                    scale: root.hovered ? 1.032 : 1.0
                    Behavior on scale { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }
                }

                // Fallback glyph when thumbnail hasn't generated or folder is empty
                Item {
                    anchors.fill: parent
                    visible: img.status !== Image.Ready || img.implicitWidth <= 0
                    IconGlyph {
                        anchors.centerIn: parent
                        name: root.isFolder ? "folder" : (root.square ? "music" : "videos")
                        duotone: true
                        width: 36
                        height: 36
                        color: Theme.isDark ? "#888890" : "#5A5E6A"
                    }
                }

                // Subtle dark hover veil + macOS Liquid Glass Play button
                Rectangle {
                    anchors.fill: parent
                    color: "#4A000000"
                    opacity: root.hovered ? 1.0 : 0.0
                    Behavior on opacity { NumberAnimation { duration: Theme.animFast } }

                    Rectangle {
                        id: playCircle
                        anchors.centerIn: parent
                        width: 46
                        height: 46
                        radius: 23
                        color: (root.separatePlayButton && playBtnArea.containsMouse) ? Theme.accentHover : Theme.accent
                        border.width: 1
                        border.color: "#44FFFFFF"
                        scale: (cardArea.pressed || (root.separatePlayButton && playBtnArea.pressed))
                            ? 0.90
                            : ((root.separatePlayButton && playBtnArea.containsMouse) ? 1.08 : (root.hovered ? 1.0 : 0.84))
                        Behavior on color { ColorAnimation { duration: 110 } }
                        Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutBack } }

                        IconGlyph {
                            anchors.centerIn: parent
                            anchors.horizontalCenterOffset: root.isPlaying ? 0 : 1.5
                            name: root.isPlaying ? "pause" : "play"
                            width: 18
                            height: 18
                            color: Theme.onAccent
                        }

                        MouseArea {
                            id: playBtnArea
                            anchors.fill: parent
                            enabled: root.separatePlayButton
                            hoverEnabled: true
                            preventStealing: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            cursorShape: Qt.PointingHandCursor
                            onClicked: (mouse) => {
                                mouse.accepted = true
                                if (mouse.button === Qt.RightButton) {
                                    var pt = playBtnArea.mapToItem(null, mouse.x, mouse.y)
                                    root.rightClicked(pt.x, pt.y)
                                } else {
                                    root.playClicked()
                                }
                            }
                        }
                    }
                }

                // Frosted duration / item count badge (bottom-right, seated cleanly above the flush YouTube progress bar)
                Rectangle {
                    visible: root.badge.length > 0
                    z: 5
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.rightMargin: 8
                    anchors.bottomMargin: root.progress > 0.01 ? 10 : 8
                    width: badgeText.implicitWidth + 12
                    height: 20
                    radius: 6
                    color: "#CC101216"
                    border.width: 1
                    border.color: "#1FFFFFFF"

                    Text {
                        id: badgeText
                        anchors.centerIn: parent
                        text: root.badge
                        color: "#F5F5F7"
                        font.family: Theme.fontMono
                        font.features: ({ "tnum": 1 })
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                    }
                }

                // YouTube-style flush edge-to-edge bottom progress bar (clipped concentrically by card's rounded mask)
                Item {
                    visible: root.progress > 0.01
                    z: 5
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 4

                    // Dual-tone contrast track (stays crisp on both dark and bright video frames)
                    Rectangle {
                        anchors.fill: parent
                        color: "#7A121418"
                    }
                    Rectangle {
                        anchors.fill: parent
                        color: "#38FFFFFF"
                    }

                    // Accent fill with subtle YouTube-inspired luminous right-edge sheen
                    Rectangle {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: parent.width * Math.min(1.0, Math.max(0.0, root.progress))
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: Theme.accent }
                            GradientStop { position: 0.78; color: Theme.accent }
                            GradientStop { position: 1.0; color: Qt.lighter(Theme.accent, 1.18) }
                        }
                    }
                }
            }

            // Crisp translucent inner specular rim on top of masked artwork
            Rectangle {
                anchors.fill: parent
                radius: Theme.radiusCard
                color: "transparent"
                border.width: 1
                border.color: root.hovered
                    ? (Theme.isDark ? "#40FFFFFF" : "#E0FFFFFF")
                    : (Theme.isDark ? "#20FFFFFF" : "#96FFFFFF")
                Behavior on border.color { ColorAnimation { duration: Theme.animFast } }
                z: 8
            }
        }

        // Clean Apple-style title & subtitle
        Column {
            width: root.width
            spacing: 2

            Text {
                width: parent.width
                text: root.title
                color: Theme.ink
                font.family: Theme.fontBody
                font.pixelSize: 13
                font.weight: Font.Medium
                elide: Text.ElideRight
            }

            Text {
                visible: root.subtitle.length > 0
                width: parent.width
                text: root.subtitle
                color: Theme.muted
                font.family: Theme.fontBody
                font.pixelSize: 12
                elide: Text.ElideRight
            }
        }
    }
}
