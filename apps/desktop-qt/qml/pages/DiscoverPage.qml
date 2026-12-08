import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Irisonic

Item {
    id: root

    property real bottomInset: 96
    signal searchKeywordRequested(string keyword)

    readonly property bool hasBrowse: typeof browseController !== "undefined" && browseController !== null
    readonly property string activeSource: hasBrowse ? (browseController.browseSource || "wy") : "wy"
    readonly property bool isLoading: hasBrowse ? browseController.browseLoading : false
    readonly property var sorts: hasBrowse ? browseController.browseSorts : []
    readonly property var hotTags: hasBrowse ? browseController.browseHotTags : []
    readonly property string selectedSortId: hasBrowse ? (browseController.selectedSortId || "") : ""
    readonly property string selectedTagId: hasBrowse ? (browseController.selectedTagId || "") : ""
    readonly property var songLists: hasBrowse ? browseController.browseSongLists : []
    readonly property var leaderboards: hasBrowse ? browseController.browseLeaderboards : []

    readonly property var sourceTabs: [
        { code: "wy", label: "网易云" },
        { code: "tx", label: "QQ音乐" },
        { code: "kg", label: "酷狗" },
        { code: "kw", label: "酷我" },
        { code: "mg", label: "咪咕" }
    ]

    function ensureBrowseLoaded() {
        if (!visible || !hasBrowse)
            return
        browseController.loadBrowse()
    }

    function cardCaption(item) {
        if (!item)
            return ""
        var author = String(item.author || item.subtitle || "").trim()
        var plays = String(item.playCount || "").trim()
        if (author.length > 0 && plays.length > 0) return author + " · " + plays
        if (author.length > 0) return author
        if (plays.length > 0) return plays + " 播放"
        return Theme.sourceLabel(String(item.source || root.activeSource))
    }

    function openPlaylistCard(item) {
        if (hasBrowse && item)
            browseController.openSongListDetail(String(item.source || root.activeSource), String(item.id || ""), item)
    }

    Component.onCompleted: ensureBrowseLoaded()
    onVisibleChanged: ensureBrowseLoaded()

    Flickable {
        id: discoverFlick
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: contentColumn.implicitHeight + root.bottomInset + 32
        boundsBehavior: Flickable.StopAtBounds
        flickDeceleration: 2800

        ScrollBar.vertical: IrisonicScrollBar {}

        ColumnLayout {
            id: contentColumn
            x: 32
            y: 8
            width: Math.max(0, discoverFlick.width - 64)
            spacing: 22

            readonly property int gridGap: 18
            readonly property int gridColumns: Math.max(3, Math.floor((width + gridGap) / 184))
            readonly property int cardSize: Math.max(128, Math.floor((width - gridGap * (gridColumns - 1)) / gridColumns))

            // Header Row: "新发现" + Segmented 5-Source Switcher + Refresh
            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Text {
                        text: "新发现"
                        color: Theme.labelPrimary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.sizeHero
                        font.weight: Font.Bold
                    }
                    Text {
                        Layout.fillWidth: true
                        text: Theme.sourceLabel(root.activeSource) + " · 官方榜单与编辑精选歌单"
                        color: Theme.labelSecondary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.sizeSubhead
                        elide: Text.ElideRight
                    }
                }

                Rectangle {
                    implicitWidth: sourcePillRow.implicitWidth + 8
                    implicitHeight: 36
                    radius: Theme.radiusPill
                    color: Theme.secondarySurface
                    border.width: 1
                    border.color: Theme.hairline

                    RowLayout {
                        id: sourcePillRow
                        anchors.centerIn: parent
                        spacing: 3
                        Repeater {
                            model: root.sourceTabs
                            delegate: SpringButton {
                                required property var modelData
                                text: modelData.label
                                variant: "pill"
                                active: root.activeSource === modelData.code
                                fontSize: Theme.sizeCaption
                                fontWeight: active ? Font.DemiBold : Font.Medium
                                implicitHeight: 28
                                horizontalPadding: 12
                                onClicked: if (root.hasBrowse) browseController.loadBrowse(modelData.code)
                            }
                        }
                    }
                }

                SpringButton {
                    iconName: "refresh"; iconSize: 15; variant: "pill"
                    loading: root.isLoading
                    implicitWidth: 34; implicitHeight: 34; radius: 17; horizontalPadding: 0
                    tooltipText: "刷新当前音源"
                    onClicked: if (root.hasBrowse) browseController.loadBrowse(root.activeSource)
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: Theme.hairline }

            // Official Charts Skeleton (prevents layout jump on initial load)
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 12
                visible: root.isLoading && root.leaderboards.length === 0

                Text {
                    text: "官方榜单"; color: Theme.labelPrimary
                    font.family: Theme.fontFamily; font.pixelSize: Theme.sizeSection; font.weight: Font.Bold
                }

                Item {
                    Layout.fillWidth: true; implicitHeight: 222; clip: true
                    Row {
                        spacing: 16; y: 6
                        Repeater {
                            model: 5
                            delegate: Column {
                                required property int index
                                width: 158; spacing: 8
                                Rectangle {
                                    width: 158; height: 158; radius: 10
                                    color: Theme.secondarySurface; border.width: 1; border.color: Theme.hairline
                                    SequentialAnimation on opacity {
                                        running: root.isLoading && root.leaderboards.length === 0 && root.visible
                                        loops: Animation.Infinite
                                        NumberAnimation { to: 0.45; duration: 720 + index * 80; easing.type: Easing.InOutSine }
                                        NumberAnimation { to: 0.90; duration: 720 + index * 80; easing.type: Easing.InOutSine }
                                    }
                                }
                                Rectangle { width: 112; height: 12; radius: 6; color: Theme.secondarySurface }
                                Rectangle { width: 74; height: 10; radius: 5; color: Theme.secondarySurface; opacity: 0.72 }
                            }
                        }
                    }
                }
            }

            // Official Charts Shelf: 官方榜单
            MediaShelf {
                Layout.fillWidth: true
                visible: root.leaderboards.length > 0
                title: "官方榜单"
                showChevron: false
                cardKind: "square"
                squareSize: 158
                itemSpacing: 16
                items: root.leaderboards
                opacity: root.isLoading ? 0.62 : 1.0
                Behavior on opacity { NumberAnimation { duration: 160 } }

                onItemClicked: (item, index) => {
                    if (root.hasBrowse && item)
                        browseController.openLeaderboardDetail(String(item.source || root.activeSource), String(item.bangid || item.id || ""), item)
                }
                onItemPlayClicked: (item, index) => { if (root.hasBrowse && item) browseController.playCardItem(item) }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: Theme.hairline; visible: root.leaderboards.length > 0 || root.isLoading }

            // Curated Playlists Header + Sort Pills + Hot Tag Filter Bar
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    Row {
                        Layout.fillWidth: true
                        spacing: 10
                        Text {
                            text: "精选歌单"; color: Theme.labelPrimary
                            font.family: Theme.fontFamily; font.pixelSize: Theme.sizeSection; font.weight: Font.Bold
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Text {
                            visible: root.songLists.length > 0
                            text: root.songLists.length + " 张歌单"
                            color: Theme.labelTertiary
                            font.family: Theme.fontFamily; font.pixelSize: Theme.sizeCaption
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }

                    Row {
                        spacing: 6
                        visible: root.sorts.length > 0
                        Repeater {
                            model: root.sorts
                            delegate: SpringButton {
                                required property var modelData
                                readonly property string sortId: String(modelData.id || "")
                                text: String(modelData.name || "")
                                variant: "pill"
                                active: root.selectedSortId === sortId
                                fontSize: Theme.sizeCaption
                                fontWeight: active ? Font.DemiBold : Font.Medium
                                implicitHeight: 28; horizontalPadding: 12
                                onClicked: if (root.hasBrowse) browseController.selectBrowseFilter(sortId, root.selectedTagId)
                            }
                        }
                    }
                }

                Flickable {
                    Layout.fillWidth: true; implicitHeight: 32
                    contentWidth: tagRow.implicitWidth; contentHeight: 32
                    flickableDirection: Flickable.HorizontalFlick
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true

                    Row {
                        id: tagRow
                        spacing: 8
                        anchors.verticalCenter: parent.verticalCenter

                        SpringButton {
                            text: "全部"; variant: "pill"
                            active: root.selectedTagId.length === 0
                            fontSize: Theme.sizeCaption
                            fontWeight: active ? Font.DemiBold : Font.Medium
                            implicitHeight: 28; horizontalPadding: 13
                            onClicked: if (root.hasBrowse) browseController.selectBrowseFilter(root.selectedSortId, "")
                        }

                        Repeater {
                            model: root.hotTags
                            delegate: SpringButton {
                                required property var modelData
                                readonly property string tagId: String(modelData.id || "")
                                text: String(modelData.name || "")
                                variant: "pill"
                                active: root.selectedTagId === tagId
                                fontSize: Theme.sizeCaption
                                fontWeight: active ? Font.DemiBold : Font.Medium
                                implicitHeight: 28; horizontalPadding: 13
                                onClicked: if (root.hasBrowse) browseController.selectBrowseFilter(root.selectedSortId, tagId)
                            }
                        }
                    }
                }
            }

            // Responsive Skeleton Grid while loading with empty songLists
            Grid {
                Layout.fillWidth: true
                columns: contentColumn.gridColumns
                columnSpacing: contentColumn.gridGap; rowSpacing: 22
                visible: root.isLoading && root.songLists.length === 0

                Repeater {
                    model: contentColumn.gridColumns * 2
                    delegate: Column {
                        required property int index
                        width: contentColumn.cardSize; spacing: 8
                        Rectangle {
                            width: contentColumn.cardSize; height: contentColumn.cardSize; radius: 12
                            color: Theme.secondarySurface; border.width: 1; border.color: Theme.hairline
                            SequentialAnimation on opacity {
                                running: root.isLoading && root.songLists.length === 0 && root.visible
                                loops: Animation.Infinite
                                NumberAnimation { to: 0.45; duration: 720 + (index % 4) * 90; easing.type: Easing.InOutSine }
                                NumberAnimation { to: 0.90; duration: 720 + (index % 4) * 90; easing.type: Easing.InOutSine }
                            }
                        }
                        Rectangle { width: parent.width * 0.82; height: 13; radius: 6; color: Theme.secondarySurface }
                        Rectangle { width: parent.width * 0.54; height: 11; radius: 5; color: Theme.secondarySurface; opacity: 0.72 }
                    }
                }
            }

            // Responsive Multi-Column Curated Playlist Cover Grid
            Grid {
                Layout.fillWidth: true
                columns: contentColumn.gridColumns
                columnSpacing: contentColumn.gridGap; rowSpacing: 22
                visible: root.songLists.length > 0
                opacity: root.isLoading ? 0.55 : 1.0
                Behavior on opacity { NumberAnimation { duration: 160 } }

                Repeater {
                    model: root.songLists
                    delegate: Item {
                        id: plCard
                        required property var modelData
                        width: contentColumn.cardSize
                        height: contentColumn.cardSize + 60
                        readonly property bool hovered: cardHover.hovered

                        HoverHandler { id: cardHover }

                        ColumnLayout {
                            anchors.fill: parent
                            spacing: 8

                            Item {
                                Layout.preferredWidth: contentColumn.cardSize
                                Layout.preferredHeight: contentColumn.cardSize
                                scale: plCard.hovered ? 1.018 : 1.0
                                Behavior on scale { SpringAnimation { spring: 4.5; damping: 0.55 } }

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.topMargin: 4; anchors.leftMargin: 2; anchors.rightMargin: 2; anchors.bottomMargin: -5
                                    radius: 13; color: Theme.shadowTint
                                    opacity: plCard.hovered ? (Theme.dark ? 0.42 : 0.24) : (Theme.dark ? 0.22 : 0.12)
                                    Behavior on opacity { NumberAnimation { duration: 160 } }
                                }

                                CoverImage {
                                    anchors.fill: parent; radius: 12
                                    sourceUrl: String(plCard.modelData.coverImageUrl || plCard.modelData.picUrl || "")
                                    fallbackSeed: String(plCard.modelData.id || plCard.modelData.name || "")
                                }

                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: root.openPlaylistCard(plCard.modelData)
                                }

                                SpringButton {
                                    anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 9
                                    width: 36; height: 36; horizontalPadding: 0; radius: 18
                                    variant: "glass"; iconName: "play"; iconSize: 15; iconColor: "#FFFFFF"
                                    hoverBgOverride: Theme.accent; tooltipText: "播放歌单"
                                    opacity: plCard.hovered ? 1.0 : 0.0; visible: opacity > 0.01
                                    Behavior on opacity { NumberAnimation { duration: 150 } }
                                    onClicked: if (root.hasBrowse) browseController.playCardItem(plCard.modelData)
                                }
                            }

                            Item {
                                Layout.fillWidth: true; Layout.preferredHeight: 52

                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: root.openPlaylistCard(plCard.modelData)
                                }

                                ColumnLayout {
                                    anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                    spacing: 3
                                    Text {
                                        Layout.fillWidth: true
                                        text: String(plCard.modelData.title || plCard.modelData.name || "精选歌单")
                                        color: Theme.labelPrimary; font.family: Theme.fontFamily
                                        font.pixelSize: 13; font.weight: Font.Medium
                                        maximumLineCount: 2; wrapMode: Text.WordWrap; elide: Text.ElideRight; lineHeight: 1.2
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: root.cardCaption(plCard.modelData)
                                        color: Theme.labelSecondary; font.family: Theme.fontFamily
                                        font.pixelSize: Theme.sizeCaption; elide: Text.ElideRight
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Clean Empty State when loaded with zero results
            ColumnLayout {
                Layout.fillWidth: true; Layout.topMargin: 28; Layout.bottomMargin: 28; spacing: 12
                visible: !root.isLoading && root.songLists.length === 0

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: "当前分类暂无精选歌单"; color: Theme.labelSecondary
                    font.family: Theme.fontFamily; font.pixelSize: Theme.sizeHeadline; font.weight: Font.Medium
                }

                SpringButton {
                    Layout.alignment: Qt.AlignHCenter
                    text: "重新加载"; iconName: "refresh"; variant: "pill"; fontSize: Theme.sizeSubhead
                    onClicked: if (root.hasBrowse) browseController.loadBrowse(root.activeSource)
                }
            }
        }
    }
}
