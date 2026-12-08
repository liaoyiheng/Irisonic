import QtQuick
import QtQuick.Controls.Basic
import Irisonic

Slider {
    id: root

    implicitHeight: 28
    focusPolicy: Qt.StrongFocus
    padding: 0
    opacity: enabled ? 1 : 0.48

    background: Rectangle {
        x: root.leftPadding + root.handle.width / 2
        y: root.topPadding + (root.availableHeight - height) / 2
        width: Math.max(0, root.availableWidth - root.handle.width)
        height: 4
        radius: height / 2
        color: Theme.pillHover

        Rectangle {
            width: parent.width * root.position
            height: parent.height
            x: root.mirrored ? parent.width - width : 0
            radius: height / 2
            color: Theme.accent
        }
    }

    handle: Rectangle {
        x: root.leftPadding + root.visualPosition * (root.availableWidth - width)
        y: root.topPadding + (root.availableHeight - height) / 2
        width: 14
        height: 14
        radius: width / 2
        color: Theme.elevatedSurface
        border { width: root.visualFocus ? 3 : 2; color: Theme.accent }
        scale: root.pressed ? Motion.pressScaleButton : 1
        Behavior on scale {
            NumberAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro }
        }
    }
}
