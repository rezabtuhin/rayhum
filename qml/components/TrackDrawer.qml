import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: root
    property string activeTab: "tracks"
    property bool isAudioMode: mpv.hasMedia && !mpv.hasVideo
    readonly property string effectiveTab: activeTab === "speed" ? "tracks" : activeTab
    signal tabSelected(string tab)
    signal closeRequested()
    signal loadSubtitleClicked()

    width: 356
    color: Theme.glassFillStrong

    // Crisp left glass rim hairline
    Rectangle {
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        width: 1
        color: Theme.glassRim
    }

    // Absorb stray clicks so video doesn't pause when clicking drawer whitespace
    MouseArea { anchors.fill: parent }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 18
        spacing: 14

        // Drawer header + close
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Text {
                text: {
                    switch (root.effectiveTab) {
                    case "tracks": return "Audio & Subtitles"
                    case "chapters": return "Chapters"
                    case "queue": return "Up next"
                    case "video": return "Picture & Info"
                    default: return "Controls"
                    }
                }
                color: Theme.ink
                font.family: Theme.fontDisplay
                font.pixelSize: 17
                font.weight: Font.DemiBold
                Layout.fillWidth: true
            }

            Rectangle {
                Layout.preferredWidth: 30
                Layout.preferredHeight: 30
                radius: 15
                color: dCloseArea.containsMouse ? Theme.capsuleHover : "transparent"
                IconGlyph { anchors.centerIn: parent; name: "close"; width: 14; height: 14; color: Theme.inkSoft }
                MouseArea {
                    id: dCloseArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.closeRequested()
                }
            }
        }

        // Compact macOS capsule tab bar (Video mode drawer)
        RowLayout {
            visible: !root.isAudioMode
            Layout.fillWidth: true
            spacing: 4

            Repeater {
                model: [
                    { id: "tracks", label: "Tracks" },
                    { id: "chapters", label: "Chapters" },
                    { id: "queue", label: "Queue" },
                    { id: "video", label: "Picture" }
                ]
                delegate: Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 30
                    radius: 15
                    color: root.activeTab === modelData.id ? Theme.accent : (tabArea.containsMouse ? Theme.capsuleHover : "transparent")
                    border.width: root.activeTab === modelData.id ? 1 : 0
                    border.color: "#2CFFFFFF"

                    Text {
                        anchors.centerIn: parent
                        text: modelData.label
                        color: root.activeTab === modelData.id ? Theme.onAccent : Theme.muted
                        font.family: Theme.fontBody
                        font.pixelSize: 12
                        font.weight: root.activeTab === modelData.id ? Font.DemiBold : Font.Normal
                    }
                    MouseArea {
                        id: tabArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.tabSelected(modelData.id)
                    }
                }
            }
        }

        Rectangle { Layout.fillWidth: true; height: 1; color: Theme.hairline }

        // Scrollable drawer body
        SmoothScrollView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: contentCol.implicitHeight + 16

            ColumnLayout {
                id: contentCol
                width: parent.width
                spacing: 14

                // === TAB 1: AUDIO & SUBTITLES ===
                ColumnLayout {
                    visible: root.effectiveTab === "tracks"
                    Layout.fillWidth: true
                    spacing: 10

                    SectionLabel { text: "Audio track" }

                    DrawerOptionRow {
                        label: "Disabled"
                        checked: mpv.currentAudioId <= 0
                        onClicked: mpv.selectAudioTrack(0)
                    }
                    Repeater {
                        model: mpv.audioTracks
                        delegate: DrawerOptionRow {
                            label: modelData.label
                            checked: modelData.id === mpv.currentAudioId
                            onClicked: mpv.selectAudioTrack(modelData.id)
                        }
                    }

                    Rectangle { Layout.fillWidth: true; height: 1; color: Theme.hairline; Layout.topMargin: 4 }

                    RowLayout {
                        Layout.fillWidth: true
                        SectionLabel { text: "Subtitles"; Layout.fillWidth: true }
                        Rectangle {
                            Layout.preferredWidth: loadSubLbl.implicitWidth + 16
                            Layout.preferredHeight: 26
                            radius: Theme.radiusControl
                            color: loadSubArea.containsMouse ? Theme.panelActive : Theme.panel
                            border.width: 1
                            border.color: Theme.hairline
                            Text {
                                id: loadSubLbl
                                anchors.centerIn: parent
                                text: "Load file"
                                color: Theme.inkSoft
                                font.family: Theme.fontBody
                                font.pixelSize: 12
                            }
                            MouseArea {
                                id: loadSubArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.loadSubtitleClicked()
                            }
                        }
                    }

                    DrawerOptionRow {
                        label: "Off"
                        checked: mpv.currentSubId <= 0 || !mpv.subVisible
                        onClicked: mpv.selectSubtitleTrack(0)
                    }
                    Repeater {
                        model: mpv.subtitleTracks
                        delegate: DrawerOptionRow {
                            label: modelData.label
                            checked: modelData.id === mpv.currentSubId && mpv.subVisible
                            onClicked: mpv.selectSubtitleTrack(modelData.id)
                        }
                    }

                    // Secondary subtitle track (dual subs!)
                    SectionLabel {
                        visible: mpv.subtitleTracks.length > 1
                        text: "Secondary subtitle"
                        Layout.topMargin: 6
                    }
                    DrawerOptionRow {
                        visible: mpv.subtitleTracks.length > 1
                        label: "None"
                        checked: mpv.currentSecondarySubId <= 0
                        onClicked: mpv.selectSecondarySubtitleTrack(0)
                    }
                    Repeater {
                        model: mpv.subtitleTracks.length > 1 ? mpv.subtitleTracks : []
                        delegate: DrawerOptionRow {
                            label: modelData.label
                            checked: modelData.id === mpv.currentSecondarySubId
                            onClicked: mpv.selectSecondarySubtitleTrack(modelData.id)
                        }
                    }

                    // Subtitle Delay & Size
                    Rectangle { Layout.fillWidth: true; height: 1; color: Theme.hairline; Layout.topMargin: 4 }
                    StepperRow {
                        label: "Subtitle timing"
                        valueText: (mpv.subDelay >= 0 ? "+" : "") + mpv.subDelay.toFixed(1) + "s"
                        onMinus: mpv.setSubDelay(mpv.subDelay - 0.1)
                        onPlus: mpv.setSubDelay(mpv.subDelay + 0.1)
                        onReset: mpv.setSubDelay(0.0)
                    }
                    StepperRow {
                        label: "Subtitle size"
                        valueText: Math.round(mpv.subScale * 100) + "%"
                        onMinus: mpv.setSubScale(mpv.subScale - 0.1)
                        onPlus: mpv.setSubScale(mpv.subScale + 0.1)
                        onReset: mpv.setSubScale(1.0)
                    }
                }

                // === TAB 2: CHAPTERS ===
                ColumnLayout {
                    visible: root.effectiveTab === "chapters"
                    Layout.fillWidth: true
                    spacing: 6

                    Text {
                        visible: mpv.chapters.length === 0
                        text: "No chapters in this file."
                        color: Theme.muted
                        font.family: Theme.fontBody
                        font.pixelSize: 13
                    }

                    Repeater {
                        model: mpv.chapters
                        delegate: Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 42
                            radius: Theme.radiusControl
                            color: modelData.index === mpv.currentChapter
                                ? Theme.panelActive
                                : (chArea.containsMouse ? Theme.panelHover : "transparent")

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 10

                                Text {
                                    text: modelData.title
                                    color: modelData.index === mpv.currentChapter ? Theme.ink : Theme.inkSoft
                                    font.family: Theme.fontBody
                                    font.pixelSize: 13
                                    font.weight: modelData.index === mpv.currentChapter ? Font.Medium : Font.Normal
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }

                                Text {
                                    text: modelData.timeText
                                    color: Theme.muted
                                    font.family: Theme.fontMono
                                    font.pixelSize: 12
                                }
                            }

                            MouseArea {
                                id: chArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: mpv.jumpToChapter(modelData.index)
                            }
                        }
                    }
                }

                // === TAB 4: UP NEXT QUEUE ===
                ColumnLayout {
                    visible: root.effectiveTab === "queue"
                    Layout.fillWidth: true
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        ActionPill {
                            Layout.fillWidth: true
                            label: mpv.shuffled ? "Shuffled" : "Shuffle"
                            active: mpv.shuffled
                            onClicked: mpv.toggleShuffle()
                        }
                        ActionPill {
                            Layout.fillWidth: true
                            label: "Clear upcoming"
                            onClicked: mpv.clearPlaylist()
                        }
                    }

                    Repeater {
                        model: mpv.playlistItems
                        delegate: Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 42
                            radius: Theme.radiusControl
                            color: modelData.current
                                ? Theme.panelActive
                                : (qArea.containsMouse ? Theme.panelHover : "transparent")

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 8

                                Rectangle {
                                    width: 6; height: 6; radius: 3
                                    color: modelData.current ? Theme.accent : "transparent"
                                }
                                Text {
                                    text: modelData.title
                                    color: modelData.current ? Theme.ink : Theme.inkSoft
                                    font.family: Theme.fontBody
                                    font.pixelSize: 13
                                    font.weight: modelData.current ? Font.Medium : Font.Normal
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                            }
                            MouseArea {
                                id: qArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: mpv.playPlaylistIndex(modelData.index)
                            }
                        }
                    }
                }

                // === TAB 5: PICTURE & INFO ===
                ColumnLayout {
                    visible: root.effectiveTab === "video"
                    Layout.fillWidth: true
                    spacing: 10

                    SectionLabel { text: "Enhancements" }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        ActionPill {
                            Layout.fillWidth: true
                            label: "Deband"
                            active: mpv.deband
                            onClicked: mpv.setDeband(!mpv.deband)
                        }
                        ActionPill {
                            Layout.fillWidth: true
                            label: "Deinterlace"
                            active: mpv.deinterlace
                            onClicked: mpv.setDeinterlace(!mpv.deinterlace)
                        }
                    }

                    SectionLabel { text: "Aspect ratio"; Layout.topMargin: 4 }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Repeater {
                            model: ["auto", "16:9", "4:3", "2.35:1"]
                            delegate: ActionPill {
                                Layout.fillWidth: true
                                label: modelData === "auto" ? "Auto" : modelData
                                active: mpv.aspectOverride === modelData
                                onClicked: mpv.setAspectOverride(modelData)
                            }
                        }
                    }

                    StepperRow {
                        label: "Zoom"
                        valueText: Math.round(Math.pow(2, mpv.videoZoom) * 100) + "%"
                        onMinus: mpv.setVideoZoom(mpv.videoZoom - 0.1)
                        onPlus: mpv.setVideoZoom(mpv.videoZoom + 0.1)
                        onReset: mpv.resetVideoTransforms()
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        ActionPill {
                            Layout.fillWidth: true
                            label: "Rotate 90° (" + mpv.videoRotate + "°)"
                            onClicked: mpv.rotateClockwise()
                        }
                        ActionPill {
                            Layout.fillWidth: true
                            label: "Reset"
                            onClicked: mpv.resetVideoTransforms()
                        }
                    }

                    Rectangle { Layout.fillWidth: true; height: 1; color: Theme.hairline; Layout.topMargin: 4 }
                    SectionLabel { text: "Stream info" }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: infoCol.implicitHeight + 20
                        radius: Theme.radiusControl
                        color: Theme.panel
                        border.width: 1
                        border.color: Theme.hairline

                        ColumnLayout {
                            id: infoCol
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 6

                            InfoLine { k: "Video"; v: mpv.videoCodec || "None" }
                            InfoLine { k: "Resolution"; v: mpv.videoWidth > 0 ? (mpv.videoWidth + " × " + mpv.videoHeight + (mpv.fps > 0 ? " @ " + mpv.fps.toFixed(2) + " fps" : "")) : "—" }
                            InfoLine { k: "Hardware decode"; v: mpv.hwdecCurrent || "no" }
                            InfoLine { k: "Audio"; v: mpv.audioCodec || "None" }
                            InfoLine { k: "Engine"; v: mpv.mpvVersion }
                        }
                    }
                }
            }
        }
    }

    component SectionLabel: Text {
        color: Theme.muted
        font.family: Theme.fontBody
        font.pixelSize: 12
        font.weight: Font.Medium
    }

    component DrawerOptionRow: Rectangle {
        property string label: ""
        property bool checked: false
        signal clicked()

        Layout.fillWidth: true
        Layout.preferredHeight: 36
        radius: Theme.radiusControl
        color: checked ? Theme.panelActive : (optArea.containsMouse ? Theme.panelHover : "transparent")
        Behavior on color { ColorAnimation { duration: Theme.animFast } }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            spacing: 10

            Text {
                text: parent.parent.label
                color: parent.parent.checked ? Theme.ink : Theme.inkSoft
                font.family: Theme.fontBody
                font.pixelSize: 13
                font.weight: parent.parent.checked ? Font.Medium : Font.Normal
                elide: Text.ElideRight
                Layout.fillWidth: true
            }

            IconGlyph {
                visible: parent.parent.checked
                name: "check"
                width: 15
                height: 15
                color: Theme.accent
            }
        }

        MouseArea {
            id: optArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: parent.clicked()
        }
    }

    component ActionPill: Rectangle {
        property string label: ""
        property bool active: false
        signal clicked()

        Layout.preferredHeight: 34
        radius: 17
        color: active ? Theme.accentMuted : (apArea.containsMouse ? Theme.capsuleHover : Theme.capsuleBg)
        border.width: 1
        border.color: active ? Theme.accent : Theme.capsuleBorder
        scale: apArea.pressed ? 0.97 : 1.0
        Behavior on color { ColorAnimation { duration: Theme.animFast } }
        Behavior on border.color { ColorAnimation { duration: Theme.animFast } }
        Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }

        Text {
            anchors.centerIn: parent
            text: parent.label
            color: parent.active ? Theme.ink : Theme.inkSoft
            font.family: Theme.fontBody
            font.pixelSize: 13
            font.weight: Font.Medium
        }

        MouseArea {
            id: apArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: parent.clicked()
        }
    }

    component StepperRow: RowLayout {
        property string label: ""
        property string valueText: ""
        signal minus()
        signal plus()
        signal reset()

        Layout.fillWidth: true
        spacing: 6

        Text {
            text: parent.label
            color: Theme.inkSoft
            font.family: Theme.fontBody
            font.pixelSize: 13
            Layout.fillWidth: true
        }

        Rectangle {
            Layout.preferredWidth: 28; Layout.preferredHeight: 28; radius: Theme.radiusControl
            color: mArea.containsMouse ? Theme.panelActive : Theme.panel
            border.width: 1; border.color: Theme.hairline
            Text { anchors.centerIn: parent; text: "−"; color: Theme.ink; font.pixelSize: 14 }
            MouseArea { id: mArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: parent.parent.minus() }
        }

        Rectangle {
            Layout.preferredWidth: 58; Layout.preferredHeight: 28; radius: Theme.radiusControl
            color: rArea.containsMouse ? Theme.panelHover : "transparent"
            Text {
                anchors.centerIn: parent
                text: parent.parent.valueText
                color: Theme.ink
                font.family: Theme.fontMono
                font.pixelSize: 12
            }
            MouseArea { id: rArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: parent.parent.reset() }
        }

        Rectangle {
            Layout.preferredWidth: 28; Layout.preferredHeight: 28; radius: Theme.radiusControl
            color: pArea.containsMouse ? Theme.panelActive : Theme.panel
            border.width: 1; border.color: Theme.hairline
            Text { anchors.centerIn: parent; text: "+"; color: Theme.ink; font.pixelSize: 14 }
            MouseArea { id: pArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: parent.parent.plus() }
        }
    }

    component InfoLine: RowLayout {
        property string k: ""
        property string v: ""
        Layout.fillWidth: true
        Text { text: parent.k; color: Theme.muted; font.family: Theme.fontBody; font.pixelSize: 12; Layout.fillWidth: true }
        Text { text: parent.v; color: Theme.inkSoft; font.family: Theme.fontBody; font.pixelSize: 12; elide: Text.ElideRight; Layout.maximumWidth: 190 }
    }
}
