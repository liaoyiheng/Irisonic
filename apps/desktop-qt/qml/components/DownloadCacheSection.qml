import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import QtQuick.Layouts
import Irisonic

ColumnLayout {
    id: root
    spacing: 12

    readonly property bool hasMedia: typeof mediaCacheService !== "undefined" && mediaCacheService !== null
    readonly property string downloadDirPath: hasMedia ? String(mediaCacheService.downloadDir || "") : ""
    readonly property string preferredQuality: hasMedia ? String(mediaCacheService.preferredDownloadQuality || "320k") : "320k"
    readonly property bool cacheEnabled: hasMedia ? Boolean(mediaCacheService.audioCacheEnabled) : false
    readonly property int cacheMaxMb: hasMedia ? Number(mediaCacheService.cacheMaxMb || 512) : 512
    readonly property real cacheBytes: hasMedia ? Number(mediaCacheService.cacheSizeBytes || 0) : 0
    readonly property int cachedCount: hasMedia ? Number(mediaCacheService.cachedTrackCount || 0) : 0
    readonly property string formattedCacheSize: hasMedia ? String(mediaCacheService.formatBytes(cacheBytes) || "0 B") : "0 B"

    readonly property color trackSurface: Theme.dark ? "#18181A" : Theme.tertiarySurface
    readonly property color thumbSurface: Theme.dark ? Theme.tertiarySurface : Theme.elevatedSurface
    readonly property color cardBg: Theme.dark ? Theme.cardSurface : Theme.secondarySurface

    readonly property url downloadDirUrl: {
        var normalized = downloadDirPath.replace(/\\/g, "/")
        if (normalized.length === 0) return ""
        if (normalized.indexOf("file://") === 0) return normalized
        return (normalized.charAt(0) === "/" ? "file://" : "file:///") + encodeURI(normalized)
    }

    FolderDialog {
        id: folderDialog; title: "选择歌曲下载目录"; currentFolder: root.downloadDirUrl
        onAccepted: {
            if (!root.hasMedia) return
            var urlStr = selectedFolder.toString()
            if (urlStr.indexOf("file:///") === 0) urlStr = decodeURIComponent(urlStr.slice(8))
            else if (urlStr.indexOf("file://") === 0) urlStr = decodeURIComponent(urlStr.slice(5))
            if (urlStr.length > 0) mediaCacheService.downloadDir = urlStr
        }
    }

    component CardBox: Rectangle {
        default property alias content: boxCol.data
        Layout.fillWidth: true; implicitHeight: boxCol.implicitHeight; radius: Theme.radiusCard; clip: true
        color: root.cardBg; border { width: 1; color: Theme.cardBorder }
        ColumnLayout { id: boxCol; anchors { left: parent.left; right: parent.right; top: parent.top } spacing: 0 }
    }
    component CardHairline: Rectangle { Layout.fillWidth: true; Layout.leftMargin: 18; Layout.rightMargin: 18; Layout.preferredHeight: 1; color: Theme.hairline }
    component InfoBadge: Rectangle {
        property string text: ""; property color bgColor: Theme.pillBg; property color fgColor: Theme.labelSecondary
        implicitWidth: bTxt.implicitWidth + 12; implicitHeight: 20; radius: Theme.radiusPill; color: bgColor
        Text { id: bTxt; anchors.centerIn: parent; text: parent.text; color: parent.fgColor; font { family: Theme.fontFamily; pixelSize: 11; weight: Font.DemiBold } }
    }
    component SettingLabel: ColumnLayout {
        property string title: ""; property string subtitle: ""; property bool monoSubtitle: false
        Layout.fillWidth: true; spacing: 3
        Text { text: parent.title; color: Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: Theme.sizeBody; weight: Font.DemiBold } }
        Text {
            visible: parent.subtitle.length > 0; Layout.fillWidth: true
            elide: parent.monoSubtitle ? Text.ElideMiddle : Text.ElideNone
            wrapMode: parent.monoSubtitle ? Text.NoWrap : Text.Wrap
            text: parent.subtitle; color: Theme.labelSecondary
            font { family: parent.monoSubtitle ? Theme.fontMono : Theme.fontFamily; pixelSize: 12 }
        }
    }
    component SegmentedPills: Rectangle {
        id: segCtrl
        property var options: []; property var currentValue: ""; property bool mono: false; property bool interactive: true
        signal picked(var value)
        implicitWidth: segRow.implicitWidth + 6; implicitHeight: 34; radius: Theme.radiusPill
        color: root.trackSurface; border { width: 1; color: Theme.hairline }
        RowLayout {
            id: segRow; anchors.fill: parent; anchors.margins: 3; spacing: 2
            Repeater {
                model: segCtrl.options
                delegate: Rectangle {
                    id: segItem
                    required property var modelData
                    readonly property bool selected: segCtrl.currentValue === modelData.value
                    implicitWidth: segTxt.implicitWidth + 18; Layout.fillHeight: true; radius: Theme.radiusPill
                    color: selected ? root.thumbSurface : (segMouse.containsMouse ? Theme.rowHover : "transparent")
                    border { width: selected ? 1 : 0; color: Theme.hairline }
                    scale: segMouse.pressed ? 0.97 : 1.0
                    Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro } }
                    Behavior on scale { SpringAnimation { spring: Motion.springMicroK; damping: Motion.springMicroDamp; epsilon: Motion.springMicroEps } }
                    Text {
                        id: segTxt; anchors.centerIn: parent; text: segItem.modelData.label
                        color: segItem.selected ? Theme.labelPrimary : Theme.labelSecondary
                        font { family: segCtrl.mono ? Theme.fontMono : Theme.fontFamily; pixelSize: segCtrl.mono ? 11 : 12; weight: segItem.selected ? Font.DemiBold : Font.Normal }
                    }
                    MouseArea {
                        id: segMouse; anchors.fill: parent; hoverEnabled: true; enabled: segCtrl.interactive
                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: segCtrl.picked(segItem.modelData.value)
                    }
                }
            }
        }
    }

    // Card 1: Song Downloads
    CardBox {
        RowLayout {
            Layout.fillWidth: true; Layout.leftMargin: 18; Layout.rightMargin: 18; Layout.topMargin: 14; Layout.bottomMargin: 14; spacing: 10
            SettingLabel {
                title: "歌曲下载目录"
                subtitle: root.downloadDirPath.length > 0 ? root.downloadDirPath : "未配置下载目录"
                monoSubtitle: root.downloadDirPath.length > 0
            }
            SpringButton { variant: "pill"; text: "更改目录"; fontSize: 12; implicitHeight: 30; horizontalPadding: 12; enabled: root.hasMedia; onClicked: folderDialog.open() }
        }

        CardHairline {}

        RowLayout {
            Layout.fillWidth: true; Layout.leftMargin: 18; Layout.rightMargin: 18; Layout.topMargin: 14; Layout.bottomMargin: 14; spacing: 14
            SettingLabel { title: "默认下载音质"; subtitle: "优先按目标音质下载，当前音源不支持时自动回落" }
            SegmentedPills {
                options: [
                    { value: "128k", label: "标准 128k" },
                    { value: "320k", label: "高品 320k" },
                    { value: "flac", label: "无损 FLAC" }
                ]
                currentValue: root.preferredQuality
                interactive: root.hasMedia
                onPicked: function(val) { if (root.hasMedia) mediaCacheService.preferredDownloadQuality = String(val) }
            }
        }
    }

    // Card 2: Audio Disk Cache
    CardBox {
        RowLayout {
            Layout.fillWidth: true; Layout.leftMargin: 18; Layout.rightMargin: 18; Layout.topMargin: 14; Layout.bottomMargin: 14; spacing: 14
            SettingLabel { title: "播放自动缓存"; subtitle: "播放时自动缓存音频到本地磁盘，二次播放即时起播并节省流量" }

            Rectangle {
                Layout.preferredWidth: 42; Layout.preferredHeight: 24; radius: 12
                color: root.cacheEnabled ? Theme.accent : (Theme.dark ? "#38FFFFFF" : "#26000000")
                opacity: root.hasMedia ? 1.0 : 0.45
                Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveSnappy } }

                Rectangle {
                    width: 20; height: 20; radius: 10; anchors.verticalCenter: parent.verticalCenter
                    x: root.cacheEnabled ? (parent.width - width - 2) : 2; color: "#FFFFFF"; border { width: 0.5; color: "#22000000" }
                    Behavior on x { SpringAnimation { spring: Motion.springSnappyK; damping: Motion.springSnappyDamp; epsilon: 0.1 } }
                }
                MouseArea {
                    anchors.fill: parent; cursorShape: root.hasMedia ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: if (root.hasMedia) mediaCacheService.audioCacheEnabled = !root.cacheEnabled
                }
            }
        }

        CardHairline {}

        RowLayout {
            Layout.fillWidth: true; Layout.leftMargin: 18; Layout.rightMargin: 18; Layout.topMargin: 14; Layout.bottomMargin: 14; spacing: 14
            opacity: root.cacheEnabled ? 1.0 : 0.52
            Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro } }

            SettingLabel { title: "缓存容量上限"; subtitle: "超出上限时按最近最少使用策略自动淘汰较早缓存" }
            SegmentedPills {
                mono: true
                options: [
                    { value: 256,  label: "256 MB" },
                    { value: 512,  label: "512 MB" },
                    { value: 1024, label: "1 GB" },
                    { value: 2048, label: "2 GB" }
                ]
                currentValue: root.cacheMaxMb
                interactive: root.hasMedia && root.cacheEnabled
                onPicked: function(val) { if (root.hasMedia) mediaCacheService.cacheMaxMb = Number(val) }
            }
        }

        CardHairline {}

        RowLayout {
            Layout.fillWidth: true; Layout.leftMargin: 18; Layout.rightMargin: 18; Layout.topMargin: 13; Layout.bottomMargin: 14; spacing: 10
            Text { text: "当前缓存占用"; color: Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: Theme.sizeBody; weight: Font.DemiBold } }
            InfoBadge { text: "已缓存 " + root.cachedCount + " 首 · " + root.formattedCacheSize; bgColor: Theme.infoSoft; fgColor: Theme.info }
            Item { Layout.fillWidth: true }
            SpringButton {
                variant: "danger"; iconName: "trash"; iconSize: 13; text: "清空缓存"; fontSize: 12
                implicitHeight: 30; horizontalPadding: 12
                enabled: root.hasMedia && (root.cachedCount > 0 || root.cacheBytes > 0)
                onClicked: if (root.hasMedia) mediaCacheService.clearAudioCache()
            }
        }
    }
}
