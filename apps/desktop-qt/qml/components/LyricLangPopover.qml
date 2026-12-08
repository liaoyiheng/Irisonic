import QtQuick
import QtQuick.Layouts
import Irisonic

Item {
    id: root

    property bool open: false
    property bool darkSurface: true
    property bool hasTranslation: true
    property bool hasRomaji: true
    property bool showTranslation: true
    property bool showRomaji: true

    signal toggleTranslationRequested()
    signal toggleRomajiRequested()
    signal closeRequested()

    implicitWidth: 148
    implicitHeight: cardRect.implicitHeight
    width: implicitWidth
    height: implicitHeight

    property real openProgress: open ? 1.0 : 0.0
    Behavior on openProgress {
        NumberAnimation {
            duration: root.open ? Motion.dur(180) : Motion.dur(130)
            easing.type: root.open ? Motion.curveSnappy : Motion.curveMicro
        }
    }

    visible: openProgress > 0.01
    opacity: openProgress
    scale: 0.92 + 0.08 * openProgress
    transformOrigin: Item.BottomRight

    // Soft ambient shadow beneath popover
    Rectangle {
        anchors { fill: cardRect; topMargin: 4; bottomMargin: -6; leftMargin: -2; rightMargin: -2 }
        radius: 14
        color: "#000000"
        opacity: root.darkSurface ? 0.42 : 0.16
    }

    // Apple Music macOS Tahoe frosted floating menu card
    Rectangle {
        id: cardRect
        width: root.width
        implicitHeight: menuCol.implicitHeight + 10
        height: implicitHeight
        radius: 12
        color: root.darkSurface ? "#E826262A" : "#F5FFFFFF"
        border.width: 1
        border.color: root.darkSurface ? "#2EFFFFFF" : "#1F000000"

        // Subtle inner top sheen
        Rectangle {
            anchors { top: parent.top; left: parent.left; right: parent.right; topMargin: 1; leftMargin: 10; rightMargin: 10 }
            height: 1
            color: root.darkSurface ? "#24FFFFFF" : "#80FFFFFF"
        }

        component MenuItemRow: Rectangle {
            id: rowItem
            property string iconName: ""
            property string label: ""
            property bool checked: false
            property bool available: true
            signal triggered()

            Layout.fillWidth: true
            Layout.preferredHeight: 32
            radius: 7

            readonly property bool hovered: rowMouse.containsMouse && available
            color: hovered ? Theme.accent : "transparent"
            opacity: available ? 1.0 : 0.36
            Behavior on color { ColorAnimation { duration: Motion.dur(100); easing.type: Motion.curveMicro } }

            RowLayout {
                anchors { fill: parent; leftMargin: 9; rightMargin: 9 }
                spacing: 8

                SpringButton {
                    enabled: false
                    opacity: 1.0
                    implicitWidth: 16; implicitHeight: 16
                    horizontalPadding: 0
                    variant: "ghost"
                    iconName: rowItem.iconName
                    iconSize: 15
                    customIconColor: rowItem.hovered
                        ? "#FFFFFF"
                        : (root.darkSurface ? "#E6FFFFFF" : Theme.labelPrimary)
                }

                Text {
                    Layout.fillWidth: true
                    text: rowItem.label
                    color: rowItem.hovered
                        ? "#FFFFFF"
                        : (root.darkSurface ? "#F2FFFFFF" : Theme.labelPrimary)
                    font { family: Theme.fontFamily; pixelSize: 13; weight: Font.Medium }
                    elide: Text.ElideRight
                }

                SpringButton {
                    visible: rowItem.available && rowItem.checked
                    enabled: false
                    opacity: 1.0
                    implicitWidth: 14; implicitHeight: 14
                    horizontalPadding: 0
                    variant: "ghost"
                    iconName: "check"
                    iconSize: 13
                    customIconColor: rowItem.hovered ? "#FFFFFF" : Theme.accent
                }
            }

            MouseArea {
                id: rowMouse
                anchors.fill: parent
                hoverEnabled: true
                enabled: rowItem.available
                cursorShape: rowItem.available ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: {
                    if (!rowItem.available) return
                    rowItem.triggered()
                    root.closeRequested()
                }
            }
        }

        ColumnLayout {
            id: menuCol
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 5 }
            spacing: 2

            MenuItemRow {
                iconName: "translateDoc"
                label: "显示翻译"
                available: root.hasTranslation
                checked: root.showTranslation
                onTriggered: root.toggleTranslationRequested()
            }

            MenuItemRow {
                iconName: "pronunciation"
                label: "显示发音"
                available: root.hasRomaji
                checked: root.showRomaji
                onTriggered: root.toggleRomajiRequested()
            }
        }
    }
}
