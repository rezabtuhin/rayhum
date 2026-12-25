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
    property real momentumVel: 0
    property real _touchVel: 0
    property double _lastTouchMs: 0
    property bool _internalScroll: false
    property bool forceDarkChrome: false
    property bool floatingPlayerPadding: !forceDarkChrome

    bottomMargin: (floatingPlayerPadding && typeof mpv !== "undefined" && mpv.hasMedia)
        ? (Theme.miniPlayerHeight + 30) : 0

    readonly property real maxY: Math.max(0, contentHeight + bottomMargin - height)

    function _setContentY(val) {
        var clamped = Math.max(0, Math.min(root.maxY, val))
        root._internalScroll = true
        root.contentY = clamped
        root._internalScroll = false
        return clamped
    }

    function stopScrollAnimations() {
        root.wheelAnimating = false
        root.momentumVel = 0
        root.targetY = root.contentY
    }

    // Vsync-locked exponential glide for mouse wheels and natural friction coast for touchpad flicks
    FrameAnimation {
        id: scrollFrame
        running: root.wheelAnimating || Math.abs(root.momentumVel) > 12.0
        onTriggered: {
            var dt = Math.min(Math.max(frameTime, 0.001), 0.05)
            if (root.wheelAnimating) {
                var diff = root.targetY - root.contentY
                if (Math.abs(diff) < 0.35) {
                    root._setContentY(root.targetY)
                    root.wheelAnimating = false
                } else {
                    var alpha = 1.0 - Math.exp(-14.0 * dt)
                    root._setContentY(root.contentY + diff * alpha)
                }
            } else if (Math.abs(root.momentumVel) > 12.0) {
                var nextY = root.contentY + root.momentumVel * dt
                if (nextY <= 0 || nextY >= root.maxY) {
                    root.targetY = root._setContentY(nextY)
                    root.momentumVel = 0
                } else {
                    root.targetY = root._setContentY(nextY)
                    root.momentumVel *= Math.exp(-5.0 * dt)
                    if (Math.abs(root.momentumVel) <= 12.0) {
                        root.momentumVel = 0
                    }
                }
            }
        }
    }

    onContentYChanged: {
        scrollBar.wake()
        if (!_internalScroll) {
            wheelAnimating = false
            momentumVel = 0
            targetY = contentY
        }
    }

    onHeightChanged: {
        if (contentY > maxY) _setContentY(maxY)
        if (targetY > maxY) targetY = maxY
    }

    onContentHeightChanged: {
        if (contentY > maxY) _setContentY(maxY)
        if (targetY > maxY) targetY = maxY
    }

    // Smooth mouse-wheel accumulation + 1:1 Wayland touchpad tracking with lift-off kinetic inertia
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

            if (event.phase === Qt.ScrollBegin) {
                root.wheelAnimating = false
                root.momentumVel = 0
                root._touchVel = 0
                root._lastTouchMs = 0
            } else if (event.phase === Qt.ScrollEnd) {
                var idleMs = Date.now() - root._lastTouchMs
                if (idleMs < 85 && Math.abs(root._touchVel) > 100) {
                    root.wheelAnimating = false
                    root.momentumVel = Math.max(-4200, Math.min(4200, root._touchVel))
                }
                root._touchVel = 0
                return
            }

            if (event.pixelDelta.y !== 0) {
                root.wheelAnimating = false
                root.momentumVel = 0
                root.targetY = root._setContentY(root.contentY - event.pixelDelta.y)

                if (event.phase !== Qt.ScrollMomentum) {
                    var now = Date.now()
                    var dtSec = (root._lastTouchMs > 0) ? Math.max(0.004, (now - root._lastTouchMs) / 1000.0) : 0.016
                    if (dtSec > 0.12) {
                        root._touchVel = 0
                    } else {
                        var instVel = (-event.pixelDelta.y) / dtSec
                        root._touchVel = root._touchVel * 0.55 + instVel * 0.45
                    }
                    root._lastTouchMs = now
                } else {
                    root._touchVel = 0
                }
            } else if (event.angleDelta.y !== 0) {
                root.momentumVel = 0
                root._touchVel = 0
                var lines = (Qt.styleHints && Qt.styleHints.wheelScrollLines > 0)
                    ? Qt.styleHints.wheelScrollLines : 3
                var stepPx = lines * 36.0
                var delta = -(event.angleDelta.y / 120.0) * stepPx
                var reversing = root.wheelAnimating
                    && ((delta > 0 && root.targetY < root.contentY) || (delta < 0 && root.targetY > root.contentY))
                var base = (root.wheelAnimating && !reversing) ? root.targetY : root.contentY
                var nextY = Math.max(0, Math.min(root.maxY, base + delta))
                root.targetY = nextY
                if (Math.abs(nextY - root.contentY) > 0.35) {
                    root.wheelAnimating = true
                } else {
                    root._setContentY(nextY)
                    root.wheelAnimating = false
                }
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
                root.stopScrollAnimations()
                if (mouse.y >= scrollBar.thumbY && mouse.y <= scrollBar.thumbY + scrollBar.thumbHeight) {
                    dragStartY = mouse.y
                    dragStartContentY = root.contentY
                } else {
                    var frac = scrollBar.maxThumbY > 0
                        ? Math.max(0, Math.min(1, (mouse.y - scrollBar.thumbHeight / 2) / scrollBar.maxThumbY))
                        : 0
                    root.targetY = root._setContentY(frac * root.maxY)
                    dragStartY = mouse.y
                    dragStartContentY = root.contentY
                }
            }
            onPositionChanged: (mouse) => {
                if (!pressed || scrollBar.maxThumbY <= 0) return
                var dy = mouse.y - dragStartY
                var nextY = dragStartContentY + (dy / scrollBar.maxThumbY) * root.maxY
                root.targetY = root._setContentY(nextY)
            }
        }
    }
}
