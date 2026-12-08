import QtQuick
import Irisonic

Item {
    id: root

    // Active marks the current track; defaults to playing so callers can pass either `playing` alone
    // or both `active: isCurrent` and `playing: isCurrent && isPlaying`.
    property bool active: playing
    property bool playing: false
    property color barColor: Theme.accent
    property int barCount: 3
    property real barWidth: 2.5
    property real barSpacing: 2
    property real maxBarHeight: 11
    property real restScale: 0.24

    readonly property bool isAnimating: root.active
        && root.playing
        && root.visible
        && Window.visibility !== Window.Minimized

    implicitWidth: Math.max(1, root.barCount * root.barWidth + Math.max(0, root.barCount - 1) * root.barSpacing)
    implicitHeight: root.maxBarHeight

    Row {
        id: barRow
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        height: parent.height
        spacing: root.barSpacing

        Repeater {
            model: root.barCount

            delegate: Rectangle {
                id: barRect
                required property int index

                readonly property var upDurations: [340, 440, 290]
                readonly property var downDurations: [300, 380, 250]
                readonly property var peakScales: [0.95, 1.0, 0.82]
                readonly property var troughScales: [0.25, 0.35, 0.20]

                readonly property int upDuration: upDurations[index % upDurations.length]
                readonly property int downDuration: downDurations[index % downDurations.length]
                readonly property real peakScale: peakScales[index % peakScales.length]
                readonly property real troughScale: troughScales[index % troughScales.length]

                width: root.barWidth
                height: Math.max(1, barRow.height)
                radius: width / 2
                color: root.barColor
                antialiasing: true

                transform: Scale {
                    id: barScale
                    origin.x: barRect.width / 2
                    origin.y: barRect.height
                    yScale: root.restScale
                }

                SequentialAnimation {
                    id: danceAnim
                    running: root.isAnimating
                    loops: Animation.Infinite

                    NumberAnimation {
                        target: barScale
                        property: "yScale"
                        to: barRect.peakScale
                        duration: Motion.dur(barRect.upDuration)
                        easing.type: Easing.InOutSine
                    }
                    NumberAnimation {
                        target: barScale
                        property: "yScale"
                        to: barRect.troughScale
                        duration: Motion.dur(barRect.downDuration)
                        easing.type: Easing.InOutSine
                    }
                }

                NumberAnimation {
                    id: restAnim
                    target: barScale
                    property: "yScale"
                    to: root.restScale
                    duration: Motion.dur(220)
                    easing.type: Easing.OutCubic
                }

                Connections {
                    target: root
                    function onIsAnimatingChanged() {
                        if (root.isAnimating) {
                            restAnim.stop()
                        } else if (root.visible && Window.visibility !== Window.Minimized) {
                            restAnim.restart()
                        } else {
                            restAnim.stop()
                            barScale.yScale = root.restScale
                        }
                    }
                }
            }
        }
    }
}
