import QtQuick
import QtQuick.Controls.Basic
import Irisonic

ToolTip {
    id: root
    delay: 450
    verticalPadding: 6
    horizontalPadding: 10
    contentItem: Text {
        text: root.text
        textFormat: Text.PlainText
        color: Theme.labelPrimary
        font { family: Theme.fontFamily; pixelSize: 12 }
    }
    background: Rectangle {
        radius: Theme.radiusControl
        color: Theme.elevatedSurface
        border { width: 1; color: Theme.cardBorder }
    }
}
