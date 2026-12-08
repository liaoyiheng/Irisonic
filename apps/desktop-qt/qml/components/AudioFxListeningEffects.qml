pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Irisonic

ColumnLayout {
    id: root

    required property var controller
    readonly property var effects: controller ? Array.from(controller.listeningEffects) : []
    readonly property var original: ({ id: "original", name: "原声", category: "original", description: "旁路一键听感音效。" })
    readonly property string selectedId: controller ? controller.listeningEffectId : "original"
    readonly property var currentEffect: effects.find(effect => effect.id === root.selectedId) || original
    readonly property bool originalSelected: currentEffect.id === "original"
    readonly property bool comparingOriginal: controller !== null && controller.auditioningOriginal
    readonly property var comparisonEffect: originalSelected ? null : currentEffect
    property int groupIndex: 0
    readonly property var groups: [
        {id: "daily", title: "日常音色"},
        {id: "scene", title: "聆听场景"},
        {id: "genre", title: "曲风"},
        {id: "spatial", title: "空间"}
    ]

    spacing: 12

    function chooseEffect(effectId) {
        controller.listeningEffectId = effectId
    }

    function stopComparison() {
        if (comparingOriginal) controller.auditioningOriginal = false
    }

    function modeNote(effect) {
        if (effect.id === "headphone_front")
            return "耳机聆听 · 仅立体声"
        if (effect.category === "spatial")
            return "仅立体声"
        if (effect.category === "legacy")
            return "兼容旧版 · 沿用原有音色与声场设置"
        return ""
    }

    component Caption: Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        color: Theme.labelSecondary
        font { family: Theme.fontFamily; pixelSize: 11 }
    }

    component FocusButton: SpringButton {
        id: button
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: text
        Accessible.onPressAction: if (enabled) clicked()
        Keys.onReturnPressed: clicked()
        Keys.onSpacePressed: clicked()
        onClicked: forceActiveFocus()

        Rectangle {
            anchors.fill: parent
            radius: button.radius
            color: "transparent"
            border { width: 2; color: Theme.accent }
            visible: button.activeFocus
        }
    }

    component EffectCard: FocusButton {
        id: card
        required property var effect
        readonly property bool selected: root.currentEffect.id === effect.id
        readonly property string note: root.modeNote(effect)

        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumWidth: 0
        implicitWidth: 1
        implicitHeight: Math.max(72, cardContent.implicitHeight + 22)
        enabled: root.controller !== null
        active: selected
        variant: "pill"
        radius: 12
        scale: pressed ? Motion.pressScaleRow : 1
        Accessible.role: Accessible.RadioButton
        Accessible.name: effect.name
        Accessible.checkable: true
        Accessible.checked: selected
        Accessible.description: note ? effect.description + "。" + note : effect.description
        onClicked: root.chooseEffect(effect.id)

        Rectangle {
            anchors.fill: parent
            radius: card.radius
            color: "transparent"
            border { width: 1; color: Theme.accentBorder }
            visible: card.selected && !card.activeFocus
        }

        ColumnLayout {
            id: cardContent
            anchors { top: parent.top; left: parent.left; right: parent.right; margins: 11 }
            spacing: 4
            Accessible.ignored: true

            RowLayout {
                Layout.fillWidth: true
                Caption {
                    text: card.effect.name
                    color: Theme.labelPrimary
                    font { pixelSize: 13; weight: Font.DemiBold }
                }
                Rectangle {
                    Layout.preferredWidth: 13
                    Layout.preferredHeight: 13
                    radius: 7
                    color: "transparent"
                    border { width: 1; color: card.selected ? Theme.accent : Theme.labelTertiary }
                    Rectangle {
                        anchors.centerIn: parent
                        width: 5; height: 5; radius: 3
                        color: Theme.accent
                        scale: card.selected ? 1 : 0
                        Behavior on scale {
                            NumberAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro }
                        }
                    }
                }
            }
            Caption { text: card.effect.description }
            Caption {
                visible: card.note.length > 0
                text: card.note
                font.weight: Font.DemiBold
            }
        }
    }

    Rectangle {
        Layout.fillWidth: true
        implicitHeight: summary.implicitHeight + 24
        radius: 14
        color: Theme.accentSoft
        border { width: 1; color: Theme.accentBorder }

        ColumnLayout {
            id: summary
            anchors { top: parent.top; left: parent.left; right: parent.right; margins: 12 }
            spacing: 6

            Caption {
                text: root.comparingOriginal ? "正在试听原声" : "当前模式"
                font.weight: Font.DemiBold
            }
            Caption {
                text: root.currentEffect.name
                color: Theme.labelPrimary
                font { pixelSize: 19; weight: Font.DemiBold }
                Accessible.role: Accessible.Heading
                Accessible.name: "当前模式：" + text
            }
            Caption {
                text: root.currentEffect.description
            }
            Caption {
                visible: text.length > 0
                text: root.modeNote(root.currentEffect)
                font.weight: Font.DemiBold
            }
            GridLayout {
                Layout.fillWidth: true
                columns: width >= 250 ? 2 : 1
                columnSpacing: 8
                rowSpacing: 6
                uniformCellWidths: true

                FocusButton {
                    Layout.fillWidth: true
                    variant: "pill"
                    text: "A · 原声"
                    active: root.originalSelected || root.comparingOriginal
                    enabled: root.controller !== null && !root.originalSelected
                    Accessible.role: Accessible.RadioButton
                    Accessible.checkable: true
                    Accessible.checked: active
                    onClicked: root.controller.auditioningOriginal = true
                }
                FocusButton {
                    Layout.fillWidth: true
                    variant: "pill"
                    text: root.comparisonEffect ? "B · " + root.comparisonEffect.name : "B · 选择音效后可对照"
                    active: !root.originalSelected && !root.comparingOriginal
                    enabled: root.controller !== null && !!root.comparisonEffect
                    Accessible.role: Accessible.RadioButton
                    Accessible.checkable: true
                    Accessible.checked: active
                    onClicked: root.stopComparison()
                }
            }
            FocusButton {
                Layout.fillWidth: true
                visible: !root.originalSelected
                enabled: root.controller !== null
                text: "设为原声"
                variant: "pill"
                onClicked: root.chooseEffect("original")
            }
            Caption {
                text: "原声仅旁路一键音效。手动均衡器与播放工具独立工作，试听音量可能不同。"
            }
        }
    }

    IrisonicSegmentedControl {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        Accessible.name: "音效分组"
        labels: ["推荐", "日常", "场景", "曲风", "空间"]
        currentIndex: root.groupIndex
        onActivated: index => root.groupIndex = index
    }

    Repeater {
        model: root.groups
        delegate: ColumnLayout {
            id: group
            required property int index
            required property var modelData
            readonly property var choices: root.effects.filter(effect => effect.category === group.modelData.id)

            Layout.fillWidth: true
            visible: choices.length > 0 && (root.groupIndex === 0 ? index < 2 : root.groupIndex === index + 1)
            spacing: 6

            Caption {
                text: group.modelData.title
                color: Theme.labelPrimary
                font { pixelSize: 13; weight: Font.DemiBold }
                Accessible.role: Accessible.Heading
                Accessible.name: text
            }
            Caption {
                visible: group.modelData.id === "spatial"
                text: "空间处理仅对确认的立体声音源生效。"
            }
            GridLayout {
                Layout.fillWidth: true
                columns: width >= 340 ? 2 : 1
                columnSpacing: 8
                rowSpacing: 8
                uniformCellWidths: true
                uniformCellHeights: true
                Repeater {
                    model: group.choices
                    EffectCard {
                        required property var modelData
                        effect: modelData
                    }
                }
            }
        }
    }
}
