import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import Irisonic

Item {
    id: root

    property Item blurSource: null
    property real layoutEpoch: 0

    readonly property bool hasCloud: typeof cloudService !== "undefined" && cloudService !== null
    readonly property var handoff: (hasCloud && cloudService.handoffState) ? cloudService.handoffState : ({})
    readonly property bool activeHandoff: hasCloud && cloudService.hasHandoff
    readonly property string deviceName: String(handoff.deviceName || "其他设备")
    readonly property string trackName: (handoff.track && handoff.track.name) ? String(handoff.track.name) : "未知曲目"
    readonly property string posText: formatMs(handoff.positionMs || 0)
    readonly property string deviceIcon: {
        var p = String(handoff.platform || "").toLowerCase()
        if (p.indexOf("ios") >= 0 || p.indexOf("android") >= 0 || p.indexOf("phone") >= 0 || p.indexOf("mobile") >= 0)
            return "phone"
        if (p.indexOf("win") >= 0 || p.indexOf("mac") >= 0 || p.indexOf("linux") >= 0 || p.indexOf("desktop") >= 0)
            return "laptop"
        return "device"
    }

    property bool resuming: false
    readonly property bool shown: activeHandoff && !resuming

    function formatMs(ms) {
        var total = Math.max(0, Math.floor(Number(ms || 0) / 1000))
        var m = Math.floor(total / 60)
        var s = total % 60
        return (m < 10 ? "0" + m : String(m)) + ":" + (s < 10 ? "0" + s : String(s))
    }

    function triggerResume() {
        if (!hasCloud || resuming) return
        resuming = true
        resumeCommitTimer.restart()
    }

    onActiveHandoffChanged: {
        if (!activeHandoff) resuming = false
    }

    Timer {
        id: resumeCommitTimer
        interval: 190
        onTriggered: {
            if (root.hasCloud) cloudService.resumeHandoff()
            root.resuming = false
        }
    }

    height: 40
    implicitWidth: Math.min(520, Math.max(260, bannerRow.implicitWidth + 24))
    width: implicitWidth
    opacity: shown ? 1.0 : 0.0
    visible: opacity > 0.01
    scale: resuming ? 0.84 : (shown ? 1.0 : 0.94)
    transformOrigin: Item.Bottom

    Behavior on opacity {
        NumberAnimation { duration: Motion.dur(resuming ? 190 : Motion.durFluid); easing.type: Motion.curveFluid }
    }
    Behavior on scale {
        NumberAnimation { duration: Motion.dur(resuming ? 200 : Motion.durFluid); easing.type: Motion.curveFluid }
    }

    transform: Translate {
        y: root.resuming ? 18 : (root.shown ? 0 : 14)
        Behavior on y {
            NumberAnimation { duration: Motion.dur(root.resuming ? 200 : Motion.durFluid); easing.type: Motion.curveFluid }
        }
    }

    LiquidGlassSurface {
        anchors.fill: parent
        variant: "pill"
        radius: 20
        blurSource: root.blurSource
        layoutEpoch: root.layoutEpoch + root.x + root.y

        RowLayout {
            id: bannerRow
            anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
            spacing: 8

            // Device badge with subtle breathing pulse ring
            Item {
                Layout.preferredWidth: 26
                Layout.preferredHeight: 26

                Rectangle {
                    id: pulseRing
                    anchors.centerIn: parent
                    width: 24
                    height: 24
                    radius: 12
                    color: "transparent"
                    border.width: 1.5
                    border.color: Theme.accent
                    opacity: 0.0
                    scale: 0.85

                    ParallelAnimation {
                        running: root.visible && root.shown && Window.visibility !== Window.Minimized
                        loops: Animation.Infinite
                        SequentialAnimation {
                            NumberAnimation { target: pulseRing; property: "scale"; from: 0.86; to: 1.38; duration: 1500; easing.type: Easing.OutCubic }
                            PauseAnimation { duration: 600 }
                        }
                        SequentialAnimation {
                            NumberAnimation { target: pulseRing; property: "opacity"; from: 0.55; to: 0.0; duration: 1500; easing.type: Easing.OutCubic }
                            PauseAnimation { duration: 600 }
                        }
                    }
                }

                Rectangle {
                    anchors.centerIn: parent
                    width: 24
                    height: 24
                    radius: 12
                    color: Theme.accentSoft
                    SpringButton {
                        anchors.centerIn: parent
                        enabled: false
                        opacity: 1.0
                        iconName: root.deviceIcon
                        iconSize: 13
                        iconColor: Theme.accent
                        horizontalPadding: 0
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                Layout.maximumWidth: 320
                elide: Text.ElideRight
                text: "来自「" + root.deviceName + "」· " + root.trackName + " " + root.posText
                color: Theme.labelPrimary
                font { family: Theme.fontFamily; pixelSize: 12; weight: Font.Medium }
            }

            SpringButton {
                text: "接着听"
                variant: "primary"
                radius: Theme.radiusPill
                fontSize: 12
                fontWeight: Font.DemiBold
                implicitHeight: 26
                horizontalPadding: 12
                onClicked: root.triggerResume()
            }

            SpringButton {
                iconName: "close"
                iconSize: 10
                variant: "circle"
                implicitWidth: 24
                implicitHeight: 24
                horizontalPadding: 0
                tooltipText: "忽略接力"
                onClicked: if (root.hasCloud) cloudService.dismissHandoff()
            }
        }
    }
}
