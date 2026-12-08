import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import QtQuick.Layouts
import Irisonic

Item {
    id: root

    signal closeRequested()
    signal openAccountRequested()
    property DesktopLyricsWindow desktopLyricsWindow: null
    property int windowCloseAction: 0
    signal windowCloseActionRequested(int action)

    enum Tab { Sources, Appearance, Storage, About }

    readonly property bool hasCtrl: typeof appController !== "undefined" && appController !== null
    readonly property bool hasCap: typeof renderCapability !== "undefined" && renderCapability !== null
    readonly property bool hasLib: typeof libraryStore !== "undefined" && libraryStore !== null
    readonly property bool sourceReady: hasCtrl && appController.userSourceInitialized

    readonly property color trackSurface: Theme.dark ? "#18181A" : Theme.tertiarySurface
    readonly property color thumbSurface: Theme.dark ? Theme.tertiarySurface : Theme.elevatedSurface

    FileDialog {
        id: localScriptDialog
        title: "选择自定义音源脚本 (.js)"
        fileMode: FileDialog.OpenFile
        nameFilters: ["JavaScript 音源脚本 (*.js)", "所有文件 (*)"]
        onAccepted: if (root.hasCtrl) appController.importLocalScript(selectedFile.toString())
    }

    function formatVersion(v) {
        var s = String(v || "").trim()
        if (s.length === 0) return ""
        return /^[vV]/.test(s) ? s : ("v" + s)
    }

    function submitOnlineUrl() {
        var trimmed = urlField.text.trim()
        if (trimmed.length === 0 || !root.hasCtrl || appController.scriptImporting)
            return
        appController.importOnlineScript(trimmed)
        urlField.text = ""
    }

    component Hairline: Rectangle {
        Layout.fillWidth: true; Layout.leftMargin: 18; Layout.rightMargin: 18; Layout.preferredHeight: 1; color: Theme.hairline
    }

    component SectionHeader: RowLayout {
        property string title: ""; property string trailing: ""
        Layout.fillWidth: true; Layout.topMargin: 6; Layout.leftMargin: 6; Layout.rightMargin: 6
        Text { Layout.fillWidth: true; text: parent.title; color: Theme.labelSecondary; font { family: Theme.fontFamily; pixelSize: 12; weight: Font.DemiBold } }
        Text { visible: parent.trailing.length > 0; text: parent.trailing; color: Theme.labelTertiary; font { family: Theme.fontFamily; pixelSize: 12 } }
    }

    component MetaBadge: Rectangle {
        property string text: ""; property color bgColor: Theme.pillBg; property color fgColor: Theme.labelSecondary; property bool mono: false
        implicitWidth: badgeText.implicitWidth + 12; implicitHeight: 20; radius: Theme.radiusPill; color: bgColor
        Text { id: badgeText; anchors.centerIn: parent; text: parent.text; color: parent.fgColor; font { family: parent.mono ? Theme.fontMono : Theme.fontFamily; pixelSize: 11; weight: Font.DemiBold } }
    }

    component RowHeading: ColumnLayout {
        property string title: ""; property string subtitle: ""
        Layout.fillWidth: true; spacing: 3
        Text { text: parent.title; color: Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: Theme.sizeBody; weight: Font.DemiBold } }
        Text { visible: parent.subtitle.length > 0; Layout.fillWidth: true; wrapMode: Text.Wrap; text: parent.subtitle; color: Theme.labelSecondary; font { family: Theme.fontFamily; pixelSize: 12 } }
    }

    component GroupCard: Rectangle {
        default property alias content: innerCol.data
        Layout.fillWidth: true; implicitHeight: innerCol.implicitHeight; radius: Theme.radiusCard; clip: true
        color: Theme.dark ? Theme.cardSurface : Theme.secondarySurface; border { width: 1; color: Theme.hairline }
        ColumnLayout { id: innerCol; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; spacing: 0 }
    }

    ColumnLayout {
        id: header
        anchors { top: parent.top; left: parent.left; right: parent.right; margins: 24 }
        spacing: 14

        RowLayout {
            Layout.fillWidth: true
            spacing: 12
            Text {
                Layout.fillWidth: true
                text: "Irisonic 设置"
                color: Theme.labelPrimary
                font { family: Theme.fontFamily; pixelSize: 22; weight: Font.Bold }
            }
            SpringButton {
                iconName: "close"; iconSize: 12; variant: "circle"
                implicitWidth: 32; implicitHeight: 32
                tooltipText: "关闭设置"
                onClicked: root.closeRequested()
            }
        }

        TabBar {
            id: settingsTabs
            Layout.fillWidth: true
            padding: 4; spacing: 4
            background: Rectangle {
                radius: Theme.radiusControl
                color: Theme.inputSurface
                border.color: Theme.hairline
            }
            onCurrentIndexChanged: flick.contentY = 0

            Repeater {
                model: ["音源", "外观", "存储", "关于"]
                TabButton {
                    id: settingsTab
                    required property string modelData
                    text: modelData
                    implicitHeight: 36
                    hoverEnabled: true
                    font { family: Theme.fontFamily; pixelSize: 13; weight: checked ? Font.DemiBold : Font.Medium }
                    background: Rectangle {
                        radius: 8
                        color: settingsTab.checked ? Theme.accentSoft : (settingsTab.hovered ? Theme.rowHover : "transparent")
                        border.width: settingsTab.visualFocus || settingsTab.checked ? 1 : 0
                        border.color: settingsTab.visualFocus ? Theme.accent : Theme.accentBorder
                    }
                    contentItem: Text {
                        text: settingsTab.text
                        font: settingsTab.font
                        color: settingsTab.checked ? Theme.accent : Theme.labelSecondary
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                }
            }
        }
    }

    Rectangle {
        id: feedback
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 24; bottomMargin: 16 }
        height: visible ? feedbackText.implicitHeight + 16 : 0
        visible: root.hasCtrl && appController.statusBanner.length > 0
        radius: Theme.radiusControl
        color: visible && appController.statusIsError ? Theme.dangerSoft : Theme.accentSoft

        Text {
            id: feedbackText
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 12 }
            text: root.hasCtrl ? appController.statusBanner : ""
            textFormat: Text.PlainText
            color: Theme.labelPrimary
            wrapMode: Text.Wrap
            maximumLineCount: 2; elide: Text.ElideRight
            font { family: Theme.fontFamily; pixelSize: 12 }
        }
    }

    Flickable {
        id: flick
        anchors { top: header.bottom; topMargin: 10; left: parent.left; right: parent.right; bottom: feedback.top; bottomMargin: feedback.visible ? 8 : 0 }
        clip: true
        contentWidth: width
        contentHeight: mainColumn.implicitHeight + 16
        boundsBehavior: Flickable.StopAtBounds

        ScrollBar.vertical: IrisonicScrollBar {}

        ColumnLayout {
            id: mainColumn
            anchors { top: parent.top; horizontalCenter: parent.horizontalCenter; topMargin: 4 }
            width: flick.width - 48
            spacing: 12

            SectionHeader { title: "云端音源"; visible: settingsTabs.currentIndex === SourcesSettingsPage.Sources }

            CloudSourcesSection {
                Layout.fillWidth: true
                visible: settingsTabs.currentIndex === SourcesSettingsPage.Sources
                onOpenAccountRequested: root.openAccountRequested()
            }

            SectionHeader { title: "自定义音源"; visible: settingsTabs.currentIndex === SourcesSettingsPage.Sources }

            GroupCard {
                visible: settingsTabs.currentIndex === SourcesSettingsPage.Sources
                // Status Row
                RowLayout {
                    Layout.fillWidth: true; Layout.margins: 18; spacing: 14

                    Rectangle {
                        Layout.preferredWidth: 38; Layout.preferredHeight: 38; radius: 10
                        color: root.sourceReady ? Theme.successSoft : Theme.warningSoft
                        Rectangle { anchors.centerIn: parent; width: 10; height: 10; radius: 5; color: root.sourceReady ? Theme.success : Theme.warning }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 4
                        RowLayout {
                            spacing: 8
                            Text {
                                Layout.maximumWidth: 380; elide: Text.ElideRight
                                text: (root.hasCtrl && appController.activeScriptName.length > 0) ? appController.activeScriptName : "未启用自定义音源"
                                color: Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: Theme.sizeHeadline; weight: Font.Bold }
                            }
                            MetaBadge {
                                text: root.sourceReady ? "运行正常" : "待启用"
                                bgColor: root.sourceReady ? Theme.successSoft : Theme.warningSoft
                                fgColor: root.sourceReady ? Theme.success : Theme.warning
                            }
                        }
                        Text {
                            Layout.fillWidth: true; wrapMode: Text.Wrap
                            text: root.hasCtrl ? appController.userSourceStatusText : "请导入本地或在线 .js 音源脚本"
                            color: Theme.labelSecondary; font { family: Theme.fontFamily; pixelSize: 12 }
                        }
                    }

                    SpringButton {
                        visible: root.hasCtrl && appController.activeScriptId.length > 0
                        text: "停用脚本"; variant: "danger"; radius: Theme.radiusPill
                        implicitHeight: 32; horizontalPadding: 14; fontSize: 12
                        onClicked: appController.unloadScript()
                    }
                }

                Hairline {}

                // Row A: Local .js Import
                RowLayout {
                    Layout.fillWidth: true; Layout.leftMargin: 18; Layout.rightMargin: 18
                    Layout.topMargin: 14; Layout.bottomMargin: 14; spacing: 14

                    RowHeading { title: "从本地导入 .js 音源脚本"; subtitle: "选择本地洛雪音乐 (LX Music) 兼容的 .js 音源文件并立即启用" }

                    SpringButton {
                        text: "选择文件..."; iconName: "upload"; iconSize: 14
                        variant: "primary"; radius: Theme.radiusPill
                        implicitHeight: 34; horizontalPadding: 16; fontSize: 13
                        onClicked: localScriptDialog.open()
                    }
                }

                Hairline {}

                // Row B: Online URL Import
                ColumnLayout {
                    Layout.fillWidth: true; Layout.leftMargin: 18; Layout.rightMargin: 18
                    Layout.topMargin: 14; Layout.bottomMargin: 16; spacing: 10

                    RowHeading { title: "从在线 URL 导入 .js 脚本"; subtitle: "输入脚本直链地址，下载并校验完成后自动加入音源列表" }

                    RowLayout {
                        Layout.fillWidth: true; spacing: 10

                        Rectangle {
                            Layout.fillWidth: true; Layout.preferredHeight: 38; radius: Theme.radiusControl
                            color: Theme.contentBg
                            border { width: urlField.activeFocus ? 1.5 : 1; color: urlField.activeFocus ? Theme.accent : Theme.inputBorder }

                            TextField {
                                id: urlField
                                anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                                placeholderText: "https://.../source.js"
                                placeholderTextColor: Theme.labelTertiary
                                color: Theme.labelPrimary; selectionColor: Theme.accent; selectedTextColor: "#FFFFFF"
                                font { family: Theme.fontFamily; pixelSize: 13 }
                                verticalAlignment: TextInput.AlignVCenter
                                background: Item {}
                                onAccepted: root.submitOnlineUrl()
                            }
                        }

                        SpringButton {
                            text: (root.hasCtrl && appController.scriptImporting) ? "导入中..." : "下载并启用"
                            iconName: "globe"; iconSize: 14; variant: "primary"; radius: Theme.radiusPill
                            loading: root.hasCtrl && appController.scriptImporting
                            enabled: !(root.hasCtrl && appController.scriptImporting) && urlField.text.trim().length > 0
                            implicitHeight: 38; horizontalPadding: 16; fontSize: 13
                            onClicked: root.submitOnlineUrl()
                        }
                    }
                }
            }

            SectionHeader {
                title: "已导入的音源脚本"
                trailing: (root.hasCtrl ? appController.userScripts.length : 0) + " 个脚本"
                visible: settingsTabs.currentIndex === SourcesSettingsPage.Sources
            }

            GroupCard {
                visible: settingsTabs.currentIndex === SourcesSettingsPage.Sources
                Text {
                    visible: !root.hasCtrl || appController.userScripts.length === 0
                    Layout.fillWidth: true; Layout.margins: 18; wrapMode: Text.Wrap
                    text: "暂无已导入脚本。可通过上方“选择文件...”或在线 URL 添加洛雪兼容自定义音源。"
                    color: Theme.labelSecondary; font { family: Theme.fontFamily; pixelSize: 13 }
                }

                Repeater {
                    model: root.hasCtrl ? appController.userScripts : []
                    delegate: ColumnLayout {
                        id: scriptItem
                        required property var modelData
                        required property int index
                        readonly property bool isActive: Boolean(modelData.active) || (root.hasCtrl && modelData.id === appController.activeScriptId)
                        readonly property bool isOnline: Boolean(modelData.isOnline) || modelData.origin === "online" || (modelData.sourceUrl || "").length > 0
                        readonly property string versionLabel: root.formatVersion(modelData.version)
                        readonly property string originText: (modelData.origin && modelData.origin.length > 0)
                            ? (modelData.origin === "online" ? "在线" : (modelData.origin === "local" ? "本地" : modelData.origin))
                            : (isOnline ? "在线" : "本地")

                        Layout.fillWidth: true; spacing: 0
                        Hairline { visible: scriptItem.index > 0 }

                        Rectangle {
                            Layout.fillWidth: true; implicitHeight: scriptRow.implicitHeight + 24
                            color: rowHover.hovered ? Theme.rowHover : "transparent"
                            Behavior on color { ColorAnimation { duration: 120 } }
                            HoverHandler { id: rowHover }

                            RowLayout {
                                id: scriptRow
                                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 18; rightMargin: 18 }
                                spacing: 12

                                Rectangle { Layout.preferredWidth: 8; Layout.preferredHeight: 8; radius: 4; color: scriptItem.isActive ? Theme.success : (Theme.dark ? "#3A3A3E" : "#C7C7CC") }

                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 4
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 6
                                        Text {
                                            Layout.maximumWidth: 280; elide: Text.ElideRight; text: scriptItem.modelData.name || "未命名音源脚本"
                                            color: Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: Theme.sizeBody; weight: Font.DemiBold }
                                        }
                                        MetaBadge { visible: scriptItem.versionLabel.length > 0; text: scriptItem.versionLabel; mono: true }
                                        MetaBadge { text: scriptItem.originText; bgColor: scriptItem.isOnline ? Theme.infoSoft : Theme.pillBg; fgColor: scriptItem.isOnline ? Theme.info : Theme.labelSecondary }
                                        MetaBadge { visible: (scriptItem.modelData.author || "").length > 0; text: scriptItem.modelData.author || "" }
                                    }
                                    Text {
                                        Layout.fillWidth: true; elide: Text.ElideRight; color: Theme.labelSecondary; font { family: Theme.fontFamily; pixelSize: 12 }
                                        text: {
                                            var parts = []
                                            if (scriptItem.modelData.description) parts.push(scriptItem.modelData.description)
                                            if (scriptItem.modelData.sourceUrl) parts.push(scriptItem.modelData.sourceUrl)
                                            return parts.length > 0 ? parts.join(" · ") : "本地导入音源脚本"
                                        }
                                    }
                                }

                                Rectangle {
                                    Layout.preferredWidth: 32; Layout.preferredHeight: 32; radius: 16
                                    color: scriptItem.isActive && !toggleScriptBtn.hovered ? Theme.successSoft : "transparent"
                                    border.width: scriptItem.isActive && !toggleScriptBtn.hovered ? 1 : 0
                                    border.color: Theme.success

                                    SpringButton {
                                        id: toggleScriptBtn
                                        anchors.fill: parent
                                        variant: scriptItem.isActive ? "ghost" : "circle"
                                        radius: 16
                                        iconName: scriptItem.isActive ? "check" : "power"
                                        iconSize: 15; implicitWidth: 32; implicitHeight: 32; horizontalPadding: 0
                                        iconColor: scriptItem.isActive
                                            ? (toggleScriptBtn.hovered ? Theme.danger : Theme.success)
                                            : (toggleScriptBtn.hovered ? Theme.accent : Theme.labelSecondary)
                                        hoverBgOverride: scriptItem.isActive ? Theme.dangerSoft : Theme.accentSoft
                                        tooltipText: scriptItem.isActive ? "当前已启用（点击停用）" : "启用该音源脚本"
                                        onClicked: if (root.hasCtrl) scriptItem.isActive ? appController.unloadScript() : appController.activateScript(scriptItem.modelData.id)
                                    }
                                }

                                SpringButton {
                                    iconName: "trash"; iconSize: 14; variant: "danger"
                                    implicitWidth: 32; implicitHeight: 32; horizontalPadding: 0; radius: 16
                                    tooltipText: "删除脚本"
                                    onClicked: if (root.hasCtrl) appController.deleteScript(scriptItem.modelData.id)
                                }
                            }
                        }
                    }
                }
            }

            SectionHeader { title: "主题与渲染"; visible: settingsTabs.currentIndex === SourcesSettingsPage.Appearance }

            GroupCard {
                visible: settingsTabs.currentIndex === SourcesSettingsPage.Appearance
                RowLayout {
                    Layout.fillWidth: true; Layout.leftMargin: 18; Layout.rightMargin: 18
                    Layout.topMargin: 14; Layout.bottomMargin: 14; spacing: 14

                    RowHeading { title: "外观主题"; subtitle: "即时切换 Irisonic 的浅色或深色主题" }

                    Rectangle {
                        implicitWidth: themeSegRow.implicitWidth + 6; implicitHeight: 36; radius: Theme.radiusPill
                        color: root.trackSurface; border { width: 1; color: Theme.hairline }

                        RowLayout {
                            id: themeSegRow; anchors.fill: parent; anchors.margins: 3; spacing: 2
                            Repeater {
                                model: [
                                    { dark: false, label: "浅色", icon: "sun" },
                                    { dark: true,  label: "深色", icon: "moon" }
                                ]
                                delegate: Rectangle {
                                    id: themeSeg
                                    required property var modelData
                                    readonly property bool selected: Theme.dark === modelData.dark
                                    implicitWidth: themeSegBtn.implicitWidth; Layout.fillHeight: true; radius: Theme.radiusPill
                                    color: selected ? root.thumbSurface : "transparent"
                                    border { width: selected ? 1 : 0; color: Theme.hairline }
                                    Behavior on color { ColorAnimation { duration: 150 } }

                                    SpringButton {
                                        id: themeSegBtn; anchors.fill: parent
                                        text: themeSeg.modelData.label; iconName: themeSeg.modelData.icon; iconSize: 14
                                        variant: "ghost"; radius: Theme.radiusPill; horizontalPadding: 12; fontSize: 12
                                        fontWeight: themeSeg.selected ? Font.DemiBold : Font.Medium
                                        customTextColor: themeSeg.selected ? Theme.labelPrimary : Theme.labelSecondary
                                        customIconColor: themeSeg.selected ? Theme.accent : Theme.labelSecondary
                                        hoverBgOverride: themeSeg.selected ? "transparent" : Theme.rowHover
                                        onClicked: if (root.hasCtrl) appController.darkMode = themeSeg.modelData.dark
                                    }
                                }
                            }
                        }
                    }
                }

                Hairline {}

                // Row B: Render Mode & Hardware Acceleration
                ColumnLayout {
                    Layout.fillWidth: true; Layout.leftMargin: 18; Layout.rightMargin: 18
                    Layout.topMargin: 14; Layout.bottomMargin: 16; spacing: 12

                    RowLayout {
                        Layout.fillWidth: true; spacing: 10
                        RowHeading {
                            title: "渲染模式与硬件加速"
                            subtitle: (root.hasCap ? renderCapability.detectedAdapter : "未知适配器") + " · "
                                + ((root.hasCap && renderCapability.hardwareGpuAvailable) ? "硬件 GPU 加速可用" : "软件/虚拟适配器，自动模式默认流畅分层")
                        }
                        RowLayout {
                            spacing: 6
                            MetaBadge { text: root.hasCap ? renderCapability.activeTierLabel : "流畅分层"; bgColor: Theme.accentSoft; fgColor: Theme.accent }
                            MetaBadge { text: (root.hasCap ? renderCapability.currentFps : 0) + " FPS"; bgColor: Theme.infoSoft; fgColor: Theme.info; mono: true }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true; implicitHeight: 36; radius: Theme.radiusControl
                        color: root.trackSurface; border { width: 1; color: Theme.hairline }

                        RowLayout {
                            anchors.fill: parent; anchors.margins: 3; spacing: 3
                            Repeater {
                                model: [
                                    { id: "auto",   label: "自动" },
                                    { id: "glass",  label: "GPU 液态玻璃" },
                                    { id: "smooth", label: "流畅分层" }
                                ]
                                delegate: Rectangle {
                                    id: modeSeg
                                    required property var modelData
                                    readonly property bool selected: root.hasCap && renderCapability.renderMode === modelData.id
                                    Layout.fillWidth: true; Layout.fillHeight: true; radius: 7
                                    color: selected ? root.thumbSurface : (modeMouse.containsMouse ? Theme.rowHover : "transparent")
                                    border { width: selected ? 1 : 0; color: Theme.hairline }
                                    scale: modeMouse.pressed ? 0.98 : 1.0
                                    Behavior on color { ColorAnimation { duration: 150 } }
                                    Behavior on scale { SpringAnimation { spring: 5.0; damping: 0.5 } }

                                    Text {
                                        anchors.centerIn: parent; text: modeSeg.modelData.label
                                        color: modeSeg.selected ? Theme.labelPrimary : Theme.labelSecondary
                                        font { family: Theme.fontFamily; pixelSize: 13; weight: modeSeg.selected ? Font.DemiBold : Font.Normal }
                                    }
                                    MouseArea {
                                        id: modeMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: if (root.hasCap) renderCapability.renderMode = modeSeg.modelData.id
                                    }
                                }
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.labelTertiary
                        font { family: Theme.fontFamily; pixelSize: 12 }
                        text: {
                            var mode = root.hasCap ? renderCapability.renderMode : "auto"
                            if (mode === "glass") return "强制启用实时背板高斯模糊与折射高光，适合具备硬件 GPU 加速的环境。"
                            if (mode === "smooth") return "采用零着色器微渐变分层表面，确保 60+ FPS 稳定流畅与更低功耗。"
                            return "根据显卡能力自动选择最佳渲染档位：支持硬件加速时启用液态玻璃，否则切换流畅分层。"
                        }
                    }
                }
            }

            SectionHeader { title: "窗口行为"; visible: settingsTabs.currentIndex === SourcesSettingsPage.Appearance }
            GroupCard {
                visible: settingsTabs.currentIndex === SourcesSettingsPage.Appearance
                ColumnLayout {
                    Layout.fillWidth: true; Layout.margins: 18; spacing: 10
                    RowHeading { title: "关闭主窗口时" }
                    IrisonicSegmentedControl {
                        Layout.fillWidth: true
                        labels: ["每次询问", "缩小到托盘", "直接退出"]
                        currentIndex: root.windowCloseAction
                        Accessible.name: "关闭主窗口时"
                        onActivated: action => root.windowCloseActionRequested(action)
                    }
                }
            }

            SectionHeader {
                title: "桌面歌词"
                visible: settingsTabs.currentIndex === SourcesSettingsPage.Appearance && root.desktopLyricsWindow !== null
            }

            GroupCard {
                id: desktopLyricsCard
                readonly property DesktopLyricsWindow overlay: root.desktopLyricsWindow
                visible: settingsTabs.currentIndex === SourcesSettingsPage.Appearance && overlay !== null

                ColumnLayout {
                    Layout.fillWidth: true; Layout.margins: 18; spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        RowHeading { title: "桌面歌词窗口"; subtitle: "播放栏或 Ctrl+Shift+L 也可开关歌词窗口" }
                        SpringButton {
                            text: active ? "关闭" : "开启"; variant: active ? "pill" : "primary"
                            active: !!desktopLyricsCard.overlay && desktopLyricsCard.overlay.open
                            onClicked: desktopLyricsCard.overlay.open = !active
                        }
                    }

                    RowHeading { title: "显示样式" }
                    IrisonicSegmentedControl {
                        Layout.fillWidth: true
                        labels: ["单行", "当前 + 下一句", "原文 + 译文"]
                        currentIndex: desktopLyricsCard.overlay ? desktopLyricsCard.overlay.lineMode : 0
                        Accessible.name: "桌面歌词显示样式"
                        onActivated: index => desktopLyricsCard.overlay.lineMode = index
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        RowHeading { title: "字号" }
                        IrisonicSlider {
                            Layout.preferredWidth: 150
                            from: 16; to: 60; stepSize: 2
                            value: desktopLyricsCard.overlay ? desktopLyricsCard.overlay.fontPixelSize : 30
                            Accessible.name: "桌面歌词字号"
                            onMoved: desktopLyricsCard.overlay.fontPixelSize = value
                        }
                        Text {
                            Layout.preferredWidth: 44
                            text: (desktopLyricsCard.overlay ? desktopLyricsCard.overlay.fontPixelSize : 30) + " px"
                            color: Theme.labelSecondary; font.family: Theme.fontMono
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        RowHeading { title: "背景透明度" }
                        IrisonicSlider {
                            Layout.preferredWidth: 150
                            from: 0; to: 100; stepSize: 5
                            value: desktopLyricsCard.overlay ? Math.round((1 - desktopLyricsCard.overlay.backgroundOpacity) * 100) : 100
                            Accessible.name: "桌面歌词背景透明度"
                            onMoved: desktopLyricsCard.overlay.backgroundOpacity = (100 - value) / 100
                        }
                        Text {
                            Layout.preferredWidth: 44
                            text: (desktopLyricsCard.overlay ? Math.round((1 - desktopLyricsCard.overlay.backgroundOpacity) * 100) : 100) + "%"
                            color: Theme.labelSecondary; font.family: Theme.fontMono
                        }
                    }

                    IrisonicSwitch {
                        Layout.fillWidth: true
                        text: "逐字高亮"
                        checked: desktopLyricsCard.overlay ? desktopLyricsCard.overlay.wordHighlightEnabled : true
                        onToggled: desktopLyricsCard.overlay.wordHighlightEnabled = checked
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        RowHeading { title: "窗口行为"; subtitle: "可在此解除锁定和鼠标穿透" }
                        SpringButton {
                            text: "置顶"; variant: "pill"
                            active: !!desktopLyricsCard.overlay && desktopLyricsCard.overlay.alwaysOnTop
                            onClicked: desktopLyricsCard.overlay.alwaysOnTop = !active
                        }
                        SpringButton {
                            text: "锁定"; variant: "pill"
                            active: !!desktopLyricsCard.overlay && desktopLyricsCard.overlay.locked
                            onClicked: desktopLyricsCard.overlay.locked = !active
                        }
                        SpringButton {
                            text: "鼠标穿透"; variant: "pill"
                            active: !!desktopLyricsCard.overlay && desktopLyricsCard.overlay.clickThrough
                            onClicked: desktopLyricsCard.overlay.clickThrough = !active
                        }
                    }
                }
            }

            SectionHeader { title: "下载与缓存设置"; visible: settingsTabs.currentIndex === SourcesSettingsPage.Storage }

            DownloadCacheSection {
                Layout.fillWidth: true
                visible: settingsTabs.currentIndex === SourcesSettingsPage.Storage
            }

            SectionHeader { title: "本地资料库"; visible: settingsTabs.currentIndex === SourcesSettingsPage.About }

            GroupCard {
                visible: settingsTabs.currentIndex === SourcesSettingsPage.About
                RowLayout {
                    Layout.fillWidth: true; Layout.leftMargin: 18; Layout.rightMargin: 18; Layout.topMargin: 13; Layout.bottomMargin: 13; spacing: 8
                    Text { Layout.fillWidth: true; text: "本地资料库统计"; color: Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: Theme.sizeBody; weight: Font.DemiBold } }
                    MetaBadge { text: (root.hasLib ? libraryStore.favoriteCount : 0) + " 首喜爱歌曲"; bgColor: Theme.accentSoft; fgColor: Theme.accent }
                    MetaBadge { text: (root.hasLib ? libraryStore.playlists.length : 0) + " 个自建歌单"; bgColor: Theme.pillBg; fgColor: Theme.labelPrimary }
                }
            }

            SectionHeader { title: "关于 Irisonic"; visible: settingsTabs.currentIndex === SourcesSettingsPage.About }

            GroupCard {
                visible: settingsTabs.currentIndex === SourcesSettingsPage.About
                RowLayout {
                    Layout.fillWidth: true; Layout.leftMargin: 18; Layout.rightMargin: 18; Layout.topMargin: 13; Layout.bottomMargin: 13; spacing: 10
                    Text { Layout.fillWidth: true; text: "应用版本"; color: Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: Theme.sizeBody; weight: Font.DemiBold } }
                    MetaBadge {
                        text: (typeof appVersion !== "undefined" && String(appVersion).length > 0) ? root.formatVersion(appVersion) : "—"
                        mono: true; bgColor: Theme.accentSoft; fgColor: Theme.accent
                    }
                }
                Hairline { visible: updateRow.visible }
                RowLayout {
                    id: updateRow
                    readonly property var updater: typeof updateService !== "undefined" ? updateService : null
                    visible: updater !== null && updater.supported
                    Layout.fillWidth: true; Layout.leftMargin: 18; Layout.rightMargin: 18; Layout.topMargin: 13; Layout.bottomMargin: 13; spacing: 10

                    RowHeading {
                        Layout.fillWidth: true
                        title: qsTr("应用更新")
                        subtitle: updateRow.updater ? updateRow.updater.message : ""
                    }
                    SpringButton {
                        visible: updateRow.updater !== null && !updateRow.updater.downloading && !updateRow.updater.ready
                                 && !updateRow.updater.verifying && !updateRow.updater.manualFallback
                        enabled: visible && !updateRow.updater.checking
                        text: qsTr("检查更新")
                        variant: "pill"
                        onClicked: updateRow.updater.check()
                    }
                    SpringButton {
                        visible: updateRow.updater !== null &&
                                 (updateRow.updater.available || updateRow.updater.downloading || updateRow.updater.ready
                                  || updateRow.updater.verifying || updateRow.updater.manualFallback)
                        text: qsTr("查看更新")
                        variant: "primary"
                        onClicked: updateDialogLoader.item.open()
                    }
                    Loader {
                        id: updateDialogLoader
                        active: updateRow.updater !== null && updateRow.updater.supported
                        visible: false
                        sourceComponent: UpdateDialog {
                            parent: updateRow.Overlay.overlay
                            focus: true
                            service: updateRow.updater
                        }
                    }
                }
                Hairline {}
                RowLayout {
                    Layout.fillWidth: true; Layout.leftMargin: 18; Layout.rightMargin: 18; Layout.topMargin: 13; Layout.bottomMargin: 13; spacing: 10
                    Text { Layout.fillWidth: true; text: "运行引擎"; color: Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: Theme.sizeBody; weight: Font.DemiBold } }
                    Text { text: "Qt 6.8 + QuickJS-NG + libmpv"; color: Theme.labelSecondary; font { family: Theme.fontMono; pixelSize: 12 } }
                }
                Hairline {}
                RowLayout {
                    Layout.fillWidth: true; Layout.leftMargin: 18; Layout.rightMargin: 18; Layout.topMargin: 13; Layout.bottomMargin: 13; spacing: 10
                    Text { text: "快捷键"; color: Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: Theme.sizeBody; weight: Font.DemiBold } }
                    Text {
                        Layout.fillWidth: true; horizontalAlignment: Text.AlignRight; wrapMode: Text.Wrap
                        text: "Space 播放/暂停 · Ctrl+F 搜索 · Ctrl+, 打开设置 · Esc 关闭弹窗或退出沉浸播放页"
                        color: Theme.labelSecondary; font { family: Theme.fontFamily; pixelSize: 12 }
                    }
                }
                Hairline {}
                RowHeading {
                    Layout.leftMargin: 18; Layout.rightMargin: 18; Layout.topMargin: 13; Layout.bottomMargin: 15
                    title: "云同步与数据安全"
                    subtitle: "本地资料库、缓存与设置保存在用户目录；登录后可实时同步喜爱歌曲、自建歌单、云端音源与亲友分享，覆盖安装升级不会丢失本地数据。"
                }
            }
        }
    }
}
