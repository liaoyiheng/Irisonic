import QtQuick
import QtQuick.Controls.Basic
import Irisonic

ScrollBar {
    id: root

    property color thumbColor: Theme.labelTertiary

    policy: ScrollBar.AsNeeded
    padding: 1
    implicitWidth: 6
    implicitHeight: 6
    background: Item {}
    contentItem: Rectangle {
        implicitWidth: 4
        implicitHeight: 4
        radius: 2
        color: root.pressed ? Theme.labelSecondary : root.thumbColor
        opacity: root.active || root.hovered ? 0.75 : 0
        Behavior on opacity {
            NumberAnimation { duration: Motion.dur(Motion.durMicroSlow); easing.type: Motion.curveMicro }
        }
    }
}
