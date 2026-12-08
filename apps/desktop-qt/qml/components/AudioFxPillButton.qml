import QtQuick
import Irisonic

SpringButton {
    id: button

    variant: "pill"
    implicitHeight: 32
    fontSize: 12
    horizontalPadding: 12
    activeFocusOnTab: true

    Accessible.role: Accessible.Button
    Accessible.name: text || tooltipText
    Accessible.onPressAction: if (enabled) clicked()
    Keys.onSpacePressed: clicked()
    Keys.onReturnPressed: clicked()
    Keys.onEnterPressed: clicked()

    Rectangle {
        anchors.fill: parent
        visible: button.activeFocus
        radius: button.radius
        color: "transparent"
        border { width: 1; color: Theme.accent }
    }
}
