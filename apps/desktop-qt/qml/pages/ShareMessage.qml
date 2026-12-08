import QtQuick
import QtQuick.Layouts
import Irisonic

Item {
    id: entry
    required property var modelData
    required property var self
    required property string timeText
    required property string coverSource
    required property string subtitle
    required property bool focused
    required property bool canPlay
    required property bool canSave
    required property double shareNow
    required property bool useLegacyDeadline

    signal playRequested()
    signal saveRequested()
    signal reactionRequested(bool react)
    signal dismissRequested()
    signal revokeRequested()
    readonly property var share: modelData.share
    readonly property bool incoming: share.direction === "incoming"
    readonly property bool unread: incoming && !share.readAt
    readonly property var author: incoming ? (share.sender || ({})) : self
    readonly property string authorName: String(author.nickname || author.username || (incoming ? "好友" : "我"))
    readonly property bool playlist: share.shareType === "playlist"
    readonly property double revokeDeadline: Number(share.revokeDeadline || 0)
        || (useLegacyDeadline && share.createdAt ? Number(share.createdAt) + 180000 : 0)
    readonly property bool canRevoke: !incoming && !share.revokedAt && !share.revokeExpired
        && shareNow > 0 && shareNow < revokeDeadline
    readonly property real messageTop: modelData.dateLabel.length ? dateDivider.height + 10 : 0

    height: messageTop + Math.max(avatar.height, bubble.height)

    Rectangle {
        id: dateDivider
        anchors.horizontalCenter: parent.horizontalCenter
        visible: modelData.dateLabel.length > 0
        width: dateText.implicitWidth + 20; height: 24
        radius: Theme.radiusPill
        color: Theme.pillBg
        Text {
            id: dateText
            anchors.centerIn: parent
            text: entry.modelData.dateLabel
            color: Theme.labelSecondary
            font { family: Theme.fontFamily; pixelSize: 12 }
        }
    }

    CoverImage {
        id: avatar
        anchors.left: entry.incoming ? parent.left : undefined
        anchors.right: entry.incoming ? undefined : parent.right
        anchors.rightMargin: 8
        y: entry.messageTop
        width: parent.width >= 260 ? 36 : 28
        height: width
        radius: width / 2
        sourceUrl: String(entry.author.avatarUrl || "")
        fallbackSeed: String(entry.author.id || entry.authorName)
        posterTitle: entry.authorName.slice(0, 1).toUpperCase()
    }

    Rectangle {
        id: bubble
        anchors.left: entry.incoming ? avatar.right : undefined
        anchors.right: entry.incoming ? undefined : avatar.left
        anchors.leftMargin: 8
        anchors.rightMargin: 8
        y: entry.messageTop
        width: Math.min(400, Math.max(240, parent.width * 0.64), parent.width - avatar.width - 16)
        implicitHeight: bubbleContent.implicitHeight + 20
        height: implicitHeight
        radius: Theme.radiusCard
        color: entry.incoming ? Theme.cardSurface : Theme.accentSoft
        border.width: entry.focused ? 2 : 1
        border.color: entry.focused ? Theme.accent : (entry.unread ? Theme.accentBorder : Theme.hairline)

        ColumnLayout {
            id: bubbleContent
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: entry.incoming ? entry.authorName : "我"
                    textFormat: Text.PlainText
                    color: Theme.labelPrimary
                    font { family: Theme.fontFamily; pixelSize: 13; weight: Font.DemiBold }
                }
                Rectangle { visible: entry.unread; width: 7; height: 7; radius: 4; color: Theme.accent }
                Text {
                    text: entry.timeText
                    color: Theme.labelSecondary
                    font { family: Theme.fontFamily; pixelSize: 11 }
                }
                SpringButton {
                    visible: entry.incoming
                    iconName: "close"; iconSize: 10; variant: "ghost"; implicitWidth: 24; implicitHeight: 24
                    horizontalPadding: 0; tooltipText: "移除此条分享"
                    onClicked: entry.dismissRequested()
                }
            }

            Text {
                visible: text.length > 0
                Layout.fillWidth: true
                text: String(entry.share.message || "").trim()
                textFormat: Text.PlainText
                color: Theme.labelPrimary; wrapMode: Text.Wrap
                font { family: Theme.fontFamily; pixelSize: 13 }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: musicCard.implicitHeight + 12
                radius: Theme.radiusControl
                color: entry.incoming ? Theme.secondarySurface : Theme.cardSurface
                RowLayout {
                    id: musicCard
                    anchors.fill: parent
                    anchors.margins: 6
                    spacing: 6
                    CoverImage {
                        Layout.preferredWidth: musicCard.width >= 180 ? 42 : 30
                        Layout.preferredHeight: musicCard.width >= 180 ? 42 : 30
                        radius: 6
                        sourceUrl: entry.coverSource
                        fallbackSeed: String(entry.share.title || entry.share.shareId)
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Text {
                            Layout.fillWidth: true; elide: Text.ElideRight; textFormat: Text.PlainText
                            text: String(entry.share.title || "未命名分享")
                            color: Theme.labelPrimary
                            font { family: Theme.fontFamily; pixelSize: 14; weight: Font.DemiBold }
                        }
                        Text {
                            Layout.fillWidth: true; elide: Text.ElideRight; textFormat: Text.PlainText
                            text: entry.subtitle; color: Theme.labelSecondary
                            font { family: Theme.fontFamily; pixelSize: 12 }
                        }
                    }
                    SpringButton {
                        visible: !entry.share.revokedAt
                        enabled: entry.canPlay
                        iconName: "play"; iconSize: 14; variant: "primary"; radius: width / 2
                        implicitWidth: 32; implicitHeight: 32; horizontalPadding: 0; tooltipText: "播放"
                        onClicked: entry.playRequested()
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 4
                Item { Layout.fillWidth: true }
                SpringButton {
                    visible: entry.incoming && entry.canSave
                    text: bubble.width >= 220 ? tooltipText : ""
                    iconName: entry.playlist ? "plus" : "star"; iconSize: 13; variant: "ghost"
                    fontSize: 12; implicitHeight: 26; horizontalPadding: text ? 8 : 0
                    tooltipText: entry.playlist ? "转存歌单" : "喜爱"
                    onClicked: entry.saveRequested()
                }
                SpringButton {
                    visible: entry.incoming
                    readonly property bool reacted: Boolean(entry.share.reactedAt)
                    iconName: reacted ? "heartFilled" : "heart"
                    iconColor: reacted ? Theme.accent : Theme.labelSecondary
                    variant: "ghost"; implicitWidth: 26; implicitHeight: 26; horizontalPadding: 0
                    tooltipText: reacted ? "取消点赞" : "点个赞"
                    onClicked: entry.reactionRequested(!reacted)
                }
                Text {
                    visible: !entry.incoming && Boolean(entry.share.revokedAt)
                    text: "已撤回"; color: Theme.labelSecondary
                    font { family: Theme.fontFamily; pixelSize: 12 }
                }
                SpringButton {
                    visible: entry.canRevoke
                    text: "撤回"; variant: "ghost"; fontSize: 12; implicitHeight: 26
                    customTextColor: Theme.labelSecondary
                    onClicked: entry.revokeRequested()
                }
            }

            Flow {
                visible: !entry.incoming && modelRepeater.count > 0
                Layout.fillWidth: true
                spacing: 6
                Repeater {
                    id: modelRepeater
                    model: entry.modelData.recipients
                    delegate: Rectangle {
                        required property var modelData
                        readonly property var recipient: modelData.user || ({})
                        readonly property string name: String(recipient.nickname || recipient.username || "成员")
                        implicitWidth: receipt.implicitWidth + 14
                        implicitHeight: 24
                        radius: Theme.radiusPill
                        color: Theme.pillBg
                        RowLayout {
                            id: receipt
                            anchors.centerIn: parent
                            spacing: 5
                            Text { text: name; textFormat: Text.PlainText; color: Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: 11 } }
                            Text { visible: Boolean(modelData.readAt); text: "已读"; color: Theme.labelSecondary; font { family: Theme.fontFamily; pixelSize: 10 } }
                            SpringButton { visible: Boolean(modelData.reactedAt); enabled: false; opacity: 1; iconName: "heartFilled"; iconSize: 11; iconColor: Theme.accent; implicitWidth: 12; implicitHeight: 12; horizontalPadding: 0 }
                        }
                    }
                }
            }
        }
    }
}
