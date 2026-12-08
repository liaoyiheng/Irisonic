import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Irisonic

Popup {
    id: root

    property Item blurSource: null
    property real layoutEpoch: 0

    readonly property bool hasCloud: typeof cloudService !== "undefined" && cloudService !== null
    readonly property bool shouldOpen: hasCloud && cloudService.mergePromptOpen
    readonly property int localCount: hasCloud ? Number(cloudService.localItemCountForMerge || 0) : 0
    readonly property bool busy: hasCloud && cloudService.syncStatus === "syncing"

    property string selectedStrategy: "merge"

    readonly property var strategies: [
        { id: "merge", title: "智能合并", recommended: true, desc: "保留本机与云端的全部喜爱歌曲和歌单，自动去重合并。" },
        { id: "cloud_wins", title: "以云端为准", recommended: false, desc: "使用云端资料库覆盖本机当前数据，适合新设备快速恢复。" },
        { id: "local_wins", title: "以本机为准", recommended: false, desc: "以本机当前资料库为主版本，覆盖上传至云端账号。" }
    ]

    onShouldOpenChanged: {
        if (shouldOpen && !opened) { selectedStrategy = "merge"; open() }
        else if (!shouldOpen && opened) close()
    }
    Component.onCompleted: if (shouldOpen && !opened) open()

    anchors.centerIn: Overlay.overlay
    width: 448; modal: true; focus: true; padding: 22; transformOrigin: Item.Center
    closePolicy: Popup.NoAutoClose

    enter: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveSnappy }
            NumberAnimation { property: "scale"; from: 0.94; to: 1.0; duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveOvershoot; easing.overshoot: 1.08 }
        }
    }
    exit: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; to: 0.0; duration: Motion.dur(150); easing.type: Easing.InCubic }
            NumberAnimation { property: "scale"; to: 0.96; duration: Motion.dur(150); easing.type: Easing.InCubic }
        }
    }

    Overlay.modal: Rectangle { color: Theme.dark ? "#88000000" : "#44000000" }
    background: LiquidGlassSurface { radius: 18; variant: "elevated"; blurSource: root.blurSource; layoutEpoch: root.layoutEpoch }

    contentItem: ColumnLayout {
        spacing: 14

        RowLayout {
            Layout.fillWidth: true; spacing: 12
            Rectangle {
                Layout.preferredWidth: 42; Layout.preferredHeight: 42; radius: 12; color: Theme.accentSoft; border.width: 1; border.color: Theme.accentBorder
                SpringButton { anchors.centerIn: parent; enabled: false; opacity: 1.0; iconName: "cloud"; iconSize: 20; iconColor: Theme.accent; horizontalPadding: 0 }
            }
            ColumnLayout {
                Layout.fillWidth: true; spacing: 2
                Text { text: "首次登录数据同步"; color: Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: 17; weight: Font.Bold } }
                Text {
                    Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.labelSecondary; font { family: Theme.fontFamily; pixelSize: 12 }
                    text: root.localCount > 0 ? ("检测到本机已有 " + root.localCount + " 条资料库数据，请选择合并方式") : "请选择本机与云端资料库的首次同步方式"
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true; spacing: 8
            Repeater {
                model: root.strategies
                delegate: Rectangle {
                    id: card
                    required property var modelData
                    readonly property bool selected: root.selectedStrategy === modelData.id

                    Layout.fillWidth: true; Layout.preferredHeight: cardRow.implicitHeight + 22; radius: 12
                    color: selected ? Theme.accentSoft : (cardMouse.containsMouse ? Theme.rowHover : (Theme.dark ? "#10FFFFFF" : "#08000000"))
                    border.width: selected ? 1.5 : 1; border.color: selected ? Theme.accent : Theme.hairline
                    scale: cardMouse.pressed ? 0.985 : (selected ? 1.0 : 0.996)

                    Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro } }
                    Behavior on border.color { ColorAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro } }
                    Behavior on scale { NumberAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro } }

                    RowLayout {
                        id: cardRow
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 14; rightMargin: 14 }
                        spacing: 12
                        Rectangle {
                            Layout.preferredWidth: 18; Layout.preferredHeight: 18; radius: 9
                            color: card.selected ? Theme.accent : "transparent"; border.width: card.selected ? 0 : 1.5; border.color: Theme.labelTertiary
                            Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durMicro) } }
                            Rectangle { anchors.centerIn: parent; width: 6; height: 6; radius: 3; color: "#FFFFFF"; visible: card.selected }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 3
                            RowLayout {
                                spacing: 6
                                Text { text: card.modelData.title; color: Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: 14; weight: Font.DemiBold } }
                                Rectangle {
                                    visible: card.modelData.recommended; implicitWidth: recLbl.implicitWidth + 10; implicitHeight: 18; radius: 9; color: Theme.accent
                                    Text { id: recLbl; anchors.centerIn: parent; text: "推荐"; color: "#FFFFFF"; font { family: Theme.fontFamily; pixelSize: 10; weight: Font.DemiBold } }
                                }
                            }
                            Text { Layout.fillWidth: true; wrapMode: Text.Wrap; text: card.modelData.desc; color: Theme.labelSecondary; font { family: Theme.fontFamily; pixelSize: 12 } }
                        }
                    }

                    MouseArea { id: cardMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.selectedStrategy = card.modelData.id }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true; Layout.topMargin: 4
            Item { Layout.fillWidth: true }
            SpringButton {
                text: root.busy ? "正在同步…" : "确认并开始同步"; variant: "primary"; radius: Theme.radiusPill
                loading: root.busy; enabled: root.hasCloud && !root.busy
                fontSize: 13; fontWeight: Font.DemiBold; implicitHeight: 36; horizontalPadding: 20
                onClicked: cloudService.resolveFirstLoginMerge(root.selectedStrategy)
            }
        }
    }
}
