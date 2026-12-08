import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Irisonic

Item {
    id: root

    property string section: "recent" // "recent" | "artists" | "albums" | "songs" | "playlists"
    property real bottomInset: 96
    property string filterText: ""

    signal addToPlaylistRequested(var track)
    signal shareTrackRequested(var track)
    onSectionChanged: { filterText = ""; if (filterInput.text !== "") filterInput.text = "" }

    readonly property bool hasStore: typeof libraryStore !== "undefined" && libraryStore !== null
    readonly property bool hasApp: typeof appController !== "undefined" && appController !== null
    readonly property bool hasBrowse: typeof browseController !== "undefined" && browseController !== null
    readonly property int favVersion: hasStore ? libraryStore.favoriteCount : 0
    readonly property string currentTrackId: (hasApp && appController.currentTrack && appController.currentTrack.id)
        ? String(appController.currentTrack.id) : ""
    readonly property bool isPlayingNow: hasApp ? appController.isPlaying : false
    readonly property string queryLower: filterText.trim().toLowerCase()
    readonly property string sectionTitle: ({
        recent: "最近添加", artists: "艺人", albums: "专辑", songs: "歌曲", playlists: "所有播放列表"
    }[section] || "最近添加")

    function filterItems(list, keys) {
        if (!list || list.length === 0) return []
        if (queryLower.length === 0) return list
        var out = []
        for (var i = 0; i < list.length; i++) {
            var item = list[i]
            if (!item) continue
            var hay = ""
            for (var k = 0; k < keys.length; k++) hay += " " + String(item[keys[k]] || "")
            if (hay.toLowerCase().indexOf(queryLower) >= 0) out.push(item)
        }
        return out
    }

    readonly property var filteredRecent: filterItems(hasStore ? libraryStore.recentlyAdded : [], ["name", "singer", "albumName"])
    readonly property var filteredArtists: filterItems(hasStore ? libraryStore.artists : [], ["name"])
    readonly property var filteredAlbums: filterItems(hasStore ? libraryStore.albums : [], ["name", "artist"])
    readonly property var filteredSongs: filterItems(hasStore ? libraryStore.allSongs : [], ["name", "singer", "albumName"])
    readonly property var playlistGridModel: {
        var out = []
        if (queryLower.length === 0 || "喜爱的歌曲 favorite".indexOf(queryLower) >= 0)
            out.push({ isFavorites: true, id: "favorites", name: "喜爱的歌曲", trackCount: favVersion, coverImageUrl: "" })
        var pls = filterItems(hasStore ? libraryStore.playlists : [], ["name", "description"])
        for (var i = 0; i < pls.length; i++) {
            out.push({
                isFavorites: false, id: String(pls[i].id || ""),
                name: String(pls[i].name || "未命名播放列表"),
                description: String(pls[i].description || ""),
                trackCount: Number(pls[i].trackCount || 0),
                coverImageUrl: String(pls[i].coverImageUrl || "")
            })
        }
        return out
    }

    property string selectedArtistName: ""
    readonly property var selectedArtist: {
        for (var i = 0; i < filteredArtists.length; ++i) {
            if (filteredArtists[i].name === selectedArtistName) return filteredArtists[i]
        }
        return filteredArtists.length > 0 ? filteredArtists[0] : null
    }
    readonly property string activeArtistName: selectedArtist ? selectedArtist.name : ""
    readonly property var artistTracks: {
        if (section !== "artists" || !activeArtistName || !hasStore) return []
        var name = activeArtistName.toLowerCase()
        return libraryStore.allSongs.filter(function(track) {
            return String(track.singer || "").trim().toLowerCase() === name
        })
    }
    readonly property var artistAlbumRows: {
        var groups = new Map()
        var tracks = artistTracks
        for (var i = 0; i < tracks.length; ++i) {
            var track = tracks[i]
            var name = String(track.albumName || "").trim()
            var key = name.toLowerCase()
            if (!groups.has(key)) groups.set(key, { name: name, cover: "", tracks: [] })
            var group = groups.get(key)
            group.tracks.push(track)
            if (!group.cover && track.coverImageUrl) group.cover = track.coverImageUrl
        }
        var rows = []
        function appendGroup(group) {
            rows.push({ album: group })
            for (var i = 0; i < group.tracks.length; ++i)
                rows.push({ album: group, trackIndex: i })
        }
        groups.forEach(function(group, key) { if (key !== "") appendGroup(group) })
        if (groups.has("")) appendGroup(groups.get(""))
        return rows
    }

    readonly property var activeGridModel: section === "albums" ? filteredAlbums
        : (section === "playlists" ? playlistGridModel : filteredRecent)

    readonly property string sectionCountLabel: section === "artists" ? (filteredArtists.length + " 位艺人")
        : (section === "albums" ? (filteredAlbums.length + " 张专辑")
        : (section === "songs" ? (filteredSongs.length + " 首歌曲")
        : (section === "playlists" ? (playlistGridModel.length + " 个播放列表") : (filteredRecent.length + " 首近期曲目"))))

    function openPlaylistDialog(mode, plId, currentName) {
        playlistDialog.mode = mode
        playlistDialog.targetId = plId || ""
        plNameInput.text = currentName || ""
        plDescInput.text = ""
        playlistDialog.open()
        Qt.callLater(function() {
            plNameInput.focusInput()
            if (mode === "rename") plNameInput.selectAll()
        })
    }

    function submitPlaylistDialog() {
        var name = plNameInput.text.trim()
        if (name.length === 0 || !hasStore) return
        if (playlistDialog.mode === "create") {
            if (libraryStore.createPlaylist(name, plDescInput.text.trim()) && hasApp)
                appController.notifyBanner("已创建播放列表 “" + name + "”", false)
        } else if (playlistDialog.targetId.length > 0 && libraryStore.renamePlaylist(playlistDialog.targetId, name)) {
            if (hasApp) appController.notifyBanner("已重命名为 “" + name + "”", false)
        }
        playlistDialog.close()
    }

    component ColHeading: Text {
        color: Theme.labelTertiary; font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.Medium
    }

    component ThinScrollBar: IrisonicScrollBar {
        visible: active && size > 0 && size < 1
    }

    component LibraryTrackRow: TrackTableRow {
        id: libraryTrackRow
        required property var playList
        isCurrent: root.currentTrackId.length > 0 && root.currentTrackId === String(track.id || "")
        isPlaying: root.isPlayingNow
        isFavorited: root.favVersion >= 0 && root.hasStore && libraryStore.isFavorite(String(track.id || ""))
        onPlayRequested: if (root.hasApp) appController.playTrackFromList(playList, rowIndex)
        onFavoriteToggled: if (root.hasStore) libraryStore.toggleFavorite(track)
        onAddNextRequested: if (root.hasApp) appController.addNextToQueue(track)
        onAppendQueueRequested: if (root.hasApp) appController.appendToQueue(track)
        onAddToPlaylistRequested: root.addToPlaylistRequested(track)
        onShareRequested: root.shareTrackRequested(track)
        onDownloadRequested: if (typeof mediaCacheService !== "undefined" && mediaCacheService !== null)
            mediaCacheService.enqueueDownload(libraryTrackRow.track)
    }

    component ArtistPicker: ListView {
        id: artistPicker
        clip: true; spacing: 3; keyNavigationEnabled: false
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ThinScrollBar {}
        model: visible ? root.filteredArtists : []

        delegate: ItemDelegate {
            id: artistEntry
            required property var modelData
            width: artistPicker.width - 8; height: 46; padding: 8
            highlighted: root.selectedArtist !== null && modelData.name === root.selectedArtist.name
            text: modelData.name
            onClicked: root.selectedArtistName = modelData.name

            background: Rectangle {
                radius: Theme.radiusControl
                color: artistEntry.highlighted ? Theme.accentSoft : (artistEntry.hovered || artistEntry.activeFocus ? Theme.rowHover : "transparent")
            }
            contentItem: RowLayout {
                spacing: 8
                CoverImage {
                    Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 15
                    sourceUrl: String(artistEntry.modelData.coverImageUrl || "")
                    fallbackSeed: artistEntry.text
                }
                Text {
                    Layout.fillWidth: true; text: artistEntry.text; elide: Text.ElideRight
                    color: artistEntry.highlighted ? Theme.accent : Theme.labelPrimary
                    font.family: Theme.fontFamily; font.pixelSize: Theme.sizeSubhead; font.weight: Font.DemiBold
                }
            }
        }
    }

    component ArtistHeader: RowLayout {
        spacing: 12
        CoverImage {
            Layout.preferredWidth: 58; Layout.preferredHeight: 58; radius: 29
            sourceUrl: root.selectedArtist ? String(root.selectedArtist.coverImageUrl || "") : ""
            fallbackSeed: root.selectedArtist ? root.selectedArtist.name : "艺人"
        }
        ColumnLayout {
            Layout.fillWidth: true; spacing: 3
            Text {
                Layout.fillWidth: true; text: root.selectedArtist ? root.selectedArtist.name : ""
                color: Theme.labelPrimary; font.family: Theme.fontFamily
                font.pixelSize: 24; font.weight: Font.Bold; elide: Text.ElideRight
            }
            ColHeading { text: root.artistTracks.length + " 首资料库歌曲" }
        }
        SpringButton {
            variant: "primary"; iconName: "play"; iconSize: 13; text: "全部播放"
            fontSize: 13; radius: Theme.radiusPill
            enabled: root.hasApp && root.artistTracks.length > 0
            onClicked: appController.playTrackFromList(root.artistTracks, 0)
        }
        SpringButton {
            visible: root.hasBrowse; variant: "pill"; iconName: "chevronRight"; iconSize: 14
            horizontalPadding: 8; tooltipText: "打开艺人详情"
            enabled: root.selectedArtist !== null
            onClicked: browseController.openArtistDetail(root.selectedArtist.name)
        }
    }

    component ArtistAlbumCard: ItemDelegate {
        id: albumCard
        required property var album
        readonly property bool canOpen: root.hasBrowse && album.name.length > 0
        padding: 10; hoverEnabled: canOpen
        text: album.name || "无专辑信息"
        onClicked: if (canOpen) browseController.openAlbumDetail(album.name)

        background: Rectangle {
            radius: Theme.radiusCard; border.width: 1; border.color: Theme.cardBorder
            color: albumCard.canOpen && (albumCard.hovered || albumCard.activeFocus)
                ? Theme.cardHoverSurface : Theme.secondarySurface
        }
        contentItem: RowLayout {
            spacing: 12
            CoverImage {
                visible: albumCard.album.name.length > 0
                Layout.preferredWidth: 52; Layout.preferredHeight: 52; radius: Theme.radiusCover
                sourceUrl: albumCard.album.cover; fallbackSeed: albumCard.text
            }
            ColumnLayout {
                Layout.fillWidth: true; spacing: 3
                Text {
                    Layout.fillWidth: true; text: albumCard.text; elide: Text.ElideRight
                    color: Theme.labelPrimary; font.family: Theme.fontFamily
                    font.pixelSize: Theme.sizeHeadline; font.weight: Font.DemiBold
                }
                ColHeading { text: albumCard.album.tracks.length + " 首歌曲" }
            }
            SpringButton {
                visible: albumCard.canOpen; enabled: false; opacity: 1
                iconName: "chevronRight"; iconSize: 14; iconColor: Theme.labelSecondary
                implicitWidth: 20; implicitHeight: 20; horizontalPadding: 0
            }
        }
    }

    component DialogField: Rectangle {
        id: fieldWrap
        property alias text: innerInput.text
        property alias placeholderText: innerInput.placeholderText
        function focusInput() { innerInput.forceActiveFocus() }
        function selectAll() { innerInput.selectAll() }
        signal accepted()

        Layout.fillWidth: true; Layout.preferredHeight: 38; radius: 10
        color: Theme.inputSurface; border.width: 1
        border.color: innerInput.activeFocus ? Theme.accent : Theme.inputBorder

        TextField {
            id: innerInput
            anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12
            placeholderTextColor: Theme.labelTertiary
            color: Theme.labelPrimary; selectionColor: Theme.accent; selectedTextColor: "#FFFFFF"
            font.family: Theme.fontFamily; font.pixelSize: 13; verticalAlignment: TextInput.AlignVCenter
            background: Item {}
            onAccepted: fieldWrap.accepted()
        }
    }

    component EmptyHint: Item {
        id: emptyRoot
        property string iconName: "songs"
        property string titleText: ""
        property string subtitleText: ""
        property bool showCreateButton: false

        ColumnLayout {
            anchors.centerIn: parent; anchors.verticalCenterOffset: -24; spacing: 10
            Rectangle {
                Layout.alignment: Qt.AlignHCenter; width: 56; height: 56; radius: 28
                color: Theme.secondarySurface; border.width: 1; border.color: Theme.hairline
                SpringButton {
                    anchors.centerIn: parent; enabled: false; opacity: 1.0
                    iconName: emptyRoot.iconName; iconSize: 24; iconColor: Theme.accent
                    implicitWidth: 32; implicitHeight: 32; horizontalPadding: 0
                }
            }
            Text {
                Layout.alignment: Qt.AlignHCenter; text: emptyRoot.titleText
                color: Theme.labelPrimary; font.family: Theme.fontFamily; font.pixelSize: 16; font.weight: Font.DemiBold
            }
            Text {
                Layout.alignment: Qt.AlignHCenter; text: emptyRoot.subtitleText
                color: Theme.labelSecondary; font.family: Theme.fontFamily; font.pixelSize: 13
            }
            SpringButton {
                visible: root.queryLower.length > 0; Layout.alignment: Qt.AlignHCenter
                variant: "pill"; text: "清空筛选"; fontSize: 13; implicitHeight: 32; horizontalPadding: 16
                onClicked: { root.filterText = ""; filterInput.text = "" }
            }
            SpringButton {
                visible: root.queryLower.length === 0 && emptyRoot.showCreateButton
                Layout.alignment: Qt.AlignHCenter
                variant: "primary"; iconName: "plus"; iconSize: 14; text: "新建播放列表"
                fontSize: 13; radius: Theme.radiusPill; implicitHeight: 34; horizontalPadding: 18
                onClicked: root.openPlaylistDialog("create", "", "")
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent; anchors.leftMargin: 32; anchors.rightMargin: 32; anchors.topMargin: 18
        spacing: 14

        // Unified Tahoe Library Header Bar
        RowLayout {
            Layout.fillWidth: true; spacing: 12

            ColumnLayout {
                Layout.fillWidth: true; spacing: 2
                Text { text: root.sectionTitle; color: Theme.labelPrimary; font.family: Theme.fontFamily; font.pixelSize: Theme.sizeHero; font.weight: Font.Bold }
                Text { text: root.sectionCountLabel; color: Theme.labelTertiary; font.family: Theme.fontFamily; font.pixelSize: 12 }
            }

            SpringButton {
                visible: (root.section === "recent" && root.filteredRecent.length > 0) || (root.section === "songs" && root.filteredSongs.length > 0)
                variant: "primary"; iconName: "play"; iconSize: 13; text: "全部播放"
                fontSize: 13; fontWeight: Font.DemiBold; radius: Theme.radiusPill; implicitHeight: 34; horizontalPadding: 16
                onClicked: if (root.hasApp) appController.playTrackFromList(root.section === "songs" ? root.filteredSongs : root.filteredRecent, 0)
            }

            SpringButton {
                visible: (root.section === "recent" && root.filteredRecent.length > 0) || (root.section === "songs" && root.filteredSongs.length > 0)
                variant: "pill"; iconName: "shuffle"; iconSize: 13; iconColor: Theme.accent; text: "随机播放"
                fontSize: 13; fontWeight: Font.DemiBold; radius: Theme.radiusPill; implicitHeight: 34; horizontalPadding: 16
                onClicked: if (root.hasApp) appController.playShuffledList(root.section === "songs" ? root.filteredSongs : root.filteredRecent)
            }

            SpringButton {
                visible: root.section === "playlists"
                variant: "primary"; iconName: "plus"; iconSize: 14; text: "新建播放列表"
                fontSize: 13; fontWeight: Font.DemiBold; radius: Theme.radiusPill; implicitHeight: 34; horizontalPadding: 16
                onClicked: root.openPlaylistDialog("create", "", "")
            }

            // Live local filter box (all 5 views)
            Rectangle {
                Layout.preferredWidth: 210; Layout.preferredHeight: 34; radius: Theme.radiusPill
                color: Theme.inputSurface; border.width: 1
                border.color: filterInput.activeFocus ? Theme.accent : Theme.inputBorder
                Behavior on border.color { ColorAnimation { duration: 140 } }

                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 6; spacing: 6
                    SpringButton {
                        enabled: false; opacity: 1.0; iconName: "search"; iconSize: 14
                        iconColor: filterInput.activeFocus ? Theme.accent : Theme.labelTertiary
                        implicitWidth: 18; implicitHeight: 18; horizontalPadding: 0
                    }
                    TextField {
                        id: filterInput
                        Layout.fillWidth: true; Layout.fillHeight: true
                        placeholderText: "筛选" + root.sectionTitle + "..."; placeholderTextColor: Theme.labelTertiary
                        color: Theme.labelPrimary; selectionColor: Theme.accent; selectedTextColor: "#FFFFFF"
                        font.family: Theme.fontFamily; font.pixelSize: 12; verticalAlignment: TextInput.AlignVCenter
                        background: Item {}
                        onTextChanged: root.filterText = text
                    }
                    SpringButton {
                        visible: filterInput.text.length > 0; variant: "circle"; iconName: "close"; iconSize: 10
                        implicitWidth: 20; implicitHeight: 20; horizontalPadding: 0; tooltipText: "清空筛选"
                        onClicked: { filterInput.text = ""; root.filterText = "" }
                    }
                }
            }
        }

        // Main Section Viewport
        Item {
            Layout.fillWidth: true; Layout.fillHeight: true

            GridLayout {
                id: artistLayout
                anchors.fill: parent; visible: root.section === "artists" && root.selectedArtist !== null
                readonly property bool stacked: width < 560
                columns: stacked ? 1 : 2; columnSpacing: 16; rowSpacing: 12

                ArtistPicker {
                    Layout.fillWidth: artistLayout.stacked
                    Layout.preferredWidth: Math.min(216, artistLayout.width * 0.25)
                    Layout.preferredHeight: artistLayout.stacked ? 98 : 0
                    Layout.fillHeight: !artistLayout.stacked
                    Layout.bottomMargin: artistLayout.stacked ? 0 : root.bottomInset
                }
                ColumnLayout {
                    Layout.fillWidth: true; Layout.fillHeight: true; spacing: 14

                    ArtistHeader { Layout.fillWidth: true }
                    ListView {
                        id: artistAlbumList
                        Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                        spacing: 2; boundsBehavior: Flickable.StopAtBounds
                        ScrollBar.vertical: ThinScrollBar {}
                        model: root.artistAlbumRows
                        footer: Item { width: 1; height: root.bottomInset }
                        Connections {
                            target: root
                            function onActiveArtistNameChanged() { artistAlbumList.positionViewAtBeginning() }
                        }
                        delegate: Loader {
                            id: albumRow
                            required property var modelData
                            required property int index
                            readonly property bool isHeader: modelData.trackIndex === undefined
                            width: artistAlbumList.width - 8
                            sourceComponent: isHeader ? albumHeading : albumTrack

                            Component {
                                id: albumHeading
                                Item {
                                    implicitHeight: artistAlbumCard.implicitHeight + (albumRow.index > 0 ? 14 : 0)
                                    ArtistAlbumCard {
                                        id: artistAlbumCard
                                        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                        album: albumRow.modelData.album
                                    }
                                }
                            }
                            Component {
                                id: albumTrack
                                LibraryTrackRow {
                                    playList: albumRow.modelData.album.tracks
                                    rowIndex: albumRow.modelData.trackIndex; track: playList[rowIndex]
                                    showAlbumColumn: false
                                }
                            }
                        }
                    }
                }
            }

            EmptyHint {
                anchors.fill: parent; visible: root.section === "artists" && root.selectedArtist === null
                iconName: "artists"
                titleText: root.queryLower.length > 0 ? "没有匹配的艺人" : "还没有资料库艺人"
                subtitleText: root.queryLower.length > 0 ? "尝试更换关键词或清空筛选条件"
                    : "喜爱歌曲或将歌曲添加到歌单，即可在这里查看艺人"
            }

            GridView {
                id: libraryGrid
                anchors.fill: parent; visible: root.section !== "songs" && root.section !== "artists"; clip: true
                readonly property bool isPlaylistMode: root.section === "playlists"
                readonly property int cols: Math.max(2, Math.floor((width + 20) / (isPlaylistMode ? 196 : 186)))
                readonly property int cardSize: Math.max(118, Math.floor(width / cols) - 20)
                cellWidth: Math.floor(width / cols); cellHeight: cardSize + 60
                boundsBehavior: Flickable.DragAndOvershootBounds
                model: visible ? root.activeGridModel : []
                footer: Item { width: 1; height: libraryGrid.count > 0 ? root.bottomInset + 24 : 0 }
                ScrollBar.vertical: ThinScrollBar {}

                delegate: Item {
                    id: cardDelegate
                    required property var modelData
                    required property int index
                    width: libraryGrid.cellWidth; height: libraryGrid.cellHeight

                    readonly property var itemData: modelData
                    readonly property bool isFavCard: libraryGrid.isPlaylistMode && Boolean(itemData.isFavorites)
                    readonly property bool isTrackCard: root.section === "recent"
                    readonly property bool isCurrentTrack: isTrackCard && root.currentTrackId.length > 0
                        && root.currentTrackId === String(itemData.id || "")
                    readonly property real artRadius: libraryGrid.isPlaylistMode ? 12 : 10
                    readonly property string cardSubtitle: isTrackCard ? String(itemData.singer || "未知歌手")
                        : ((root.section === "albums" && itemData.artist ? String(itemData.artist) + " · " : "")
                            + Number(itemData.trackCount || 0) + " 首")

                    Item {
                        width: libraryGrid.cardSize; height: libraryGrid.cardSize + 46
                        anchors.horizontalCenter: parent.horizontalCenter
                        HoverHandler { id: cardHover }

                        Item {
                            id: artworkBox
                            width: libraryGrid.cardSize; height: libraryGrid.cardSize
                            scale: (!cardDelegate.isTrackCard && !libraryGrid.isPlaylistMode && cardHover.hovered) ? 1.03 : 1.0
                            Behavior on scale { SpringAnimation { spring: 4.5; damping: 0.55 } }

                            Rectangle {
                                anchors.fill: parent; anchors.topMargin: 6; anchors.bottomMargin: -6
                                anchors.leftMargin: 4; anchors.rightMargin: 4
                                radius: cardDelegate.artRadius + 1; color: Theme.shadowTint
                                opacity: cardHover.hovered ? (Theme.dark ? 0.48 : 0.24) : (Theme.dark ? 0.26 : 0.14)
                            }

                            // Featured Crimson Star Card for 喜爱的歌曲
                            Rectangle {
                                visible: cardDelegate.isFavCard
                                anchors.fill: parent; radius: cardDelegate.artRadius
                                border.width: 1; border.color: "#38FFFFFF"
                                gradient: Gradient {
                                    GradientStop { position: 0.0; color: "#FF375F" }
                                    GradientStop { position: 1.0; color: "#B81742" }
                                }
                                SpringButton {
                                    anchors.centerIn: parent; enabled: false; opacity: 1.0
                                    width: 72; height: 72; horizontalPadding: 0
                                    iconName: "starFilled"; iconSize: 58; iconColor: "#FFFFFF"
                                }
                            }

                            CoverImage {
                                visible: !cardDelegate.isFavCard
                                anchors.fill: parent; radius: cardDelegate.artRadius
                                sourceUrl: String(cardDelegate.itemData.coverImageUrl || "")
                                fallbackSeed: String(cardDelegate.itemData.id || cardDelegate.itemData.name || root.section)
                                playing: cardDelegate.isCurrentTrack && root.isPlayingNow
                            }

                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (cardDelegate.isTrackCard) {
                                        if (root.hasApp) appController.playTrackFromList(root.filteredRecent, cardDelegate.index)
                                    } else if (root.section === "albums") {
                                        if (root.hasBrowse) browseController.openAlbumDetail(String(cardDelegate.itemData.name || ""))
                                    } else if (root.hasBrowse) {
                                        if (cardDelegate.isFavCard) browseController.openFavoritesDetail()
                                        else browseController.openLocalPlaylistDetail(String(cardDelegate.itemData.id || ""))
                                    }
                                }
                            }

                            SpringButton {
                                anchors.left: libraryGrid.isPlaylistMode ? parent.left : undefined
                                anchors.right: libraryGrid.isPlaylistMode ? undefined : parent.right
                                anchors.bottom: parent.bottom; anchors.margins: 10
                                width: 34; height: 34; horizontalPadding: 0; variant: "glass"; radius: 17
                                iconName: "play"; iconSize: 14; iconColor: "#FFFFFF"; hoverBgOverride: Theme.accent
                                tooltipText: "播放"
                                opacity: cardHover.hovered && (cardDelegate.isTrackCard
                                    || (libraryGrid.isPlaylistMode && Number(cardDelegate.itemData.trackCount || 0) > 0)) ? 1.0 : 0.0
                                visible: opacity > 0.01
                                Behavior on opacity { NumberAnimation { duration: 140 } }
                                onClicked: {
                                    if (cardDelegate.isTrackCard && root.hasApp)
                                        appController.playTrackFromList(root.filteredRecent, cardDelegate.index)
                                    else if (libraryGrid.isPlaylistMode && root.hasBrowse)
                                        browseController.playCardItem(cardDelegate.isFavCard
                                            ? ({ kind: "favorites" }) : ({ kind: "localPlaylist", id: String(cardDelegate.itemData.id || "") }))
                                }
                            }

                            SpringButton {
                                id: plMoreBtn
                                visible: libraryGrid.isPlaylistMode && !cardDelegate.isFavCard && (cardHover.hovered || plMenu.visible)
                                anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 10
                                width: 32; height: 32; horizontalPadding: 0; variant: "glass"; radius: 16
                                iconName: "more"; iconSize: 15; iconColor: "#FFFFFF"; tooltipText: "播放列表选项"
                                onClicked: plMenu.popup(plMoreBtn, -110, plMoreBtn.height + 4)
                            }

                            Menu {
                                id: plMenu
                                width: 156; padding: 5
                                delegate: IrisonicMenuItem {}
                                palette.mid: Theme.dark ? "#3DFFFFFF" : "#30000000"
                                background: Rectangle { radius: 10; color: Theme.elevatedSurface; border.width: 1; border.color: Theme.cardBorder }

                                IrisonicMenuItem {
                                    text: "重命名…"
                                    onTriggered: root.openPlaylistDialog("rename", String(cardDelegate.itemData.id || ""), String(cardDelegate.itemData.name || ""))
                                }
                                IrisonicMenuItem {
                                    text: "删除播放列表"
                                    destructive: true
                                    onTriggered: if (root.hasStore && libraryStore.deletePlaylist(String(cardDelegate.itemData.id || "")) && root.hasApp)
                                        appController.notifyBanner("已删除播放列表", false)
                                }
                            }
                        }

                        Text {
                            anchors.top: artworkBox.bottom; anchors.topMargin: 8; width: parent.width
                            text: String(cardDelegate.itemData.name || "未命名")
                            color: cardDelegate.isCurrentTrack ? Theme.accent : Theme.labelPrimary
                            font.family: Theme.fontFamily; font.pixelSize: 13; font.weight: Font.DemiBold; elide: Text.ElideRight
                        }

                        Text {
                            anchors.top: artworkBox.bottom; anchors.topMargin: 26; width: parent.width
                            text: cardDelegate.cardSubtitle
                            color: Theme.labelSecondary
                            font.family: Theme.fontFamily; font.pixelSize: 12; elide: Text.ElideRight
                        }
                    }
                }

                EmptyHint {
                    anchors.fill: parent
                    visible: libraryGrid.visible && root.activeGridModel.length === 0
                    iconName: root.section
                    showCreateButton: root.section === "playlists"
                    titleText: root.queryLower.length > 0 ? ("没有匹配的" + root.sectionTitle)
                        : (root.section === "albums" ? "还没有资料库专辑"
                        : (root.section === "playlists" ? "暂无播放列表" : "资料库还没有添加歌曲"))
                    subtitleText: root.queryLower.length > 0 ? "尝试更换关键词或清空筛选条件"
                        : (root.section === "playlists"
                            ? "点击上方新建播放列表，开始整理你的私人歌单"
                            : "在主页、新发现或搜索页星标喜爱的歌曲，即可自动出现在这里")
                }
            }

            // Virtualized 4-Column Track Table for Songs (歌曲)
            ColumnLayout {
                anchors.fill: parent; visible: root.section === "songs"; spacing: 0

                Item {
                    id: songsHeader
                    Layout.fillWidth: true; Layout.preferredHeight: 28
                    readonly property bool wide: width >= 680
                    readonly property bool showAlbum: width >= 820
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 6; anchors.rightMargin: 8; spacing: 10
                        Item { Layout.preferredWidth: 20 }
                        ColHeading { Layout.fillWidth: true; Layout.minimumWidth: 130; text: "歌曲" }
                        ColHeading { visible: songsHeader.wide; Layout.preferredWidth: Math.min(240, Math.max(110, Math.round(songsHeader.width * 0.24))); text: "艺人" }
                        ColHeading { visible: songsHeader.wide && songsHeader.showAlbum; Layout.preferredWidth: Math.min(260, Math.max(110, Math.round(songsHeader.width * 0.26))); text: "专辑" }
                        ColHeading { Layout.preferredWidth: 42; horizontalAlignment: Text.AlignRight; text: "时间" }
                        Item { Layout.preferredWidth: 26 }
                        Item { Layout.preferredWidth: 28 }
                    }
                    Rectangle { anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; height: 1; color: Theme.hairline }
                }

                ListView {
                    id: songsList
                    Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 1
                    boundsBehavior: Flickable.DragAndOvershootBounds
                    model: root.section === "songs" ? root.filteredSongs : []
                    footer: Item { width: 1; height: root.bottomInset + 24 }
                    ScrollBar.vertical: ThinScrollBar {}

                    delegate: LibraryTrackRow {
                        required property var modelData; required property int index
                        width: songsList.width; track: modelData; rowIndex: index; playList: root.filteredSongs
                    }

                    EmptyHint {
                        anchors.fill: parent; visible: root.section === "songs" && root.filteredSongs.length === 0; iconName: "songs"
                        titleText: root.queryLower.length > 0 ? "没有匹配的歌曲" : "资料库暂无歌曲"
                        subtitleText: root.queryLower.length > 0 ? "尝试更换筛选关键词" : "点击歌曲左侧星标或将歌曲添加到歌单，就会汇总在这里"
                    }
                }
            }
        }
    }

    // Create / Rename Local Playlist Modal Popup
    Popup {
        id: playlistDialog
        property string mode: "create"; property string targetId: ""
        anchors.centerIn: Overlay.overlay; width: 380; modal: true; focus: true; padding: 20
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        Overlay.modal: Rectangle { color: Theme.dark ? "#7A000000" : "#40000000" }
        background: Rectangle { radius: 14; color: Theme.elevatedSurface; border.width: 1; border.color: Theme.cardBorder }
        contentItem: ColumnLayout {
            spacing: 12
            Text { text: playlistDialog.mode === "create" ? "新建播放列表" : "重命名播放列表"; color: Theme.labelPrimary; font.family: Theme.fontFamily; font.pixelSize: 16; font.weight: Font.Bold }
            DialogField { id: plNameInput; placeholderText: "播放列表名称"; onAccepted: root.submitPlaylistDialog() }
            DialogField { id: plDescInput; visible: playlistDialog.mode === "create"; placeholderText: "简介（可选）"; onAccepted: root.submitPlaylistDialog() }
            RowLayout {
                Layout.fillWidth: true; Layout.topMargin: 4; spacing: 8
                Item { Layout.fillWidth: true }
                SpringButton { variant: "pill"; text: "取消"; fontSize: 13; implicitHeight: 32; horizontalPadding: 16; onClicked: playlistDialog.close() }
                SpringButton { variant: "primary"; text: playlistDialog.mode === "create" ? "创建" : "保存"; fontSize: 13; fontWeight: Font.DemiBold; implicitHeight: 32; horizontalPadding: 18; enabled: plNameInput.text.trim().length > 0; onClicked: root.submitPlaylistDialog() }
            }
        }
    }
}
