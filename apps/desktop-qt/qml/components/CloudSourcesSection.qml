import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Irisonic

ColumnLayout {
    id: root
    spacing: 10

    signal openAccountRequested()

    readonly property bool hasCloud: typeof cloudService !== "undefined" && cloudService !== null
    readonly property bool loggedIn: hasCloud && cloudService.loggedIn
    readonly property var sourcesList: (hasCloud && cloudService.cloudSources) ? cloudService.cloudSources : []
    readonly property bool isLoading: hasCloud && cloudService.cloudSourcesLoading

    function formatVersion(v) {
        var s = String(v || "").trim()
        if (s.length === 0) return ""
        return /^[vV]/.test(s) ? s : ("v" + s)
    }

    component BadgePill: Rectangle {
        property string text: ""; property color bgColor: Theme.pillBg; property color fgColor: Theme.labelSecondary; property bool mono: false
        implicitWidth: lbl.implicitWidth + 12; implicitHeight: 20; radius: Theme.radiusPill; color: bgColor
        Text { id: lbl; anchors.centerIn: parent; text: parent.text; color: parent.fgColor; font { family: parent.mono ? Theme.fontMono : Theme.fontFamily; pixelSize: 11; weight: Font.DemiBold } }
    }

    Rectangle {
        Layout.fillWidth: true; implicitHeight: cardCol.implicitHeight; radius: Theme.radiusCard; clip: true
        color: Theme.dark ? Theme.cardSurface : Theme.secondarySurface; border { width: 1; color: Theme.hairline }

        ColumnLayout {
            id: cardCol
            anchors { left: parent.left; right: parent.right; top: parent.top }
            spacing: 0

            // Logged-out prompt
            RowLayout {
                visible: !root.loggedIn; Layout.fillWidth: true; Layout.margins: 18; spacing: 14
                Rectangle {
                    Layout.preferredWidth: 40; Layout.preferredHeight: 40; radius: 11; color: Theme.accentSoft; border.width: 1; border.color: Theme.accentBorder
                    SpringButton { anchors.centerIn: parent; enabled: false; opacity: 1.0; iconName: "cloud"; iconSize: 19; iconColor: Theme.accent; horizontalPadding: 0 }
                }
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 3
                    Text { text: "云端音源库"; color: Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: Theme.sizeHeadline; weight: Font.Bold } }
                    Text { Layout.fillWidth: true; wrapMode: Text.Wrap; text: "登录 Irisonic 账号后即可一键拉取管理员配置的云端音源"; color: Theme.labelSecondary; font { family: Theme.fontFamily; pixelSize: 12 } }
                }
                SpringButton {
                    text: "登录账号"; iconName: "user"; iconSize: 13; variant: "primary"; radius: Theme.radiusPill
                    fontSize: 13; fontWeight: Font.DemiBold; implicitHeight: 34; horizontalPadding: 16
                    onClicked: root.openAccountRequested()
                }
            }

            // Logged-in header
            RowLayout {
                visible: root.loggedIn; Layout.fillWidth: true
                Layout.leftMargin: 18; Layout.rightMargin: 16; Layout.topMargin: 14; Layout.bottomMargin: 12; spacing: 10
                Rectangle {
                    Layout.preferredWidth: 32; Layout.preferredHeight: 32; radius: 9; color: Theme.accentSoft
                    SpringButton { anchors.centerIn: parent; enabled: false; opacity: 1.0; iconName: "cloud"; iconSize: 16; iconColor: Theme.accent; horizontalPadding: 0 }
                }
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 1
                    RowLayout {
                        spacing: 7
                        Text { text: "管理员下发的云端音源"; color: Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: Theme.sizeBody; weight: Font.DemiBold } }
                        BadgePill { text: root.sourcesList.length + " 个可用"; bgColor: Theme.accentSoft; fgColor: Theme.accent }
                    }
                    Text { text: "选择任一云端脚本即可安全下载并自动启用"; color: Theme.labelSecondary; font { family: Theme.fontFamily; pixelSize: 12 } }
                }
                SpringButton {
                    text: "刷新列表"; iconName: "refresh"; iconSize: 13; variant: "pill"; radius: Theme.radiusPill
                    fontSize: 12; implicitHeight: 30; horizontalPadding: 12; loading: root.isLoading
                    enabled: root.hasCloud && !root.isLoading
                    onClicked: cloudService.refreshCloudSources()
                }
            }

            Rectangle { visible: root.loggedIn; Layout.fillWidth: true; Layout.leftMargin: 18; Layout.rightMargin: 18; Layout.preferredHeight: 1; color: Theme.hairline }

            // Logged-in empty / loading state
            RowLayout {
                visible: root.loggedIn && root.sourcesList.length === 0; Layout.fillWidth: true; Layout.margins: 18; spacing: 10
                SpringButton { visible: root.isLoading; enabled: false; opacity: 1.0; loading: true; iconSize: 16; iconColor: Theme.accent; implicitWidth: 20; implicitHeight: 20; horizontalPadding: 0 }
                Text { Layout.fillWidth: true; text: root.isLoading ? "正在获取云端音源列表…" : "管理员暂未为当前账号配置云端音源"; color: Theme.labelSecondary; font { family: Theme.fontFamily; pixelSize: 13 } }
            }

            // Cloud sources rows with staggered smooth fade-in
            Repeater {
                model: root.loggedIn ? root.sourcesList : []
                delegate: Item {
                    id: srcRow
                    required property var modelData; required property int index
                    readonly property bool isActive: Boolean(modelData.active)
                    readonly property bool isDownloading: Boolean(modelData.downloading)
                    readonly property bool isGlobal: String(modelData.scope || "global") === "global"
                    readonly property string versionLabel: root.formatVersion(modelData.version)

                    Layout.fillWidth: true; Layout.preferredHeight: innerRow.implicitHeight + 24; opacity: 0.0
                    transform: Translate { id: rowSlide; y: 8 }
                    Component.onCompleted: enterAnim.restart()

                    SequentialAnimation {
                        id: enterAnim
                        PauseAnimation { duration: Math.min(280, srcRow.index * 35) }
                        ParallelAnimation {
                            NumberAnimation { target: srcRow; property: "opacity"; to: 1.0; duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveSnappy }
                            NumberAnimation { target: rowSlide; property: "y"; to: 0; duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveSnappy }
                        }
                    }

                    Rectangle { visible: srcRow.index > 0; anchors { top: parent.top; left: parent.left; right: parent.right; leftMargin: 18; rightMargin: 18 } height: 1; color: Theme.hairline }

                    RowLayout {
                        id: innerRow
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 18; rightMargin: 16 }
                        spacing: 12

                        Rectangle {
                            Layout.preferredWidth: 8; Layout.preferredHeight: 8; radius: 4
                            color: srcRow.isActive ? Theme.success : (Theme.dark ? "#3A3A3E" : "#C7C7CC")
                        }

                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 4
                            RowLayout {
                                spacing: 7
                                Text { Layout.maximumWidth: 360; text: String(srcRow.modelData.name || "未命名音源"); color: Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: 14; weight: Font.DemiBold } elide: Text.ElideRight }
                                BadgePill { visible: srcRow.versionLabel.length > 0; text: srcRow.versionLabel; mono: true; bgColor: Theme.pillBg; fgColor: Theme.labelSecondary }
                                BadgePill { text: srcRow.isGlobal ? "全局" : "分组"; bgColor: srcRow.isGlobal ? Theme.infoSoft : Theme.accentSoft; fgColor: srcRow.isGlobal ? Theme.info : Theme.accent }
                            }
                            Text {
                                Layout.fillWidth: true; elide: Text.ElideRight; color: Theme.labelSecondary; font { family: Theme.fontFamily; pixelSize: 12 }
                                text: {
                                    var author = String(srcRow.modelData.author || "").trim(), desc = String(srcRow.modelData.description || "").trim()
                                    if (author.length > 0 && desc.length > 0) return author + " · " + desc
                                    return desc.length > 0 ? desc : (author.length > 0 ? ("作者：" + author) : "云端托管脚本")
                                }
                            }
                        }

                        SpringButton {
                            visible: srcRow.isDownloading; variant: "circle"; loading: true; enabled: false; opacity: 1.0
                            iconSize: 15; iconColor: Theme.accent; implicitWidth: 32; implicitHeight: 32; horizontalPadding: 0
                            tooltipText: "正在拉取音源脚本..."
                        }

                        Rectangle {
                            visible: srcRow.isActive && !srcRow.isDownloading
                            Layout.preferredWidth: 32; Layout.preferredHeight: 32; radius: 16
                            color: Theme.successSoft; border.width: 1; border.color: Theme.success

                            SpringButton {
                                anchors.centerIn: parent; enabled: false; opacity: 1.0
                                variant: "ghost"; hoverBgOverride: "transparent"
                                iconName: "check"; iconSize: 15; iconColor: Theme.success
                                implicitWidth: 30; implicitHeight: 30; horizontalPadding: 0
                            }

                            HoverHandler { id: activeHover }
                            ToolTip {
                                visible: activeHover.hovered
                                delay: 450; text: "当前已启用"
                                padding: 6; leftPadding: 10; rightPadding: 10
                                contentItem: Text { text: "当前已启用"; color: Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: 12 } }
                                background: Rectangle { radius: 8; color: Theme.elevatedSurface; border { width: 1; color: Theme.cardBorder } }
                            }
                        }

                        SpringButton {
                            id: activateBtn
                            visible: !srcRow.isActive && !srcRow.isDownloading
                            variant: "circle"; iconName: "power"; iconSize: 15
                            implicitWidth: 32; implicitHeight: 32; horizontalPadding: 0
                            iconColor: activateBtn.hovered ? Theme.accent : Theme.labelSecondary
                            hoverBgOverride: Theme.accentSoft
                            tooltipText: "下载并启用此云端音源"
                            onClicked: if (root.hasCloud) cloudService.activateCloudSource(String(srcRow.modelData.id || ""))
                        }
                    }
                }
            }
        }
    }
}
