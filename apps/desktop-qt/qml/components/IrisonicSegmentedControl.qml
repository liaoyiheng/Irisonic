import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Irisonic

Control {
    id: root

    property list<string> labels
    property int currentIndex: 0
    property bool tabs: false
    signal activated(int index)

    readonly property real segmentWidth: labels.length > 0 ? availableWidth / labels.length : 0

    function focusCurrent(reason) {
        const segment = segments.itemAt(currentIndex)
        if (segment)
            segment.forceActiveFocus(reason)
    }

    function selectFrom(index, step, reason) {
        const next = (index + step + labels.length) % labels.length
        activated(next)
        focusCurrent(reason)
    }

    padding: 3
    implicitWidth: labels.length * 64 + leftPadding + rightPadding
    implicitHeight: 34
    opacity: enabled ? 1 : 0.48
    Accessible.role: tabs ? Accessible.PageTabList : Accessible.Grouping

    background: Rectangle {
        radius: height / 2
        color: Theme.pillBg
        border { width: 1; color: Theme.hairline }
    }

    contentItem: Item {
        Rectangle {
            visible: root.currentIndex >= 0 && root.currentIndex < root.labels.length
            x: root.segmentWidth * (root.mirrored ? root.labels.length - 1 - root.currentIndex : root.currentIndex)
            width: root.segmentWidth
            height: parent.height
            radius: height / 2
            color: Theme.accentSoft
            border { width: 1; color: Theme.accentBorder }
            Behavior on x {
                NumberAnimation { duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveSnappy }
            }
        }

        RowLayout {
            anchors.fill: parent
            layoutDirection: root.mirrored ? Qt.RightToLeft : Qt.LeftToRight
            spacing: 0

            Repeater {
                id: segments
                model: root.labels
                delegate: AbstractButton {
                    id: segment
                    required property int index
                    required property string modelData

                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1
                    Layout.minimumWidth: 0
                    text: modelData
                    padding: 5
                    focusPolicy: selected ? Qt.StrongFocus : Qt.ClickFocus
                    readonly property bool selected: index === root.currentIndex
                    Accessible.role: root.tabs ? Accessible.PageTab : Accessible.RadioButton
                    Accessible.name: text
                    Accessible.selected: root.tabs && selected
                    Accessible.selectable: root.tabs
                    Accessible.checkable: !root.tabs
                    Accessible.checked: !root.tabs && selected
                    onClicked: root.activated(index)
                    Keys.onReturnPressed: root.activated(index)
                    Keys.onLeftPressed: root.selectFrom(index, root.mirrored ? 1 : -1, Qt.BacktabFocusReason)
                    Keys.onRightPressed: root.selectFrom(index, root.mirrored ? -1 : 1, Qt.TabFocusReason)

                    contentItem: Text {
                        text: segment.text
                        color: segment.selected ? Theme.labelPrimary : Theme.labelSecondary
                        elide: Text.ElideRight
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        font { family: Theme.fontFamily; pixelSize: 12; weight: segment.selected ? Font.DemiBold : Font.Medium }
                        scale: segment.down ? Motion.pressScaleButton : 1
                        Behavior on scale {
                            NumberAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro }
                        }
                    }
                    background: Rectangle {
                        radius: height / 2
                        color: segment.hovered && !segment.selected ? Theme.pillHover : "transparent"
                        border { width: segment.visualFocus ? 1 : 0; color: Theme.accent }
                        Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durMicro) } }
                    }
                }
            }
        }
    }
}
