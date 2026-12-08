import QtQuick
import QtQuick.Controls.Basic
import Irisonic

Switch {
    id: root

    padding: 4
    spacing: 8
    focusPolicy: Qt.StrongFocus
    opacity: enabled ? 1 : 0.48
    font { family: Theme.fontFamily; pixelSize: 12; weight: Font.DemiBold }

    contentItem: Text {
        leftPadding: root.text.length && root.mirrored ? root.indicator.width + root.spacing : 0
        rightPadding: root.text.length && !root.mirrored ? root.indicator.width + root.spacing : 0
        text: root.text
        font: root.font
        color: Theme.labelPrimary
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }

    indicator: Rectangle {
        implicitWidth: 36
        implicitHeight: 20
        x: !root.text.length ? (root.width - width) / 2
            : root.mirrored ? root.leftPadding : root.width - width - root.rightPadding
        y: (root.height - height) / 2
        radius: height / 2
        color: root.checked ? Theme.accent : (root.hovered ? Theme.pillHover : Theme.pillBg)
        border { width: 1; color: root.checked ? Theme.accent : Theme.hairline }
        Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro } }

        Rectangle {
            width: 14
            height: width
            radius: width / 2
            anchors.verticalCenter: parent.verticalCenter
            x: 3 + root.visualPosition * (parent.width - width - 6)
            color: root.checked ? Theme.accentPillText : Theme.labelPrimary
            scale: root.down ? Motion.pressScaleButton : 1
            Behavior on x {
                enabled: !root.pressed
                NumberAnimation { duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveSnappy }
            }
            Behavior on scale { NumberAnimation { duration: Motion.dur(Motion.durMicro) } }
        }
    }

    background: Rectangle {
        radius: 8
        color: "transparent"
        border { width: root.visualFocus ? 1 : 0; color: Theme.accent }
    }
}
