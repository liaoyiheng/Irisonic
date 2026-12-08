import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Irisonic

Dialog {
    id: root

    required property var service

    anchors.centerIn: Overlay.overlay
    width: Math.min(480, parent ? parent.width - 32 : 480)
    modal: true
    padding: 18
    title: qsTr("更新 Irisonic · %1").arg(service.version)
    footer: null
    Overlay.modal: Rectangle { color: Theme.dark ? "#7A000000" : "#40000000" }

    background: Rectangle {
        radius: 16
        color: Theme.elevatedSurface
        border.color: Theme.hairline
    }

    header: Label {
        padding: 18
        bottomPadding: 0
        text: root.title
        textFormat: Text.PlainText
        color: Theme.labelPrimary
        font.family: Theme.fontFamily
        font.pixelSize: Theme.sizeBody
        font.bold: true
    }

    contentItem: ColumnLayout {
        spacing: 12

        Flickable {
            id: notesView
            visible: root.service.notes.length > 0
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(notes.implicitHeight, 180)
            contentWidth: width
            contentHeight: notes.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            ScrollBar.vertical: IrisonicScrollBar {}

            Label {
                id: notes
                width: notesView.width - 8
                text: root.service.notes
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: Theme.labelPrimary
                font.family: Theme.fontFamily
            }
        }

        Label {
            Layout.fillWidth: true
            text: root.service.ready ? root.service.message + "\n" + qsTr("选择重启并更新后，Irisonic 将退出并在更新成功后重新打开。") : root.service.message
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            color: Theme.labelSecondary
            font.family: Theme.fontFamily
        }

        IrisonicProgressBar {
            visible: root.service.downloading
            Layout.fillWidth: true
            value: root.service.progress
        }

        RowLayout {
            Layout.alignment: Qt.AlignRight

            SpringButton {
                text: qsTr("关闭")
                onClicked: root.close()
            }
            SpringButton {
                visible: root.service.downloading
                text: qsTr("取消下载")
                onClicked: root.service.cancelDownload()
            }
            SpringButton {
                visible: root.service.available || root.service.ready
                text: root.service.ready ? qsTr("重启并更新") : qsTr("下载安装包")
                variant: "primary"
                onClicked: {
                    if (root.service.ready)
                        root.service.install()
                    else
                        root.service.download()
                }
            }
            SpringButton {
                visible: root.service.manualFallback
                text: root.service.manualDownloadInFolder ? qsTr("打开下载目录") : qsTr("在浏览器中下载")
                variant: "primary"
                onClicked: root.service.openManualDownload()
            }
        }
    }
}
