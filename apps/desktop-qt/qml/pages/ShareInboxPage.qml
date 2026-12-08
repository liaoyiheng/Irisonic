import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Irisonic

Item {
    id: root

    property real bottomInset: 96
    signal openAccountRequested()
    signal shareCurrentTrackRequested(var track, string conversationKey)

    readonly property bool hasCloud: typeof cloudService !== "undefined" && cloudService !== null
    readonly property bool hasCtrl: typeof appController !== "undefined" && appController !== null
    readonly property bool hasLib: typeof libraryStore !== "undefined" && libraryStore !== null
    readonly property bool loggedIn: hasCloud && cloudService.loggedIn
    readonly property bool legacy: hasCloud && cloudService.legacyShareTimeline
    readonly property bool detached: hasCloud && cloudService.shareTimelineHasNewer
    readonly property bool busy: hasCloud && cloudService.shareTimelineBusy
    readonly property int unreadCount: hasCloud ? cloudService.unreadShareCount : 0
    readonly property bool hasOlder: hasCloud && cloudService.shareTimelineHasOlder

    readonly property var self: hasCloud ? cloudService.currentUser : ({})
    readonly property string selfId: String(self.id || "")
    property string conversationKey: ""
    property var conversations: []
    readonly property var selectedConversation: legacy ? findConversation(conversations, conversationKey)
        : (hasCloud ? conversations.find(entry => entry.key === cloudService.shareConversationKey) || null : null)
    property var timeline: []
    property string focusedShareId: ""
    property var scrollAnchor: null
    property var pendingPosition: null
    property bool openingNotification: false
    property double shareNow: 0

    function updateShareClock() {
        if (loggedIn) shareNow = cloudService.shareServerNow()
    }

    Timer {
        interval: 250
        repeat: true
        running: root.loggedIn && root.visible
        triggeredOnStart: true
        onTriggered: root.updateShareClock()
    }

    function findConversation(entries, key) {
        return entries.find(conversation => conversation.key === key) || entries[0] || null
    }

    function syncConversations() {
        if (!loggedIn) return
        if (legacy) syncTimeline(rememberScroll(false))
        else conversations = conversationList.directoryEntries(cloudService.shareConversations)
    }

    function syncTimeline(anchor) {
        if (!loggedIn) return
        updateShareClock()
        if (!legacy) {
            timeline = conversationList.scopedRows(cloudService.shareTimeline)
            queuePosition(anchor)
            return
        }
        const previousKey = selectedConversation?.key
        const entries = conversationList.buildConversations(cloudService.userGroups, cloudService.shareTimeline,
                                                           selfId, conversations)
        const selected = findConversation(entries, conversationKey)
        if (!conversationKey && selected?.latest) conversationKey = selected.key
        conversations = entries
        timeline = selected ? selected.rows : []
        queuePosition(selected?.key === previousKey ? anchor : { bottom: true })
    }

    function openLatest() {
        if (!loggedIn) return
        const cancelNotification = openingNotification
        openingNotification = false
        focusedShareId = ""
        queuePosition({ bottom: true })
        if (cancelNotification || detached) cloudService.showLatestShares()
    }

    function selectConversation(key) {
        const selected = conversations.find(conversation => conversation.key === key)
        if (!selected) return
        if (!legacy) {
            timelineList.loadedAtTop = false
            openingNotification = false
            focusedShareId = ""
            cloudService.selectShareConversation(key)
            return
        }
        conversationKey = key
        timeline = selected.rows
        timelineList.loadedAtTop = false
        openLatest()
    }

    function openAroundShare(shareId) {
        if (!loggedIn || !shareId) return
        openingNotification = true
        cloudService.openShareTimelineAround(String(shareId))
    }

    function positionShare(shareId) {
        if (!shareId) {
            timelineList.loadedAtTop = false
            focusedShareId = ""
            queuePosition({ bottom: true })
            return
        }
        if (!legacy) {
            conversationList.revealNotification(cloudService.shareConversationKey)
            timelineList.loadedAtTop = false
            focusedShareId = shareId
            queuePosition({ id: shareId, center: true })
            return
        }
        const containsShare = conversation => conversation.rows.some(row => row.share.shareId === shareId)
        const selected = selectedConversation && containsShare(selectedConversation)
            ? selectedConversation : conversations.find(containsShare)
        if (!selected) return
        conversationList.revealNotification(selected.key)
        conversationKey = selected.key
        timeline = selected.rows
        timelineList.loadedAtTop = false
        focusedShareId = shareId
        queuePosition({ id: shareId, center: true })
    }

    function rememberScroll(preserveAnchor) {
        if (pendingPosition) return pendingPosition
        if (!timeline.length || (!preserveAnchor && timelineList.atLatest && !detached))
            return { bottom: true }

        // The viewport can start inside the header or in the gap between two rows.
        let index = -1
        const scanEnd = timelineList.spacing + (timelineList.headerItem ? timelineList.headerItem.height : 0) + 1
        for (let y = 0; index < 0 && y <= scanEnd; ++y)
            index = timelineList.indexAt(timelineList.width / 2, timelineList.contentY + y)
        if (index < 0) return { bottom: timelineList.atLatest }
        const row = timelineList.itemAtIndex(index)
        return { id: timeline[index].share.shareId, nextId: timeline[index + 1]?.share.shareId,
                 index: index, offset: row ? timelineList.contentY - row.y - row.messageTop : 0 }
    }

    function queuePosition(position) {
        pendingPosition = position
        Qt.callLater(applyPosition)
    }

    function applyPosition() {
        const position = pendingPosition
        if (!position || !timelineList.visible || timelineList.height <= 0) return
        timelineList.movedByDrag = false
        timelineList.cancelFlick()
        timelineList.forceLayout()
        if (position.bottom) {
            timelineList.positionViewAtEnd()
        } else if (timeline.length > 0) {
            let index = timeline.findIndex(row => row.share.shareId === position.id)
            if (index < 0 && position.index !== undefined) {
                index = timeline.findIndex(row => row.share.shareId === position.nextId)
                if (index < 0) index = Math.min(position.index, timeline.length - 1)
            }
            if (index >= 0) {
                timelineList.positionViewAtIndex(index, position.center ? ListView.Center : ListView.Beginning)
                if (!position.center) {
                    timelineList.forceLayout()
                    const row = timelineList.itemAtIndex(index)
                    if (row) {
                        timelineList.contentY = row.y + row.messageTop + position.offset
                        timelineList.returnToBounds()
                    }
                }
            }
        }
        pendingPosition = null
    }

    function formatTime(ts) {
        if (!ts) return ""
        return Qt.formatTime(conversationList.localDate(ts), "HH:mm")
    }

    function extractCover(item) {
        var payload = item.payload || ({})
        return String(payload.coverImageUrl || (payload.tracks && payload.tracks.length > 0 &&
                      payload.tracks[0].coverImageUrl) || "")
    }

    function extractSubtitle(item) {
        var payload = item.payload || ({})
        if (item.shareType !== "playlist") return String(payload.singer || payload.artist || "单曲分享")
        var count = payload.tracks ? payload.tracks.length : 0
        return count + " 首歌曲 · " + (item.playlistMode === "live" ? "实时同步歌单" : "歌单快照")
    }

    function shareTracks(item) {
        const payload = item.payload || ({})
        const tracks = item.shareType === "playlist" ? (payload.tracks || []) : [payload]
        return tracks.filter(track => track && track.id)
    }

    function playSharedItem(item) {
        if (!hasCtrl) return
        const tracks = shareTracks(item)
        if (!tracks.length) return
        if (!item.readAt && item.deliveryId) cloudService.markShareRead(item.deliveryId)
        appController.playTrackFromList(tracks, 0)
    }

    function saveOrFavSharedItem(item) {
        if (!item.readAt && item.deliveryId) cloudService.markShareRead(item.deliveryId)
        if (item.shareType === "playlist") {
            cloudService.saveSharedPlaylistToLibrary(item)
        } else if (hasLib && item.payload) {
            var added = libraryStore.toggleFavorite(item.payload)
            if (hasCtrl) appController.notifyBanner(added ? "已加入「喜爱的歌曲」" : "已从「喜爱的歌曲」移除", false)
        }
    }

    Connections {
        target: root.hasCloud ? cloudService : null
        function onShareTimelineAboutToChange(preserveAnchor) {
            root.scrollAnchor = root.rememberScroll(preserveAnchor)
        }
        function onShareTimelineChanged() {
            root.syncTimeline(root.scrollAnchor || { bottom: true })
            root.scrollAnchor = null
        }
        function onShareConversationsChanged() { root.syncConversations() }
        function onGroupsChanged() { if (root.legacy) root.syncTimeline(root.rememberScroll(false)) }
        function onShareTimelinePositionRequested(shareId) { root.positionShare(shareId) }
        function onShareTimelineStateChanged() {
            root.updateShareClock()
            if (!root.busy) {
                root.openingNotification = false
                timelineList.loadedAtTop = false
            }
        }
    }
    onLoggedInChanged: {
        if (loggedIn) return
        conversations = []
        timeline = []
        conversationKey = ""
        focusedShareId = ""
        scrollAnchor = null
        pendingPosition = null
        openingNotification = false
    }
    onSelfIdChanged: Qt.callLater(syncProfile)
    function syncProfile() { if (legacy) syncTimeline(rememberScroll(false)) }
    Component.onCompleted: {
        if (!loggedIn) return
        syncConversations()
        syncTimeline({ bottom: true })
    }

    RowLayout {
        anchors { fill: parent; bottomMargin: root.bottomInset }
        spacing: 16

        ShareConversationList {
            id: conversationList
            Layout.preferredWidth: Math.max(160, Math.min(300, root.width * 0.36))
            Layout.fillHeight: true
            visible: root.loggedIn
            conversations: root.conversations
            selectedKey: root.selectedConversation?.key || ""
            unreadCount: root.unreadCount
            onConversationSelected: key => root.selectConversation(key)
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            ColumnLayout {
                anchors.centerIn: parent
                visible: !root.loggedIn
                spacing: 12
                Text { Layout.alignment: Qt.AlignHCenter; text: "亲友分享"; color: Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: Theme.sizeHero; weight: Font.Bold } }
                Text { Layout.alignment: Qt.AlignHCenter; text: "登录云账号，开启亲友音乐分享"; color: Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: 16; weight: Font.Bold } }
                SpringButton { Layout.alignment: Qt.AlignHCenter; text: "登录 Irisonic 账号"; iconName: "user"; variant: "primary"; onClicked: root.openAccountRequested() }
            }

            RowLayout {
                id: conversationHeader
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
                height: visible ? 44 : 0
                visible: root.loggedIn
                spacing: 6

                CoverImage {
                    visible: root.selectedConversation !== null && conversationHeader.width >= 260
                    Layout.preferredWidth: 42; Layout.preferredHeight: 42; radius: 21
                    sourceUrl: root.selectedConversation?.avatarUrl || ""
                    fallbackSeed: root.selectedConversation?.key || ""
                    posterTitle: root.selectedConversation?.group ? "组"
                        : (root.selectedConversation?.name || "").slice(0, 1).toUpperCase()
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 3
                    Text {
                        Layout.fillWidth: true
                        text: root.selectedConversation?.name || "会话"
                        textFormat: Text.PlainText
                        color: Theme.labelPrimary
                        elide: Text.ElideRight
                        font { family: Theme.fontFamily; pixelSize: Theme.sizeSection; weight: Font.DemiBold }
                    }
                    Text {
                        visible: root.selectedConversation !== null
                        text: root.selectedConversation?.group ? "群组" : "好友"
                        color: Theme.labelSecondary
                        font { family: Theme.fontFamily; pixelSize: Theme.sizeCaption }
                    }
                }
                SpringButton {
                    visible: root.selectedConversation !== null
                    enabled: root.hasCtrl && appController.hasCurrentTrack
                    text: conversationHeader.width >= 380 ? "分享当前歌曲" : ""
                    iconName: "share"; iconSize: 14; variant: "ghost"; active: true
                    fontSize: 12; horizontalPadding: text ? 10 : 0
                    tooltipText: enabled ? "分享当前歌曲" : "当前没有歌曲可分享"
                    onClicked: root.shareCurrentTrackRequested(appController.currentTrack, root.selectedConversation.key)
                }
                SpringButton {
                    visible: root.detached
                    enabled: !root.busy
                    text: conversationHeader.width >= 480 ? "载入最新" : ""
                    iconName: "chevronDown"; iconSize: 14; variant: "pill"
                    horizontalPadding: text ? 8 : 0
                    tooltipText: "载入最新"
                    onClicked: root.openLatest()
                }
                SpringButton {
                    iconName: "refresh"; iconSize: 14; variant: "pill"
                    implicitWidth: 34; horizontalPadding: 0; tooltipText: "刷新分享"
                    onClicked: cloudService.refreshShares()
                }
            }

            Rectangle {
                id: headerRule
                visible: conversationHeader.visible
                anchors { left: conversationHeader.left; right: conversationHeader.right; top: conversationHeader.bottom; topMargin: 8 }
                height: 1
                color: Theme.hairline
            }

            ListView {
                id: timelineList
                anchors { left: conversationHeader.left; right: conversationHeader.right; top: headerRule.bottom; bottom: parent.bottom; topMargin: 6 }
                visible: root.loggedIn
                model: root.timeline
                clip: true
                spacing: 14
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: IrisonicScrollBar {}
                readonly property bool atLatest: count === 0 || contentHeight <= height + 1 || atYEnd
                property real dragStartY: 0
                property bool movedByDrag: false
                property bool loadedAtTop: false

                function loadAtTop() {
                    if (!enabled || root.pendingPosition || root.busy || !root.hasOlder || !atYBeginning || loadedAtTop)
                        return
                    loadedAtTop = true
                    cloudService.loadOlderShares()
                }
                onVisibleChanged: if (visible) Qt.callLater(root.applyPosition)
                onHeightChanged: if (root.pendingPosition) Qt.callLater(root.applyPosition)
                onAtYBeginningChanged: if (!atYBeginning && !root.pendingPosition && moving) loadedAtTop = false
                onDragStarted: {
                    dragStartY = contentY
                    movedByDrag = true
                }
                onMovementEnded: {
                    const scrolledUp = movedByDrag && contentY < dragStartY
                    movedByDrag = false
                    if (scrolledUp) loadAtTop()
                }

                WheelHandler {
                    target: null
                    onWheel: event => {
                        const delta = event.pixelDelta.y || event.angleDelta.y
                        if (delta > 0 && timelineList.contentHeight > timelineList.height) {
                            if (!timelineList.atYBeginning) timelineList.loadedAtTop = false
                            Qt.callLater(timelineList.loadAtTop)
                        }
                        event.accepted = false
                    }
                }

                header: Item {
                    width: timelineList.width
                    height: root.hasOlder ? 42 : 0
                    SpringButton {
                        anchors.centerIn: parent
                        visible: root.hasOlder
                        enabled: !root.busy
                        text: root.busy ? "正在加载…" : "加载更早的分享"
                        variant: "pill"
                        onClicked: cloudService.loadOlderShares()
                    }
                }

                delegate: ShareMessage {
                    id: message
                    width: ListView.view.width
                    self: root.self
                    timeText: root.formatTime(share.createdAt)
                    coverSource: root.extractCover(share)
                    subtitle: root.extractSubtitle(share)
                    focused: share.shareId === root.focusedShareId
                    canPlay: root.hasCtrl && root.shareTracks(share).length > 0
                    canSave: share.shareType === "playlist" || (root.hasLib && root.shareTracks(share).length > 0)
                    shareNow: root.shareNow
                    useLegacyDeadline: root.legacy
                    onPlayRequested: root.playSharedItem(message.share)
                    onSaveRequested: root.saveOrFavSharedItem(message.share)
                    onDismissRequested: cloudService.dismissInboxShare(message.share.deliveryId)
                    onRevokeRequested: cloudService.revokeSentShare(message.share.shareId)
                    onReactionRequested: react => {
                        cloudService.toggleShareReact(message.share.deliveryId, react)
                        if (message.unread) cloudService.markShareRead(message.share.deliveryId)
                    }
                }
            }

            Text {
                anchors.centerIn: timelineList
                visible: root.loggedIn && timelineList.count === 0
                text: root.busy ? "正在加载分享…" : (root.hasOlder ? "已加载的记录中暂无此会话的分享" : "暂无分享")
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                color: Theme.labelSecondary
                font { family: Theme.fontFamily; pixelSize: 14 }
            }
            SpringButton {
                anchors { right: parent.right; bottom: parent.bottom; margins: 16 }
                visible: root.loggedIn && !root.pendingPosition && !timelineList.atLatest
                enabled: !root.busy
                iconName: "chevronDown"; iconSize: 18; variant: "pill"; radius: width / 2
                implicitWidth: 36; implicitHeight: 36; horizontalPadding: 0
                tooltipText: "回到已加载的最新分享"
                Accessible.role: Accessible.Button
                Accessible.name: tooltipText
                Accessible.onPressAction: if (enabled) root.openLatest()
                activeFocusOnTab: true
                Keys.onReturnPressed: clicked()
                Keys.onSpacePressed: clicked()
                onClicked: root.openLatest()
            }
        }
    }
}
