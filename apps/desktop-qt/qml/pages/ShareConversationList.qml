import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Irisonic

Item {
    id: root

    required property var conversations
    required property string selectedKey
    required property int unreadCount
    signal conversationSelected(string key)

    property string filter: "all"
    readonly property string query: search.text.trim().toLowerCase()
    readonly property var visibleConversations: conversations.filter(conversation =>
        (filter === "all" || conversation.group === (filter === "groups"))
        && conversation.name.toLowerCase().includes(query))

    function revealNotification(key) {
        if (visibleConversations.some(conversation => conversation.key === key)) return
        filter = "all"
        search.clear()
    }

    function localDate(timestamp) {
        const value = Number(timestamp)
        return new Date(value < 1e12 ? value * 1000 : value)
    }

    function latestTime(timestamp) {
        if (!timestamp) return ""
        const date = localDate(timestamp)
        const today = new Date()
        if (date.toDateString() === today.toDateString()) return Qt.formatTime(date, "HH:mm")
        today.setDate(today.getDate() - 1)
        if (date.toDateString() === today.toDateString()) return "昨天"
        return Qt.formatDate(date, "M/d")
    }

    function nameOf(person, fallback) {
        return String(person.nickname || person.username || fallback)
    }

    function addPerson(index, person, selfId) {
        if (!person || !person.id || String(person.id) === selfId) return null
        const key = "user:" + person.id
        const conversation = index[key] ?? (index[key] = { key, group: false, name: "", avatarUrl: "", rows: [] })
        if (!conversation.name) conversation.name = nameOf(person, "")
        if (!conversation.avatarUrl) conversation.avatarUrl = String(person.avatarUrl || "")
        return conversation
    }

    function addGroup(index, id, name) {
        if (!id) return null
        const key = "group:" + id
        const conversation = index[key] ?? (index[key] = { key, group: true, name: "", avatarUrl: "", rows: [] })
        if (!conversation.name && name) conversation.name = String(name)
        return conversation
    }

    function addShare(index, share, selfId) {
        const incoming = share.direction === "incoming"
        const sender = incoming ? addPerson(index, share.sender, selfId) : null
        const deliveries = incoming ? [share] : Array.from(share.recipients)
        const rows = Object.create(null)
        for (const delivery of deliveries) {
            const conversation = delivery.groupId || delivery.targetType === "group"
                ? addGroup(index, delivery.groupId, delivery.groupName)
                : (incoming ? sender : addPerson(index, delivery.user, selfId))
            if (!conversation) continue
            if (!rows[conversation.key]) {
                rows[conversation.key] = { share, recipients: [] }
                conversation.rows.push(rows[conversation.key])
            }
            if (!incoming) rows[conversation.key].recipients.push(delivery)
        }
    }

    function buildConversations(groups, shares, selfId, previous) {
        const index = Object.create(null)
        for (const group of Array.from(groups)) {
            addGroup(index, group.id, group.name)
            for (const member of Array.from(group.members)) addPerson(index, member, selfId)
        }
        for (const share of Array.from(shares)) addShare(index, share, selfId)
        for (const conversation of previous) {
            if (conversation.group && conversation.seenInTimeline && !index[conversation.key]) {
                const retained = addGroup(index, conversation.key.slice("group:".length), conversation.name)
                retained.seenInTimeline = true
            }
        }
        const entries = Object.values(index)
        for (const conversation of entries) {
            if (!conversation.name) conversation.name = conversation.group ? "群组" : "好友"
            labelRows(conversation.rows)
            const latest = conversation.rows[conversation.rows.length - 1]?.share
            conversation.latest = latest
            conversation.seenInTimeline = conversation.seenInTimeline || Boolean(latest)
            conversation.summary = latest ? preview(latest, conversation.group) : ""
        }
        entries.sort((a, b) => Number(b.latest?.createdAt || 0) - Number(a.latest?.createdAt || 0)
                     || Number(Boolean(b.latest)) - Number(Boolean(a.latest))
                     || a.name.localeCompare(b.name) || a.key.localeCompare(b.key))
        return entries
    }

    function labelRows(rows) {
        let previousDay = ""
        for (const row of rows) {
            const ts = row.share.createdAt
            const day = ts ? Qt.formatDate(localDate(ts), "yyyy年M月d日") : ""
            row.dateLabel = day === previousDay ? "" : day
            previousDay = day
        }
        return rows
    }

    function scopedRows(items) {
        return labelRows(Array.from(items, share => ({ share, recipients: share.recipients || [] })))
    }

    function directoryEntries(items) {
        return Array.from(items, item => ({
            key: item.key, group: item.group, name: item.name, avatarUrl: item.avatarUrl,
            latest: item.latest, unreadCount: item.unreadCount,
            summary: item.latest?.shareId ? preview(item.latest, false) : ""
        }))
    }

    function preview(share, group) {
        const title = String(share.title || "").trim()
        const kind = share.shareType === "playlist" ? "歌单" : "歌曲"
        const body = share.revokedAt ? "已撤回分享" : (String(share.message || "").trim().replace(/\s+/g, " ")
                     || (title ? kind + " · " + title : "分享了" + kind))
        if (share.direction === "outgoing") return "我：" + body
        if (group) return nameOf(share.sender || ({}), "好友") + "：" + body
        return body
    }

    onSelectedKeyChanged: Qt.callLater(list.revealSelection)

    ColumnLayout {
        id: tools
        anchors { top: parent.top; left: parent.left; right: parent.right; margins: 14 }
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            Text {
                Layout.fillWidth: true
                text: "亲友分享"
                color: Theme.labelPrimary
                font { family: Theme.fontFamily; pixelSize: Theme.sizeHero; weight: Font.Bold }
            }
            Text {
                visible: root.unreadCount > 0
                text: root.unreadCount + " 未读"
                color: Theme.accent
                font { family: Theme.fontFamily; pixelSize: 12 }
            }
        }

        TextField {
            id: search
            Layout.fillWidth: true
            Layout.preferredHeight: 34
            placeholderText: "搜索好友或群组"
            placeholderTextColor: Theme.labelSecondary
            color: Theme.labelPrimary
            selectionColor: Theme.accent
            selectedTextColor: Theme.accentPillText
            font { family: Theme.fontFamily; pixelSize: 13 }
            leftPadding: 32
            rightPadding: 8
            Accessible.name: placeholderText
            background: Rectangle {
                radius: Theme.radiusControl
                color: Theme.pillBg
                border.color: search.activeFocus ? Theme.accentBorder : "transparent"
                SpringButton {
                    anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                    enabled: false
                    opacity: 1
                    iconName: "search"; iconSize: 14; iconColor: Theme.labelSecondary
                    width: 16; height: 16; horizontalPadding: 0
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            ButtonGroup { id: filters }
            Repeater {
                model: [{ key: "all", label: "全部" }, { key: "friends", label: "好友" },
                        { key: "groups", label: "群组" }]
                delegate: Button {
                    id: filterButton
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.preferredHeight: 30
                    text: modelData.label
                    checkable: true
                    checked: root.filter === modelData.key
                    ButtonGroup.group: filters
                    hoverEnabled: true
                    onClicked: root.filter = modelData.key
                    contentItem: Text {
                        text: filterButton.text
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        color: filterButton.checked ? Theme.accent : Theme.labelPrimary
                        font { family: Theme.fontFamily; pixelSize: 12; weight: Font.DemiBold }
                    }
                    background: Rectangle {
                        radius: Theme.radiusPill
                        color: filterButton.checked ? Theme.accentSoft
                              : (filterButton.hovered ? Theme.pillHover : Theme.pillBg)
                        border.color: filterButton.checked || filterButton.visualFocus ? Theme.accentBorder : "transparent"
                    }
                }
            }
        }
    }

    ListView {
        id: list
        anchors { top: tools.bottom; bottom: parent.bottom; left: parent.left; right: parent.right; margins: 14 }
        model: root.visibleConversations
        clip: true
        spacing: 3
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: IrisonicScrollBar { width: 5 }
        onModelChanged: Qt.callLater(revealSelection)

        function revealSelection() {
            const index = root.visibleConversations.findIndex(conversation => conversation.key === root.selectedKey)
            if (index < 0) return
            forceLayout()
            positionViewAtIndex(index, ListView.Contain)
        }

        delegate: ItemDelegate {
            id: contact
            required property var modelData
            width: ListView.view.width - 5
            height: 62
            padding: 8
            highlighted: root.selectedKey === modelData.key
            hoverEnabled: true
            Accessible.name: modelData.name + (modelData.group ? "，群组" : "")
            Accessible.description: modelData.summary
            onClicked: root.conversationSelected(modelData.key)

            background: Rectangle {
                radius: Theme.radiusControl
                color: contact.highlighted ? Theme.accentSoft
                    : (contact.hovered || contact.visualFocus ? Theme.rowHover : "transparent")
            }

            contentItem: RowLayout {
                spacing: 8
                CoverImage {
                    Layout.preferredWidth: 38
                    Layout.preferredHeight: 38
                    radius: 19
                    sourceUrl: contact.modelData.avatarUrl
                    fallbackSeed: contact.modelData.key
                    posterTitle: contact.modelData.group ? "组" : contact.modelData.name.slice(0, 1).toUpperCase()
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 3
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        Text {
                            Layout.fillWidth: true
                            text: contact.modelData.name
                            textFormat: Text.PlainText
                            color: Theme.labelPrimary
                            elide: Text.ElideRight
                            font { family: Theme.fontFamily; pixelSize: 13; weight: Font.DemiBold }
                        }
                        Text {
                            visible: text.length > 0
                            text: root.latestTime(contact.modelData.latest?.createdAt)
                            color: Theme.labelSecondary
                            font { family: Theme.fontFamily; pixelSize: 11 }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            Layout.fillWidth: true
                            visible: text.length > 0
                            text: contact.modelData.summary || (contact.modelData.group ? "群组" : "")
                            textFormat: Text.PlainText
                            color: Theme.labelSecondary
                            elide: Text.ElideRight
                            font { family: Theme.fontFamily; pixelSize: 11 }
                        }
                        Text {
                            visible: Number(contact.modelData.unreadCount || 0) > 0
                            text: String(contact.modelData.unreadCount || "")
                            color: Theme.accent
                            font { family: Theme.fontFamily; pixelSize: 11 }
                        }
                    }
                }
            }
        }
    }

    Text {
        anchors.centerIn: list
        visible: list.count === 0
        text: root.query || root.filter !== "all" ? "没有匹配的会话" : "暂无好友或群组"
        color: Theme.labelSecondary
        font { family: Theme.fontFamily; pixelSize: 12 }
    }
}
