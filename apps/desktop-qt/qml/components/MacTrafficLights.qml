import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Window
import Irisonic

Item {
    id: root

    property Window targetWindow: null
    property bool darkBackdrop: false
    property bool customClose: false
    property bool customMaximize: false

    signal closeClicked()
    signal minimizeClicked()
    signal maximizeClicked()

    implicitWidth: 52
    implicitHeight: 14

    readonly property bool windowActive: !targetWindow || targetWindow.active
    readonly property bool groupHovered: groupHover.hovered || closeDot.hovered || minDot.hovered || maxDot.hovered
    readonly property bool showActiveColors: windowActive || groupHovered
    readonly property bool onDark: darkBackdrop || Theme.dark
    readonly property color inactiveFill: onDark ? "#38FFFFFF" : "#22000000"
    readonly property color inactiveBorder: onDark ? "#1CFFFFFF" : "#16000000"

    HoverHandler { id: groupHover }

    component TrafficDot: Rectangle {
        id: dot

        property color fillColor: "#FF5F57"
        property color pressedColor: "#E0443E"
        property color borderTint: "#26000000"
        property string tooltipText: ""
        signal triggered()

        readonly property bool hovered: dotMouse.containsMouse
        readonly property bool pressed: dotMouse.pressed

        width: 12
        height: 12
        radius: 6
        anchors.verticalCenter: parent.verticalCenter

        color: root.showActiveColors ? (pressed ? pressedColor : fillColor) : root.inactiveFill
        border.width: 1
        border.color: root.showActiveColors ? borderTint : root.inactiveBorder

        scale: pressed ? 0.90 : 1.0
        Behavior on scale { SpringAnimation { spring: Motion.springMicroK; damping: Motion.springMicroDamp; epsilon: Motion.springMicroEps } }
        Behavior on color { ColorAnimation { duration: Motion.dur(120); easing.type: Motion.curveMicro } }

        MouseArea {
            id: dotMouse
            anchors.fill: parent
            anchors.margins: -2
            hoverEnabled: true
            preventStealing: true
            acceptedButtons: Qt.LeftButton
            cursorShape: Qt.PointingHandCursor
            onClicked: dot.triggered()
        }

        IrisonicToolTip {
            visible: dot.hovered && dot.tooltipText.length > 0
            delay: 520
            text: dot.tooltipText
        }
    }

    // Red: Close
    TrafficDot {
        id: closeDot
        x: 0
        fillColor: "#FF5F57"
        pressedColor: "#D9453E"
        borderTint: "#298C1D18"
        tooltipText: "关闭"
        onTriggered: {
            if (root.customClose) root.closeClicked()
            else if (root.targetWindow) root.targetWindow.close()
        }

        Item {
            anchors.centerIn: parent
            width: 8; height: 8
            opacity: root.groupHovered ? 0.85 : 0.0
            Behavior on opacity { NumberAnimation { duration: Motion.dur(110); easing.type: Motion.curveMicro } }

            Rectangle { anchors.centerIn: parent; width: 7; height: 1.4; radius: 0.7; rotation: 45; antialiasing: true; color: "#5C0906" }
            Rectangle { anchors.centerIn: parent; width: 7; height: 1.4; radius: 0.7; rotation: -45; antialiasing: true; color: "#5C0906" }
        }
    }

    // Yellow: Minimize
    TrafficDot {
        id: minDot
        x: 20
        fillColor: "#FEBC2E"
        pressedColor: "#D99B16"
        borderTint: "#298C5A00"
        tooltipText: "最小化"
        onTriggered: {
            root.minimizeClicked()
            if (root.targetWindow) root.targetWindow.showMinimized()
        }

        Rectangle {
            anchors.centerIn: parent
            width: 7; height: 1.4; radius: 0.7; antialiasing: true
            color: "#6B4200"
            opacity: root.groupHovered ? 0.85 : 0.0
            Behavior on opacity { NumberAnimation { duration: Motion.dur(110); easing.type: Motion.curveMicro } }
        }
    }

    // Green: Maximize / Restore
    TrafficDot {
        id: maxDot
        x: 40
        readonly property bool isMax: root.targetWindow && root.targetWindow.visibility === Window.Maximized
        fillColor: "#28C840"
        pressedColor: "#1FA634"
        borderTint: "#290B5C15"
        tooltipText: isMax ? "还原" : "最大化"
        onTriggered: {
            if (root.customMaximize) {
                root.maximizeClicked()
            } else if (root.targetWindow) {
                if (isMax) root.targetWindow.showNormal()
                else root.targetWindow.showMaximized()
            }
        }

        Item {
            anchors.centerIn: parent
            width: 8; height: 8
            opacity: root.groupHovered ? 0.85 : 0.0
            Behavior on opacity { NumberAnimation { duration: Motion.dur(110); easing.type: Motion.curveMicro } }

            Rectangle { anchors.centerIn: parent; width: 7; height: 1.4; radius: 0.7; antialiasing: true; color: "#084D12" }
            Rectangle { anchors.centerIn: parent; width: 1.4; height: 7; radius: 0.7; antialiasing: true; color: "#084D12" }
        }
    }
}
