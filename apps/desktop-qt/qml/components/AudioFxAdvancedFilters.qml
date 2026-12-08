import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import QtQuick.Layouts
import Irisonic

ColumnLayout {
    id: root

    required property var controller
    property bool showAdvanced: false
    readonly property bool popupOpen: presetSelect.menuOpen || bandSelect.menuOpen
        || typeSelect.menuOpen || portableDialog.visible
    readonly property var presets: controller ? controller.presets : []
    readonly property var bands: controller ? controller.parametricBands : []
    readonly property int maxBands: 20
    property int selectedIndex: 0
    readonly property int bandIndex: Math.min(selectedIndex, bands.length - 1)
    readonly property var activeBand: bandIndex < 0 ? null : bands[bandIndex]
    property string portableFeedback: ""
    property bool portableFailed: false

    spacing: 8
    enabled: controller !== null

    function closePopups() {
        presetSelect.closeMenu()
        bandSelect.closeMenu()
        typeSelect.closeMenu()
        if (portableDialog.visible)
            portableDialog.close()
    }

    function resetEq() {
        controller.applyPreset("flat")
        controller.preampDb = 0
        controller.parametricEnabled = false
        controller.parametricBands = []
        controller.bassBoost = 0
        controller.stereoWidth = 1
        selectedIndex = 0
        portableFeedback = ""
    }

    function copyBands() {
        const copy = []
        for (let i = 0; i < bands.length; ++i) {
            const band = bands[i]
            copy.push({type: band.type, enabled: band.enabled, frequency_hz: band.frequency_hz,
                       gain_db: band.gain_db, q: band.q})
        }
        return copy
    }

    function addBand() {
        const next = copyBands()
        next.push({type: "peak", enabled: true, frequency_hz: 1000, gain_db: 0, q: 1})
        controller.parametricBands = next
        selectedIndex = next.length - 1
    }

    function editBand(key, value) {
        const next = copyBands()
        next[bandIndex][key] = value
        controller.parametricBands = next
    }

    function removeBand() {
        const next = copyBands()
        const removedIndex = bandIndex
        next.splice(removedIndex, 1)
        controller.parametricBands = next
        selectedIndex = Math.max(0, Math.min(removedIndex, next.length - 1))
    }

    component SectionCard: Rectangle {
        default property alias content: body.data
        Layout.fillWidth: true
        implicitHeight: body.implicitHeight + 16
        radius: 12
        color: Theme.dark ? "#16FFFFFF" : "#08000000"
        border { width: 1; color: Theme.hairline }
        children: ColumnLayout {
            id: body
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 8 }
            spacing: 6
        }
    }

    component SectionTitle: Text {
        Layout.fillWidth: true
        color: Theme.labelPrimary
        font { family: Theme.fontFamily; pixelSize: 12; weight: Font.DemiBold }
    }

    component Caption: Text {
        color: Theme.labelSecondary
        font { family: Theme.fontFamily; pixelSize: 11 }
    }

    component PickerRow: GridLayout {
        Layout.fillWidth: true
        columns: width >= 300 ? 2 : 1
        columnSpacing: 8
        rowSpacing: 6
    }

    component FxPicker: AudioFxPillButton {
        id: trigger

        required property var choices
        required property int currentIndex
        property string emptyText: ""
        readonly property string displayText: choices[currentIndex]?.label ?? emptyText
        readonly property bool menuOpen: choiceMenu.visible
        signal activated(int index)

        Layout.fillWidth: true
        Layout.minimumWidth: 80
        Layout.preferredWidth: 128
        active: menuOpen
        Accessible.description: displayText

        function closeMenu() {
            choiceMenu.returnFocus = false
            choiceMenu.close()
        }
        onClicked: {
            if (choiceMenu.visible) {
                choiceMenu.close()
            } else if (choices.length > 0) {
                forceActiveFocus(Qt.PopupFocusReason)
                choiceMenu.returnFocus = true
                choiceMenu.open()
            }
        }
        Keys.onDownPressed: if (!menuOpen) clicked()

        Image {
            id: chevron
            anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
            width: 14; height: 14
            source: trigger.buildSvgUri(trigger.menuOpen ? "expand" : "chevronDown", trigger.resolvedFg)
        }
        Text {
            anchors { left: parent.left; leftMargin: 12; right: chevron.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
            text: trigger.displayText
            color: trigger.resolvedFg
            textFormat: Text.PlainText
            elide: Text.ElideRight
            font { family: Theme.fontFamily; pixelSize: trigger.fontSize; weight: trigger.fontWeight }
            Accessible.ignored: true
        }

        Menu {
            id: choiceMenu
            property bool returnFocus: false
            popupType: Popup.Item
            focus: true
            y: trigger.height + 4
            margins: 6
            padding: 5
            width: Math.min(Math.max(trigger.width, 160), trigger.Window.window ? trigger.Window.window.width - 12 : 160)
            height: Math.min(count * 32 + 2 * padding, 234,
                             trigger.Window.window ? trigger.Window.window.height - 12 : 234)
            onOpened: {
                currentIndex = Math.max(0, trigger.currentIndex)
                itemAt(currentIndex)?.forceActiveFocus(Qt.PopupFocusReason)
            }
            onClosed: if (returnFocus && trigger.enabled && trigger.visible)
                trigger.forceActiveFocus(Qt.PopupFocusReason)
            background: Rectangle {
                radius: 10
                color: Theme.elevatedSurface
                border { width: 1; color: Theme.cardBorder }
            }
            Instantiator {
                model: trigger.choices
                delegate: IrisonicMenuItem {
                    id: option
                    required property int index
                    required property var modelData
                    readonly property bool selected: index === trigger.currentIndex
                    text: modelData.label
                    Accessible.checkable: true
                    Accessible.checked: selected
                    indicator: Text {
                        anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        visible: option.selected
                        text: "✓"
                        color: option.highlighted ? Theme.accentPillText : Theme.accent
                        Accessible.ignored: true
                    }
                    rightPadding: 24
                    onTriggered: trigger.activated(index)
                }
                onObjectAdded: (index, item) => choiceMenu.insertItem(index, item)
                onObjectRemoved: (index, item) => choiceMenu.removeItem(item)
            }
        }
    }

    component StepIndicator: Rectangle {
        id: stepIndicator
        required property string label
        required property bool pressed
        implicitWidth: 40
        implicitHeight: 40
        radius: Theme.radiusControl - 2
        color: pressed ? Theme.accentSoft : Theme.pillBg
        Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durMicro) } }

        Text {
            anchors.centerIn: parent
            text: stepIndicator.label
            color: !stepIndicator.enabled ? Theme.labelTertiary
                : stepIndicator.pressed ? Theme.accent : Theme.labelPrimary
            font { family: Theme.fontFamily; pixelSize: 16 }
        }
    }

    component BandNumber: SpinBox {
        id: numberBox
        required property string field
        required property real lowerLimit
        required property real upperLimit
        required property real fallbackValue
        readonly property int factor: 100
        Layout.fillWidth: true
        editable: true
        wheelEnabled: false
        from: Math.round(lowerLimit * factor)
        to: Math.round(upperLimit * factor)
        value: Math.round((root.activeBand ? root.activeBand[field] : fallbackValue) * factor)
        font { family: Theme.fontMono; pixelSize: 11 }
        contentItem: TextInput {
            text: numberBox.displayText
            clip: width < implicitWidth
            padding: 6
            font: numberBox.font
            color: Theme.labelPrimary
            selectionColor: Theme.accent
            selectedTextColor: Theme.accentPillText
            horizontalAlignment: TextInput.AlignHCenter
            verticalAlignment: TextInput.AlignVCenter
            readOnly: !numberBox.editable
            validator: numberBox.validator
            inputMethodHints: numberBox.inputMethodHints
        }
        up.indicator: StepIndicator {
            x: numberBox.mirrored ? 0 : numberBox.width - width
            height: numberBox.height
            label: "+"
            pressed: numberBox.up.pressed
        }
        down.indicator: StepIndicator {
            x: numberBox.mirrored ? numberBox.width - width : 0
            height: numberBox.height
            label: "−"
            pressed: numberBox.down.pressed
        }
        background: Rectangle {
            implicitWidth: 140
            radius: Theme.radiusControl
            color: numberBox.enabled ? Theme.inputSurface : Theme.pillBg
            border.color: numberBox.activeFocus ? Theme.accent : Theme.inputBorder
            Behavior on border.color { ColorAnimation { duration: Motion.dur(Motion.durMicro) } }
        }
        validator: DoubleValidator {
            locale: numberBox.locale.name
            notation: DoubleValidator.StandardNotation
            bottom: numberBox.lowerLimit
            top: numberBox.upperLimit
            decimals: 2
        }
        textFromValue: (v, locale) => Number(v / factor).toLocaleString(locale, 'f', 2)
        valueFromText: (text, locale) => Math.round(Number.fromLocaleString(locale, text) * factor)
        onValueModified: root.editBand(field, value / factor)
    }

    SectionCard {
        visible: root.showAdvanced
        RowLayout {
            Layout.fillWidth: true
            SectionTitle { text: "参数均衡器" }
            Caption { text: root.bands.length + " / " + root.maxBands + " 个频段" }
            IrisonicSwitch {
                text: "启用"
                Accessible.name: "启用参数均衡器"
                enabled: root.controller !== null && root.controller.enabled
                checked: root.controller !== null && root.controller.parametricEnabled
                onToggled: root.controller.parametricEnabled = checked
            }
        }

        PickerRow {
            FxPicker {
                id: bandSelect
                Accessible.name: "选择要编辑的参数均衡频段"
                enabled: root.activeBand !== null
                choices: Array.from(root.bands, (band, i) => ({label: (i + 1) + " · "
                    + Number(band.frequency_hz).toLocaleString(Qt.locale(), 'f', 0) + " Hz"
                    + (band.enabled ? "" : "（已关闭）")}))
                currentIndex: root.bandIndex
                emptyText: "尚未添加频段"
                onActivated: index => root.selectedIndex = index
            }
            RowLayout {
                spacing: 6
                AudioFxPillButton {
                    text: "添加频段"
                    enabled: root.bands.length < root.maxBands
                    onClicked: root.addBand()
                }
                AudioFxPillButton {
                    text: "删除"
                    enabled: root.activeBand !== null
                    tooltipText: "删除当前频段"
                    onClicked: root.removeBand()
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            visible: root.activeBand !== null
            IrisonicSwitch {
                text: "启用此频段"
                checked: root.activeBand !== null && root.activeBand.enabled
                onToggled: root.editBand("enabled", checked)
            }
            FxPicker {
                id: typeSelect
                Accessible.name: "滤波器类型"
                choices: [{label: "峰值", value: "peak"}, {label: "低架", value: "low_shelf"},
                          {label: "高架", value: "high_shelf"}]
                currentIndex: choices.findIndex(choice => choice.value === root.activeBand?.type)
                onActivated: index => root.editBand("type", choices[index].value)
            }
        }

        GridLayout {
            Layout.fillWidth: true
            visible: root.activeBand !== null
            columns: 3
            columnSpacing: 8; rowSpacing: 2
            Caption { text: "频率 (Hz)" }
            Caption { text: "增益 (dB)" }
            Caption { text: "Q 值" }
            BandNumber {
                Accessible.name: "频率（Hz）"
                field: "frequency_hz"; lowerLimit: 10; upperLimit: 24000; fallbackValue: 1000
                stepSize: 1000
            }
            BandNumber {
                Accessible.name: "增益（dB）"
                field: "gain_db"; lowerLimit: -12; upperLimit: 12; fallbackValue: 0
                stepSize: 50
            }
            BandNumber {
                Accessible.name: "Q 值"
                field: "q"; lowerLimit: 0.1; upperLimit: 20; fallbackValue: 1
                stepSize: 10
            }
        }
    }

    SectionCard {
        SectionTitle { text: "均衡器预设" }
        PickerRow {
            FxPicker {
                id: presetSelect
                Accessible.name: "均衡器预设"
                choices: Array.from(root.presets, preset => ({label: preset.name, value: preset.id}))
                currentIndex: choices.findIndex(choice => choice.value === root.controller?.presetId)
                emptyText: "自定义"
                onActivated: index => root.controller.applyPreset(choices[index].value)
            }
            RowLayout {
                spacing: 6
                AudioFxPillButton {
                    text: "导入…"
                    Accessible.name: "导入均衡器 JSON"
                    onClicked: portableDialog.choose(false)
                }
                AudioFxPillButton {
                    text: "导出…"
                    Accessible.name: "导出均衡器 JSON"
                    onClicked: portableDialog.choose(true)
                }
                AudioFxPillButton {
                    text: "重置"
                    tooltipText: "仅重置手动均衡器的设置"
                    Accessible.description: tooltipText
                    onClicked: root.resetEq()
                }
            }
        }
        Caption {
            Layout.fillWidth: true
            text: "JSON 可在 Android 与 Windows 间交换前置增益、十段均衡和参数均衡。"
            wrapMode: Text.Wrap
        }
        Caption {
            Layout.fillWidth: true
            visible: text.length > 0
            text: root.portableFeedback
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            color: root.portableFailed ? Theme.danger : Theme.success
        }
    }

    FileDialog {
        id: portableDialog
        title: fileMode === FileDialog.SaveFile ? "导出均衡器预设" : "导入均衡器预设"
        nameFilters: ["均衡器预设 (*.json)"]
        defaultSuffix: "json"
        function choose(save) {
            root.portableFeedback = ""
            fileMode = save ? FileDialog.SaveFile : FileDialog.OpenFile
            open()
        }
        onAccepted: {
            const save = fileMode === FileDialog.SaveFile
            const error = save ? root.controller.exportPortableEqPreset(selectedFile, "我的均衡器预设")
                               : root.controller.importPortableEqPreset(selectedFile)
            root.portableFailed = error.length > 0
            const operation = save ? "导出" : "导入"
            root.portableFeedback = root.portableFailed ? operation + "失败：" + error : "已" + operation + "均衡器预设"
        }
    }

}
