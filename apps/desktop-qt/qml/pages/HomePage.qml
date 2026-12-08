import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Irisonic

Item {
    id: root

    property real bottomInset: 96

    signal openLibraryRecentRequested()
    signal openDiscoverRequested()
    signal openSearchRequested(string keyword)
    signal addToPlaylistRequested(var track)

    readonly property bool hasBrowse: typeof browseController !== "undefined" && browseController !== null
    readonly property bool hasLibrary: typeof libraryStore !== "undefined" && libraryStore !== null
    readonly property bool hasApp: typeof appController !== "undefined" && appController !== null

    readonly property bool homeLoading: hasBrowse ? browseController.homeLoading : false
    readonly property var topPicks: hasBrowse ? browseController.homeTopPicks : []
    readonly property var homePlaylists: hasBrowse ? browseController.homePlaylists : []
    readonly property var homeLeaderboards: hasBrowse ? browseController.homeLeaderboards : []
    readonly property var hotKeywords: hasBrowse ? browseController.hotKeywords : []
    readonly property var recentTracks: hasLibrary ? libraryStore.recentlyPlayed : []

    readonly property string greetingSubtitle: {
        var h = new Date().getHours()
        var greet = h < 6 ? "夜深了" : (h < 12 ? "早上好" : (h < 18 ? "下午好" : "晚上好"))
        var suffix = (hasApp && appController.userSourceInitialized && appController.activeScriptName)
            ? (" · 音源：" + appController.activeScriptName)
            : " · 为你整理的精选歌单与官方热榜"
        return greet + suffix
    }

    function openEditorialItem(item) {
        if (!hasBrowse || !item)
            return
        var src = String(item.source || "wy")
        if (String(item.kind || "") === "leaderboard")
            browseController.openLeaderboardDetail(src, String(item.bangid || item.id || ""), item)
        else
            browseController.openSongListDetail(src, String(item.id || ""), item)
    }

    function playBrowseItem(item) {
        if (hasBrowse && item)
            browseController.playCardItem(item)
    }

    Component.onCompleted: {
        if (hasBrowse && !browseController.homeLoading && browseController.homeTopPicks.length === 0)
            browseController.loadHome(false)
    }

    Flickable {
        id: homeFlick
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: pageColumn.implicitHeight + root.bottomInset + 32
        boundsBehavior: Flickable.StopAtBounds
        flickDeceleration: 2800

        ScrollBar.vertical: IrisonicScrollBar {}

        ColumnLayout {
            id: pageColumn
            x: 32
            y: 8
            width: Math.max(0, homeFlick.width - 64)
            spacing: 24

            // Page Header: Tahoe Apple Music "主页"
            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    Text {
                        text: "主页"
                        color: Theme.labelPrimary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.sizeHero
                        font.weight: Font.Bold
                    }

                    Text {
                        Layout.fillWidth: true
                        text: root.greetingSubtitle
                        color: Theme.labelSecondary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.sizeSubhead
                        elide: Text.ElideRight
                    }
                }

                SpringButton {
                    iconName: "refresh"
                    iconSize: 15
                    variant: "pill"
                    loading: root.homeLoading
                    implicitWidth: 34
                    implicitHeight: 34
                    radius: 17
                    horizontalPadding: 0
                    tooltipText: "刷新主页推荐"
                    onClicked: if (root.hasBrowse) browseController.loadHome(true)
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: Theme.hairline }

            // Section 1 Skeleton: 为你精选 loading placeholders
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 12
                visible: root.homeLoading && root.topPicks.length === 0

                Text {
                    text: "为你精选"
                    color: Theme.labelPrimary
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.sizeSection
                    font.weight: Font.Bold
                }

                Item {
                    Layout.fillWidth: true
                    implicitHeight: 318
                    clip: true

                    Row {
                        spacing: 16
                        y: 6

                        Repeater {
                            model: 4
                            delegate: Rectangle {
                                required property int index
                                width: 236
                                height: 306
                                radius: 14
                                color: Theme.secondarySurface
                                border.width: 1
                                border.color: Theme.hairline

                                SequentialAnimation on opacity {
                                    running: root.homeLoading && root.topPicks.length === 0 && root.visible
                                    loops: Animation.Infinite
                                    NumberAnimation { to: 0.48; duration: 760 + index * 90; easing.type: Easing.InOutSine }
                                    NumberAnimation { to: 0.92; duration: 760 + index * 90; easing.type: Easing.InOutSine }
                                }

                                Column {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    anchors.margins: 16
                                    spacing: 8
                                    Rectangle { width: 76; height: 10; radius: 5; color: Theme.tertiarySurface }
                                    Rectangle { width: parent.width * 0.78; height: 16; radius: 6; color: Theme.tertiarySurface }
                                    Rectangle { width: parent.width * 0.52; height: 11; radius: 5; color: Theme.tertiarySurface }
                                }
                            }
                        }
                    }
                }
            }

            // Section 1: 为你精选 (Tall Editorial Shelf)
            MediaShelf {
                Layout.fillWidth: true
                visible: root.topPicks.length > 0
                title: "为你精选"
                showChevron: false
                cardKind: "editorial"
                editorialWidth: 236
                editorialHeight: 306
                itemSpacing: 16
                items: root.topPicks
                onItemClicked: (item, index) => root.openEditorialItem(item)
                onItemPlayClicked: (item, index) => root.playBrowseItem(item)
            }

            // Section 2: 最近播放 (Square Cover Shelf)
            Rectangle {
                Layout.fillWidth: true
                height: 1
                color: Theme.hairline
                visible: root.recentTracks.length > 0 && (root.topPicks.length > 0 || root.homeLoading)
            }

            MediaShelf {
                Layout.fillWidth: true
                visible: root.recentTracks.length > 0
                title: "最近播放"
                showChevron: true
                cardKind: "square"
                squareSize: 164
                itemSpacing: 16
                items: root.recentTracks
                onHeaderClicked: root.openLibraryRecentRequested()
                onItemClicked: (item, index) => { if (root.hasApp) appController.playTrackFromList(root.recentTracks, index) }
                onItemPlayClicked: (item, index) => { if (root.hasApp) appController.playTrackFromList(root.recentTracks, index) }
            }

            // Section 3: 精选歌单 (Square Cover Shelf)
            Rectangle { Layout.fillWidth: true; height: 1; color: Theme.hairline; visible: root.homePlaylists.length > 0 }

            MediaShelf {
                Layout.fillWidth: true
                visible: root.homePlaylists.length > 0
                title: "精选歌单"
                showChevron: true
                cardKind: "square"
                squareSize: 168
                itemSpacing: 16
                items: root.homePlaylists
                onHeaderClicked: root.openDiscoverRequested()
                onItemClicked: (item, index) => {
                    if (root.hasBrowse && item)
                        browseController.openSongListDetail(String(item.source || "wy"), String(item.id || ""), item)
                }
                onItemPlayClicked: (item, index) => root.playBrowseItem(item)
            }

            // Section 4: 热门榜单 (Square Cover Shelf)
            Rectangle { Layout.fillWidth: true; height: 1; color: Theme.hairline; visible: root.homeLeaderboards.length > 0 }

            MediaShelf {
                Layout.fillWidth: true
                visible: root.homeLeaderboards.length > 0
                title: "热门榜单"
                showChevron: true
                cardKind: "square"
                squareSize: 164
                itemSpacing: 16
                items: root.homeLeaderboards
                onHeaderClicked: root.openDiscoverRequested()
                onItemClicked: (item, index) => {
                    if (root.hasBrowse && item)
                        browseController.openLeaderboardDetail(String(item.source || "wy"), String(item.bangid || item.id || ""), item)
                }
                onItemPlayClicked: (item, index) => root.playBrowseItem(item)
            }

            // Clean Offline / Empty Retry Fallback
            ColumnLayout {
                Layout.fillWidth: true
                Layout.topMargin: 24
                Layout.bottomMargin: 24
                spacing: 12
                visible: !root.homeLoading && root.topPicks.length === 0
                    && root.homePlaylists.length === 0 && root.homeLeaderboards.length === 0

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: "暂未加载到推荐内容"
                    color: Theme.labelSecondary
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.sizeHeadline
                    font.weight: Font.Medium
                }

                SpringButton {
                    Layout.alignment: Qt.AlignHCenter
                    text: "重新加载"
                    iconName: "refresh"
                    variant: "pill"
                    fontSize: Theme.sizeSubhead
                    onClicked: if (root.hasBrowse) browseController.loadHome(true)
                }
            }

            // Section 5: 大家都在搜 (Compact Tahoe Pill Footer)
            Rectangle { Layout.fillWidth: true; height: 1; color: Theme.hairline; visible: root.hotKeywords.length > 0 }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 12
                visible: root.hotKeywords.length > 0

                Text {
                    text: "大家都在搜"
                    color: Theme.labelPrimary
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.sizeHeadline
                    font.weight: Font.Bold
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 8

                    Repeater {
                        model: root.hotKeywords.slice(0, 16)
                        delegate: Rectangle {
                            id: kwPill
                            required property string modelData
                            implicitWidth: kwLabel.implicitWidth + 24
                            implicitHeight: 30
                            radius: Theme.radiusPill
                            color: kwMouse.containsMouse ? Theme.pillHover : Theme.pillBg
                            border.width: 1
                            border.color: Theme.hairline

                            scale: kwMouse.pressed ? 0.96 : 1.0
                            Behavior on scale { SpringAnimation { spring: 4.5; damping: 0.5 } }
                            Behavior on color { ColorAnimation { duration: 140 } }

                            Text {
                                id: kwLabel
                                anchors.centerIn: parent
                                text: kwPill.modelData
                                color: Theme.pillText
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.sizeCaption
                                font.weight: Font.Medium
                            }

                            MouseArea {
                                id: kwMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.openSearchRequested(kwPill.modelData)
                            }
                        }
                    }
                }
            }
        }
    }
}
