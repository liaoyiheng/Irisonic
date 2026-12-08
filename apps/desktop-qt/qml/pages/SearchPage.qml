import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Irisonic

Item {
    id: root

    property real bottomInset: 96
    signal addToPlaylistRequested(var track)
    signal shareTrackRequested(var track)

    readonly property bool hasBrowse: typeof browseController !== "undefined" && browseController !== null
    readonly property bool hasStore: typeof libraryStore !== "undefined" && libraryStore !== null
    readonly property bool hasApp: typeof appController !== "undefined" && appController !== null
    readonly property bool hasMedia: typeof mediaCacheService !== "undefined" && mediaCacheService !== null
    readonly property string activeQuery: hasBrowse ? String(browseController.searchQuery || "") : ""
    readonly property string activeSource: hasBrowse ? String(browseController.searchSource || "all") : "all"
    readonly property string activeTab: hasBrowse ? String(browseController.searchTab || "tracks") : "tracks"
    readonly property bool isPlaylistsTab: activeTab === "playlists"
    readonly property bool isTracksTab: activeTab === "tracks"
    readonly property string categoryLabel: isPlaylistsTab ? "歌单" : activeTab === "albums" ? "专辑" : activeTab === "artists" ? "艺人" : "歌曲"
    readonly property var cards: !hasBrowse ? [] : isPlaylistsTab ? browseController.searchPlaylists : browseController.searchGroups
    readonly property int resultCount: isTracksTab ? searchTracks.length : cards.length
    readonly property bool isLibraryScope: hasBrowse && browseController.searchInLibrary
    readonly property bool isLoading: hasBrowse ? browseController.searchLoading : false
    readonly property bool isStreaming: hasBrowse ? browseController.searchStreaming : false
    readonly property var searchTracks: (hasBrowse && browseController.searchTracks) ? browseController.searchTracks : []
    readonly property var searchTips: (hasBrowse && browseController.searchTips) ? browseController.searchTips : []
    readonly property var visibleTips: searchTips.length > 8 ? searchTips.slice(0, 8) : searchTips
    readonly property var searchHistory: (hasBrowse && browseController.searchHistory) ? browseController.searchHistory : []
    readonly property var hotKeywords: (hasBrowse && browseController.hotKeywords) ? browseController.hotKeywords : []
    readonly property bool showLanding: activeQuery.length === 0
    readonly property string currentTrackId: (hasApp && appController.currentTrack && appController.currentTrack.id) ? String(appController.currentTrack.id) : ""
    readonly property bool isPlayingNow: hasApp ? appController.isPlaying : false
    readonly property int favVersion: hasStore ? libraryStore.favoriteCount : 0
    readonly property var sourceTabs: [
        { code: "all", label: "全网聚合" }, { code: "wy", label: "网易云" }, { code: "tx", label: "QQ音乐" },
        { code: "kg", label: "酷狗" }, { code: "kw", label: "酷我" }, { code: "mg", label: "咪咕" }
    ]

    function focusSearchInput() { searchInput.forceActiveFocus(); searchInput.selectAll() }
    function runSearch(keyword) {
        var trimmed = String(keyword || "").trim()
        searchInput.text = trimmed
        if (!hasBrowse) return
        browseController.clearSearchTips()
        if (trimmed.length > 0) browseController.submitSearch(trimmed, "", "")
        else browseController.searchQuery = ""
    }
    function selectSource(code) {
        if (!hasBrowse) return
        var typed = searchInput.text.trim()
        if (typed.length > 0 && typed !== root.activeQuery) browseController.submitSearch(typed, code, "")
        else browseController.searchSource = code
    }
    function selectTab(tabCode) {
        if (!hasBrowse) return
        var typed = searchInput.text.trim()
        if (typed.length > 0 && typed !== root.activeQuery) browseController.submitSearch(typed, "", tabCode)
        else browseController.searchTab = tabCode
    }
    function openCard(item) {
        if (!hasBrowse || !item) return
        if (!isPlaylistsTab) browseController.openSearchGroup(item)
        else if (item.kind === "localPlaylist") browseController.openLocalPlaylistDetail(String(item.id || ""))
        else browseController.openSongListDetail(String(item.source || root.activeSource), String(item.id || ""), item)
    }
    function cardCaption(item) {
        if (!item) return ""
        if (!isPlaylistsTab) {
            var origin = item.local ? "资料库" : Theme.sourceLabel(String(item.source || ""))
            return [item.artist, origin].filter(function(value) { return Boolean(value) }).join(" · ")
        }
        if (item.kind === "localPlaylist") return String(item.trackCount || 0) + " 首歌曲"
        var author = String(item.author || item.subtitle || "").trim()
        var plays = String(item.playCount || "").trim()
        var src = Theme.sourceLabel(String(item.source || root.activeSource))
        if (author.length > 0 && plays.length > 0) return author + " · " + plays
        if (author.length > 0) return author + (root.activeSource === "all" ? (" · " + src) : "")
        return plays.length > 0 ? (src + " · " + plays) : src
    }

    Connections {
        target: root.hasBrowse ? browseController : null
        function onSearchQueryChanged() { if (!searchInput.activeFocus && searchInput.text !== root.activeQuery) searchInput.text = root.activeQuery }
    }

    component ColHeading: Text { color: Theme.labelTertiary; font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.Medium }
    component ThinScrollBar: IrisonicScrollBar {}
    component EmptyState: ColumnLayout {
        id: emptyRoot
        property string icon: "search"
        property string heading: ""
        property string hint: root.isLibraryScope ? "尝试更换搜索关键词" : "尝试切换音源或更换搜索关键词"
        spacing: 8
        SpringButton { Layout.alignment: Qt.AlignHCenter; enabled: false; opacity: 0.5; iconName: emptyRoot.icon; iconSize: 28; iconColor: Theme.labelTertiary; implicitWidth: 40; implicitHeight: 40; horizontalPadding: 0 }
        Text { Layout.alignment: Qt.AlignHCenter; text: emptyRoot.heading; color: Theme.labelPrimary; font.family: Theme.fontFamily; font.pixelSize: Theme.sizeHeadline; font.weight: Font.DemiBold }
        Text { Layout.alignment: Qt.AlignHCenter; text: emptyRoot.hint; color: Theme.labelSecondary; font.family: Theme.fontFamily; font.pixelSize: Theme.sizeSubhead }
    }

    ColumnLayout {
        anchors.fill: parent; anchors.leftMargin: 32; anchors.rightMargin: 32; anchors.topMargin: 8; spacing: 14

        // 1. Top Header & Live Result / Streaming Status Badge
        RowLayout {
            Layout.fillWidth: true; spacing: 12
            Text { text: "搜索"; color: Theme.labelPrimary; font.family: Theme.fontFamily; font.pixelSize: Theme.sizeHero; font.weight: Font.Bold }
            Item { Layout.fillWidth: true }
            Rectangle {
                visible: root.isStreaming || root.isLoading || !root.showLanding
                implicitHeight: 26; implicitWidth: statusRow.implicitWidth + 18; radius: Theme.radiusPill
                color: root.isStreaming ? Theme.accentSoft : Theme.pillBg
                border.width: 1; border.color: root.isStreaming ? Theme.accentBorder : Theme.hairline
                Row {
                    id: statusRow; anchors.centerIn: parent; spacing: 7
                    Rectangle {
                        visible: root.isStreaming; width: 7; height: 7; radius: 4; anchors.verticalCenter: parent.verticalCenter; color: Theme.accent
                        SequentialAnimation on opacity {
                            running: root.isStreaming && root.visible; loops: Animation.Infinite
                            NumberAnimation { to: 0.30; duration: 560; easing.type: Easing.InOutSine }
                            NumberAnimation { to: 1.00; duration: 560; easing.type: Easing.InOutSine }
                        }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: (root.isStreaming ? "并行搜索中 · " : root.isLoading ? "正在搜索 · " : "")
                            + root.resultCount + (root.isTracksTab ? " 首" : " 个") + root.categoryLabel
                            + (!root.isLibraryScope && !root.isTracksTab && !root.isPlaylistsTab ? " · 从歌曲结果整理" : "")
                        color: root.isStreaming ? Theme.accent : Theme.labelSecondary
                        font.family: Theme.fontFamily; font.pixelSize: Theme.sizeCaption; font.weight: root.isStreaming ? Font.DemiBold : Font.Medium
                    }
                }
            }
        }

        // 2. Tahoe Search Capsule + Floating Live Suggestions Dropdown
        Item {
            id: searchBarArea
            Layout.fillWidth: true; Layout.preferredHeight: 44; z: 20

            RowLayout {
                anchors.fill: parent; spacing: 10
                Rectangle {
                    id: searchCapsule
                    Layout.fillWidth: true; Layout.fillHeight: true; radius: 12; color: Theme.inputSurface
                    border.width: searchInput.activeFocus ? 1.5 : 1
                    border.color: searchInput.activeFocus ? Theme.accent : Theme.inputBorder
                    Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durThemeCrossfade); easing.type: Motion.curveMicro } }
                    Behavior on border.color { ColorAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro } }

                    // Tahoe animated focus halo glow
                    Rectangle {
                        anchors.fill: parent; anchors.margins: -3; radius: parent.radius + 3
                        color: "transparent"; border.width: 2; border.color: Theme.accentSoft
                        opacity: searchInput.activeFocus ? 1.0 : 0.0
                        scale: searchInput.activeFocus ? 1.0 : 0.985
                        visible: opacity > 0.01
                        Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durMicroSlow); easing.type: Motion.curveMicro } }
                        Behavior on scale { SpringAnimation { spring: Motion.springMicroK; damping: Motion.springMicroDamp; epsilon: Motion.springMicroEps } }
                    }

                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 8; spacing: 8
                        SpringButton { enabled: false; opacity: 1.0; iconName: "search"; iconSize: 16; iconColor: searchInput.activeFocus ? Theme.accent : Theme.labelTertiary; implicitWidth: 20; implicitHeight: 20; horizontalPadding: 0 }
                        TextField {
                            id: searchInput
                            Layout.fillWidth: true; Layout.fillHeight: true
                            placeholderText: root.isLibraryScope
                                ? (root.isPlaylistsTab ? "搜索资料库歌单..." : "搜索资料库歌曲、艺人或专辑...")
                                : "搜索歌曲、艺人、专辑或歌单..."
                            placeholderTextColor: Theme.labelTertiary
                            color: Theme.labelPrimary; selectionColor: Theme.accent; selectedTextColor: "#FFFFFF"
                            font.family: Theme.fontFamily; font.pixelSize: Theme.sizeBody
                            verticalAlignment: TextInput.AlignVCenter; background: Item {}
                            onAccepted: { root.runSearch(text); focus = false }
                            onTextEdited: {
                                if (!root.hasBrowse || root.isLibraryScope) return
                                if (text.trim().length > 0) browseController.requestSearchTips(text)
                                else browseController.clearSearchTips()
                            }
                            Keys.onEscapePressed: function(event) {
                                if (root.hasBrowse && root.visibleTips.length > 0) { browseController.clearSearchTips(); event.accepted = true }
                                else event.accepted = false
                            }
                        }
                        SpringButton {
                            visible: searchInput.text.length > 0; variant: "circle"; iconName: "close"; iconSize: 10
                            implicitWidth: 24; implicitHeight: 24; horizontalPadding: 0; tooltipText: "清空搜索"
                            onClicked: {
                                searchInput.text = ""
                                if (root.hasBrowse) { browseController.clearSearchTips(); browseController.searchQuery = "" }
                                searchInput.forceActiveFocus()
                            }
                        }
                    }
                }
                SpringButton {
                    text: "搜索"; variant: "primary"; radius: Theme.radiusPill; loading: root.isLoading && !root.isStreaming
                    implicitHeight: 44; horizontalPadding: 22; fontSize: Theme.sizeBody; fontWeight: Font.DemiBold
                    onClicked: { root.runSearch(searchInput.text); searchInput.focus = false }
                }
            }

            // Floating Live Suggestions Dropdown (up to 8 tips)
            Item {
                id: tipsDropdown
                z: 30; x: searchCapsule.x; y: searchCapsule.height + 6
                width: searchCapsule.width; height: tipsColumn.implicitHeight + 12
                readonly property bool tipsOpen: searchInput.activeFocus && searchInput.text.trim().length > 0 && root.visibleTips.length > 0
                opacity: tipsOpen ? 1.0 : 0.0
                visible: opacity > 0.01
                transform: Translate {
                    y: tipsDropdown.tipsOpen ? 0 : -6
                    Behavior on y { NumberAnimation { duration: Motion.dur(Motion.durMicroSlow); easing.type: Motion.curveFluid } }
                }
                Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro } }
                Rectangle { anchors.fill: parent; anchors.topMargin: 6; anchors.leftMargin: 3; anchors.rightMargin: 3; anchors.bottomMargin: -6; radius: 14; color: Theme.shadowTint; opacity: Theme.dark ? 0.56 : 0.24 }
                Rectangle {
                    anchors.fill: parent; radius: 12; color: Theme.elevatedSurface; border.width: 1; border.color: Theme.cardBorder
                    Column {
                        id: tipsColumn
                        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 6; spacing: 2
                        Repeater {
                            model: root.visibleTips
                            delegate: Rectangle {
                                required property string modelData
                                width: tipsColumn.width; height: 34; radius: 8
                                color: tipMouse.containsMouse ? Theme.rowHover : "transparent"
                                scale: tipMouse.pressed ? Motion.pressScaleRow : 1.0
                                Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro } }
                                Behavior on scale { SpringAnimation { spring: Motion.springMicroK; damping: Motion.springMicroDamp; epsilon: Motion.springMicroEps } }
                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 8
                                    SpringButton { enabled: false; opacity: 1.0; iconName: "search"; iconSize: 13; iconColor: Theme.labelTertiary; implicitWidth: 16; implicitHeight: 16; horizontalPadding: 0 }
                                    Text { Layout.fillWidth: true; text: modelData; color: Theme.labelPrimary; font.family: Theme.fontFamily; font.pixelSize: Theme.sizeSubhead; elide: Text.ElideRight }
                                }
                                MouseArea { id: tipMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.runSearch(modelData); searchInput.focus = false } }
                            }
                        }
                    }
                }
            }
        }

        // 3. Filter Bar: Scope, Online Sources, Result Type
        RowLayout {
            Layout.fillWidth: true; spacing: 12
            Row {
                spacing: 3
                SpringButton {
                    text: "在线"; variant: "pill"; active: !root.isLibraryScope
                    fontSize: Theme.sizeCaption; implicitHeight: 30; horizontalPadding: 13
                    onClicked: if (root.hasBrowse) browseController.searchInLibrary = false
                }
                SpringButton {
                    text: "资料库"; variant: "pill"; active: root.isLibraryScope
                    fontSize: Theme.sizeCaption; implicitHeight: 30; horizontalPadding: 13
                    onClicked: if (root.hasBrowse) browseController.searchInLibrary = true
                }
            }
            Item { visible: root.isLibraryScope; Layout.fillWidth: true }
            Flickable {
                visible: !root.isLibraryScope
                Layout.fillWidth: true; Layout.preferredHeight: 32; clip: true
                contentWidth: sourceRow.implicitWidth; contentHeight: 32
                flickableDirection: Flickable.HorizontalFlick; boundsBehavior: Flickable.StopAtBounds
                Row {
                    id: sourceRow; spacing: 6; anchors.verticalCenter: parent.verticalCenter
                    Repeater {
                        model: root.sourceTabs
                        delegate: SpringButton {
                            required property var modelData
                            text: modelData.label; variant: "pill"; active: root.activeSource === modelData.code
                            fontSize: Theme.sizeCaption; fontWeight: active ? Font.DemiBold : Font.Medium; implicitHeight: 30; horizontalPadding: 13
                            onClicked: root.selectSource(modelData.code)
                        }
                    }
                }
            }
            Rectangle {
                implicitWidth: categorySegments.implicitWidth + 6
                implicitHeight: 34
                radius: Theme.radiusControl
                color: Theme.inputSurface
                border { width: 1; color: Theme.hairline }

                RowLayout {
                    id: categorySegments
                    anchors { fill: parent; margins: 3 }
                    spacing: 0

                    Repeater {
                        model: [{ code: "tracks", label: "单曲" }, { code: "albums", label: "专辑" },
                            { code: "artists", label: "艺人" }, { code: "playlists", label: "歌单" }]
                        delegate: TabButton {
                            id: categoryButton
                            required property var modelData
                            Layout.preferredWidth: 52
                            Layout.fillHeight: true
                            text: modelData.label
                            checkable: false
                            checked: root.activeTab === modelData.code
                            font { family: Theme.fontFamily; pixelSize: Theme.sizeCaption; weight: checked ? Font.DemiBold : Font.Medium }
                            contentItem: Text {
                                text: categoryButton.text
                                font: categoryButton.font
                                color: categoryButton.checked || categoryButton.hovered ? Theme.labelPrimary : Theme.labelSecondary
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }
                            background: Rectangle {
                                radius: Theme.radiusControl - 3
                                color: categoryButton.checked ? (Theme.dark ? Theme.tertiarySurface : Theme.elevatedSurface) : "transparent"
                                border.width: categoryButton.checked || categoryButton.visualFocus ? 1 : 0
                                border.color: categoryButton.visualFocus ? Theme.accent : Theme.cardBorder
                            }
                            onClicked: root.selectTab(modelData.code)
                        }
                    }
                }
            }
        }

        // Hairline divider with subtle streaming sweep
        Item {
            id: progressTrack
            Layout.fillWidth: true; Layout.preferredHeight: 2; clip: true
            Rectangle { anchors.left: parent.left; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; height: 1; color: Theme.hairline }
            Rectangle {
                id: progressThumb
                visible: root.isStreaming || root.isLoading
                width: Math.max(84, progressTrack.width * 0.24); height: 2; radius: 1; color: Theme.accent
                NumberAnimation on x { running: (root.isStreaming || root.isLoading) && root.visible; from: -progressThumb.width; to: progressTrack.width; duration: 1100; loops: Animation.Infinite; easing.type: Easing.InOutSine }
            }
        }

        // 4. Body Area: Landing State | Songs Table | Playlists Grid
        Item {
            Layout.fillWidth: true; Layout.fillHeight: true

            // A. Landing State (Recent Searches + Hot Keywords)
            Flickable {
                id: landingFlick
                anchors.fill: parent; visible: root.showLanding; clip: true
                contentWidth: width; contentHeight: landingCol.implicitHeight + root.bottomInset + 28
                boundsBehavior: Flickable.StopAtBounds
                ColumnLayout {
                    id: landingCol; width: landingFlick.width; spacing: 24
                    ColumnLayout {
                        visible: root.searchHistory.length > 0; Layout.fillWidth: true; spacing: 12
                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "最近搜索"; color: Theme.labelPrimary; font.family: Theme.fontFamily; font.pixelSize: 16; font.weight: Font.Bold }
                            Item { Layout.fillWidth: true }
                            SpringButton { text: "清空"; iconName: "trash"; iconSize: 13; variant: "ghost"; fontSize: Theme.sizeCaption; customTextColor: Theme.labelSecondary; iconColor: Theme.labelSecondary; implicitHeight: 26; horizontalPadding: 8; onClicked: if (root.hasBrowse) browseController.clearSearchHistory() }
                        }
                        Flow {
                            Layout.fillWidth: true; spacing: 8
                            Repeater {
                                model: root.searchHistory
                                delegate: Rectangle {
                                    required property string modelData
                                    implicitHeight: 32; implicitWidth: histRow.implicitWidth + 18; radius: Theme.radiusPill
                                    color: histHover.hovered ? Theme.pillHover : Theme.pillBg; border.width: 1; border.color: Theme.hairline
                                    scale: histMouse.pressed ? Motion.pressScaleButton : (histHover.hovered ? Motion.hoverScaleButton : 1.0)
                                    Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro } }
                                    Behavior on scale { SpringAnimation { spring: Motion.springMicroK; damping: Motion.springMicroDamp; epsilon: Motion.springMicroEps } }
                                    HoverHandler { id: histHover }
                                    MouseArea { id: histMouse; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.runSearch(modelData) }
                                    RowLayout {
                                        id: histRow; anchors.centerIn: parent; spacing: 4
                                        Text { text: modelData; color: Theme.pillText; font.family: Theme.fontFamily; font.pixelSize: Theme.sizeSubhead; font.weight: Font.Medium }
                                        SpringButton { iconName: "close"; iconSize: 9; variant: "ghost"; iconColor: Theme.labelTertiary; implicitWidth: 18; implicitHeight: 18; horizontalPadding: 0; tooltipText: "移除记录"; onClicked: if (root.hasBrowse) browseController.removeSearchHistoryItem(modelData) }
                                    }
                                }
                            }
                        }
                    }
                    ColumnLayout {
                        visible: !root.isLibraryScope && root.hotKeywords.length > 0; Layout.fillWidth: true; spacing: 12
                        Text { text: "热门搜索"; color: Theme.labelPrimary; font.family: Theme.fontFamily; font.pixelSize: 16; font.weight: Font.Bold }
                        Flow {
                            Layout.fillWidth: true; spacing: 8
                            Repeater {
                                model: root.hotKeywords
                                delegate: SpringButton { required property string modelData; text: modelData; variant: "pill"; fontSize: Theme.sizeSubhead; implicitHeight: 32; horizontalPadding: 14; onClicked: root.runSearch(modelData) }
                            }
                        }
                    }
                }
            }

            // B. Results View — Songs Tab (Apple Music 4-Column Hairline Table)
            ColumnLayout {
                anchors.fill: parent; visible: !root.showLanding && root.isTracksTab; spacing: 0
                Item {
                    id: songsHeader
                    visible: root.searchTracks.length > 0; Layout.fillWidth: true; Layout.preferredHeight: 28
                    readonly property bool wideLayout: width >= 680
                    readonly property bool showAlbum: width >= 820
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 6; anchors.rightMargin: 8; spacing: 10
                        Item { Layout.preferredWidth: 20 }
                        ColHeading { Layout.fillWidth: true; Layout.minimumWidth: 130; text: "歌曲" }
                        ColHeading { visible: songsHeader.wideLayout; Layout.preferredWidth: Math.min(240, Math.max(110, Math.round(songsHeader.width * 0.24))); text: "艺人" }
                        ColHeading { visible: songsHeader.wideLayout && songsHeader.showAlbum; Layout.preferredWidth: Math.min(260, Math.max(110, Math.round(songsHeader.width * 0.26))); text: "专辑" }
                        Item { Layout.preferredWidth: 22 }
                        ColHeading { Layout.preferredWidth: 42; horizontalAlignment: Text.AlignRight; text: "时间" }
                        Item { Layout.preferredWidth: 26 }
                        Item { Layout.preferredWidth: 28 }
                    }
                    Rectangle { anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; height: 1; color: Theme.hairline }
                }

                Item {
                    Layout.fillWidth: true; Layout.fillHeight: true
                    ListView {
                        id: songsList
                        anchors.fill: parent; clip: true; spacing: 1; boundsBehavior: Flickable.DragAndOvershootBounds
                        model: root.searchTracks
                        ScrollBar.vertical: ThinScrollBar {}
                        delegate: TrackTableRow {
                            required property var modelData
                            required property int index
                            width: songsList.width; track: modelData; rowIndex: index
                            isCurrent: root.currentTrackId.length > 0 && root.currentTrackId === String(modelData.id || "")
                            isPlaying: root.isPlayingNow
                            isFavorited: (root.favVersion >= 0) && root.hasStore && libraryStore.isFavorite(String(modelData.id || ""))
                            defaultSource: root.isLibraryScope || root.activeSource === "all" ? "" : root.activeSource
                            infoFromLibrary: root.isLibraryScope
                            onPlayRequested: if (root.hasApp) appController.playTrackFromList(root.searchTracks, index)
                            onFavoriteToggled: if (root.hasStore) libraryStore.toggleFavorite(modelData)
                            onAddNextRequested: if (root.hasApp) appController.addNextToQueue(modelData)
                            onAppendQueueRequested: if (root.hasApp) appController.appendToQueue(modelData)
                            onAddToPlaylistRequested: root.addToPlaylistRequested(modelData)
                            onShareRequested: root.shareTrackRequested(modelData)
                            onDownloadRequested: if (root.hasMedia) mediaCacheService.enqueueDownload(modelData)
                        }
                        footer: Item { width: songsList.width; height: root.bottomInset + 24 }
                    }
                    Column {
                        id: skeletonCol
                        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.topMargin: 6
                        visible: root.isLoading && root.searchTracks.length === 0; spacing: 6
                        Repeater {
                            model: 7
                            delegate: RowLayout {
                                required property int index
                                width: skeletonCol.width; height: 44; spacing: 10; opacity: 0.85
                                SequentialAnimation on opacity {
                                    running: root.isLoading && root.searchTracks.length === 0 && root.visible; loops: Animation.Infinite
                                    NumberAnimation { to: 0.38; duration: 680 + (index % 4) * 80; easing.type: Easing.InOutSine }
                                    NumberAnimation { to: 0.88; duration: 680 + (index % 4) * 80; easing.type: Easing.InOutSine }
                                }
                                Rectangle { Layout.preferredWidth: 34; Layout.preferredHeight: 34; radius: 6; color: Theme.secondarySurface }
                                Column {
                                    Layout.fillWidth: true; spacing: 6
                                    Rectangle { width: Math.min(240, parent.width * 0.45); height: 12; radius: 6; color: Theme.secondarySurface }
                                    Rectangle { width: Math.min(150, parent.width * 0.28); height: 10; radius: 5; color: Theme.secondarySurface; opacity: 0.7 }
                                }
                                Rectangle { Layout.preferredWidth: 42; Layout.preferredHeight: 10; radius: 5; color: Theme.secondarySurface; opacity: 0.6 }
                            }
                        }
                    }
                    EmptyState { anchors.centerIn: parent; visible: !root.isLoading && !root.isStreaming && root.searchTracks.length === 0; icon: "search"; heading: "未找到与 “" + root.activeQuery + "” 相关的歌曲" }
                }
            }

            // C. Album, artist and playlist results
            Item {
                anchors.fill: parent; visible: !root.showLanding && !root.isTracksTab
                GridView {
                    id: playlistsGrid
                    anchors.fill: parent; clip: true
                    // The final cell's gap also keeps the overlay scrollbar clear of the cards.
                    readonly property int gridGap: 18
                    readonly property int cols: Math.max(1, Math.floor(width / 184))
                    readonly property int cardSize: Math.max(1, cellWidth - gridGap)
                    cellWidth: Math.max(1, Math.floor(width / cols))
                    cellHeight: cardSize + 74
                    boundsBehavior: Flickable.DragAndOvershootBounds
                    model: root.cards
                    ScrollBar.vertical: ThinScrollBar {}
                    delegate: Item {
                        id: plCard
                        required property var modelData
                        width: playlistsGrid.cardSize; height: playlistsGrid.cardSize + 56
                        readonly property bool hovered: plHover.hovered
                        HoverHandler { id: plHover }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.openCard(plCard.modelData) }
                        ColumnLayout {
                            anchors.fill: parent; spacing: 8
                            Item {
                                Layout.preferredWidth: playlistsGrid.cardSize; Layout.preferredHeight: playlistsGrid.cardSize
                                scale: plCard.hovered ? Motion.hoverScaleCard : 1.0
                                Behavior on scale { SpringAnimation { spring: 4.6; damping: 0.56; epsilon: Motion.springMicroEps } }
                                transform: Translate {
                                    y: plCard.hovered ? -3 : 0
                                    Behavior on y { SpringAnimation { spring: 4.6; damping: 0.56; epsilon: 0.1 } }
                                }
                                Rectangle {
                                    anchors.fill: parent; anchors.topMargin: 4; anchors.leftMargin: 2; anchors.rightMargin: 2; anchors.bottomMargin: -5; radius: 13; color: Theme.shadowTint
                                    opacity: plCard.hovered ? (Theme.dark ? 0.44 : 0.26) : (Theme.dark ? 0.22 : 0.12); scale: plCard.hovered ? 1.025 : 0.98
                                    Behavior on opacity { NumberAnimation { duration: Motion.dur(220); easing.type: Motion.curveMicro } }
                                    Behavior on scale { NumberAnimation { duration: Motion.dur(220); easing.type: Motion.curveMicro } }
                                }
                                CoverImage { anchors.fill: parent; radius: 12; sourceUrl: String(plCard.modelData.coverImageUrl || plCard.modelData.picUrl || ""); fallbackSeed: String(plCard.modelData.id || plCard.modelData.name || "") }
                                Item {
                                    anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 9; width: 36; height: 36
                                    opacity: plCard.hovered ? 1.0 : 0.0; scale: plCard.hovered ? 1.0 : 0.76; visible: root.isPlaylistsTab && opacity > 0.01
                                    transform: Translate { y: plCard.hovered ? 0 : 8; Behavior on y { NumberAnimation { duration: Motion.dur(220); easing.type: Motion.curveFluid } } }
                                    Behavior on opacity { NumberAnimation { duration: Motion.dur(180); easing.type: Motion.curveMicro } }
                                    Behavior on scale { SpringAnimation { spring: 5.4; damping: 0.52; epsilon: Motion.springMicroEps } }
                                    SpringButton {
                                        anchors.fill: parent; horizontalPadding: 0; radius: 18; variant: "glass"; iconName: "play"; iconSize: 15; iconColor: "#FFFFFF"; hoverBgOverride: Theme.accent; tooltipText: "播放歌单"
                                        onClicked: if (root.hasBrowse) browseController.playCardItem(plCard.modelData)
                                    }
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true; Layout.preferredHeight: 48; spacing: 2
                                Text { Layout.fillWidth: true; text: String(plCard.modelData.title || plCard.modelData.name || root.categoryLabel); color: Theme.labelPrimary; font.family: Theme.fontFamily; font.pixelSize: 13; font.weight: Font.Medium; maximumLineCount: 2; wrapMode: Text.WordWrap; elide: Text.ElideRight; lineHeight: 1.18 }
                                Text { Layout.fillWidth: true; text: root.cardCaption(plCard.modelData); color: Theme.labelSecondary; font.family: Theme.fontFamily; font.pixelSize: Theme.sizeCaption; elide: Text.ElideRight }
                                Item { Layout.fillHeight: true }
                            }
                        }
                    }
                    footer: Item { width: playlistsGrid.width; height: root.bottomInset + 24 }
                }
                ColumnLayout {
                    anchors.centerIn: parent; visible: (root.isLoading || root.isStreaming) && root.cards.length === 0; spacing: 10
                    SpringButton { Layout.alignment: Qt.AlignHCenter; enabled: false; opacity: 1.0; loading: true; iconSize: 22; iconColor: Theme.accent; implicitWidth: 36; implicitHeight: 36; horizontalPadding: 0 }
                    Text { Layout.alignment: Qt.AlignHCenter; text: "正在搜索" + root.categoryLabel + "…"; color: Theme.labelSecondary; font.family: Theme.fontFamily; font.pixelSize: Theme.sizeBody }
                }
                EmptyState { anchors.centerIn: parent; visible: !root.isLoading && !root.isStreaming && root.cards.length === 0; icon: root.isPlaylistsTab ? "playlists" : "search"; heading: "未找到与 “" + root.activeQuery + "” 相关的" + root.categoryLabel }
            }
        }
    }
}
