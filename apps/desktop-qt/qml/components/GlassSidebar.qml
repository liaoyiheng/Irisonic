import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Window
import Irisonic

Item {
    id: root

    property Window targetWindow: null
    property string activeRoute: "home"
    property bool collapsed: false
    property bool libraryExpanded: true
    property bool playlistsExpanded: true

    signal routeSelected(string routeId)
    signal favoritesSelected()
    signal playlistSelected(string playlistId)
    signal createPlaylistRequested()
    signal toggleCollapsedRequested()
    signal accountClicked()

    width: collapsed ? Theme.sidebarCollapsedWidth : Theme.sidebarExpandedWidth
    Behavior on width { NumberAnimation { duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveSnappy } }

    readonly property bool expandedEnough: width > 140
    readonly property bool hasCtrl: typeof appController !== "undefined" && appController !== null
    readonly property bool hasLib: typeof libraryStore !== "undefined" && libraryStore !== null
    readonly property bool hasBrowse: typeof browseController !== "undefined" && browseController !== null
    readonly property bool hasCloud: typeof cloudService !== "undefined" && cloudService !== null
    readonly property bool cloudLoggedIn: hasCloud && cloudService.loggedIn
    readonly property var cloudUser: (hasCloud && cloudService.currentUser) ? cloudService.currentUser : ({})
    readonly property int unreadShareCount: hasCloud ? Number(cloudService.unreadShareCount || 0) : 0
    readonly property bool detailOpen: hasBrowse && browseController.detailOpen
    readonly property var detailHeader: hasBrowse ? browseController.detailHeader : ({})
    readonly property bool isFavoritesActive: detailOpen && detailHeader.kind === "favorites"
    readonly property string activeLocalPlaylistId: detailOpen ? (detailHeader.localPlaylistId || "") : ""
    readonly property bool inLocalCollectionDetail: isFavoritesActive || activeLocalPlaylistId.length > 0
    readonly property int favoriteCount: hasLib ? libraryStore.favoriteCount : 0
    readonly property var localPlaylists: hasLib ? libraryStore.playlists : []
    readonly property bool sourceReady: hasCtrl && appController.userSourceInitialized

    // Shared spring-gliding active pill state
    property Item activeNavItem: null
    property real pillY: 4
    property real pillH: 30
    property bool pillShown: false
    property bool pillReady: false

    function selectPillTarget(targetRow) {
        if (!targetRow || targetRow.inFooter) { activeNavItem = null; pillShown = false; return }
        activeNavItem = targetRow
        resyncActivePill()
        if (!pillReady) Qt.callLater(function() { root.pillReady = true })
    }

    function resyncActivePill() {
        if (!activeNavItem || !activeNavItem.selected || activeNavItem.inFooter || !activeNavItem.sectionOpen) {
            pillShown = false; return
        }
        var pt = activeNavItem.mapToItem(navColumn, 0, 0)
        pillY = navColumn.y + pt.y
        pillH = Math.max(28, activeNavItem.height)
        pillShown = true
    }

    onExpandedEnoughChanged: Qt.callLater(resyncActivePill)
    onLibraryExpandedChanged: Qt.callLater(resyncActivePill)
    onPlaylistsExpandedChanged: Qt.callLater(resyncActivePill)

    readonly property var primaryItems: [
        { id: "search",   label: "搜索",   icon: "search" },
        { id: "home",     label: "主页",   icon: "home" },
        { id: "discover", label: "新发现", icon: "newBrowse" },
        { id: "shares",   label: "分享",   icon: "inbox" }
    ]

    readonly property var libraryItems: [
        { id: "library_recent",  label: "最近添加", icon: "recent" },
        { id: "library_artists", label: "艺人",     icon: "artists" },
        { id: "library_albums",  label: "专辑",     icon: "albums" },
        { id: "library_songs",   label: "歌曲",     icon: "songs" },
        { id: "library_downloads", label: "已下载", icon: "download" }
    ]

    // Reuse SpringButton's canonical Tahoe SVG icon catalog without duplication
    SpringButton { id: iconCatalog; visible: false }

    component NavRow: Item {
        id: rowRoot

        property string label: ""
        property string iconName: ""
        property bool selected: false
        property string coverUrl: ""
        property bool circularCover: false
        property string badgeText: ""
        property int unreadBadge: 0
        property int prevUnreadBadge: 0
        property color dotColor: "transparent"
        property bool accentIcon: false
        property bool inFooter: false
        property bool sectionOpen: true
        signal triggered()

        Layout.fillWidth: true; Layout.preferredHeight: 30

        // Snap SVG icon color directly (NEVER ColorAnimation on SVG data URI inputs)
        readonly property color resolvedIconColor: selected || accentIcon ? Theme.accent : Theme.labelSecondary

        onUnreadBadgeChanged: {
            if (unreadBadge > prevUnreadBadge && unreadBadge > 0) unreadPopAnim.restart()
            prevUnreadBadge = unreadBadge
        }

        onSelectedChanged: if (selected) root.selectPillTarget(rowRoot)
        onYChanged: if (selected && !inFooter) root.resyncActivePill()
        Component.onCompleted: {
            prevUnreadBadge = unreadBadge
            if (selected) Qt.callLater(function() { root.selectPillTarget(rowRoot) })
        }

        scale: rowMouse.pressed ? 0.98 : 1.0
        Behavior on scale { SpringAnimation { spring: Motion.springMicroK; damping: Motion.springMicroDamp; epsilon: Motion.springMicroEps } }

        Rectangle {
            anchors { fill: parent; leftMargin: root.expandedEnough ? 0 : 4; rightMargin: root.expandedEnough ? 0 : 4 }
            radius: 8
            color: (rowRoot.inFooter && rowRoot.selected)
                ? (Theme.dark ? "#1FFFFFFF" : "#E8E8ED")
                : (!rowRoot.selected && rowMouse.containsMouse ? Theme.rowHover : "transparent")
            border.width: (rowRoot.inFooter && rowRoot.selected) ? 1 : 0; border.color: Theme.dark ? "#14FFFFFF" : "#12000000"
            Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro } }
        }

        RowLayout {
            anchors { fill: parent; leftMargin: root.expandedEnough ? 9 : 0; rightMargin: root.expandedEnough ? 8 : 0 }
            spacing: 8

            Item {
                Layout.alignment: root.expandedEnough ? Qt.AlignVCenter : Qt.AlignHCenter
                Layout.preferredWidth: 18; Layout.preferredHeight: 18
                CoverImage { anchors.fill: parent; visible: rowRoot.coverUrl.length > 0; radius: rowRoot.circularCover ? 9 : 4; sourceUrl: rowRoot.coverUrl; fallbackSeed: rowRoot.label }
                Image {
                    anchors.centerIn: parent; visible: rowRoot.coverUrl.length === 0 && rowRoot.iconName.length > 0
                    width: 15; height: 15; source: iconCatalog.buildSvgUri(rowRoot.iconName, rowRoot.resolvedIconColor)
                    sourceSize: Qt.size(30, 30); fillMode: Image.PreserveAspectFit; smooth: true; mipmap: true; cache: true
                }
                Rectangle {
                    visible: !root.expandedEnough && (rowRoot.dotColor.a > 0 || rowRoot.unreadBadge > 0)
                    anchors { right: parent.right; bottom: parent.bottom; rightMargin: -2; bottomMargin: -1 }
                    width: 7; height: 7; radius: 4; color: rowRoot.unreadBadge > 0 ? Theme.accent : rowRoot.dotColor; border.width: 1; border.color: Theme.sidebarBg
                }
            }

            Text {
                visible: root.expandedEnough; text: rowRoot.label; color: rowRoot.selected ? Theme.accent : Theme.labelPrimary
                font { family: Theme.fontFamily; pixelSize: 13; weight: rowRoot.selected ? Font.DemiBold : Font.Medium }
                elide: Text.ElideRight; Layout.fillWidth: true
            }
            Rectangle { visible: root.expandedEnough && rowRoot.dotColor.a > 0; Layout.preferredWidth: 7; Layout.preferredHeight: 7; radius: 4; color: rowRoot.dotColor }
            Rectangle {
                id: unreadPill
                visible: root.expandedEnough && rowRoot.unreadBadge > 0
                Layout.preferredWidth: Math.max(18, unreadTxt.implicitWidth + 10)
                Layout.preferredHeight: 17
                radius: 9
                color: Theme.accent
                SequentialAnimation {
                    id: unreadPopAnim
                    NumberAnimation { target: unreadPill; property: "scale"; from: 1.0; to: 1.24; duration: Motion.dur(110); easing.type: Easing.OutQuad }
                    NumberAnimation { target: unreadPill; property: "scale"; to: 1.0; duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveOvershoot; easing.overshoot: 1.5 }
                }
                Text {
                    id: unreadTxt
                    anchors.centerIn: parent
                    text: rowRoot.unreadBadge > 99 ? "99+" : String(rowRoot.unreadBadge)
                    color: "#FFFFFF"
                    font { family: Theme.fontFamily; pixelSize: 10; weight: Font.Bold }
                }
            }
            Text {
                visible: root.expandedEnough && rowRoot.badgeText.length > 0 && rowRoot.unreadBadge === 0
                text: rowRoot.badgeText; color: rowRoot.selected ? Theme.accent : Theme.labelTertiary
                font { family: Theme.fontFamily; pixelSize: 11; weight: Font.Medium }
            }
        }

        MouseArea { id: rowMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: rowRoot.triggered() }
        IrisonicToolTip {
            visible: !root.expandedEnough && rowMouse.containsMouse && rowRoot.label.length > 0
            delay: 320
            text: rowRoot.label
        }
    }

    component SectionToggle: Item {
        id: secRoot
        property string title: ""
        property bool expanded: true
        property bool showAddButton: false
        signal toggleRequested()
        signal addRequested()

        Layout.fillWidth: true; Layout.topMargin: root.expandedEnough ? 10 : 5; Layout.bottomMargin: root.expandedEnough ? 2 : 3
        Layout.preferredHeight: root.expandedEnough ? 22 : 9

        Rectangle { visible: !root.expandedEnough; anchors.centerIn: parent; width: 24; height: 1; color: Theme.hairline }

        RowLayout {
            visible: root.expandedEnough
            anchors { fill: parent; leftMargin: 9; rightMargin: 4 }
            spacing: 4
            Item {
                Layout.fillWidth: true; Layout.fillHeight: true
                RowLayout {
                    anchors.fill: parent; spacing: 4
                    Text { text: secRoot.title; color: Theme.labelTertiary; font { family: Theme.fontFamily; pixelSize: 11; weight: Font.DemiBold } }
                    Image {
                        Layout.preferredWidth: 10; Layout.preferredHeight: 10
                        source: iconCatalog.buildSvgUri("chevronDown", Theme.labelTertiary); sourceSize: Qt.size(20, 20)
                        fillMode: Image.PreserveAspectFit; smooth: true
                        rotation: secRoot.expanded ? 0 : -90; opacity: headerMouse.containsMouse ? 1.0 : 0.72
                        Behavior on rotation { NumberAnimation { duration: Motion.dur(180); easing.type: Motion.curveMicro } }
                    }
                    Item { Layout.fillWidth: true }
                }
                MouseArea { id: headerMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: secRoot.toggleRequested() }
            }
            SpringButton {
                visible: secRoot.showAddButton; iconName: "plus"; iconSize: 11; implicitWidth: 20; implicitHeight: 20; radius: 6; horizontalPadding: 0
                customIconColor: Theme.labelSecondary; tooltipText: "新建播放列表"; onClicked: secRoot.addRequested()
            }
        }
    }

    // Flush-left Tahoe sidebar surface with selective theme crossfade
    Rectangle {
        anchors.fill: parent; color: Theme.sidebarBg
        Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durThemeCrossfade); easing.type: Motion.curveMicro } }
    }

    ColumnLayout {
        anchors.fill: parent; spacing: 0

        // Top draggable macOS Tahoe header (clean traffic lights + sidebar toggle only)
        Item {
            Layout.fillWidth: true; Layout.preferredHeight: root.expandedEnough ? 38 : 66

            MouseArea {
                anchors.fill: parent; acceptedButtons: Qt.LeftButton
                onPressed: if (root.targetWindow) root.targetWindow.startSystemMove()
                onDoubleClicked: {
                    if (!root.targetWindow) return
                    if (root.targetWindow.visibility === Window.Maximized) root.targetWindow.showNormal()
                    else root.targetWindow.showMaximized()
                }
            }

            RowLayout {
                visible: root.expandedEnough
                anchors { fill: parent; leftMargin: 14; rightMargin: 8 }
                spacing: 0

                MacTrafficLights { Layout.alignment: Qt.AlignVCenter; targetWindow: root.targetWindow; darkBackdrop: Theme.dark }
                Item { Layout.fillWidth: true }
                SpringButton {
                    Layout.alignment: Qt.AlignVCenter; iconName: "sidebar"; iconSize: 13
                    implicitWidth: 24; implicitHeight: 24; radius: 6; horizontalPadding: 0
                    customIconColor: Theme.labelSecondary; tooltipText: "收起侧栏"
                    onClicked: root.toggleCollapsedRequested()
                }
            }

            ColumnLayout {
                visible: !root.expandedEnough
                anchors { fill: parent; topMargin: 12; bottomMargin: 8 }
                spacing: 8

                MacTrafficLights { Layout.alignment: Qt.AlignHCenter; targetWindow: root.targetWindow; darkBackdrop: Theme.dark }
                SpringButton {
                    Layout.alignment: Qt.AlignHCenter; iconName: "sidebar"; iconSize: 13
                    implicitWidth: 24; implicitHeight: 24; radius: 6; horizontalPadding: 0
                    customIconColor: Theme.labelSecondary; tooltipText: "展开侧栏"
                    onClicked: root.toggleCollapsedRequested()
                }
            }
        }

        // Scrollable navigation body with shared spring-gliding selection pill
        Flickable {
            id: navFlickable
            Layout.fillWidth: true; Layout.fillHeight: true; clip: true
            contentWidth: width; contentHeight: navColumn.implicitHeight + 14
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: IrisonicScrollBar { width: 4 }

            // Shared persistent Tahoe neutral/soft selection pill (z: 0 behind NavRows)
            Rectangle {
                id: activePill
                z: 0
                x: navColumn.x + (root.expandedEnough ? 0 : 4)
                width: Math.max(0, navColumn.width - (root.expandedEnough ? 0 : 8))
                y: root.pillY; height: root.pillH; radius: 8
                color: Theme.dark ? "#1FFFFFFF" : "#E8E8ED"
                border.width: 1; border.color: Theme.dark ? "#12FFFFFF" : "#0F000000"
                opacity: root.pillShown ? 1.0 : 0.0; visible: opacity > 0.01
                Behavior on y { enabled: root.pillReady; SpringAnimation { spring: Motion.springSnappyK; damping: Motion.springSnappyDamp; epsilon: 0.25 } }
                Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durMicroSlow); easing.type: Motion.curveMicro } }
                Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durThemeCrossfade); easing.type: Motion.curveMicro } }
            }

            ColumnLayout {
                id: navColumn
                z: 1
                anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: root.expandedEnough ? 8 : 6; rightMargin: root.expandedEnough ? 8 : 6; topMargin: 2 }
                spacing: 2
                onHeightChanged: Qt.callLater(root.resyncActivePill)

                Repeater {
                    model: root.primaryItems
                    delegate: NavRow {
                        required property var modelData
                        label: modelData.label; iconName: modelData.icon
                        unreadBadge: modelData.id === "shares" ? root.unreadShareCount : 0
                        selected: !root.inLocalCollectionDetail && root.activeRoute === modelData.id
                        onTriggered: root.routeSelected(modelData.id)
                    }
                }

                SectionToggle { title: "资料库"; expanded: root.libraryExpanded; onToggleRequested: root.libraryExpanded = !root.libraryExpanded }

                Item {
                    id: libraryWrap
                    readonly property bool open: root.libraryExpanded || !root.expandedEnough
                    Layout.fillWidth: true; Layout.preferredHeight: open ? libraryCol.implicitHeight : 0
                    opacity: open ? 1.0 : 0.0; visible: Layout.preferredHeight > 0.5; clip: true
                    onHeightChanged: root.resyncActivePill()
                    Behavior on Layout.preferredHeight { NumberAnimation { duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveSnappy } }
                    Behavior on opacity { NumberAnimation { duration: Motion.dur(180); easing.type: Motion.curveMicro } }

                    ColumnLayout {
                        id: libraryCol; anchors { left: parent.left; right: parent.right; top: parent.top } spacing: 2
                        Repeater {
                            model: root.libraryItems
                            delegate: NavRow {
                                required property var modelData
                                label: modelData.label; iconName: modelData.icon; sectionOpen: libraryWrap.open
                                selected: !root.inLocalCollectionDetail && root.activeRoute === modelData.id
                                onTriggered: root.routeSelected(modelData.id)
                            }
                        }
                    }
                }

                SectionToggle {
                    title: "播放列表"; expanded: root.playlistsExpanded; showAddButton: true
                    onToggleRequested: root.playlistsExpanded = !root.playlistsExpanded
                    onAddRequested: root.createPlaylistRequested()
                }

                Item {
                    id: playlistsWrap
                    readonly property bool open: root.playlistsExpanded || !root.expandedEnough
                    Layout.fillWidth: true; Layout.preferredHeight: open ? playlistsCol.implicitHeight : 0
                    opacity: open ? 1.0 : 0.0; visible: Layout.preferredHeight > 0.5; clip: true
                    onHeightChanged: root.resyncActivePill()
                    Behavior on Layout.preferredHeight { NumberAnimation { duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveSnappy } }
                    Behavior on opacity { NumberAnimation { duration: Motion.dur(180); easing.type: Motion.curveMicro } }

                    ColumnLayout {
                        id: playlistsCol; anchors { left: parent.left; right: parent.right; top: parent.top } spacing: 2
                        NavRow {
                            label: "所有播放列表"; iconName: "playlists"; sectionOpen: playlistsWrap.open
                            selected: !root.inLocalCollectionDetail && root.activeRoute === "library_playlists"
                            onTriggered: root.routeSelected("library_playlists")
                        }
                        NavRow {
                            label: "喜爱的歌曲"; iconName: "starFilled"; accentIcon: true; sectionOpen: playlistsWrap.open
                            selected: root.isFavoritesActive; badgeText: root.favoriteCount > 0 ? String(root.favoriteCount) : ""
                            onTriggered: root.favoritesSelected()
                        }
                        Repeater {
                            model: root.localPlaylists
                            delegate: NavRow {
                                required property var modelData
                                label: modelData.name || "未命名歌单"; iconName: "songs"; sectionOpen: playlistsWrap.open
                                coverUrl: modelData.coverImageUrl || ""
                                badgeText: (modelData.trackCount || 0) > 0 ? String(modelData.trackCount) : ""
                                selected: root.activeLocalPlaylistId === (modelData.id || "")
                                onTriggered: root.playlistSelected(modelData.id || "")
                            }
                        }
                    }
                }
            }
        }

        // Bottom pinned utility bar: Cloud Account + 音源与设置
        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: Theme.hairline }
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 74
            ColumnLayout {
                anchors {
                    fill: parent
                    leftMargin: root.expandedEnough ? 8 : 6
                    rightMargin: root.expandedEnough ? 8 : 6
                    topMargin: 6
                    bottomMargin: 6
                }
                spacing: 2
                NavRow {
                    label: root.cloudLoggedIn
                        ? String(root.cloudUser.nickname || root.cloudUser.username || "云账号")
                        : "登录云账号"
                    iconName: "user"
                    coverUrl: root.cloudLoggedIn ? String(root.cloudUser.avatarUrl || "") : ""
                    circularCover: true
                    inFooter: true
                    dotColor: (root.cloudLoggedIn && root.hasCloud && cloudService.wsConnected) ? Theme.success : "transparent"
                    onTriggered: root.accountClicked()
                }
                NavRow {
                    label: "音源与设置"
                    iconName: "sources"
                    inFooter: true
                    selected: !root.inLocalCollectionDetail && root.activeRoute === "sources"
                    dotColor: root.sourceReady ? Theme.success : Theme.warning
                    onTriggered: root.routeSelected("sources")
                }
            }
        }
    }

    // Crisp 1px right hairline divider
    Rectangle { anchors { right: parent.right; top: parent.top; bottom: parent.bottom } width: 1; color: Theme.hairline }
}
