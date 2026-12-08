import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Effects
import QtQuick.Layouts
import Irisonic

Item {
    id: root

    property var lyricLines: []
    property int activeIndex: -1
    property real positionMs: 0
    property bool isPlaying: false
    property bool showTranslation: true
    property bool showRomaji: true
    property int fontSize: 28
    property bool immersiveStyle: true
    property bool compactLayout: false

    signal lineClicked(real timeMs)

    property bool userBrowsing: false
    property int prevActiveIndex: -1
    property int scrollDirection: 1
    property int wavePulse: 0
    property real wheelTargetY: 0

    readonly property bool hasLyrics: Boolean(root.lyricLines && root.lyricLines.length > 0)
    readonly property bool useEdgeMask: (typeof renderCapability !== "undefined" && renderCapability !== null) && renderCapability.glassEffectsEnabled

    // Theme-aware surface palette (immersive dark backdrop vs docked Tahoe Light/Dark panel)
    readonly property color activeTextColor: root.immersiveStyle ? "#FFFFFF" : Theme.labelPrimary
    readonly property color inactiveTextColor: root.immersiveStyle ? "#99FFFFFF" : Theme.labelSecondary
    readonly property color hoverTextColor: root.immersiveStyle ? "#CCFFFFFF" : Theme.labelPrimary
    readonly property color subActiveColor: root.immersiveStyle ? "#B8FFFFFF" : Theme.labelSecondary
    readonly property color subInactiveColor: root.immersiveStyle ? "#70FFFFFF" : Theme.labelTertiary
    readonly property color subHoverColor: root.immersiveStyle ? "#8CFFFFFF" : Theme.labelSecondary
    readonly property color romajiActiveColor: root.immersiveStyle ? "#8CFFFFFF" : Theme.labelSecondary
    readonly property color romajiInactiveColor: root.immersiveStyle ? "#52FFFFFF" : Theme.labelTertiary
    readonly property color romajiHoverColor: root.immersiveStyle ? "#70FFFFFF" : Theme.labelSecondary
    readonly property color wordSungColor: root.immersiveStyle ? "#FFFFFF" : Theme.labelPrimary
    readonly property color wordUnsungColor: root.immersiveStyle ? "#52FFFFFF" : Theme.labelTertiary
    readonly property color hoverWashColor: root.immersiveStyle ? "#14FFFFFF" : Theme.rowHover
    readonly property color scrollbarColor: root.immersiveStyle ? "#4DFFFFFF" : Theme.pillHover
    readonly property color dockedSurfaceColor: Theme.dark ? "#1B1B1E" : "#FAFAFC"
    readonly property color vignetteEndColor: root.immersiveStyle ? "#8C09090D" : Qt.rgba(dockedSurfaceColor.r, dockedSurfaceColor.g, dockedSurfaceColor.b, 0.96)

    function clampContentY(val) {
        var minY = lyricList.originY - lyricList.topMargin
        var maxY = Math.max(minY, lyricList.originY + lyricList.contentHeight + lyricList.bottomMargin - lyricList.height)
        return Math.max(minY, Math.min(maxY, val))
    }

    function scrollToActiveLine(animated, customDuration) {
        if (!root.hasLyrics || root.activeIndex < 0 || root.activeIndex >= lyricList.count || lyricList.height <= 0) return
        var item = lyricList.itemAtIndex(root.activeIndex)
        if (!item) {
            lyricList.positionViewAtIndex(root.activeIndex, ListView.Center)
            item = lyricList.itemAtIndex(root.activeIndex)
            if (!item) return
        }
        var targetY = clampContentY(item.y - lyricList.height * (root.compactLayout ? 0.14 : 0.30))
        wheelScrollAnim.stop(); followScrollAnim.stop()
        if (!animated) { lyricList.contentY = targetY; return }
        followScrollAnim.duration = Motion.dur(customDuration || 520)
        followScrollAnim.to = targetY
        followScrollAnim.restart()
    }

    onActiveIndexChanged: {
        if (activeIndex >= 0 && prevActiveIndex >= 0 && activeIndex !== prevActiveIndex) {
            scrollDirection = activeIndex > prevActiveIndex ? 1 : -1
            if (!userBrowsing && visible) wavePulse += 1
        }
        prevActiveIndex = activeIndex
        if (!userBrowsing && visible) scrollToActiveLine(true, 520)
    }
    onLyricLinesChanged: {
        userBrowsing = false; resumeFollowTimer.stop(); prevActiveIndex = -1
        followScrollAnim.stop(); wheelScrollAnim.stop()
        Qt.callLater(function() { scrollToActiveLine(false, 0) })
    }
    onVisibleChanged: if (visible && !userBrowsing) Qt.callLater(function() { scrollToActiveLine(false, 0) })
    onFontSizeChanged: if (visible && !userBrowsing) Qt.callLater(function() { scrollToActiveLine(false, 0) })

    LyricPlaybackClock {
        id: lyricClock
        positionMs: root.positionMs
        running: root.visible && root.isPlaying && root.hasLyrics
    }

    // Graceful 3-second manual browse hold before gliding back to active line
    Timer {
        id: resumeFollowTimer
        interval: 3000; repeat: false
        onTriggered: { root.userBrowsing = false; root.scrollToActiveLine(true, 580) }
    }

    // Velocity-damped OutQuint follow scroll + inertial wheel smoothing
    NumberAnimation { id: followScrollAnim; target: lyricList; property: "contentY"; duration: Motion.dur(520); easing.type: Motion.curveFluid }
    NumberAnimation { id: wheelScrollAnim; target: lyricList; property: "contentY"; duration: Motion.dur(140); easing.type: Motion.curveMicro }

    // Clean empty / instrumental state
    ColumnLayout {
        anchors.centerIn: parent; width: Math.min(parent.width - 32, 320); visible: !root.hasLyrics; spacing: root.compactLayout ? 8 : 10
        Canvas {
            id: emptyNoteCanvas
            Layout.alignment: Qt.AlignHCenter; width: root.compactLayout ? 36 : 42; height: width; antialiasing: true
            property bool darkWatch: Theme.dark
            onDarkWatchChanged: requestPaint()
            onPaint: {
                var ctx = getContext("2d"); ctx.reset()
                var tone = root.immersiveStyle ? "rgba(255, 255, 255, 0.38)" : (Theme.dark ? "rgba(255, 255, 255, 0.28)" : "rgba(29, 29, 31, 0.26)")
                var s = width / 42.0; ctx.scale(s, s)
                ctx.strokeStyle = tone; ctx.fillStyle = tone; ctx.lineWidth = 2.6; ctx.lineCap = "round"; ctx.lineJoin = "round"
                ctx.beginPath(); ctx.moveTo(15, 31); ctx.lineTo(15, 11); ctx.lineTo(34, 7); ctx.lineTo(34, 26); ctx.stroke()
                ctx.beginPath(); ctx.ellipse(8, 27, 10, 7); ctx.fill()
                ctx.beginPath(); ctx.ellipse(26, 23, 10, 7); ctx.fill()
            }
        }
        Text {
            Layout.alignment: Qt.AlignHCenter; text: root.isPlaying ? "纯音乐，请欣赏" : "暂无同步歌词"
            color: root.immersiveStyle ? "#B8FFFFFF" : Theme.labelSecondary
            font { family: Theme.fontFamily; pixelSize: root.compactLayout ? 15 : 18; weight: Font.DemiBold }
        }
        Text {
            Layout.alignment: Qt.AlignHCenter; Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
            text: root.isPlaying ? "暂无同步歌词" : "播放支持歌词的曲目时将自动同步显示"
            color: root.immersiveStyle ? "#66FFFFFF" : Theme.labelTertiary
            font { family: Theme.fontFamily; pixelSize: root.compactLayout ? 12 : 13 }
        }
    }

    // Soft alpha gradient mask for GPU tier
    Rectangle {
        id: edgeFadeMask
        anchors.fill: parent; visible: false
        layer.enabled: root.useEdgeMask && root.visible && width > 2 && height > 2
        gradient: Gradient {
            GradientStop { position: 0.00; color: "#00FFFFFF" }
            GradientStop { position: root.compactLayout ? 0.08 : 0.11; color: "#FFFFFFFF" }
            GradientStop { position: root.compactLayout ? 0.88 : 0.85; color: "#FFFFFFFF" }
            GradientStop { position: 1.00; color: "#00FFFFFF" }
        }
    }

    Item {
        id: lyricViewport
        anchors.fill: parent; visible: root.hasLyrics
        layer.enabled: root.useEdgeMask && root.visible && width > 2 && height > 2
        layer.smooth: true
        layer.effect: MultiEffect { maskEnabled: true; maskSource: edgeFadeMask; maskThresholdMin: 0.0; maskSpreadAtMin: 1.0 }

        ListView {
            id: lyricList
            anchors.fill: parent; clip: true; spacing: root.compactLayout ? 14 : 20; cacheBuffer: 640
            topMargin: root.compactLayout ? 20 : Math.max(72, Math.round(height * 0.28))
            bottomMargin: root.compactLayout ? Math.max(88, Math.round(height * 0.36)) : Math.max(110, Math.round(height * 0.42))
            boundsBehavior: Flickable.DragAndOvershootBounds; model: root.lyricLines
            highlightRangeMode: ListView.NoHighlightRange; highlightFollowsCurrentItem: false

            onHeightChanged: if (root.visible && !root.userBrowsing) Qt.callLater(function() { root.scrollToActiveLine(false, 0) })
            onDragStarted: { root.userBrowsing = true; resumeFollowTimer.restart(); followScrollAnim.stop(); wheelScrollAnim.stop() }

            WheelHandler {
                onWheel: (event) => {
                    root.userBrowsing = true; resumeFollowTimer.restart(); followScrollAnim.stop()
                    var base = wheelScrollAnim.running ? root.wheelTargetY : lyricList.contentY
                    var delta = event.pixelDelta.y !== 0 ? event.pixelDelta.y : (event.angleDelta.y * 0.72)
                    root.wheelTargetY = root.clampContentY(base - delta)
                    wheelScrollAnim.stop(); wheelScrollAnim.to = root.wheelTargetY; wheelScrollAnim.restart()
                }
            }

            ScrollBar.vertical: IrisonicScrollBar {
                policy: root.userBrowsing ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
                width: 4
                thumbColor: root.scrollbarColor
            }

            delegate: Item {
                id: lineItem
                required property var modelData
                required property int index

                readonly property bool isActive: index === root.activeIndex
                readonly property bool isCredit: Boolean(modelData.isCredit)
                readonly property var wordList: modelData.words || []
                readonly property bool hasWords: wordList.length > 0
                readonly property bool lineHovered: lineMouse.containsMouse
                readonly property int distance: root.activeIndex >= 0 ? Math.abs(index - root.activeIndex) : 1
                readonly property real depthOpacity: isActive ? 1.0 : (lineHovered ? 0.90 : (root.userBrowsing ? 0.78 : (distance === 1 ? 0.62 : (distance === 2 ? 0.44 : 0.28))))

                property real pressScale: lineMouse.pressed ? 0.975 : 1.0
                Behavior on pressScale { SpringAnimation { spring: Motion.springMicroK; damping: Motion.springMicroDamp; epsilon: Motion.springMicroEps } }

                width: lyricList.width
                height: lineContainer.implicitHeight + (root.compactLayout ? 12 : 18)

                // Distance-staggered GPU Translate.y wave on active line advance
                SequentialAnimation {
                    id: waveAnim
                    PropertyAction { target: waveShift; property: "y"; value: root.scrollDirection * (6 + lineItem.distance * 1.5) }
                    PauseAnimation { duration: Math.min(220, lineItem.distance * 36) }
                    NumberAnimation { target: waveShift; property: "y"; to: 0; duration: Motion.dur(420); easing.type: Motion.curveFluid }
                }
                Connections {
                    target: root
                    function onWavePulseChanged() { if (lineItem.distance <= 5 && root.visible) waveAnim.restart() }
                }

                // Subtle hover wash
                Rectangle {
                    anchors { fill: parent; leftMargin: root.compactLayout ? 6 : 0; rightMargin: root.compactLayout ? 6 : 8; topMargin: 2; bottomMargin: 2 }
                    radius: root.compactLayout ? 10 : 12; color: root.hoverWashColor
                    opacity: lineItem.lineHovered ? (lineMouse.pressed ? 1.0 : 0.85) : 0.0
                    Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durMicroSlow); easing.type: Motion.curveMicro } }
                }

                ColumnLayout {
                    id: lineContainer
                    anchors { left: parent.left; right: parent.right; leftMargin: root.compactLayout ? 14 : 8; rightMargin: root.compactLayout ? 14 : 56; verticalCenter: parent.verticalCenter }
                    spacing: root.compactLayout ? 3 : 5; transformOrigin: Item.Left
                    scale: lineItem.isActive ? 1.0 : (lineItem.lineHovered ? 0.965 : 0.935)
                    opacity: lineItem.depthOpacity
                    transform: [
                        Translate { id: waveShift; y: 0 },
                        Scale { origin.x: 0; origin.y: lineContainer.height * 0.5; xScale: lineItem.pressScale; yScale: lineItem.pressScale }
                    ]
                    Behavior on scale { SpringAnimation { spring: Motion.springFluidK; damping: Motion.springFluidDamp; epsilon: Motion.springFluidEps } }
                    Behavior on opacity { NumberAnimation { duration: Motion.dur(300); easing.type: Motion.curveMicro } }

                    TimedLyricLine {
                        visible: lineItem.isActive && lineItem.hasWords && !lineItem.isCredit
                        Layout.fillWidth: true
                        words: lineItem.isActive && !lineItem.isCredit ? lineItem.wordList : []
                        positionMs: lyricClock.smoothPositionMs
                        fontSize: root.fontSize
                        compactLayout: root.compactLayout
                        glow: root.immersiveStyle
                        sungColor: root.wordSungColor
                        unsungColor: root.wordUnsungColor
                        sweepUnsungColor: Qt.alpha(unsungColor, root.immersiveStyle ? 0.34 : 0.72)
                    }

                    Text {
                        visible: !(lineItem.isActive && lineItem.hasWords && !lineItem.isCredit)
                        Layout.fillWidth: true; wrapMode: Text.Wrap; lineHeight: 1.22; text: lineItem.modelData.text || ""
                        color: lineItem.isActive ? root.activeTextColor : (lineItem.lineHovered ? root.hoverTextColor : root.inactiveTextColor)
                        font { family: Theme.fontFamily; pixelSize: lineItem.isCredit ? Math.max(11, Math.round(root.fontSize * (root.compactLayout ? 0.62 : 0.5))) : root.fontSize; weight: lineItem.isCredit ? Font.Medium : Font.Bold }
                        Behavior on color { ColorAnimation { duration: Motion.dur(200) } }
                    }

                    Text {
                        visible: root.showTranslation && (lineItem.modelData.translation || "").length > 0 && !lineItem.isCredit
                        Layout.fillWidth: true; wrapMode: Text.Wrap; lineHeight: 1.25; text: lineItem.modelData.translation || ""
                        color: lineItem.isActive ? root.subActiveColor : (lineItem.lineHovered ? root.subHoverColor : root.subInactiveColor)
                        font { family: Theme.fontFamily; pixelSize: Math.max(12, root.fontSize - (root.compactLayout ? 5 : 8)); weight: Font.Medium }
                        Behavior on color { ColorAnimation { duration: Motion.dur(200) } }
                    }

                    Text {
                        visible: root.showRomaji && (lineItem.modelData.romaji || "").length > 0 && !lineItem.isCredit
                        Layout.fillWidth: true; wrapMode: Text.Wrap; text: lineItem.modelData.romaji || ""
                        color: lineItem.isActive ? root.romajiActiveColor : (lineItem.lineHovered ? root.romajiHoverColor : root.romajiInactiveColor)
                        font { family: Theme.fontFamily; pixelSize: Math.max(11, root.fontSize - (root.compactLayout ? 6 : 10)); weight: Font.Normal }
                        Behavior on color { ColorAnimation { duration: Motion.dur(200) } }
                    }
                }

                // Hover timestamp pill (theme-aware pill in docked mode, minimal ghost in immersive mode)
                Rectangle {
                    visible: opacity > 0.01; opacity: lineItem.lineHovered ? 1.0 : 0.0
                    Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro } }
                    anchors { right: parent.right; rightMargin: root.compactLayout ? 10 : 14; verticalCenter: parent.verticalCenter }
                    width: tsLabel.implicitWidth + (root.immersiveStyle ? 0 : 12); height: root.immersiveStyle ? tsLabel.implicitHeight : 20
                    radius: Theme.radiusPill; color: root.immersiveStyle ? "transparent" : Theme.pillBg
                    border.width: root.immersiveStyle ? 0 : 1; border.color: Theme.hairline
                    Text {
                        id: tsLabel; anchors.centerIn: parent
                        text: (typeof appController !== "undefined" && appController) ? appController.formatTime(lineItem.modelData.timeMs || 0) : ""
                        color: root.immersiveStyle ? "#99FFFFFF" : Theme.labelSecondary
                        font { family: Theme.fontMono; pixelSize: 11; weight: Font.Medium }
                    }
                }

                MouseArea {
                    id: lineMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: { root.userBrowsing = false; resumeFollowTimer.stop(); root.lineClicked(lineItem.modelData.timeMs || 0) }
                }
            }
        }
    }

    // Top & bottom subtle vignette scrims in docked Tahoe panel (smooth tier; omit dark bar on colorful immersive backdrop)
    Rectangle {
        visible: root.hasLyrics && !root.useEdgeMask && root.compactLayout && !root.immersiveStyle
        anchors { top: parent.top; left: parent.left; right: parent.right }
        height: 22; z: 2
        gradient: Gradient { GradientStop { position: 0.0; color: root.vignetteEndColor } GradientStop { position: 1.0; color: "transparent" } }
    }
    Rectangle {
        visible: root.hasLyrics && !root.useEdgeMask && !root.immersiveStyle
        anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
        height: 48; z: 2
        gradient: Gradient { GradientStop { position: 0.0; color: "transparent" } GradientStop { position: 1.0; color: root.vignetteEndColor } }
    }
}
