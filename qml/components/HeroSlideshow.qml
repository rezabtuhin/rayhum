import QtQuick

Item {
    id: root
    property var slides: []
    property string fallbackSource: ""
    property bool portraitFocus: false
    property bool active: true
    property int slideIntervalMs: 5800

    readonly property int slideCount: (slides && slides.length) ? slides.length : 0
    readonly property int currentSlideIndex: _currentIndex
    readonly property bool showingSlides: slideCount > 0

    property int _currentIndex: 0
    property int _activeSlot: 0 // 0 = imgA, 1 = imgB
    property string _displayedUrl: ""
    property bool _pendingSwap: false
    property int _kenBurnsDir: 1

    clip: true

    function effectiveUrlForIndex(idx) {
        if (slides && slides.length > 0) {
            return slides[idx % slides.length]
        }
        return fallbackSource || ""
    }

    function showUrl(nextUrl) {
        if (!nextUrl || nextUrl.length === 0) return
        if (nextUrl === _displayedUrl) return

        _displayedUrl = nextUrl
        const targetImg = (_activeSlot === 0) ? imgB : imgA
        _pendingSwap = true
        if (targetImg.source.toString() === nextUrl && targetImg.status === Image.Ready) {
            commitSwap()
        } else {
            targetImg.source = nextUrl
        }
    }

    function commitSwap() {
        if (!_pendingSwap) return
        _pendingSwap = false
        _kenBurnsDir = -_kenBurnsDir
        _activeSlot = (_activeSlot === 0) ? 1 : 0
        restartKenBurns(_activeSlot === 0 ? imgA : imgB)
    }

    function restartKenBurns(target) {
        if (target === imgA) {
            kbAnimA.stop()
            imgA.kbScale = (_kenBurnsDir > 0) ? 1.03 : 1.09
            imgA.kbOffsetX = (_kenBurnsDir > 0) ? -8 : 8
            if (root.active) kbAnimA.start()
        } else {
            kbAnimB.stop()
            imgB.kbScale = (_kenBurnsDir > 0) ? 1.03 : 1.09
            imgB.kbOffsetX = (_kenBurnsDir > 0) ? -8 : 8
            if (root.active) kbAnimB.start()
        }
    }

    function syncSlides() {
        if (slides && slides.length > 0) {
            // If the currently displayed slide is still in the updated list (progressive load), keep playing seamlessly
            const existingIdx = slides.indexOf(_displayedUrl)
            if (existingIdx >= 0) {
                _currentIndex = existingIdx
                return
            }
            _currentIndex = 0
            showUrl(slides[0])
            advanceTimer.restart()
        } else {
            _currentIndex = 0
            showUrl(fallbackSource)
        }
    }

    function jumpToSlide(idx) {
        if (!slides || slides.length === 0) return
        const clamped = Math.max(0, Math.min(slides.length - 1, idx))
        _currentIndex = clamped
        showUrl(slides[clamped])
        advanceTimer.restart()
    }

    onSlidesChanged: syncSlides()
    onFallbackSourceChanged: {
        if (!slides || slides.length === 0) {
            showUrl(fallbackSource)
        }
    }
    onActiveChanged: {
        if (!active) {
            if (kbAnimA.running && !kbAnimA.paused) kbAnimA.pause()
            if (kbAnimB.running && !kbAnimB.paused) kbAnimB.pause()
        } else {
            if (kbAnimA.paused) kbAnimA.resume()
            if (kbAnimB.paused) kbAnimB.resume()
        }
    }
    Component.onCompleted: syncSlides()

    Timer {
        id: advanceTimer
        interval: root.slideIntervalMs
        repeat: true
        running: root.active && root.slideCount > 1
        onTriggered: {
            if (!root.slides || root.slides.length <= 1) return
            root._currentIndex = (root._currentIndex + 1) % root.slides.length
            root.showUrl(root.slides[root._currentIndex])
        }
    }

    // Immediate crisp fallback layer underneath (never flashes blank while decoding)
    Image {
        anchors.fill: parent
        source: root.fallbackSource
        fillMode: Image.PreserveAspectCrop
        verticalAlignment: root.portraitFocus ? Image.AlignTop : Image.AlignVCenter
        asynchronous: true
        smooth: true
        mipmap: true
        visible: imgA.status !== Image.Ready && imgB.status !== Image.Ready
    }

    // Double-buffer Slot A
    Image {
        id: imgA
        property real kbScale: 1.03
        property real kbOffsetX: 0

        anchors.fill: parent
        fillMode: Image.PreserveAspectCrop
        // Preserve faces on square/portrait artist photos while keeping 16:9 widescreen fanarts & video frames centered
        verticalAlignment: (root.portraitFocus && sourceSize.width > 0 && sourceSize.height >= sourceSize.width * 0.85)
            ? Image.AlignTop : Image.AlignVCenter
        asynchronous: true
        cache: true
        smooth: true
        mipmap: true
        opacity: (root._activeSlot === 0 && status === Image.Ready) ? 1.0 : 0.0
        scale: kbScale
        transform: Translate { x: imgA.kbOffsetX }

        Behavior on opacity {
            NumberAnimation { duration: 1050; easing.type: Easing.InOutCubic }
        }

        onStatusChanged: {
            if (status === Image.Ready && root._pendingSwap && root._activeSlot === 1) {
                root.commitSwap()
            } else if (status === Image.Error && root._pendingSwap && root._activeSlot === 1) {
                root._pendingSwap = false
            }
        }
    }

    // Double-buffer Slot B
    Image {
        id: imgB
        property real kbScale: 1.03
        property real kbOffsetX: 0

        anchors.fill: parent
        fillMode: Image.PreserveAspectCrop
        verticalAlignment: (root.portraitFocus && sourceSize.width > 0 && sourceSize.height >= sourceSize.width * 0.85)
            ? Image.AlignTop : Image.AlignVCenter
        asynchronous: true
        cache: true
        smooth: true
        mipmap: true
        opacity: (root._activeSlot === 1 && status === Image.Ready) ? 1.0 : 0.0
        scale: kbScale
        transform: Translate { x: imgB.kbOffsetX }

        Behavior on opacity {
            NumberAnimation { duration: 1050; easing.type: Easing.InOutCubic }
        }

        onStatusChanged: {
            if (status === Image.Ready && root._pendingSwap && root._activeSlot === 0) {
                root.commitSwap()
            } else if (status === Image.Error && root._pendingSwap && root._activeSlot === 0) {
                root._pendingSwap = false
            }
        }
    }

    // Gentle living Ken Burns motion for Slot A (loops softly if single slide, sweeps smoothly if multi-slide)
    ParallelAnimation {
        id: kbAnimA
        loops: root.slideCount <= 1 ? Animation.Infinite : 1
        SequentialAnimation {
            NumberAnimation {
                target: imgA
                property: "kbScale"
                to: root._kenBurnsDir > 0 ? 1.10 : 1.03
                duration: root.slideIntervalMs + 1600
                easing.type: Easing.InOutSine
            }
            NumberAnimation {
                target: imgA
                property: "kbScale"
                to: root._kenBurnsDir > 0 ? 1.03 : 1.10
                duration: root.slideCount <= 1 ? (root.slideIntervalMs + 1600) : 1
                easing.type: Easing.InOutSine
            }
        }
        SequentialAnimation {
            NumberAnimation {
                target: imgA
                property: "kbOffsetX"
                to: root._kenBurnsDir > 0 ? 8 : -8
                duration: root.slideIntervalMs + 1600
                easing.type: Easing.InOutSine
            }
            NumberAnimation {
                target: imgA
                property: "kbOffsetX"
                to: root._kenBurnsDir > 0 ? -8 : 8
                duration: root.slideCount <= 1 ? (root.slideIntervalMs + 1600) : 1
                easing.type: Easing.InOutSine
            }
        }
    }

    ParallelAnimation {
        id: kbAnimB
        loops: root.slideCount <= 1 ? Animation.Infinite : 1
        SequentialAnimation {
            NumberAnimation {
                target: imgB
                property: "kbScale"
                to: root._kenBurnsDir > 0 ? 1.10 : 1.03
                duration: root.slideIntervalMs + 1600
                easing.type: Easing.InOutSine
            }
            NumberAnimation {
                target: imgB
                property: "kbScale"
                to: root._kenBurnsDir > 0 ? 1.03 : 1.10
                duration: root.slideCount <= 1 ? (root.slideIntervalMs + 1600) : 1
                easing.type: Easing.InOutSine
            }
        }
        SequentialAnimation {
            NumberAnimation {
                target: imgB
                property: "kbOffsetX"
                to: root._kenBurnsDir > 0 ? 8 : -8
                duration: root.slideIntervalMs + 1600
                easing.type: Easing.InOutSine
            }
            NumberAnimation {
                target: imgB
                property: "kbOffsetX"
                to: root._kenBurnsDir > 0 ? -8 : 8
                duration: root.slideCount <= 1 ? (root.slideIntervalMs + 1600) : 1
                easing.type: Easing.InOutSine
            }
        }
    }
}
