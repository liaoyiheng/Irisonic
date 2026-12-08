import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Irisonic

Item {
    id: root

    property real bottomInset: 96
    signal addToPlaylistRequested(var track)
    signal shareTrackRequested(var track)
    signal sharePlaylistRequested(string title, var tracks, string playlistId)

    readonly property bool hasBrowse: typeof browseController !== "undefined" && browseController !== null
    readonly property bool hasStore: typeof libraryStore !== "undefined" && libraryStore !== null
    readonly property bool hasApp: typeof appController !== "undefined" && appController !== null
    readonly property bool hasMedia: typeof mediaCacheService !== "undefined" && mediaCacheService !== null
    readonly property var headerInfo: (hasBrowse && browseController.detailHeader) ? browseController.detailHeader : ({})
    readonly property string detailKind: headerInfo.kind ? String(headerInfo.kind) : ""
    readonly property string localPlaylistId: headerInfo.localPlaylistId ? String(headerInfo.localPlaylistId) : ""
    readonly property string headerTitle: headerInfo.title ? String(headerInfo.title) : "未命名列表"
    readonly property string headerSubtitle: headerInfo.subtitle ? String(headerInfo.subtitle) : ""
    readonly property string headerMeta: headerInfo.meta ? String(headerInfo.meta) : ""
    readonly property string headerDesc: headerInfo.description ? String(headerInfo.description) : ""
    readonly property string headerCover: headerInfo.coverImageUrl ? String(headerInfo.coverImageUrl) : ""
    readonly property string headerSource: headerInfo.source ? String(headerInfo.source) : ""
    readonly property var tracksModel: (hasBrowse && browseController.filteredDetailTracks) ? browseController.filteredDetailTracks : []
    readonly property var albumsModel: hasBrowse ? browseController.detailAlbums : []
    readonly property bool isLoading: hasBrowse ? browseController.detailLoading : false
    readonly property string activeFilter: hasBrowse ? String(browseController.detailFilter || "") : ""
    readonly property string currentTrackId: (hasApp && appController.currentTrack && appController.currentTrack.id)
        ? String(appController.currentTrack.id) : ""
    readonly property bool isPlayingNow: hasApp ? appController.isPlaying : false
    readonly property int favVersion: hasStore ? libraryStore.favoriteCount : 0
    readonly property int playlistVersion: hasStore ? libraryStore.playlists.length : 0
    readonly property string onlinePlaylistKey: detailKind === "songlist" && headerInfo.id
        ? ("songlist:" + headerSource + ":" + String(headerInfo.id)) : ""
    readonly property bool onlinePlaylistSaved: playlistVersion >= 0 && hasStore && onlinePlaylistKey.length > 0
        && libraryStore.isOnlinePlaylistSaved(onlinePlaylistKey)

    function openRenameDialog() {
        renameInput.text = root.headerTitle
        renamePopup.open()
        Qt.callLater(function() { renameInput.forceActiveFocus(); renameInput.selectAll() })
    }

    function commitRename() {
        var trimmed = renameInput.text.trim()
        if (trimmed.length === 0 || root.localPlaylistId.length === 0 || !hasStore) return
        if (libraryStore.renamePlaylist(root.localPlaylistId, trimmed)) {
            if (hasApp) appController.notifyBanner("播放列表已重命名为 “" + trimmed + "”", false)
            renamePopup.close()
        }
    }

    component ColHeading: Text {
        color: Theme.labelTertiary
        font.family: Theme.fontFamily
        font.pixelSize: 11
        font.weight: Font.Medium
    }

    ListView {
        id: trackList
        anchors.fill: parent
        clip: true
        leftMargin: 32; rightMargin: 32; topMargin: 8; spacing: 1
        boundsBehavior: Flickable.DragAndOvershootBounds
        model: root.tracksModel

        ScrollBar.vertical: IrisonicScrollBar {}

        header: Item {
            id: headerContainer
            width: Math.max(0, trackList.width - trackList.leftMargin - trackList.rightMargin)
            height: headerCol.implicitHeight + 4
            readonly property bool wideLayout: width >= 680
            readonly property bool showAlbum: width >= 820
            readonly property bool showIndex: root.detailKind === "leaderboard"

            ColumnLayout {
                id: headerCol
                width: parent.width
                spacing: 0

                // Apple Music macOS Tahoe Hero Header
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 24

                    // 212x212 rounded artwork with soft ambient shadow
                    Item {
                        Layout.preferredWidth: 212; Layout.preferredHeight: 212; Layout.alignment: Qt.AlignVCenter
                        readonly property real artRadius: root.detailKind === "artist" ? 106 : 10
                        readonly property bool useFavPlate: root.detailKind === "favorites" && root.headerCover.length === 0

                        Rectangle {
                            anchors.fill: parent
                            anchors.topMargin: 8; anchors.leftMargin: 5; anchors.rightMargin: 5; anchors.bottomMargin: -8
                            radius: parent.artRadius + 2
                            color: Theme.shadowTint
                            opacity: Theme.dark ? 0.48 : 0.22
                        }

                        Rectangle {
                            visible: parent.useFavPlate
                            anchors.fill: parent
                            radius: parent.artRadius
                            border.width: 1; border.color: Theme.accentBorder
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: Theme.dark ? "#3A1621" : "#FFF0F3" }
                                GradientStop { position: 1.0; color: Theme.dark ? "#1F1218" : "#FFE2E8" }
                            }
                            SpringButton {
                                anchors.centerIn: parent; enabled: false; opacity: 1.0
                                width: 96; height: 96; horizontalPadding: 0
                                iconName: "starFilled"; iconSize: 78; iconColor: Theme.accent
                            }
                        }

                        CoverImage {
                            visible: !parent.useFavPlate
                            anchors.fill: parent
                            radius: parent.artRadius
                            sourceUrl: root.headerCover
                            fallbackSeed: root.detailKind === "leaderboard" && root.headerInfo.id
                                ? String(root.headerInfo.id)
                                : (root.headerTitle + "_" + root.detailKind)
                            posterEyebrow: root.detailKind === "leaderboard" && root.headerCover.length === 0 ? "TOP CHARTS" : ""
                            posterTitle: root.detailKind === "leaderboard" && root.headerCover.length === 0 ? root.headerTitle : ""
                        }
                    }

                    // Metadata & action column
                    ColumnLayout {
                        Layout.fillWidth: true; Layout.minimumHeight: 212; Layout.alignment: Qt.AlignVCenter
                        spacing: 5

                        Item { Layout.fillHeight: true; Layout.minimumHeight: 2; Layout.maximumHeight: 26 }

                        Text {
                            Layout.fillWidth: true
                            text: root.headerTitle
                            color: Theme.labelPrimary
                            font.family: Theme.fontFamily; font.pixelSize: 26; font.weight: Font.Bold
                            maximumLineCount: 2; wrapMode: Text.WordWrap; elide: Text.ElideRight; lineHeight: 1.15
                        }

                        Text {
                            visible: root.headerSubtitle.length > 0
                            Layout.fillWidth: true
                            text: root.headerSubtitle
                            color: Theme.accent
                            font.family: Theme.fontFamily; font.pixelSize: 15; font.weight: Font.Medium
                            elide: Text.ElideRight
                        }

                        Text {
                            visible: root.headerMeta.length > 0
                            Layout.fillWidth: true
                            text: root.headerMeta
                            color: Theme.labelTertiary
                            font.family: Theme.fontFamily; font.pixelSize: 12; font.weight: Font.Medium
                            elide: Text.ElideRight
                        }

                        Item { Layout.fillHeight: true; Layout.minimumHeight: 8 }

                        Text {
                            visible: root.headerDesc.length > 0
                            Layout.fillWidth: true
                            text: root.headerDesc
                            color: Theme.labelSecondary
                            font.family: Theme.fontFamily; font.pixelSize: 13
                            maximumLineCount: 2; wrapMode: Text.WordWrap; elide: Text.ElideRight; lineHeight: 1.35
                        }

                        // Action pills + local playlist controls + live filter box
                        RowLayout {
                            Layout.fillWidth: true; Layout.topMargin: 8; spacing: 8

                            SpringButton {
                                variant: "pill"; iconName: "play"; iconSize: 13
                                iconColor: Theme.accent; customTextColor: Theme.accent
                                text: "播放"; fontSize: 13; fontWeight: Font.DemiBold; radius: Theme.radiusPill
                                implicitHeight: 32; horizontalPadding: 20
                                enabled: root.tracksModel.length > 0
                                onClicked: if (root.hasApp) appController.playTrackFromList(root.tracksModel, 0)
                            }

                            SpringButton {
                                variant: "pill"; iconName: "shuffle"; iconSize: 13
                                iconColor: Theme.accent; customTextColor: Theme.accent
                                text: "随机播放"; fontSize: 13; fontWeight: Font.DemiBold; radius: Theme.radiusPill
                                implicitHeight: 32; horizontalPadding: 18
                                enabled: root.tracksModel.length > 0
                                onClicked: if (root.hasApp) appController.playShuffledList(root.tracksModel)
                            }

                            SpringButton {
                                visible: root.detailKind === "songlist"
                                variant: "pill"; active: root.onlinePlaylistSaved
                                iconName: root.onlinePlaylistSaved ? "starFilled" : "star"; iconSize: 13
                                iconColor: root.onlinePlaylistSaved ? Theme.accentPillText : Theme.labelSecondary
                                text: root.onlinePlaylistSaved ? "已收藏" : "收藏歌单"
                                fontSize: 13; fontWeight: Font.DemiBold; radius: Theme.radiusPill
                                implicitHeight: 32; horizontalPadding: 16
                                enabled: root.tracksModel.length > 0 && root.onlinePlaylistKey.length > 0
                                onClicked: {
                                    if (!root.hasStore) return
                                    var saved = libraryStore.toggleSaveOnlinePlaylist(root.onlinePlaylistKey,
                                        root.headerTitle, root.headerDesc, browseController.detailTracks)
                                    if (root.hasApp) appController.notifyBanner(saved ? "已收藏歌单到资料库" : "已取消收藏歌单", false)
                                }
                            }

                            SpringButton {
                                visible: root.detailKind === "songlist" || root.detailKind === "localPlaylist" || root.detailKind === "favorites"
                                variant: "pill"; iconName: "share"; iconSize: 13
                                text: "分享"; fontSize: 13; fontWeight: Font.Medium; radius: Theme.radiusPill
                                implicitHeight: 32; horizontalPadding: 14
                                enabled: root.tracksModel.length > 0
                                onClicked: root.sharePlaylistRequested(root.headerTitle, root.tracksModel, root.localPlaylistId)
                            }

                            SpringButton {
                                visible: root.detailKind === "localPlaylist" && root.localPlaylistId.length > 0
                                variant: "pill"; text: "重命名"; fontSize: 13; radius: Theme.radiusPill
                                implicitHeight: 32; horizontalPadding: 14
                                onClicked: root.openRenameDialog()
                            }

                            SpringButton {
                                visible: root.detailKind === "localPlaylist" && root.localPlaylistId.length > 0
                                variant: "danger"; iconName: "trash"; iconSize: 13; text: "删除"
                                fontSize: 13; radius: Theme.radiusPill; implicitHeight: 32; horizontalPadding: 14
                                onClicked: {
                                    if (root.hasStore && libraryStore.deletePlaylist(root.localPlaylistId)) {
                                        if (root.hasApp) appController.notifyBanner("已删除播放列表", false)
                                        if (root.hasBrowse) browseController.closeDetail()
                                    }
                                }
                            }

                            Item { Layout.fillWidth: true }

                            Rectangle {
                                Layout.preferredWidth: Math.min(220, Math.max(140, headerContainer.width * 0.24))
                                Layout.preferredHeight: 30
                                radius: Theme.radiusPill
                                color: Theme.inputSurface
                                border.width: 1; border.color: filterField.activeFocus ? Theme.accent : Theme.inputBorder
                                Behavior on border.color { ColorAnimation { duration: 140 } }

                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 6; spacing: 6

                                    SpringButton {
                                        enabled: false; opacity: 1.0; iconName: "search"; iconSize: 13
                                        iconColor: filterField.activeFocus ? Theme.accent : Theme.labelTertiary
                                        implicitWidth: 18; implicitHeight: 18; horizontalPadding: 0
                                    }

                                    TextField {
                                        id: filterField
                                        Layout.fillWidth: true; Layout.fillHeight: true
                                        placeholderText: "筛选当前歌曲…"
                                        placeholderTextColor: Theme.labelTertiary
                                        color: Theme.labelPrimary; selectionColor: Theme.accent; selectedTextColor: "#FFFFFF"
                                        font.family: Theme.fontFamily; font.pixelSize: 12
                                        verticalAlignment: TextInput.AlignVCenter
                                        background: Item {}
                                        Component.onCompleted: text = root.activeFilter
                                        onTextEdited: if (root.hasBrowse) browseController.detailFilter = text

                                        Connections {
                                            target: root
                                            function onActiveFilterChanged() {
                                                if (filterField.text !== root.activeFilter) filterField.text = root.activeFilter
                                            }
                                        }
                                    }

                                    SpringButton {
                                        visible: root.activeFilter.length > 0
                                        variant: "circle"; iconName: "close"; iconSize: 10
                                        implicitWidth: 20; implicitHeight: 20; horizontalPadding: 0
                                        tooltipText: "清空筛选"
                                        onClicked: if (root.hasBrowse) browseController.detailFilter = ""
                                    }
                                }
                            }
                        }
                    }
                }

                ColumnLayout {
                    visible: root.albumsModel.length > 0
                    Layout.fillWidth: true; Layout.topMargin: 20; spacing: 8
                    Text {
                        text: "专辑"; color: Theme.labelPrimary
                        font.family: Theme.fontFamily; font.pixelSize: 16; font.weight: Font.Bold
                    }
                    ListView {
                        id: albumList
                        Layout.fillWidth: true; Layout.preferredHeight: 128
                        orientation: ListView.Horizontal; spacing: 12; clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: root.albumsModel
                        ScrollBar.horizontal: IrisonicScrollBar {}
                        delegate: Item {
                            id: albumCard
                            required property var modelData
                            width: 112; height: 118
                            Column {
                                anchors.fill: parent; spacing: 5
                                CoverImage {
                                    width: 92; height: 92; radius: 8
                                    sourceUrl: String(albumCard.modelData.coverImageUrl || "")
                                    fallbackSeed: String(albumCard.modelData.title || "")
                                }
                                Text {
                                    width: parent.width; elide: Text.ElideRight
                                    text: String(albumCard.modelData.title || "")
                                    color: albumMouse.containsMouse ? Theme.accent : Theme.labelPrimary
                                    font.family: Theme.fontFamily; font.pixelSize: Theme.sizeCaption
                                }
                            }
                            MouseArea {
                                id: albumMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: browseController.openDetailAlbum(albumCard.modelData)
                            }
                        }
                    }
                }

                // 4-Column Apple Music Table Header
                Item {
                    Layout.fillWidth: true; Layout.topMargin: 20; Layout.preferredHeight: 28

                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 6; anchors.rightMargin: 8; spacing: 10
                        Item { Layout.preferredWidth: 20 }
                        ColHeading { visible: headerContainer.showIndex; Layout.preferredWidth: 24; horizontalAlignment: Text.AlignRight; text: "#" }
                        ColHeading { Layout.fillWidth: true; Layout.minimumWidth: 130; text: "歌曲" }
                        ColHeading {
                            visible: headerContainer.wideLayout
                            Layout.preferredWidth: Math.min(240, Math.max(110, Math.round(headerContainer.width * 0.24)))
                            text: "艺人"
                        }
                        ColHeading {
                            visible: headerContainer.wideLayout && headerContainer.showAlbum
                            Layout.preferredWidth: Math.min(260, Math.max(110, Math.round(headerContainer.width * 0.26)))
                            text: "专辑"
                        }
                        ColHeading { Layout.preferredWidth: 42; horizontalAlignment: Text.AlignRight; text: "时间" }
                        Item { Layout.preferredWidth: 26 }
                        Item { Layout.preferredWidth: 28 }
                    }

                    Rectangle {
                        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                        height: 1; color: Theme.hairline
                    }
                }
            }
        }

        delegate: TrackTableRow {
            required property var modelData
            required property int index

            width: Math.max(0, trackList.width - trackList.leftMargin - trackList.rightMargin)
            track: modelData
            rowIndex: index
            isCurrent: root.currentTrackId.length > 0 && root.currentTrackId === String(modelData.id || "")
            isPlaying: root.isPlayingNow
            isFavorited: (root.favVersion >= 0) && root.hasStore && libraryStore.isFavorite(String(modelData.id || ""))
            showIndex: root.detailKind === "leaderboard"
            allowRemoveFromPlaylist: root.detailKind === "localPlaylist"
            defaultSource: root.headerSource
            infoFromDetail: true
            infoFromLibrary: false

            onPlayRequested: if (root.hasApp) appController.playTrackFromList(root.tracksModel, index)
            onFavoriteToggled: {
                if (!root.hasStore) return
                var added = libraryStore.toggleFavorite(modelData)
                if (root.hasApp) appController.notifyBanner(added ? "已加入「喜爱的歌曲」" : "已从「喜爱的歌曲」移除", false)
            }
            onAddNextRequested: if (root.hasApp) appController.addNextToQueue(modelData)
            onAppendQueueRequested: if (root.hasApp) appController.appendToQueue(modelData)
            onAddToPlaylistRequested: root.addToPlaylistRequested(modelData)
            onShareRequested: root.shareTrackRequested(modelData)
            onDownloadRequested: if (root.hasMedia) mediaCacheService.enqueueDownload(modelData)
            onRemoveFromPlaylistRequested: if (root.hasStore && root.localPlaylistId.length > 0)
                libraryStore.removeTrackFromPlaylist(root.localPlaylistId, String(modelData.id || ""))
        }

        footer: Column {
            width: Math.max(0, trackList.width - trackList.leftMargin - trackList.rightMargin)

            Item {
                visible: root.tracksModel.length === 0
                width: parent.width; height: visible ? 176 : 0

                ColumnLayout {
                    anchors.centerIn: parent; spacing: 10

                    SpringButton {
                        visible: root.isLoading; Layout.alignment: Qt.AlignHCenter
                        enabled: false; opacity: 1.0; loading: true; iconSize: 22; iconColor: Theme.accent
                        implicitWidth: 36; implicitHeight: 36
                    }

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: root.isLoading ? "正在加载歌曲…"
                            : (root.activeFilter.trim().length > 0 ? "没有匹配 “" + root.activeFilter.trim() + "” 的歌曲"
                            : (root.detailKind === "favorites" ? "还没有喜爱的歌曲"
                            : (root.detailKind === "localPlaylist" ? "该播放列表暂无歌曲" : "暂无可播放歌曲")))
                        color: Theme.labelPrimary
                        font.family: Theme.fontFamily; font.pixelSize: 15; font.weight: Font.DemiBold
                    }

                    Text {
                        visible: !root.isLoading; Layout.alignment: Qt.AlignHCenter
                        text: root.activeFilter.trim().length > 0 ? "尝试更换关键词或清空筛选条件"
                            : (root.detailKind === "favorites"
                                ? "在任意歌曲列表点击星标即可添加到喜爱的歌曲"
                                : "在曲目右键菜单中可将歌曲加入播放列表")
                        color: Theme.labelSecondary; font.family: Theme.fontFamily; font.pixelSize: 13
                    }

                    SpringButton {
                        visible: !root.isLoading && root.activeFilter.trim().length > 0
                        Layout.alignment: Qt.AlignHCenter
                        variant: "pill"; text: "清空筛选"; fontSize: 13; implicitHeight: 32; horizontalPadding: 16
                        onClicked: if (root.hasBrowse) browseController.detailFilter = ""
                    }
                }
            }

            Item { width: 1; height: root.bottomInset + 24 }
        }
    }

    // Inline Rename Local Playlist Popup
    Popup {
        id: renamePopup
        anchors.centerIn: Overlay.overlay
        width: 360; modal: true; focus: true; padding: 20
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        Overlay.modal: Rectangle { color: Theme.dark ? "#7A000000" : "#40000000" }
        background: Rectangle { radius: 14; color: Theme.elevatedSurface; border.width: 1; border.color: Theme.cardBorder }

        contentItem: ColumnLayout {
            spacing: 14
            Text {
                text: "重命名播放列表"; color: Theme.labelPrimary
                font.family: Theme.fontFamily; font.pixelSize: 16; font.weight: Font.Bold
            }
            Rectangle {
                Layout.fillWidth: true; Layout.preferredHeight: 38; radius: 10
                color: Theme.inputSurface; border.width: 1
                border.color: renameInput.activeFocus ? Theme.accent : Theme.inputBorder
                TextField {
                    id: renameInput
                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12
                    placeholderText: "输入新的播放列表名称"; placeholderTextColor: Theme.labelTertiary
                    color: Theme.labelPrimary; selectionColor: Theme.accent; selectedTextColor: "#FFFFFF"
                    font.family: Theme.fontFamily; font.pixelSize: 13; verticalAlignment: TextInput.AlignVCenter
                    background: Item {}
                    onAccepted: root.commitRename()
                }
            }
            RowLayout {
                Layout.fillWidth: true; spacing: 8
                Item { Layout.fillWidth: true }
                SpringButton { variant: "pill"; text: "取消"; fontSize: 13; implicitHeight: 32; horizontalPadding: 16; onClicked: renamePopup.close() }
                SpringButton {
                    variant: "primary"; text: "保存"; fontSize: 13; fontWeight: Font.DemiBold
                    implicitHeight: 32; horizontalPadding: 18; enabled: renameInput.text.trim().length > 0
                    onClicked: root.commitRename()
                }
            }
        }
    }
}
