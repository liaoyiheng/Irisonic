import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Irisonic

ColumnLayout {
    id: root

    property real bottomInset: 96
    readonly property var media: typeof mediaCacheService !== "undefined" ? mediaCacheService : null
    readonly property int activeCount: visible && media ? media.activeDownloadCount : 0
    readonly property int completedCount: visible && media ? media.completedDownloadCount : 0

    spacing: 12

    function taskStatus(task) {
        switch (task.status) {
        case "queued": return "等待下载…"
        case "resolving": return "正在解析音源…"
        case "downloading": {
            const percent = Math.round(task.progress * 100) + "%"
            if (task.totalBytes <= 0) return percent
            return percent + " · " + media.formatBytes(task.receivedBytes) + " / " + media.formatBytes(task.totalBytes)
        }
        case "completed": {
            const bytes = task.totalBytes || task.receivedBytes
            return bytes > 0 ? "已完成 · " + media.formatBytes(bytes) : "已完成"
        }
        case "failed": return task.error ? "下载失败 · " + task.error : "下载失败"
        case "canceled": return "已取消"
        default: return task.status
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.leftMargin: 24; Layout.rightMargin: 24; Layout.topMargin: 24
        spacing: 8

        Text {
            text: "已下载"
            color: Theme.labelPrimary
            font { family: Theme.fontFamily; pixelSize: Theme.sizeHero; weight: Font.Bold }
        }
        Item { Layout.fillWidth: true }
        SpringButton {
            visible: root.completedCount > 0
            variant: "pill"; iconName: "trash"; iconSize: 13; text: "清除已完成"
            tooltipText: "仅清除下载记录，保留本地文件"
            onClicked: root.media.clearCompletedDownloads()
        }
        SpringButton {
            enabled: root.media !== null
            variant: "pill"; iconName: "folder"; iconSize: 13; text: "打开文件夹"
            onClicked: root.media.openDownloadFolder()
        }
    }

    Text {
        Layout.leftMargin: 24
        visible: tasksView.count > 0
        text: root.activeCount + " 进行中 · " + root.completedCount + " 已完成"
        color: Theme.labelSecondary
        font { family: Theme.fontFamily; pixelSize: 13 }
    }

    ListView {
        id: tasksView
        Layout.fillWidth: true; Layout.fillHeight: true
        Layout.leftMargin: 24; Layout.rightMargin: 24
        Layout.bottomMargin: root.bottomInset
        clip: true
        spacing: 6
        boundsBehavior: Flickable.StopAtBounds
        reuseItems: true
        model: root.visible && root.media ? root.media.downloadTasks : null
        delegate: DownloadRow { width: ListView.view.width - 10 }
        ScrollBar.vertical: IrisonicScrollBar {}

        Text {
            parent: tasksView
            anchors.centerIn: parent
            width: parent.width - 24
            visible: tasksView.count === 0
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: root.media ? "暂无下载记录。在歌曲行悬停或右键即可下载到本地。" : "下载服务不可用"
            color: Theme.labelSecondary
            font { family: Theme.fontFamily; pixelSize: 13 }
        }
    }

    component DownloadRow: Rectangle {
        id: row
        required property var modelData
        readonly property string status: modelData.status
        readonly property bool active: status === "queued" || status === "resolving" || status === "downloading"
        readonly property bool completed: status === "completed"
        readonly property bool retryable: status === "failed" || status === "canceled"

        height: 56
        radius: 10
        color: hover.hovered ? Theme.rowHover : Theme.cardSurface
        border.color: Theme.hairline
        HoverHandler { id: hover }

        RowLayout {
            anchors { fill: parent; leftMargin: 10; rightMargin: 8 }
            spacing: 10
            CoverImage {
                Layout.preferredWidth: 38; Layout.preferredHeight: 38; radius: 6
                sourceUrl: row.modelData.coverImageUrl || ""
                fallbackSeed: row.modelData.id
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4
                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    Text {
                        Layout.maximumWidth: 260; Layout.preferredWidth: implicitWidth; elide: Text.ElideRight
                        text: row.modelData.name || "未知歌曲"
                        color: Theme.labelPrimary
                        font { family: Theme.fontFamily; pixelSize: 13; weight: Font.DemiBold }
                    }
                    Text {
                        Layout.fillWidth: true; elide: Text.ElideRight
                        text: row.modelData.singer || ""
                        color: Theme.labelSecondary
                        font { family: Theme.fontFamily; pixelSize: 12 }
                    }
                    Text {
                        text: (row.modelData.quality || "").toUpperCase()
                        color: Theme.labelSecondary
                        font { family: Theme.fontMono; pixelSize: 10; weight: Font.DemiBold }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    IrisonicProgressBar {
                        visible: row.active
                        Layout.fillWidth: true
                        indeterminate: row.status !== "downloading" || row.modelData.totalBytes <= 0
                        value: row.modelData.progress
                    }
                    Text {
                        Layout.fillWidth: !row.active
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        text: root.taskStatus(row.modelData)
                        color: row.completed ? Theme.success : (row.status === "failed" ? Theme.danger : Theme.labelSecondary)
                        font { family: row.active ? Theme.fontMono : Theme.fontFamily; pixelSize: 11 }
                    }
                }
            }
            DownloadActions {
                task: row.modelData
                active: row.active
                completed: row.completed
                retryable: row.retryable
            }
        }
    }

    component DownloadActions: RowLayout {
        id: actions
        required property var task
        required property bool active
        required property bool completed
        required property bool retryable
        spacing: 2

        TaskButton {
            visible: actions.active; iconName: "close"; tooltipText: "取消下载"
            onClicked: root.media.cancelDownload(actions.task.id)
        }
        TaskButton {
            visible: actions.retryable; iconName: "refresh"; iconColor: Theme.accent; tooltipText: "重试下载"
            onClicked: root.media.retryDownload(actions.task.id)
        }
        TaskButton {
            visible: actions.completed; iconName: "folder"; tooltipText: "打开文件所在目录"
            onClicked: {
                if (actions.task.filePath) root.media.openFileLocation(actions.task.filePath)
                else root.media.openDownloadFolder()
            }
        }
        TaskButton {
            visible: !actions.active; iconName: "trash"; tooltipText: "移除记录"
            onClicked: root.media.removeDownloadRecord(actions.task.id)
        }
    }

    component TaskButton: SpringButton {
        variant: "ghost"; iconColor: Theme.labelSecondary; iconSize: 13
        implicitWidth: 28; implicitHeight: 28; horizontalPadding: 0
    }
}
