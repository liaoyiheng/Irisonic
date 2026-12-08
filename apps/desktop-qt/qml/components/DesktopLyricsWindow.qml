import QtQuick
import QtQuick.Window
import QtCore
import Irisonic

Window {
    id: root

    enum LineMode { SingleLine, CurrentAndNext, OriginalAndTranslation }

    property bool open: false
    property alias lineMode: preferences.lineMode
    property alias fontPixelSize: preferences.fontPixelSize
    property alias alwaysOnTop: preferences.alwaysOnTop
    property alias locked: preferences.locked
    property alias clickThrough: preferences.clickThrough
    property alias backgroundOpacity: preferences.backgroundOpacity
    property alias wordHighlightEnabled: preferences.wordHighlightEnabled

    readonly property bool interactive: !locked && !clickThrough
    readonly property bool hasTrack: typeof appController !== "undefined" && appController !== null
        && appController.hasCurrentTrack
    readonly property var lines: hasTrack ? appController.lyricLines : []
    readonly property int activeIndex: hasTrack ? appController.activeLyricIndex : -1
    readonly property var currentLine: lineAt(activeIndex)
    readonly property string currentText: currentLine ? String(currentLine.text || "").trim() : ""
    readonly property var currentWords: currentLine ? (currentLine.words || []) : []
    readonly property bool showTimedLine: wordHighlightEnabled && currentText.length > 0
        && !currentLine.isCredit && currentWords.length > 0
    readonly property string secondaryText: {
        if (!currentText) return ""
        if (lineMode === DesktopLyricsWindow.OriginalAndTranslation)
            return String(currentLine.translation || "").trim()
        if (lineMode === DesktopLyricsWindow.CurrentAndNext) {
            const nextLine = lineAt(activeIndex + 1)
            return nextLine ? String(nextLine.text || "").trim() : ""
        }
        return ""
    }
    property bool positionInitialized: false

    function lineAt(index) {
        return index >= 0 && index < lines.length ? lines[index] : null
    }

    title: "Irisonic · 桌面歌词"
    transientParent: null
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus
        | (alwaysOnTop ? Qt.WindowStaysOnTopHint : 0)
        | (clickThrough ? Qt.WindowTransparentForInput : 0)
    color: "transparent"
    visible: open && positionInitialized && (interactive || currentText.length > 0)
    readonly property int preferredWidth: 672
    width: preferredWidth
    height: panel.implicitHeight

    Settings {
        id: preferences
        category: "DesktopLyrics"
        property int lineMode: DesktopLyricsWindow.SingleLine
        property int fontPixelSize: 30
        property bool alwaysOnTop: true
        property bool locked: false
        property bool clickThrough: false
        property real backgroundOpacity: 0
        property bool wordHighlightEnabled: true
        onBackgroundOpacityChanged: {
            const normalized = Number.isFinite(backgroundOpacity) ? Math.max(0, Math.min(1, backgroundOpacity)) : 0
            if (backgroundOpacity !== normalized) backgroundOpacity = normalized
        }
        property bool hasPosition: false
        property int windowX: 0
        property int windowY: 0
    }

    function keepOnScreen(centerOnFirstScreen = false) {
        const screens = Qt.application.screens
        if (!screens.length) return

        // Pick the display the window overlaps most; fall back to the first display
        // if its saved position no longer overlaps any connected screen.
        let target = screens[0]
        let bestArea = 0
        for (let i = 0; i < screens.length; ++i) {
            const display = screens[i]
            const overlapWidth = Math.min(x + width, display.virtualX + display.width) - Math.max(x, display.virtualX)
            const overlapHeight = Math.min(y + height, display.virtualY + display.height) - Math.max(y, display.virtualY)
            const area = Math.max(0, overlapWidth) * Math.max(0, overlapHeight)
            if (area <= bestArea) continue
            bestArea = area
            target = display
        }
        const resetPosition = !bestArea || centerOnFirstScreen
        if (resetPosition) target = screens[0]
        width = Math.min(preferredWidth, target.width)
        if (resetPosition) {
            x = Math.round(target.virtualX + (target.width - width) / 2)
            y = Math.round(target.virtualY + target.height - height - 96)
        }
        x = Math.max(target.virtualX, Math.min(x, target.virtualX + target.width - width))
        y = Math.max(target.virtualY, Math.min(y, target.virtualY + target.height - height))
    }

    function showAtSavedPosition() {
        if (preferences.hasPosition) {
            x = preferences.windowX
            y = preferences.windowY
        }
        keepOnScreen(!preferences.hasPosition)
        positionInitialized = true
    }

    function savePosition() {
        preferences.windowX = x
        preferences.windowY = y
        preferences.hasPosition = true
    }

    onOpenChanged: {
        if (open) showAtSavedPosition()
        else {
            positionInitialized = false
            if (savePositionTimer.running) {
                savePositionTimer.stop()
                savePosition()
            }
        }
    }
    onClosing: (event) => { event.accepted = false; open = false }
    onXChanged: if (visible) savePositionTimer.restart()
    onYChanged: if (visible) savePositionTimer.restart()
    onHeightChanged: if (open) Qt.callLater(keepOnScreen)
    onVisibleChanged: if (visible) Qt.callLater(keepOnScreen)

    Connections {
        target: Qt.application
        function onScreensChanged() { if (root.open) Qt.callLater(root.keepOnScreen) }
    }
    Connections {
        target: root.screen
        function onWidthChanged() { if (root.open) Qt.callLater(root.keepOnScreen) }
        function onHeightChanged() { if (root.open) Qt.callLater(root.keepOnScreen) }
        function onVirtualXChanged() { if (root.open) Qt.callLater(root.keepOnScreen) }
        function onVirtualYChanged() { if (root.open) Qt.callLater(root.keepOnScreen) }
    }
    Timer { id: savePositionTimer; interval: 200; onTriggered: root.savePosition() }

    LyricPlaybackClock {
        id: lyricClock
        positionMs: root.hasTrack ? appController.positionMs : 0
        running: root.visible && root.showTimedLine && appController.isPlaying
    }

    Item {
        id: panel
        anchors.fill: parent
        implicitHeight: Math.max(36, lyrics.implicitHeight + 16)

        // Windows layered windows let clicks pass through fully transparent pixels.
        Rectangle {
            anchors.fill: parent
            visible: root.interactive && root.backgroundOpacity < 1
            color: Qt.alpha(Theme.immersiveBg, 1 / 255)
        }

        Rectangle {
            anchors.fill: parent
            radius: Theme.radiusCard
            color: Theme.immersiveBg
            border.color: "#38FFFFFF"
            opacity: root.backgroundOpacity
        }

        MouseArea {
            anchors.fill: parent
            enabled: root.interactive
            hoverEnabled: true
            cursorShape: Qt.SizeAllCursor
            property point dragOffset
            property bool nativeMove: false
            onPressed: (mouse) => {
                dragOffset = Qt.point(mouse.x, mouse.y)
                nativeMove = root.startSystemMove()
            }
            onPositionChanged: (mouse) => {
                if (!pressed || nativeMove) return
                const point = panel.mapToGlobal(mouse.x, mouse.y)
                root.x = point.x - dragOffset.x
                root.y = point.y - dragOffset.y
            }
        }

        Column {
            id: lyrics
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 52 }
            spacing: 3

            TimedLyricLine {
                width: parent.width
                visible: root.showTimedLine
                words: visible ? root.currentWords : []
                positionMs: lyricClock.smoothPositionMs
                fontSize: root.fontPixelSize
                fontWeight: Font.DemiBold
                centered: true
                outlined: true
                sungColor: "#FFFFFF"
                unsungColor: "#AAAAAA"
            }
            Text {
                width: parent.width
                visible: !root.showTimedLine
                text: root.currentText || "桌面歌词"
                textFormat: Text.PlainText
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                color: root.currentText ? "#FFFFFF" : "#C0FFFFFF"
                style: Text.Outline
                styleColor: Theme.immersiveBg
                font {
                    family: Theme.fontFamily
                    pixelSize: root.currentText ? root.fontPixelSize : 14
                    weight: root.currentText ? Font.DemiBold : Font.Medium
                }
            }
            Text {
                width: parent.width
                visible: text.length > 0
                text: root.secondaryText
                textFormat: Text.PlainText
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                color: "#D0FFFFFF"
                style: Text.Outline
                styleColor: Theme.immersiveBg
                font { family: Theme.fontFamily; pixelSize: Math.round(root.fontPixelSize * 0.72) }
            }
        }

        SpringButton {
            anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
            visible: root.interactive
            iconName: "close"; iconSize: 12
            radius: 13; implicitWidth: 26; implicitHeight: 26
            variant: "glass"; customIconColor: "#FFFFFF"
            tooltipText: "关闭桌面歌词"
            onClicked: root.open = false
        }
    }
}
