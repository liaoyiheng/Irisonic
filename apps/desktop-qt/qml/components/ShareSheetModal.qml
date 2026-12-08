import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Irisonic

Popup {
    id: root

    property Item blurSource: null
    property real layoutEpoch: 0

    signal openAccountRequested()

    readonly property bool hasCloud: typeof cloudService !== "undefined" && cloudService !== null
    readonly property bool loggedIn: hasCloud && cloudService.loggedIn
    readonly property bool sending: hasCloud && cloudService.shareSending
    readonly property var groups: (hasCloud && cloudService.userGroups) ? cloudService.userGroups : []
    readonly property string myUserId: (hasCloud && cloudService.currentUser && cloudService.currentUser.id) ? String(cloudService.currentUser.id) : ""

    property string shareType: "track"
    property string shareTitle: ""
    property string shareSubtitle: ""
    property string shareCover: ""
    property var sharePayload: ({})
    property string playlistMode: "snapshot"
    property var selectedGroupIds: []
    property var selectedUserIds: []
    property bool sendSucceeded: false
    property string sendError: ""
    property real sendSuccessScale: 1.0

    readonly property var uniqueMembers: {
        var seen = {}, out = []
        for (var i = 0; i < groups.length; i++) {
            var mems = (groups[i] && groups[i].members) ? groups[i].members : []
            for (var j = 0; j < mems.length; j++) {
                var m = mems[j]
                if (!m || !m.id) continue
                var uid = String(m.id)
                if (uid === myUserId || seen[uid]) continue
                seen[uid] = true; out.push(m)
            }
        }
        return out
    }
    readonly property int totalTargets: selectedGroupIds.length + selectedUserIds.length

    function resetState() {
        selectedGroupIds = []; selectedUserIds = []; sendSucceeded = false; sendError = ""; sendSuccessScale = 1.0
        messageField.text = ""; autoCloseTimer.stop()
        if (hasCloud && loggedIn) cloudService.refreshGroups()
    }

    function openForTrack(trackObj, conversationKey) {
        if (!trackObj) return
        shareType = "track"; shareTitle = String(trackObj.name || "未知歌曲")
        shareSubtitle = String(trackObj.singer || trackObj.artist || "未知歌手")
        shareCover = String(trackObj.coverImageUrl || ""); sharePayload = trackObj; playlistMode = ""
        resetState()
        if (conversationKey) {
            const id = conversationKey.slice(conversationKey.indexOf(":") + 1)
            if (conversationKey.startsWith("group:") && groups.some(group => String(group.id) === id)) {
                selectedGroupIds = [id]
            } else if (conversationKey.startsWith("user:") && uniqueMembers.some(user => String(user.id) === id)) {
                selectedUserIds = [id]
            }
        }
        open()
    }

    function openForPlaylist(title, tracksList, playlistId) {
        var list = tracksList || []
        shareType = "playlist"; shareTitle = String(title || "未命名歌单"); shareSubtitle = list.length + " 首歌曲"
        shareCover = (list.length > 0 && list[0] && list[0].coverImageUrl) ? String(list[0].coverImageUrl) : ""
        sharePayload = { id: String(playlistId || ""), name: shareTitle, tracks: list }
        playlistMode = "snapshot"; resetState(); open()
    }

    function toggleId(arr, idStr) {
        var next = [], found = false
        for (var i = 0; i < arr.length; i++) {
            if (String(arr[i]) === idStr) found = true
            else next.push(arr[i])
        }
        if (!found) next.push(idStr)
        return next
    }
    function hasId(arr, idStr) {
        for (var i = 0; i < arr.length; i++) if (String(arr[i]) === idStr) return true
        return false
    }

    function submitShare() {
        if (!hasCloud || !loggedIn || sending || sendSucceeded || totalTargets === 0) return
        sendError = ""
        cloudService.sendShare(shareType, shareTitle, messageField.text.trim(), sharePayload, shareType === "playlist" ? playlistMode : "", selectedGroupIds, selectedUserIds)
    }

    anchors.centerIn: Overlay.overlay
    width: 484; modal: true; focus: true; padding: 20; transformOrigin: Item.Center
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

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

    Overlay.modal: Rectangle { color: Theme.dark ? "#85000000" : "#44000000" }
    background: LiquidGlassSurface { radius: 18; variant: "elevated"; blurSource: root.blurSource; layoutEpoch: root.layoutEpoch }

    SequentialAnimation {
        id: sendSuccessAnim
        NumberAnimation { target: root; property: "sendSuccessScale"; from: 0.76; to: 1.1; duration: Motion.dur(170); easing.type: Motion.curveOvershoot; easing.overshoot: 1.45 }
        NumberAnimation { target: root; property: "sendSuccessScale"; to: 1.0; duration: Motion.dur(130); easing.type: Motion.curveMicro }
    }
    Timer { id: autoCloseTimer; interval: 550; onTriggered: root.close() }

    Connections {
        target: root.hasCloud ? cloudService : null
        function onShareSent(ok, msg) {
            if (!root.opened) return
            if (ok) { root.sendSucceeded = true; root.sendError = ""; sendSuccessAnim.restart(); autoCloseTimer.restart() }
            else root.sendError = (msg && String(msg).length > 0) ? String(msg) : "发送分享失败，请稍后重试"
        }
    }

    contentItem: ColumnLayout {
        spacing: 13

        RowLayout {
            Layout.fillWidth: true; spacing: 8
            Text { Layout.fillWidth: true; text: root.shareType === "playlist" ? "分享歌单给亲友" : "分享歌曲给亲友"; color: Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: 17; weight: Font.Bold } }
            SpringButton { iconName: "close"; iconSize: 11; variant: "circle"; implicitWidth: 26; implicitHeight: 26; onClicked: root.close() }
        }

        // Top preview card
        Rectangle {
            Layout.fillWidth: true; Layout.preferredHeight: 62; radius: 12; color: Theme.dark ? "#14FFFFFF" : "#08000000"; border.width: 1; border.color: Theme.hairline
            RowLayout {
                anchors { fill: parent; leftMargin: 10; rightMargin: 12 }
                spacing: 12
                CoverImage { Layout.preferredWidth: 44; Layout.preferredHeight: 44; radius: 8; sourceUrl: root.shareCover; fallbackSeed: root.shareTitle }
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 2
                    Text { Layout.fillWidth: true; elide: Text.ElideRight; text: root.shareTitle; color: Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: 14; weight: Font.DemiBold } }
                    Text { Layout.fillWidth: true; elide: Text.ElideRight; text: root.shareSubtitle; color: Theme.labelSecondary; font { family: Theme.fontFamily; pixelSize: 12 } }
                }
                Rectangle {
                    implicitWidth: typeLbl.implicitWidth + 14; implicitHeight: 22; radius: Theme.radiusPill; color: Theme.accentSoft
                    Text { id: typeLbl; anchors.centerIn: parent; text: root.shareType === "playlist" ? "歌单" : "单曲"; color: Theme.accent; font { family: Theme.fontFamily; pixelSize: 11; weight: Font.DemiBold } }
                }
            }
        }

        // Logged-out fallback
        ColumnLayout {
            visible: !root.loggedIn; Layout.fillWidth: true; Layout.topMargin: 8; Layout.bottomMargin: 8; spacing: 10
            Text { Layout.alignment: Qt.AlignHCenter; text: "登录后即可将喜欢的音乐分享给亲友组与好友"; color: Theme.labelSecondary; font { family: Theme.fontFamily; pixelSize: 13 } }
            SpringButton { Layout.alignment: Qt.AlignHCenter; text: "去登录云账号"; iconName: "user"; iconSize: 13; variant: "primary"; radius: Theme.radiusPill; implicitHeight: 34; horizontalPadding: 18; onClicked: { root.close(); root.openAccountRequested() } }
        }

        // Logged-in picker & message form
        ColumnLayout {
            visible: root.loggedIn; Layout.fillWidth: true; spacing: 11

            Flickable {
                Layout.fillWidth: true; Layout.preferredHeight: Math.min(220, Math.max(76, targetsCol.implicitHeight + 4))
                contentWidth: width; contentHeight: targetsCol.implicitHeight + 4; clip: true; boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: IrisonicScrollBar { width: 4 }

                ColumnLayout {
                    id: targetsCol; width: parent.width; spacing: 12

                    // Section 1: Groups
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 7
                        Text { text: "分享给整个组"; color: Theme.labelSecondary; font { family: Theme.fontFamily; pixelSize: 12; weight: Font.DemiBold } }
                        Flow {
                            Layout.fillWidth: true; spacing: 8
                            Repeater {
                                model: root.groups
                                delegate: Rectangle {
                                    id: groupPill; required property var modelData
                                    readonly property string gid: String(modelData.id || "")
                                    readonly property bool selected: root.hasId(root.selectedGroupIds, gid)
                                    property real bounceScale: 1.0

                                    implicitWidth: gRow.implicitWidth + 20; implicitHeight: 32; radius: Theme.radiusPill
                                    color: selected ? Theme.accent : (gMouse.containsMouse ? Theme.pillHover : Theme.pillBg)
                                    border.width: 1; border.color: selected ? Theme.accent : Theme.hairline; scale: bounceScale
                                    Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durMicro) } }

                                    SequentialAnimation {
                                        id: groupBounce
                                        NumberAnimation { target: groupPill; property: "bounceScale"; from: 1.0; to: 1.06; duration: Motion.dur(110); easing.type: Easing.OutQuad }
                                        NumberAnimation { target: groupPill; property: "bounceScale"; to: 1.0; duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveOvershoot; easing.overshoot: 1.35 }
                                    }
                                    RowLayout {
                                        id: gRow; anchors.centerIn: parent; spacing: 6
                                        SpringButton { enabled: false; opacity: 1.0; iconName: groupPill.selected ? "check" : "users"; iconSize: 13; iconColor: groupPill.selected ? "#FFFFFF" : Theme.labelSecondary; implicitWidth: 14; implicitHeight: 14; horizontalPadding: 0 }
                                        Text { text: String(groupPill.modelData.name || "未命名组"); color: groupPill.selected ? "#FFFFFF" : Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: 12; weight: groupPill.selected ? Font.DemiBold : Font.Medium } }
                                    }
                                    MouseArea { id: gMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.selectedGroupIds = root.toggleId(root.selectedGroupIds, groupPill.gid); groupBounce.restart() } }
                                }
                            }
                        }
                        Text { visible: root.groups.length === 0; text: "暂未加入任何亲友组，请联系管理员分配分组"; color: Theme.labelTertiary; font { family: Theme.fontFamily; pixelSize: 12 } }
                    }

                    // Section 2: Specific Members
                    ColumnLayout {
                        visible: root.uniqueMembers.length > 0; Layout.fillWidth: true; spacing: 7
                        Text { text: "分享给组内指定人"; color: Theme.labelSecondary; font { family: Theme.fontFamily; pixelSize: 12; weight: Font.DemiBold } }
                        Flow {
                            Layout.fillWidth: true; spacing: 8
                            Repeater {
                                model: root.uniqueMembers
                                delegate: Rectangle {
                                    id: memChip; required property var modelData
                                    readonly property string uid: String(modelData.id || "")
                                    readonly property bool selected: root.hasId(root.selectedUserIds, uid)
                                    readonly property string displayName: String(modelData.nickname || modelData.username || "成员")
                                    property real chipScale: 1.0

                                    implicitWidth: mRow.implicitWidth + 18; implicitHeight: 38; radius: Theme.radiusPill
                                    color: selected ? Theme.accentSoft : (mMouse.containsMouse ? Theme.rowHover : (Theme.dark ? "#12FFFFFF" : "#08000000"))
                                    border.width: selected ? 1.5 : 1; border.color: selected ? Theme.accent : Theme.hairline; scale: chipScale
                                    Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durMicro) } }
                                    Behavior on border.color { ColorAnimation { duration: Motion.dur(Motion.durMicro) } }

                                    SequentialAnimation {
                                        id: memBounce
                                        NumberAnimation { target: memChip; property: "chipScale"; from: 1.0; to: 1.06; duration: Motion.dur(110); easing.type: Easing.OutQuad }
                                        NumberAnimation { target: memChip; property: "chipScale"; to: 1.0; duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveOvershoot; easing.overshoot: 1.35 }
                                    }
                                    RowLayout {
                                        id: mRow; anchors { verticalCenter: parent.verticalCenter; left: parent.left; leftMargin: 6 } spacing: 7
                                        Item {
                                            Layout.preferredWidth: 26; Layout.preferredHeight: 26
                                            CoverImage { anchors.fill: parent; radius: 13; sourceUrl: String(memChip.modelData.avatarUrl || ""); fallbackSeed: memChip.uid; posterTitle: String(memChip.modelData.avatarUrl || "").length === 0 ? memChip.displayName.slice(0, 1).toUpperCase() : "" }
                                            Rectangle {
                                                visible: memChip.selected; anchors { right: parent.right; bottom: parent.bottom; margins: -2 } width: 13; height: 13; radius: 7; color: Theme.accent; border.width: 1.5; border.color: Theme.elevatedSurface
                                                SpringButton { anchors.centerIn: parent; enabled: false; opacity: 1.0; iconName: "check"; iconSize: 8; iconColor: "#FFFFFF"; horizontalPadding: 0 }
                                            }
                                        }
                                        Text { text: memChip.displayName; color: memChip.selected ? Theme.accent : Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: 12; weight: memChip.selected ? Font.DemiBold : Font.Medium } }
                                    }
                                    MouseArea { id: mMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.selectedUserIds = root.toggleId(root.selectedUserIds, memChip.uid); memBounce.restart() } }
                                }
                            }
                        }
                    }
                }
            }

            // Playlist mode toggle
            RowLayout {
                visible: root.shareType === "playlist"; Layout.fillWidth: true; spacing: 8
                Text { Layout.fillWidth: true; text: "歌单分享模式"; color: Theme.labelSecondary; font { family: Theme.fontFamily; pixelSize: 12; weight: Font.Medium } }
                Rectangle {
                    Layout.preferredWidth: 204; Layout.preferredHeight: 32; radius: Theme.radiusPill; color: Theme.dark ? "#16FFFFFF" : "#0D000000"; border.width: 1; border.color: Theme.hairline
                    Rectangle { y: 3; height: parent.height - 6; width: (parent.width - 6) / 2; x: root.playlistMode === "snapshot" ? 3 : (3 + width); radius: Theme.radiusPill; color: Theme.accent; Behavior on x { SpringAnimation { spring: Motion.springSnappyK; damping: Motion.springSnappyDamp; epsilon: 0.2 } } }
                    RowLayout {
                        anchors { fill: parent; leftMargin: 3; rightMargin: 3 }
                        spacing: 0
                        Repeater {
                            model: [{ id: "snapshot", label: "歌单快照" }, { id: "live", label: "实时同步歌单" }]
                            delegate: Item {
                                required property var modelData; Layout.fillWidth: true; Layout.fillHeight: true
                                Text { anchors.centerIn: parent; text: modelData.label; color: root.playlistMode === modelData.id ? "#FFFFFF" : Theme.labelSecondary; font { family: Theme.fontFamily; pixelSize: 12; weight: Font.DemiBold } }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.playlistMode = modelData.id }
                            }
                        }
                    }
                }
            }

            TextField {
                id: messageField; Layout.fillWidth: true; Layout.preferredHeight: 38
                placeholderText: "附言（可选），例如：这首歌超好听，推荐给你…"; placeholderTextColor: Theme.labelTertiary
                color: Theme.labelPrimary; selectionColor: Theme.accent; selectedTextColor: "#FFFFFF"
                font { family: Theme.fontFamily; pixelSize: 13 } leftPadding: 12; rightPadding: 12; onAccepted: root.submitShare()
                background: Rectangle { radius: 10; color: Theme.inputSurface; border.width: 1; border.color: messageField.activeFocus ? Theme.accent : Theme.inputBorder; Behavior on border.color { ColorAnimation { duration: Motion.dur(Motion.durMicro) } } }
            }

            Text { visible: root.sendError.length > 0; Layout.fillWidth: true; text: root.sendError; color: Theme.danger; wrapMode: Text.Wrap; font { family: Theme.fontFamily; pixelSize: 12 } }

            RowLayout {
                Layout.fillWidth: true; Layout.topMargin: 2; spacing: 8
                Text { Layout.fillWidth: true; Layout.alignment: Qt.AlignVCenter; elide: Text.ElideRight; text: root.totalTargets > 0 ? ("已选 " + root.selectedGroupIds.length + " 个组 · " + root.selectedUserIds.length + " 位好友") : "请选择至少一个组或好友"; color: Theme.labelTertiary; font { family: Theme.fontFamily; pixelSize: 12 } }
                SpringButton { Layout.alignment: Qt.AlignVCenter; text: "取消"; variant: "pill"; radius: Theme.radiusPill; fontSize: 13; implicitHeight: 34; onClicked: root.close() }
                Rectangle {
                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: sendBtnRow.implicitWidth + 28; implicitHeight: 34; radius: Theme.radiusPill
                    color: root.sendSucceeded ? Theme.success : (root.totalTargets === 0 ? Theme.pillBg : (sendMouse.containsMouse && !root.sending ? Theme.accentHover : Theme.accent))
                    border.width: root.totalTargets === 0 && !root.sendSucceeded ? 1 : 0
                    border.color: Theme.hairline
                    scale: root.sendSucceeded ? root.sendSuccessScale : (sendMouse.pressed && root.totalTargets > 0 && !root.sending ? Motion.pressScaleButton : 1.0)
                    Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveSnappy } }
                    Behavior on scale { SpringAnimation { spring: Motion.springMicroK; damping: Motion.springMicroDamp; epsilon: Motion.springMicroEps } }
                    RowLayout {
                        id: sendBtnRow; anchors.centerIn: parent; spacing: 6
                        SpringButton { Layout.alignment: Qt.AlignVCenter; Layout.preferredWidth: 14; Layout.preferredHeight: 14; enabled: false; opacity: 1.0; loading: root.sending && !root.sendSucceeded; iconName: root.sendSucceeded ? "check" : "send"; iconSize: 13; iconColor: root.totalTargets === 0 && !root.sendSucceeded ? Theme.labelTertiary : "#FFFFFF"; implicitWidth: 14; implicitHeight: 14; horizontalPadding: 0 }
                        Text { Layout.alignment: Qt.AlignVCenter; verticalAlignment: Text.AlignVCenter; text: root.sendSucceeded ? "已发送" : (root.sending ? "发送中…" : "发送分享"); color: root.totalTargets === 0 && !root.sendSucceeded ? Theme.labelTertiary : "#FFFFFF"; font { family: Theme.fontFamily; pixelSize: 13; weight: Font.DemiBold } }
                    }
                    MouseArea { id: sendMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: (root.totalTargets > 0 && !root.sending && !root.sendSucceeded) ? Qt.PointingHandCursor : Qt.ArrowCursor; onClicked: root.submitShare() }
                }
            }
        }
    }
}
