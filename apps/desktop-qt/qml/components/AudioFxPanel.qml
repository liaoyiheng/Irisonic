import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import QtQuick.Layouts
import Irisonic

FocusScope {
    id: root

    property bool open: false
    property bool opensBelowTrigger: false
    readonly property bool presetMenuOpen: advancedFilters.popupOpen || profileDialog.visible
    signal closeRequested()

    readonly property var controller: typeof audioFxController === "undefined" ? null : audioFxController
    readonly property bool manualEqEnabled: controller !== null && controller.enabled
    property int pageIndex: 0
    property bool advancedOpen: false
    property string autoEqFeedback: ""
    property bool autoEqFailed: false
    property Item previousFocus: null

    readonly property real preferredHeight: 410
    readonly property real availableHeight: parent
        ? Math.max(0, parent.height - (opensBelowTrigger ? 70 : Theme.playbackBarHeight + 40)) : preferredHeight
    implicitWidth: 538
    implicitHeight: Math.min(preferredHeight, availableHeight)
    visible: opacity > 0.005
    enabled: open
    opacity: open ? 1 : 0
    scale: open ? 1 : 0.96
    transformOrigin: opensBelowTrigger ? Item.TopRight : Item.BottomRight
    transform: Translate {
        y: root.open ? 0 : (root.opensBelowTrigger ? -8 : 8)
        Behavior on y { NumberAnimation { duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveSnappy } }
    }
    Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durMicroSlow); easing.type: Motion.curveMicro } }
    Behavior on scale { NumberAnimation { duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveSnappy } }

    onOpenChanged: {
        if (open) {
            previousFocus = Window.window ? Window.window.activeFocusItem : null
            Qt.callLater(() => { if (root.open) tabs.focusCurrent(Qt.PopupFocusReason) })
        } else {
            closePopups()
            resetScroll()
            if (previousFocus)
                previousFocus.forceActiveFocus(Qt.PopupFocusReason)
            previousFocus = null
        }
    }
    onPageIndexChanged: {
        closePopups()
        resetScroll()
        if (open) pageTransition.restart()
    }

    function closePopups() {
        listening.stopComparison()
        advancedFilters.closePopups()
        if (profileDialog.visible) profileDialog.close()
    }

    function resetScroll() {
        panelScroll.cancelFlick()
        panelScroll.contentY = 0
    }

    function revealFocus(item) {
        let ancestor = item
        while (ancestor && ancestor !== panelScroll.contentItem)
            ancestor = ancestor.parent
        if (!ancestor || !item || presetMenuOpen || !panelScroll.interactive) return
        const top = item.mapToItem(ancestor, 0, 0).y
        const bottom = top + item.height
        const currentY = panelScroll.contentY
        if (top - 4 < currentY)
            panelScroll.contentY = Math.max(0, top - 4)
        else if (bottom + 4 > currentY + panelScroll.height)
            panelScroll.contentY = Math.min(panelScroll.contentHeight - panelScroll.height, bottom + 4 - panelScroll.height)
    }

    Connections {
        target: root.Window.window
        function onActiveFocusItemChanged() {
            if (root.open) root.revealFocus(root.Window.window.activeFocusItem)
        }
    }

    component FxAction: SpringButton {
        id: action
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: text || tooltipText
        Accessible.onPressAction: if (enabled) clicked()
        Keys.onSpacePressed: clicked()
        Keys.onReturnPressed: clicked()
        Rectangle {
            anchors.fill: parent
            visible: action.activeFocus
            radius: action.radius
            color: "transparent"
            border { width: 1; color: Theme.accent }
        }
    }

    component ToolCard: Rectangle {
        default property alias content: body.data
        Layout.fillWidth: true
        implicitHeight: body.implicitHeight + 20
        radius: 12
        color: Theme.pillBg
        border { width: 1; color: Theme.hairline }
        children: ColumnLayout {
            id: body
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
            spacing: 6
        }
    }

    component Caption: Text {
        Layout.fillWidth: true
        color: Theme.labelSecondary
        wrapMode: Text.Wrap
        font { family: Theme.fontFamily; pixelSize: 11 }
    }

    component SliderCard: ToolCard {
        id: card
        required property string label
        required property real setting
        property string unit: "×"
        property real from: 0.5
        property real to: 2
        property real step: 0.05
        property real neutral: 1
        signal changed(real value)

        RowLayout {
            Layout.fillWidth: true
            Text {
                Layout.fillWidth: true
                text: card.label
                color: Theme.labelPrimary
                font { family: Theme.fontFamily; pixelSize: 12; weight: Font.DemiBold }
            }
            Text {
                text: card.setting.toFixed(card.step === 0.5 ? 1 : 2) + card.unit
                color: Theme.labelSecondary
                font { family: Theme.fontMono; pixelSize: 11 }
            }
            FxAction {
                text: "恢复"; implicitHeight: 22; fontSize: 11; horizontalPadding: 8
                enabled: card.setting !== card.neutral
                Accessible.name: "恢复默认" + card.label
                onClicked: card.changed(card.neutral)
            }
        }
        IrisonicSlider {
            Layout.fillWidth: true
            Layout.preferredHeight: 22
            Accessible.name: card.label + (card.unit === "×" ? "（倍）" : "（dB）")
            from: card.from; to: card.to; stepSize: card.step; snapMode: IrisonicSlider.SnapAlways
            value: card.setting
            onMoved: card.changed(value)
        }
    }

    Rectangle { anchors { fill: parent; topMargin: 10; leftMargin: -4; rightMargin: -4; bottomMargin: -14 } radius: 22; color: Theme.shadowTint; opacity: Theme.dark ? 0.52 : 0.22 }
    Rectangle { anchors { fill: parent; topMargin: 3; leftMargin: -1; rightMargin: -1; bottomMargin: -4 } radius: 19; color: Theme.shadowTint; opacity: Theme.dark ? 0.42 : 0.16 }

    Rectangle {
        anchors.fill: parent
        radius: 18
        color: Theme.elevatedSurface
        border { width: 1; color: Theme.cardBorder }
        clip: true
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: wheel => wheel.accepted = true }
        Rectangle {
            anchors { top: parent.top; left: parent.left; right: parent.right; leftMargin: 18; rightMargin: 18; topMargin: 1 }
            height: 1; color: Theme.specularHighlight; opacity: Theme.dark ? 0.18 : 0.65
        }

        RowLayout {
            id: header
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
            spacing: 10
            IrisonicSegmentedControl {
                id: tabs
                Layout.fillWidth: true
                tabs: true
                Accessible.name: "音效设置页面"
                labels: ["音效", "均衡器", "播放工具"]
                currentIndex: root.pageIndex
                onActivated: index => root.pageIndex = index
            }
            FxAction {
                iconName: "close"; variant: "circle"; iconSize: 12
                implicitWidth: 30; implicitHeight: 30; horizontalPadding: 0
                tooltipText: "关闭 (Esc)"
                onClicked: root.closeRequested()
            }
        }

        Flickable {
            id: panelScroll
            anchors { left: parent.left; right: parent.right; top: header.bottom; bottom: parent.bottom; topMargin: 8; bottomMargin: 4 }
            clip: true
            contentWidth: width
            contentHeight: pages.height + 20
            flickableDirection: Flickable.VerticalFlick
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > height
            ScrollBar.vertical: IrisonicScrollBar {
                policy: panelScroll.interactive ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
                width: 10
            }

            StackLayout {
                id: pages
                anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 14; rightMargin: 18; topMargin: 6 }
                height: [listening.implicitHeight, equalizer.implicitHeight, tools.implicitHeight][currentIndex]
                currentIndex: root.pageIndex
                transform: Translate { id: pageOffset }

                ParallelAnimation {
                    id: pageTransition
                    NumberAnimation { target: pages; property: "opacity"; from: 0.68; to: 1; duration: Motion.dur(Motion.durMicroSlow); easing.type: Motion.curveMicro }
                    NumberAnimation { target: pageOffset; property: "y"; from: 4; to: 0; duration: Motion.dur(Motion.durMicroSlow); easing.type: Motion.curveMicro }
                }

                AudioFxListeningEffects { id: listening; controller: root.controller }

                ColumnLayout {
                    id: equalizer
                    spacing: 9
                    RowLayout {
                        Layout.fillWidth: true
                        IrisonicSwitch {
                            Layout.fillWidth: true
                            text: "手动均衡器"
                            enabled: root.controller !== null
                            checked: root.manualEqEnabled
                            onToggled: root.controller.enabled = checked
                        }
                        FxAction {
                            text: root.advancedOpen ? "收起高级" : "高级"
                            iconName: root.advancedOpen ? "expand" : "chevronDown"
                            variant: "ghost"; fontSize: 12; iconSize: 12; implicitHeight: 28; horizontalPadding: 8
                            active: root.advancedOpen
                            onClicked: {
                                root.advancedOpen = !root.advancedOpen
                                if (!root.advancedOpen) {
                                    advancedFilters.closePopups()
                                    root.resetScroll()
                                }
                            }
                        }
                    }
                    Caption {
                        text: root.manualEqEnabled ? "手动曲线可与听感音效叠加。" : "手动均衡器已旁路；仍可编辑曲线或选择预设。"
                    }
                    AudioFxGraphicEqualizer { Layout.fillWidth: true; controller: root.controller }
                    AudioFxAdvancedFilters {
                        id: advancedFilters
                        Layout.fillWidth: true
                        controller: root.controller
                        showAdvanced: root.advancedOpen
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        visible: root.advancedOpen
                        enabled: root.controller !== null
                        SliderCard {
                            label: "低音增强"; unit: " dB"; from: 0; to: 12; step: 0.5; neutral: 0
                            setting: root.controller ? root.controller.bassBoost : 0
                            onChanged: value => root.controller.bassBoost = value
                        }
                        SliderCard {
                            label: "声场宽度"
                            setting: root.controller ? root.controller.stereoWidth : 1
                            onChanged: value => root.controller.stereoWidth = value
                        }
                    }
                }

                ColumnLayout {
                    id: tools
                    spacing: 8
                    enabled: root.controller !== null
                    ToolCard {
                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                Layout.fillWidth: true
                                text: "音量平衡"; color: Theme.labelPrimary
                                font { family: Theme.fontFamily; pixelSize: 12; weight: Font.DemiBold }
                            }
                            IrisonicSegmentedControl {
                                Accessible.name: "音量平衡"
                                labels: ["关闭", "曲目", "专辑"]
                                currentIndex: root.controller ? root.controller.loudnessMode : 0
                                onActivated: index => root.controller.loudnessMode = index
                            }
                        }
                        Caption { text: "优先使用 ReplayGain 标签；缺少标签时，可测量完整本地或已下载文件。" }
                    }
                    ToolCard {
                        IrisonicSwitch {
                            Layout.fillWidth: true
                            text: "夜间压缩"
                            checked: root.controller !== null && root.controller.nightCompressionEnabled
                            Accessible.description: "缩小一首歌内轻声和响声的差距"
                            onToggled: root.controller.nightCompressionEnabled = checked
                        }
                        Caption { text: "缩小一首歌内轻声和响声的差距。" }
                    }
                    ToolCard {
                        RowLayout {
                            Layout.fillWidth: true
                            IrisonicSwitch {
                                Layout.fillWidth: true
                                text: "耳机补偿 (AutoEq)"
                                checked: root.controller !== null && root.controller.headphoneCompensationEnabled
                                onToggled: root.controller.headphoneCompensationEnabled = checked
                            }
                            AudioFxPillButton {
                                text: "导入…"
                                Accessible.name: "导入 AutoEq 配置"
                                onClicked: profileDialog.open()
                            }
                        }
                        Caption { text: (root.controller ? root.controller.headphoneFilterCount : 0) + " 个补偿滤波器 · 导入不会自动启用补偿" }
                        Caption {
                            visible: text.length > 0
                            text: root.autoEqFeedback
                            textFormat: Text.PlainText
                            color: root.autoEqFailed ? Theme.danger : Theme.success
                        }
                    }
                    SliderCard {
                        label: "播放倍速"
                        setting: root.controller ? root.controller.playbackSpeed : 1
                        onChanged: value => root.controller.playbackSpeed = value
                    }
                }
            }
        }
    }

    FileDialog {
        id: profileDialog
        title: "选择本地 AutoEq 参数均衡配置"
        fileMode: FileDialog.OpenFile
        nameFilters: ["AutoEq 配置 (*.txt)", "所有文件 (*)"]
        onAccepted: {
            const error = root.controller.importAutoEqProfile(selectedFile)
            root.autoEqFailed = error.length > 0
            root.autoEqFeedback = root.autoEqFailed ? "导入失败：" + error : "已导入 AutoEq 配置"
        }
    }
}
