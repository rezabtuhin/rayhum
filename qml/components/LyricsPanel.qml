import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts

Item {
    id: root
    property color accentColor: "#FFFFFF"
    property bool activePane: true
    signal showQueueRequested()

    // =========================================================================
    // 60 FPS INTERPOLATED KARAOKE CLOCK (ytm-rs lead offsets: 150ms word / 115ms line)
    // =========================================================================
    readonly property bool isSynced: lyricsMgr.syncType !== "none"
    readonly property bool isWordSynced: lyricsMgr.syncType === "word"
    readonly property double leadMs: isWordSynced ? 150.0 : 115.0

    property double anchorPosSec: mpv.position
    property double anchorWallMs: Date.now()
    property double livePosSec: mpv.position

    readonly property double clockMs: Math.max(0.0, (livePosSec - lyricsMgr.effectiveOffset) * 1000.0 + leadMs)
    readonly property double scrollClockMs: Math.max(0.0, (livePosSec - lyricsMgr.effectiveOffset) * 1000.0 + 500.0)

    readonly property int baseFontSize: Math.round(Math.max(24, Math.min(34, width * 0.056)) * lyricsMgr.textScale)
    readonly property int plainFontSize: Math.round(Math.max(19, Math.min(24, width * 0.042)) * lyricsMgr.textScale)
    readonly property int lineFontWeight: {
        switch (lyricsMgr.fontWeight) {
        case "medium":    return Font.Medium
        case "semibold":  return Font.DemiBold
        case "extrabold": return Font.ExtraBold
        default:          return Font.Bold
        }
    }

    property bool userScrolling: false
    property int activeIndex: -1
    property int scrollIndex: -1

    function findActiveIndex(ms) {
        var list = lyricsMgr.lines
        if (!list || list.length === 0 || !root.isSynced) return -1
        var lo = 0
        var hi = list.length - 1
        var ans = -1
        while (lo <= hi) {
            var mid = (lo + hi) >> 1
            if (list[mid].startMs <= ms) {
                ans = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        if (ans >= 0) {
            var item = list[ans]
            if (item.instrumental && item.durMs > 0 && ms >= item.startMs + item.durMs + 250) {
                return -1
            }
        }
        return ans
    }

    function updateActiveIndices() {
        if (!root.isSynced || !lyricsMgr.hasLyrics) {
            activeIndex = -1
            scrollIndex = -1
            return
        }
        activeIndex = findActiveIndex(clockMs)
        scrollIndex = findActiveIndex(scrollClockMs)
    }

    // Group TTML/LRC syllable parts into non-breaking whole words so Flow never splits mid-word
    function groupPartsByWord(parts, isBg) {
        var groups = []
        if (!parts || parts.length === 0) return groups
        var cur = []
        var cjkRe = /[\u3000-\u9FFF\uAC00-\uD7AF\uF900-\uFAFF]/
        for (var i = 0; i < parts.length; ++i) {
            var p = parts[i]
            if (Boolean(p.bg) !== isBg) continue
            var txt = p.text || ""
            if (txt.length === 0) continue

            if (cur.length > 0 && (txt.charAt(0) === " " || txt.charAt(0) === "\t")) {
                groups.push(cur)
                cur = []
            }
            cur.push(p)

            var endsSpace = txt.charAt(txt.length - 1) === " " || txt.charAt(txt.length - 1) === "\t"
            if (endsSpace || cjkRe.test(txt)) {
                groups.push(cur)
                cur = []
            }
        }
        if (cur.length > 0) groups.push(cur)
        return groups
    }

    function scrollToLine(idx, immediate) {
        if (idx < 0 || idx >= lineRepeater.count) return
        var item = lineRepeater.itemAt(idx)
        if (!item) return
        var maxY = Math.max(0, lyricsFlick.contentHeight - lyricsFlick.height)
        // Anchor active line ~30% from viewport top (matches ytm-rs karaoke target_ratio = 0.32)
        var target = item.y - lyricsFlick.height * 0.30
        target = Math.max(0, Math.min(maxY, target))
        lyricsFlick.wheelAnimating = false
        lyricsFlick.momentumVel = 0
        if (immediate) {
            scrollAnim.stop()
            lyricsFlick.contentY = target
        } else {
            scrollAnim.stop()
            scrollAnim.to = target
            scrollAnim.start()
        }
    }

    onClockMsChanged: updateActiveIndices()
    onScrollIndexChanged: {
        if (!userScrolling && scrollIndex >= 0 && root.isSynced && root.visible && root.activePane) {
            scrollToLine(scrollIndex, false)
        }
    }
    onActivePaneChanged: {
        if (activePane && !userScrolling && scrollIndex >= 0) {
            Qt.callLater(function() { scrollToLine(scrollIndex, true) })
        }
    }
    onHeightChanged: {
        if (!userScrolling && scrollIndex >= 0 && root.isSynced) {
            Qt.callLater(function() { scrollToLine(scrollIndex, true) })
        }
    }

    Connections {
        target: mpv
        function onPositionChanged() {
            root.anchorPosSec = mpv.position
            root.anchorWallMs = Date.now()
            root.livePosSec = mpv.position
            root.updateActiveIndices()
        }
        function onPausedChanged() {
            root.anchorPosSec = mpv.position
            root.anchorWallMs = Date.now()
            root.livePosSec = mpv.position
        }
        function onCurrentPathChanged() {
            root.userScrolling = false
            root.activeIndex = -1
            root.scrollIndex = -1
            scrollAnim.stop()
            lyricsFlick.contentY = 0
        }
    }

    Connections {
        target: lyricsMgr
        function onLyricsChanged() {
            root.userScrolling = false
            root.updateActiveIndices()
            scrollAnim.stop()
            if (root.isSynced && root.scrollIndex >= 0) {
                Qt.callLater(function() { root.scrollToLine(root.scrollIndex, true) })
            } else {
                lyricsFlick.contentY = 0
            }
        }
        function onTimingOffsetChanged() {
            root.updateActiveIndices()
            if (!root.userScrolling && root.scrollIndex >= 0) {
                root.scrollToLine(root.scrollIndex, false)
            }
        }
    }

    FrameAnimation {
        running: root.visible && root.activePane && lyricsMgr.hasLyrics && root.isSynced && !mpv.paused && mpv.hasMedia
        onTriggered: {
            var dt = (Date.now() - root.anchorWallMs) / 1000.0
            var est = root.anchorPosSec + dt * mpv.speed
            if (Math.abs(est - mpv.position) > 0.40) {
                est = mpv.position
                root.anchorPosSec = mpv.position
                root.anchorWallMs = Date.now()
            }
            root.livePosSec = est
        }
    }

    // =========================================================================
    // SOFT TOP / BOTTOM ALPHA EDGE FADE MASK (keeps lyrics fully interactive)
    // =========================================================================
    Item {
        id: lyricsFadeMask
        anchors.fill: lyricsViewport
        visible: false
        layer.enabled: true

        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.00; color: "#00FFFFFF" }
                GradientStop { position: 0.13; color: "#FFFFFFFF" }
                GradientStop { position: 0.85; color: "#FFFFFFFF" }
                GradientStop { position: 1.00; color: "#00FFFFFF" }
            }
        }
    }

    // =========================================================================
    // MAIN SCROLLABLE KARAOKE LYRICS STAGE
    // =========================================================================
    Item {
        id: lyricsViewport
        anchors.fill: parent
        visible: lyricsMgr.hasLyrics
        layer.enabled: true
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: lyricsFadeMask
            maskThresholdMin: 0.0
            maskSpreadAtMin: 1.0
        }

        Flickable {
            id: lyricsFlick
            anchors.fill: parent
            interactive: false
            contentWidth: width
            contentHeight: lyricsColumn.implicitHeight + topPad + bottomPad
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            property real wheelTargetY: 0
            property bool wheelAnimating: false
            property real momentumVel: 0
            property real _touchVel: 0
            property double _lastTouchMs: 0
            property bool _internalScroll: false
            readonly property real maxY: Math.max(0, contentHeight - height)
            readonly property real topPad: root.isSynced ? Math.round(height * 0.24) : 44
            readonly property real bottomPad: root.isSynced ? Math.round(height * 0.44) : 64

            function _setContentY(val) {
                var clamped = Math.max(0, Math.min(lyricsFlick.maxY, val))
                lyricsFlick._internalScroll = true
                lyricsFlick.contentY = clamped
                lyricsFlick._internalScroll = false
                return clamped
            }

            onContentYChanged: {
                if (!_internalScroll) {
                    wheelAnimating = false
                    momentumVel = 0
                    wheelTargetY = contentY
                }
            }

            NumberAnimation {
                id: scrollAnim
                target: lyricsFlick
                property: "contentY"
                duration: lyricsMgr.quickScroll ? 220 : 540
                easing.type: Easing.OutCubic
            }

            FrameAnimation {
                id: wheelFrame
                running: lyricsFlick.wheelAnimating || Math.abs(lyricsFlick.momentumVel) > 12.0
                onTriggered: {
                    var dt = Math.min(Math.max(frameTime, 0.001), 0.05)
                    if (lyricsFlick.wheelAnimating) {
                        var diff = lyricsFlick.wheelTargetY - lyricsFlick.contentY
                        if (Math.abs(diff) < 0.35) {
                            lyricsFlick._setContentY(lyricsFlick.wheelTargetY)
                            lyricsFlick.wheelAnimating = false
                        } else {
                            var alpha = 1.0 - Math.exp(-14.0 * dt)
                            lyricsFlick._setContentY(lyricsFlick.contentY + diff * alpha)
                        }
                    } else if (Math.abs(lyricsFlick.momentumVel) > 12.0) {
                        var nextY = lyricsFlick.contentY + lyricsFlick.momentumVel * dt
                        if (nextY <= 0 || nextY >= lyricsFlick.maxY) {
                            lyricsFlick.wheelTargetY = lyricsFlick._setContentY(nextY)
                            lyricsFlick.momentumVel = 0
                        } else {
                            lyricsFlick.wheelTargetY = lyricsFlick._setContentY(nextY)
                            lyricsFlick.momentumVel *= Math.exp(-5.0 * dt)
                            if (Math.abs(lyricsFlick.momentumVel) <= 12.0) {
                                lyricsFlick.momentumVel = 0
                            }
                        }
                    }
                }
            }

            // Smooth mouse wheel + 1:1 Wayland touchpad scrolling with lift-off kinetic inertia
            WheelHandler {
                orientation: Qt.Vertical
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: (event) => {
                    if (lyricsFlick.maxY <= 0) {
                        event.accepted = false
                        return
                    }
                    event.accepted = true
                    scrollAnim.stop()
                    if (root.isSynced) {
                        root.userScrolling = true
                    }

                    if (event.phase === Qt.ScrollBegin) {
                        lyricsFlick.wheelAnimating = false
                        lyricsFlick.momentumVel = 0
                        lyricsFlick._touchVel = 0
                        lyricsFlick._lastTouchMs = 0
                    } else if (event.phase === Qt.ScrollEnd) {
                        var idleMs = Date.now() - lyricsFlick._lastTouchMs
                        if (idleMs < 85 && Math.abs(lyricsFlick._touchVel) > 100) {
                            lyricsFlick.wheelAnimating = false
                            lyricsFlick.momentumVel = Math.max(-4200, Math.min(4200, lyricsFlick._touchVel))
                        }
                        lyricsFlick._touchVel = 0
                        return
                    }

                    if (event.pixelDelta.y !== 0) {
                        lyricsFlick.wheelAnimating = false
                        lyricsFlick.momentumVel = 0
                        lyricsFlick.wheelTargetY = lyricsFlick._setContentY(lyricsFlick.contentY - event.pixelDelta.y)
                        if (event.phase !== Qt.ScrollMomentum) {
                            var now = Date.now()
                            var dtSec = (lyricsFlick._lastTouchMs > 0) ? Math.max(0.004, (now - lyricsFlick._lastTouchMs) / 1000.0) : 0.016
                            if (dtSec > 0.12) {
                                lyricsFlick._touchVel = 0
                            } else {
                                var instVel = (-event.pixelDelta.y) / dtSec
                                lyricsFlick._touchVel = lyricsFlick._touchVel * 0.55 + instVel * 0.45
                            }
                            lyricsFlick._lastTouchMs = now
                        } else {
                            lyricsFlick._touchVel = 0
                        }
                    } else if (event.angleDelta.y !== 0) {
                        lyricsFlick.momentumVel = 0
                        lyricsFlick._touchVel = 0
                        var lines = (Qt.styleHints && Qt.styleHints.wheelScrollLines > 0)
                            ? Qt.styleHints.wheelScrollLines : 3
                        var stepPx = lines * 36.0
                        var delta = -(event.angleDelta.y / 120.0) * stepPx
                        var reversing = lyricsFlick.wheelAnimating
                            && ((delta > 0 && lyricsFlick.wheelTargetY < lyricsFlick.contentY)
                                || (delta < 0 && lyricsFlick.wheelTargetY > lyricsFlick.contentY))
                        var base = (lyricsFlick.wheelAnimating && !reversing) ? lyricsFlick.wheelTargetY : lyricsFlick.contentY
                        var nextY = Math.max(0, Math.min(lyricsFlick.maxY, base + delta))
                        lyricsFlick.wheelTargetY = nextY
                        if (Math.abs(nextY - lyricsFlick.contentY) > 0.35) {
                            lyricsFlick.wheelAnimating = true
                        } else {
                            lyricsFlick._setContentY(nextY)
                            lyricsFlick.wheelAnimating = false
                        }
                    }
                }
            }

            Column {
                id: lyricsColumn
                x: 24
                y: lyricsFlick.topPad
                width: lyricsFlick.width - 48
                spacing: root.isSynced ? 28 : 16

                Repeater {
                    id: lineRepeater
                    model: lyricsMgr.lines

                    delegate: Item {
                        id: lineDelegate
                        readonly property var lineData: modelData
                        readonly property bool isInst: lineData.instrumental === true
                        readonly property bool isRightVocal: lineData.agent === "v2"
                        readonly property bool isActive: root.isSynced && (index === root.activeIndex)
                        readonly property bool isPast: root.isSynced && root.activeIndex >= 0 && (index < root.activeIndex)
                        readonly property bool hasWordParts: root.isWordSynced && lineData.parts && lineData.parts.length > 0
                        readonly property var mainWordGroups: hasWordParts ? root.groupPartsByWord(lineData.parts, false) : []
                        readonly property var bgWordGroups: (lineData.parts && lineData.parts.length > 0) ? root.groupPartsByWord(lineData.parts, true) : []

                        // Progress [0..1] for active instrumental break note fill
                        readonly property real instProgress: {
                            if (!isInst || !isActive) return isPast ? 1.0 : 0.0
                            var dur = lineData.durMs > 0 ? lineData.durMs : 4000
                            return Math.max(0.0, Math.min(1.0, (root.clockMs - lineData.startMs) / dur))
                        }

                        width: lyricsColumn.width
                        height: isInst ? 44 : lineContentCol.implicitHeight + 6

                        // ---------------------------------------------------------
                        // CASE A: INSTRUMENTAL BREAK (glowing eighth-note ♪, matches ytm-rs!)
                        // ---------------------------------------------------------
                        Item {
                            visible: lineDelegate.isInst
                            width: 34
                            height: 44
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: lineDelegate.isRightVocal ? undefined : parent.left
                            anchors.right: lineDelegate.isRightVocal ? parent.right : undefined

                            scale: lineDelegate.isActive ? 1.06 : (instHover.containsMouse ? 1.0 : 0.92)
                            Behavior on scale { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }

                            // Offscreen white eighth-note source for organic note-shaped bloom
                            Item {
                                id: glowNoteSrc
                                anchors.fill: dimNote
                                visible: false
                                layer.enabled: true
                                IconGlyph {
                                    anchors.fill: parent
                                    name: "music-note"
                                    color: "#FFFFFF"
                                }
                            }

                            // Soft note-shaped white glow (matches ytm-rs; fits well inside 24px gutter without clipping)
                            MultiEffect {
                                anchors.fill: dimNote
                                source: glowNoteSrc
                                visible: opacity > 0.01
                                opacity: lineDelegate.isActive ? (0.55 + 0.35 * lineDelegate.instProgress) : 0.0
                                Behavior on opacity { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
                                blurEnabled: true
                                blur: 0.72
                                blurMax: 32
                                autoPaddingEnabled: true
                            }

                            // Dimmed base eighth-note silhouette
                            IconGlyph {
                                id: dimNote
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: lineDelegate.isRightVocal ? undefined : parent.left
                                anchors.right: lineDelegate.isRightVocal ? parent.right : undefined
                                name: "music-note"
                                width: 32
                                height: 32
                                color: lineDelegate.isActive ? "#55FFFFFF" : (instHover.containsMouse ? "#90FFFFFF" : "#40FFFFFF")
                                Behavior on color { ColorAnimation { duration: 220 } }
                            }

                            // Bottom-to-top glowing white progress fill over the break duration
                            Item {
                                visible: lineDelegate.isActive
                                anchors.horizontalCenter: dimNote.horizontalCenter
                                anchors.bottom: dimNote.bottom
                                width: dimNote.width
                                height: dimNote.height * Math.max(0.18, lineDelegate.instProgress)
                                clip: true

                                IconGlyph {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    anchors.bottom: parent.bottom
                                    name: "music-note"
                                    width: dimNote.width
                                    height: dimNote.height
                                    color: "#FFFFFF"
                                }
                            }

                            MouseArea {
                                id: instHover
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.userScrolling = false
                                    mpv.seekAbsolute(Math.max(0, lineData.startMs / 1000.0 + lyricsMgr.effectiveOffset))
                                }
                            }
                        }

                        // ---------------------------------------------------------
                        // CASE B: LYRIC TEXT LINE (word/syllable-synced, line-synced, or plain)
                        // ---------------------------------------------------------
                        Column {
                            id: lineContentCol
                            visible: !lineDelegate.isInst
                            width: parent.width
                            spacing: 6

                            transformOrigin: lineDelegate.isRightVocal ? Item.Right : Item.Left
                            scale: !root.isSynced
                                ? 1.0
                                : (lineDelegate.isActive ? 1.0 : (lineHover.containsMouse ? 0.975 : 0.95))
                            opacity: !root.isSynced
                                ? 0.88
                                : (lineDelegate.isActive ? 1.0 : (lineHover.containsMouse ? 0.72 : (lineDelegate.isPast ? 0.30 : 0.36)))

                            Behavior on scale { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                            Behavior on opacity { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }

                            // 1) Word / Syllable-synced Karaoke Flow (when active or has rich parts)
                            Flow {
                                id: mainWordFlow
                                visible: lineDelegate.hasWordParts && lineDelegate.mainWordGroups.length > 0
                                width: parent.width
                                x: (lineDelegate.isRightVocal && implicitWidth < parent.width)
                                    ? (parent.width - implicitWidth) : 0
                                spacing: 0

                                Repeater {
                                    model: lineDelegate.mainWordGroups
                                    delegate: Row {
                                        readonly property var syllables: modelData
                                        spacing: 0

                                        Repeater {
                                            model: syllables
                                            delegate: Item {
                                                id: sylBox
                                                readonly property int pStart: modelData.startMs || 0
                                                readonly property int pDur: modelData.durMs || 0
                                                readonly property real fillFrac: {
                                                    if (!lineDelegate.isActive) return 0.0
                                                    if (pDur > 0) return Math.max(0.0, Math.min(1.0, (root.clockMs - pStart) / pDur))
                                                    return root.clockMs >= pStart ? 1.0 : 0.0
                                                }
                                                readonly property real liftY: (lineDelegate.isActive && fillFrac > 0.01 && fillFrac < 0.99)
                                                    ? (-2.2 * Math.sin(fillFrac * Math.PI))
                                                    : 0.0

                                                width: baseSyl.implicitWidth
                                                height: baseSyl.implicitHeight

                                                Text {
                                                    id: baseSyl
                                                    y: sylBox.liftY
                                                    text: modelData.text
                                                    color: lineDelegate.isActive ? "#54FFFFFF" : "#FFFFFF"
                                                    font.family: Theme.fontDisplay
                                                    font.pixelSize: root.baseFontSize
                                                    font.weight: root.lineFontWeight
                                                    font.letterSpacing: -0.35
                                                }

                                                // Crisp white progressive sweep overlay while singing
                                                Item {
                                                    visible: lineDelegate.isActive && sylBox.fillFrac > 0.001
                                                    x: 0
                                                    y: sylBox.liftY
                                                    width: baseSyl.implicitWidth * sylBox.fillFrac
                                                    height: baseSyl.implicitHeight
                                                    clip: true

                                                    Text {
                                                        text: baseSyl.text
                                                        color: "#FFFFFF"
                                                        font: baseSyl.font
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // 2) Line-synced or Unsynced Text Line
                            Text {
                                visible: !(lineDelegate.hasWordParts && lineDelegate.mainWordGroups.length > 0)
                                width: parent.width
                                text: lineData.text || ""
                                color: "#FFFFFF"
                                font.family: Theme.fontDisplay
                                font.pixelSize: root.isSynced ? root.baseFontSize : root.plainFontSize
                                font.weight: root.isSynced ? root.lineFontWeight : Font.DemiBold
                                font.letterSpacing: root.isSynced ? -0.35 : -0.15
                                lineHeight: 1.22
                                wrapMode: Text.WordWrap
                                horizontalAlignment: lineDelegate.isRightVocal ? Text.AlignRight : Text.AlignLeft
                            }

                            // 3) Background Vocals (TTML role="x-bg" or LRC [bg: ...])
                            Flow {
                                visible: lyricsMgr.showBgVocals && lineDelegate.bgWordGroups.length > 0
                                width: parent.width
                                x: (lineDelegate.isRightVocal && implicitWidth < parent.width)
                                    ? (parent.width - implicitWidth) : 0
                                spacing: 0

                                Repeater {
                                    model: lineDelegate.bgWordGroups
                                    delegate: Row {
                                        readonly property var syllables: modelData
                                        spacing: 0

                                        Repeater {
                                            model: syllables
                                            delegate: Item {
                                                id: bgSylBox
                                                readonly property int pStart: modelData.startMs || 0
                                                readonly property int pDur: modelData.durMs || 0
                                                readonly property real fillFrac: {
                                                    if (!lineDelegate.isActive) return 0.0
                                                    if (pDur > 0) return Math.max(0.0, Math.min(1.0, (root.clockMs - pStart) / pDur))
                                                    return root.clockMs >= pStart ? 1.0 : 0.0
                                                }

                                                width: bgBaseSyl.implicitWidth
                                                height: bgBaseSyl.implicitHeight

                                                Text {
                                                    id: bgBaseSyl
                                                    text: modelData.text
                                                    color: lineDelegate.isActive ? "#52FFFFFF" : "#B8FFFFFF"
                                                    font.family: Theme.fontDisplay
                                                    font.pixelSize: Math.round(root.baseFontSize * 0.66)
                                                    font.weight: Font.DemiBold
                                                }

                                                Item {
                                                    visible: lineDelegate.isActive && bgSylBox.fillFrac > 0.001
                                                    anchors.left: parent.left
                                                    anchors.top: parent.top
                                                    width: bgBaseSyl.implicitWidth * bgSylBox.fillFrac
                                                    height: bgBaseSyl.implicitHeight
                                                    clip: true

                                                    Text {
                                                        text: bgBaseSyl.text
                                                        color: "#E8FFFFFF"
                                                        font: bgBaseSyl.font
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // 4) Optional Romanization / Translation subtitle
                            Text {
                                visible: lyricsMgr.showSubLines
                                    && ((lineData.romanization && lineData.romanization.length > 0)
                                        || (lineData.translation && lineData.translation.length > 0))
                                width: parent.width
                                text: (lineData.romanization && lineData.romanization.length > 0)
                                    ? lineData.romanization
                                    : (lineData.translation || "")
                                color: "#B8FFFFFF"
                                font.family: Theme.fontBody
                                font.pixelSize: Math.max(13, Math.round(root.baseFontSize * 0.50))
                                font.weight: Font.Medium
                                wrapMode: Text.WordWrap
                                horizontalAlignment: lineDelegate.isRightVocal ? Text.AlignRight : Text.AlignLeft
                            }
                        }

                        MouseArea {
                            id: lineHover
                            visible: !lineDelegate.isInst && root.isSynced
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.userScrolling = false
                                mpv.seekAbsolute(Math.max(0, lineData.startMs / 1000.0 + lyricsMgr.effectiveOffset))
                            }
                        }
                    }
                }

                // Songwriter & Provider Footer Credits (matches Apple Music / ytm-rs)
                Column {
                    visible: lyricsMgr.hasLyrics
                    width: parent.width
                    topPadding: 22
                    spacing: 4

                    Text {
                        visible: lyricsMgr.songwriters.length > 0
                        width: parent.width
                        text: "Written by " + lyricsMgr.songwriters.join(", ")
                        color: "#72FFFFFF"
                        font.family: Theme.fontBody
                        font.pixelSize: 12
                        font.weight: Font.Medium
                        wrapMode: Text.WordWrap
                    }

                    Text {
                        visible: lyricsMgr.providerName.length > 0
                        width: parent.width
                        text: "Lyrics provided by " + lyricsMgr.providerName
                        color: "#54FFFFFF"
                        font.family: Theme.fontBody
                        font.pixelSize: 11
                    }
                }
            }
        }
    }

    // =========================================================================
    // FLOATING "RESUME AUTO-SCROLL" PILL (appears when manually scrolled)
    // =========================================================================
    Rectangle {
        id: resumePill
        z: 6
        anchors.top: parent.top
        anchors.topMargin: 8
        anchors.horizontalCenter: parent.horizontalCenter
        width: resumeLbl.implicitWidth + 28
        height: 32
        radius: 16
        color: resumeArea.containsMouse ? "#45FFFFFF" : "#28FFFFFF"
        border.width: 1
        border.color: "#38FFFFFF"
        opacity: (lyricsMgr.hasLyrics && root.isSynced && root.userScrolling) ? 1.0 : 0.0
        visible: opacity > 0.01
        scale: resumeArea.pressed ? 0.94 : 1.0
        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on color { ColorAnimation { duration: 120 } }
        Behavior on scale { NumberAnimation { duration: 90 } }

        Text {
            id: resumeLbl
            anchors.centerIn: parent
            text: "Resume sync"
            color: "#FFFFFF"
            font.family: Theme.fontBody
            font.pixelSize: 12
            font.weight: Font.DemiBold
        }

        MouseArea {
            id: resumeArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                root.userScrolling = false
                if (root.scrollIndex >= 0) {
                    root.scrollToLine(root.scrollIndex, false)
                }
            }
        }
    }

    // =========================================================================
    // LOADING & EMPTY STATES
    // =========================================================================
    Column {
        anchors.centerIn: parent
        visible: !lyricsMgr.hasLyrics
        spacing: 14
        width: Math.min(parent.width - 32, 340)

        IconGlyph {
            id: stateNoteIcon
            anchors.horizontalCenter: parent.horizontalCenter
            name: "music-note"
            width: 40
            height: 40
            color: lyricsMgr.loading ? "#D8FFFFFF" : "#55FFFFFF"

            SequentialAnimation on opacity {
                loops: Animation.Infinite
                running: lyricsMgr.loading && root.visible && root.activePane
                onRunningChanged: {
                    if (!running) stateNoteIcon.opacity = 1.0
                }
                NumberAnimation { from: 0.38; to: 1.0; duration: 750; easing.type: Easing.InOutSine }
                NumberAnimation { from: 1.0; to: 0.38; duration: 750; easing.type: Easing.InOutSine }
            }
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: lyricsMgr.loading ? "Searching for lyrics…" : "No lyrics available"
            color: lyricsMgr.loading ? "#CCFFFFFF" : "#99FFFFFF"
            font.family: Theme.fontDisplay
            font.pixelSize: 18
            font.weight: Font.DemiBold
        }

        Text {
            visible: !lyricsMgr.loading
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: "Place a .lrc or .ttml file beside the track, or check your connection."
            color: "#66FFFFFF"
            font.family: Theme.fontBody
            font.pixelSize: 13
        }

        Rectangle {
            visible: !lyricsMgr.loading && mpv.playlistCount > 0
            anchors.horizontalCenter: parent.horizontalCenter
            width: showQLbl.implicitWidth + 28
            height: 34
            radius: 17
            color: showQArea.containsMouse ? "#30FFFFFF" : "#1DFFFFFF"
            border.width: 1
            border.color: "#2CFFFFFF"
            Behavior on color { ColorAnimation { duration: 120 } }

            Text {
                id: showQLbl
                anchors.centerIn: parent
                text: "Show Up Next"
                color: "#F0FFFFFF"
                font.family: Theme.fontBody
                font.pixelSize: 13
                font.weight: Font.Medium
            }

            MouseArea {
                id: showQArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.showQueueRequested()
            }
        }
    }
}
