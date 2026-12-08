import QtQuick
import QtQuick.Controls.Basic
import Irisonic

MenuItem {
    id: root

    property bool destructive: false

    implicitHeight: 32
    indicator: null
    arrow: null

    contentItem: Text {
        leftPadding: 8
        rightPadding: 8
        text: root.text
        textFormat: Text.PlainText
        color: !root.enabled ? Theme.labelTertiary
            : (root.destructive ? Theme.danger : (root.highlighted ? Theme.accentPillText : Theme.labelPrimary))
        font.family: Theme.fontFamily
        font.pixelSize: 13
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }

    background: Rectangle {
        radius: 6
        color: root.highlighted ? (root.destructive ? Theme.dangerSoft : Theme.accent) : "transparent"
    }
}
