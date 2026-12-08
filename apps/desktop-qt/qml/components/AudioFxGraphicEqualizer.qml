import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Irisonic

ColumnLayout {
    id: root

    required property var controller
    readonly property bool processing: controller !== null && controller.enabled
    readonly property var gains: controller ? controller.bandGains : []
    readonly property var labels: controller ? controller.bandLabels : []
    spacing: 8

    function gainText(gain) {
        return (gain > 0 ? "+" : "") + gain.toFixed(1)
    }

    function curvePoints(width, height) {
        const points = []
        for (let i = 0; i < 10; ++i) {
            const fader = faders.itemAt(i + 1)
            const gain = fader ? fader.animatedGain : Number(gains[i] || 0)
            points.push({x: 10 + (width - 20) * i / 9, y: 8 + (height - 16) * (12 - gain) / 24})
        }
        return points
    }

    function traceCurve(ctx, points, height) {
        const clampY = y => Math.max(2, Math.min(height - 2, y))
        for (let i = 0; i < points.length - 1; ++i) {
            const p0 = points[Math.max(0, i - 1)], p1 = points[i]
            const p2 = points[i + 1], p3 = points[Math.min(points.length - 1, i + 2)]
            ctx.bezierCurveTo(p1.x + (p2.x - p0.x) / 6, clampY(p1.y + (p2.y - p0.y) / 6),
                              p2.x - (p3.x - p1.x) / 6, clampY(p2.y - (p3.y - p1.y) / 6), p2.x, p2.y)
        }
    }

    onProcessingChanged: curve.requestPaint()
    Connections { target: Theme; function onDarkChanged() { curve.requestPaint() } }

    Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 68
        radius: 12
        color: Theme.secondarySurface
        border { width: 1; color: Theme.hairline }

        Repeater {
            model: ["+12", "0", "−12"]
            Text {
                required property int index
                required property string modelData
                x: 6
                y: 3 + (parent.height - height - 6) * index / 2
                width: 22
                horizontalAlignment: Text.AlignRight
                text: modelData
                color: Theme.labelSecondary
                font { family: Theme.fontMono; pixelSize: 9 }
            }
        }

        Canvas {
            id: curve
            anchors { fill: parent; leftMargin: 36; rightMargin: 12; topMargin: 4; bottomMargin: 4 }
            Accessible.ignored: true
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onVisibleChanged: if (visible) requestPaint()
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                if (width <= 20 || height <= 16) return
                const midY = height / 2
                ctx.strokeStyle = Theme.hairline
                ctx.beginPath()
                ctx.moveTo(0, 8); ctx.lineTo(width, 8)
                ctx.moveTo(0, height - 8); ctx.lineTo(width, height - 8)
                ctx.stroke()
                ctx.strokeStyle = Theme.cardBorder
                ctx.setLineDash([3, 3])
                ctx.beginPath(); ctx.moveTo(0, midY); ctx.lineTo(width, midY); ctx.stroke()
                ctx.setLineDash([])

                const points = root.curvePoints(width, height)
                const first = points[0], last = points[points.length - 1]
                ctx.globalAlpha = root.processing ? 1 : 0.48
                ctx.fillStyle = Theme.accentSoft
                ctx.beginPath(); ctx.moveTo(first.x, midY); ctx.lineTo(first.x, first.y)
                root.traceCurve(ctx, points, height)
                ctx.lineTo(last.x, midY); ctx.closePath(); ctx.fill()
                ctx.beginPath(); ctx.moveTo(first.x, first.y)
                root.traceCurve(ctx, points, height)
                ctx.lineWidth = 2
                ctx.lineCap = "round"
                ctx.strokeStyle = Theme.accent
                ctx.stroke()
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.preferredHeight: 114
        spacing: 4
        Repeater {
            id: faders
            model: 11
            delegate: ColumnLayout {
                id: fader
                required property int index
                readonly property bool isPreamp: index === 0
                readonly property string label: isPreamp ? "前置" : (root.labels[index - 1] || "")
                readonly property real gain: !root.controller ? 0 : isPreamp
                    ? root.controller.preampDb : Number(root.gains[index - 1] || 0)
                property real animatedGain: slider.value
                readonly property real thumbPosition: (12 - animatedGain) / 24

                Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1
                spacing: 3
                Behavior on animatedGain {
                    enabled: !slider.pressed && root.visible
                    NumberAnimation { duration: Motion.dur(Motion.durSnappySlow); easing.type: Motion.curveFluid }
                }
                onAnimatedGainChanged: if (root.visible) curve.requestPaint()

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: root.gainText(fader.animatedGain)
                    color: Theme.labelSecondary
                    font { family: Theme.fontMono; pixelSize: 10 }
                    Accessible.ignored: true
                }

                Slider {
                    id: slider
                    Layout.fillHeight: true; Layout.fillWidth: true
                    enabled: root.controller !== null
                    Accessible.name: fader.isPreamp ? "前置增益（dB）" : fader.label + " 频段增益（dB）"
                    focusPolicy: Qt.StrongFocus
                    orientation: Qt.Vertical
                    from: -12; to: 12; stepSize: 0.5; snapMode: Slider.SnapAlways
                    topPadding: 2; bottomPadding: 2; leftPadding: 0; rightPadding: 0
                    value: fader.gain
                    function commitGain(gain) {
                        if (fader.isPreamp) root.controller.preampDb = gain
                        else root.controller.setBandGain(fader.index - 1, gain)
                    }
                    onMoved: commitGain(value)
                    Keys.onPressed: event => {
                        if (event.key !== Qt.Key_Home) return
                        commitGain(0)
                        event.accepted = true
                    }
                    background: Item {
                        Rectangle {
                            anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; bottom: parent.bottom; topMargin: 7; bottomMargin: 7 }
                            width: 4; radius: 2; color: Theme.pillHover
                            Rectangle {
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: parent.height * Math.min(0.5, fader.thumbPosition)
                                height: parent.height * Math.abs(0.5 - fader.thumbPosition)
                                width: parent.width; radius: 2
                                color: root.processing ? Theme.accent : Theme.labelTertiary
                            }
                        }
                        Rectangle {
                            anchors.centerIn: parent
                            width: 12; height: 1; color: Theme.labelTertiary
                        }
                    }
                    handle: Rectangle {
                        width: 12; height: 12; radius: 6
                        x: (slider.width - width) / 2
                        y: slider.topPadding + (slider.availableHeight - height) * fader.thumbPosition
                        color: Theme.labelPrimary
                        border { width: slider.visualFocus ? 3 : 2; color: root.processing || slider.visualFocus ? Theme.accent : Theme.labelTertiary }
                        scale: slider.pressed || slider.visualFocus ? Motion.hoverScaleCard : 1
                        Behavior on scale { NumberAnimation { duration: Motion.dur(Motion.durMicro) } }
                    }
                }

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: fader.label
                    color: Theme.labelSecondary
                    font { family: Theme.fontMono; pixelSize: 10 }
                    Accessible.ignored: true
                }
            }
        }
    }
}
