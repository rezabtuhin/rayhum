import QtQuick

Flickable {
    id: root
    interactive: false
    boundsBehavior: Flickable.StopAtBounds
    clip: true
    flickDeceleration: 3500
    maximumFlickVelocity: 4500

    property real targetY: 0
    property bool wheelAnimating: false
    property bool forceDarkChrome: false
    property bool floatingPlayerPadding: !forceDarkChrome

    bottomMargin: (floatingPlayerPadding && typeof mpv !== "undefined" && mpv.hasMedia)
        ? (Theme.miniPlayerHeight + 30) : 0

    readonly property real maxY: Math.max(0, contentHeight + bottomMargin - height)

    NumberAnimation {
        id: scrollAnim
        target: root
        property: "contentY"
        duration: 145
        easing.type: Easing.OutCubic
        onStopped: root.wheelAnimating = false
    }

    onContentYChanged: {
        scrollBar.wake()
        if (!wheelAnimating) {
            targetY = contentY
        }
    }

    onHeightChanged: {
        if (contentY > maxY) contentY = maxY
        targetY = contentY
    }

    onContentHeightChanged: {
        if (contentY > maxY) contentY = maxY
        targetY = contentY
    }

    // System-matched desktop mouse-wheel speed + native 1:1 Wayland touchpad scrolling
    WheelHandler {
        id: wheelHandler
        orientation: Qt.Vertical
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: (event) => {
            if (root.maxY <= 0) {
                event.accepted = false
                return
            }
            event.accepted = true
            scrollBar.wake()

            if (event.pixelDelta.y !== 0) {
                scrollAnim.stop()
                root.wheelAnimating = false
                root.contentY = Math.max(0, Math.min(root.maxY, root.contentY - event.pixelDelta.y))
                root.targetY = root.contentY
            } else if (event.angleDelta.y !== 0) {
                var lines = (Qt.styleHints && Qt.styleHints.wheelScrollLines > 0)
                    ? Qt.styleHints.wheelScrollLines : 3
                var stepPx = lines * 40.0
                var delta = -(event.angleDelta.y / 120.0) * stepPx
                var base = root.wheelAnimating ? root.targetY : root.contentY
                var nextY = Math.max(0, Math.min(root.maxY, base + delta))
                root.targetY = nextY
                root.wheelAnimating = true
                scrollAnim.stop()
                scrollAnim.from = root.contentY
                scrollAnim.to = nextY
                scrollAnim.start()
            }
        }
    }

    // Auto-hiding overlay scrollbar pinned to the Flickable viewport (not contentItem)
    Item {
        id: scrollBar
        parent: root
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        anchors.topMargin: 6
        anchors.bottomMargin: 6
        anchors.rightMargin: 3
        width: 14
        z: 50
        visible: root.contentHeight > root.height + 1

        property bool activeVisible: false
        readonly property bool hoveredOrPressed: barMouse.containsMouse || barMouse.pressed
        readonly property real trackHeight: Math.max(1, height)
        readonly property real thumbRatio: root.contentHeight > 0 ? Math.min(1.0, root.height / root.contentHeight) : 1.0
        readonly property real thumbHeight: Math.max(36, trackHeight * thumbRatio)
        readonly property real maxThumbY: Math.max(0, trackHeight - thumbHeight)
        readonly property real thumbY: root.maxY > 0 ? (root.contentY / root.maxY) * maxThumbY : 0

        function wake() {
            if (root.contentHeight > root.height + 1) {
                activeVisible = true
                hideBarTimer.restart()
            }
        }

        Timer {
            id: hideBarTimer
            interval: 1100
            onTriggered: {
                if (!scrollBar.hoveredOrPressed) {
                    scrollBar.activeVisible = false
                }
            }
        }

        Rectangle {
            id: thumb
            anchors.right: parent.right
            anchors.rightMargin: 2
            y: scrollBar.thumbY
            width: scrollBar.hoveredOrPressed ? 8 : 5
            height: scrollBar.thumbHeight
            radius: width / 2
            color: root.forceDarkChrome
                ? (barMouse.pressed ? "#CCF2F4F8" : (barMouse.containsMouse ? "#99F2F4F8" : "#66C8CDD6"))
                : (barMouse.pressed ? Theme.scrollThumbPressed : (barMouse.containsMouse ? Theme.scrollThumbHover : Theme.scrollThumb))
            opacity: (scrollBar.activeVisible || scrollBar.hoveredOrPressed) ? 1.0 : 0.0

            Behavior on width { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 220 } }
            Behavior on color { ColorAnimation { duration: 120 } }
        }

        MouseArea {
            id: barMouse
            anchors.fill: parent
            hoverEnabled: true
            preventStealing: true
            cursorShape: Qt.PointingHandCursor
            property real dragStartY: 0
            property real dragStartContentY: 0

            onEntered: scrollBar.wake()
            onExited: hideBarTimer.restart()
            onPressed: (mouse) => {
                scrollAnim.stop()
                root.wheelAnimating = false
                if (mouse.y >= scrollBar.thumbY && mouse.y <= scrollBar.thumbY + scrollBar.thumbHeight) {
                    dragStartY = mouse.y
                    dragStartContentY = root.contentY
                } else {
                    var frac = scrollBar.maxThumbY > 0
                        ? Math.max(0, Math.min(1, (mouse.y - scrollBar.thumbHeight / 2) / scrollBar.maxThumbY))
                        : 0
                    root.contentY = frac * root.maxY
                    root.targetY = root.contentY
                    dragStartY = mouse.y
                    dragStartContentY = root.contentY
                }
            }
            onPositionChanged: (mouse) => {
                if (!pressed || scrollBar.maxThumbY <= 0) return
                var dy = mouse.y - dragStartY
                var nextY = dragStartContentY + (dy / scrollBar.maxThumbY) * root.maxY
                root.contentY = Math.max(0, Math.min(root.maxY, nextY))
                root.targetY = root.contentY
            }
        }
    }
}
