import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Irisonic

Item {
    id: root

    property var track: ({})
    property int rowIndex: 0
    property bool isCurrent: false
    property bool isPlaying: false
    property bool isFavorited: false
    property bool showAlbumColumn: true
    property bool showIndex: false
    property bool compact: false
    property bool allowRemoveFromPlaylist: false
    property string defaultSource: ""
    property bool infoFromDetail: false
    property bool infoFromLibrary: true

    signal playRequested()
    signal favoriteToggled()
    signal addNextRequested()
    signal appendQueueRequested()
    signal addToPlaylistRequested()
    signal shareRequested()
    signal removeFromPlaylistRequested()
    signal downloadRequested()

    implicitWidth: 640
    implicitHeight: 44
    height: implicitHeight

    property bool favBurstArmed: false
    property int mediaRev: 0

    readonly property bool hasMedia: typeof mediaCacheService !== "undefined" && mediaCacheService !== null
    readonly property bool hasBrowse: typeof browseController !== "undefined" && browseController !== null
    readonly property bool hovered: rowHover.hovered || contextMenu.visible
    readonly property bool wideLayout: width >= 680
    readonly property bool showAlbum: showAlbumColumn && width >= 820
    readonly property string trackIdStr: (track && track.id !== undefined && track.id !== null) ? String(track.id) : ""
    readonly property string trackTitle: (track && track.name) ? String(track.name) : "未知歌曲"
    readonly property string trackArtist: (track && track.singer) ? String(track.singer) : "未知歌手"
    readonly property string trackAlbum: (track && track.albumName) ? String(track.albumName) : ""
    readonly property string trackCover: (track && track.coverImageUrl) ? String(track.coverImageUrl) : ""
    readonly property string trackSource: (track && track.source) ? String(track.source) : defaultSource
    readonly property string trackDuration: formatDuration(track)
    readonly property string downloadState: (mediaRev >= 0 && hasMedia && trackIdStr.length > 0)
        ? String(mediaCacheService.trackDownloadState(trackSource, trackIdStr) || "") : ""
    readonly property bool cachedLocally: (mediaRev >= 0 && hasMedia && trackIdStr.length > 0)
        ? Boolean(mediaCacheService.isTrackCached(trackSource, trackIdStr)) : false
    readonly property bool dlBusy: downloadState === "queued" || downloadState === "resolving" || downloadState === "downloading"
    readonly property bool dlCompleted: downloadState === "completed"
    readonly property bool dlFailed: downloadState === "failed"

    function openDownloadedLocation() {
        if (!hasMedia) return
        var tasks = mediaCacheService.downloadTasks
        if (tasks && tasks.length > 0) {
            for (var i = 0; i < tasks.length; i++) {
                var t = tasks[i]
                if (!t || t.status !== "completed" || !t.filePath || String(t.filePath).length === 0) continue
                var idMatch = root.trackIdStr.length > 0
                    && (String(t.trackId || "") === root.trackIdStr || String(t.id || "").indexOf(root.trackIdStr) >= 0)
                var metaMatch = String(t.name || "") === root.trackTitle && String(t.source || "") === root.trackSource
                if (idMatch || metaMatch) {
                    mediaCacheService.openFileLocation(String(t.filePath))
                    return
                }
            }
        }
        mediaCacheService.openDownloadFolder()
    }

    Connections {
        target: root.hasMedia ? mediaCacheService : null
        function onDownloadsChanged() { root.mediaRev += 1 }
        function onCacheStatsChanged() { root.mediaRev += 1 }
    }

    readonly property var artistCredits: track && track.singer
        ? String(track.singer).split("、").map(function(name) { return name.trim() }).filter(Boolean) : []

    function openInfo(album, artist) {
        if (!hasBrowse) return
        if (!album && !artist && artistCredits.length > 1) {
            artistMenu.popup()
            return
        }
        browseController.openTrackInfo(track, album, infoFromDetail, infoFromLibrary,
                                       artist || (album ? "" : artistCredits[0] || ""))
    }

    component InfoText: Text {
        id: infoLabel
        property bool album: false
        readonly property bool canOpen: root.hasBrowse && text.trim().length > 0
            && (album || Boolean(root.track && root.track.singer))
        color: infoMouse.containsMouse ? Theme.accent : Theme.labelSecondary
        font.family: Theme.fontFamily
        font.underline: infoMouse.containsMouse
        elide: Text.ElideRight

        MouseArea {
            id: infoMouse
            anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
            width: Math.min(parent.width, parent.implicitWidth)
            enabled: infoLabel.canOpen; hoverEnabled: true; acceptedButtons: Qt.LeftButton
            cursorShape: Qt.PointingHandCursor
            onClicked: root.openInfo(infoLabel.album)
        }
    }

    function formatDuration(t) {
        if (!t) return ""
        if (t.interval && String(t.interval).length > 0) return String(t.interval)
        var ms = Number(t.durationMs || 0)
        if (!ms || ms <= 0) return ""
        var totalSec = Math.floor(ms / 1000)
        var mins = Math.floor(totalSec / 60)
        var secs = totalSec % 60
        return mins + ":" + (secs < 10 ? "0" + secs : secs)
    }

    onTrackChanged: favBurstArmed = false

    onIsFavoritedChanged: {
        if (isFavorited && favBurstArmed)
            favBurstAnim.restart()
        favBurstArmed = false
    }

    // Subtle GPU tactile scale feedback on row press
    scale: rowPressArea.pressed ? Motion.pressScaleRow : 1.0
    Behavior on scale {
        SpringAnimation { spring: 6.5; damping: 0.6; epsilon: Motion.springMicroEps }
    }

    HoverHandler { id: rowHover }

    // Flat transparent row at rest; soft rounded Tahoe hover/active fill
    Rectangle {
        anchors.fill: parent
        radius: 7
        color: root.isCurrent ? (Theme.dark ? "#1FFFFFFF" : "#E6E6EB") : (root.hovered ? Theme.rowHover : "transparent")
        Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro } }
    }

    // Subtle 1px inset hairline separator
    Rectangle {
        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
        anchors.leftMargin: root.showIndex ? 104 : 70; anchors.rightMargin: 10
        height: 1; color: Theme.hairline
        opacity: (root.hovered || root.isCurrent) ? 0.0 : 1.0
        Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro } }
    }

    // Row click / right-click area (sits beneath interactive buttons)
    MouseArea {
        id: rowPressArea
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: function(mouse) {
            if (mouse.button === Qt.RightButton)
                contextMenu.popup()
            else
                root.playRequested()
        }
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 6; anchors.rightMargin: 8
        spacing: 10

        // Favorite star slot (★): hidden at rest when unfavorited, revealed on hover, accent filled when favorited
        Item {
            id: favSlot
            Layout.preferredWidth: 20; Layout.preferredHeight: 20
            property real popFactor: 1.0

            Rectangle {
                id: favRing
                anchors.centerIn: parent; width: 24; height: 24; radius: 12
                color: "transparent"; border.width: 2; border.color: Theme.accent
                opacity: 0.0; scale: 0.5; visible: opacity > 0.01
            }

            ParallelAnimation {
                id: favBurstAnim
                SequentialAnimation {
                    NumberAnimation { target: favSlot; property: "popFactor"; from: 1.0; to: 1.36; duration: Motion.dur(110); easing.type: Easing.OutQuad }
                    NumberAnimation { target: favSlot; property: "popFactor"; to: 1.0; duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveOvershoot; easing.overshoot: 1.4 }
                }
                NumberAnimation { target: favRing; property: "scale"; from: 0.5; to: 1.35; duration: Motion.dur(320); easing.type: Motion.curveMicro }
                NumberAnimation { target: favRing; property: "opacity"; from: 0.65; to: 0.0; duration: Motion.dur(320); easing.type: Motion.curveMicro }
            }

            SpringButton {
                anchors.centerIn: parent
                width: 20; height: 20; horizontalPadding: 0; variant: "ghost"
                iconName: root.isFavorited ? "starFilled" : "star"
                iconSize: 12
                iconColor: root.isFavorited ? Theme.accent : Theme.labelTertiary
                opacity: root.isFavorited ? 1.0 : (root.hovered ? 0.85 : 0.0)
                tooltipText: root.isFavorited ? "取消喜爱" : "喜爱"
                transform: Scale { origin.x: 10; origin.y: 10; xScale: favSlot.popFactor; yScale: favSlot.popFactor }
                onClicked: {
                    root.favBurstArmed = !root.isFavorited
                    root.favoriteToggled()
                }
                Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro } }
            }
        }

        // Optional index column — swaps seamlessly to NowPlayingEqualizer on current track
        Item {
            visible: root.showIndex
            Layout.preferredWidth: 24; Layout.preferredHeight: 20

            Text {
                anchors.fill: parent
                visible: !root.isCurrent
                horizontalAlignment: Text.AlignRight
                verticalAlignment: Text.AlignVCenter
                text: String(root.rowIndex + 1)
                color: Theme.labelTertiary
                font.family: Theme.fontMono; font.pixelSize: 12; font.weight: Font.Normal
            }

            NowPlayingEqualizer {
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                visible: root.isCurrent
                active: root.isCurrent
                playing: root.isPlaying
                barColor: Theme.accent
                barWidth: 2.5; barSpacing: 2; maxBarHeight: 11
            }
        }

        // 34x34 rounded artwork with hover play / NowPlayingEqualizer state
        CoverImage {
            Layout.preferredWidth: 34; Layout.preferredHeight: 34
            radius: 6
            sourceUrl: root.trackCover
            fallbackSeed: (root.track && root.track.id) ? String(root.track.id) : root.trackTitle
            isCurrent: !root.showIndex && root.isCurrent
            playing: !root.showIndex && root.isCurrent && root.isPlaying
            hoveredOverlay: root.hovered && !(root.isCurrent && root.isPlaying)
            overlayIcon: "play"
        }

        // Song title (and compact subtitle when narrow)
        ColumnLayout {
            Layout.fillWidth: true; Layout.minimumWidth: 130; spacing: 1

            Text {
                Layout.fillWidth: true; text: root.trackTitle
                color: root.isCurrent ? Theme.accent : Theme.labelPrimary
                font.family: Theme.fontFamily; font.pixelSize: 13
                font.weight: root.isCurrent ? Font.DemiBold : Font.Medium
                elide: Text.ElideRight
            }

            RowLayout {
                visible: !root.showAlbum && (!root.wideLayout || root.trackAlbum.length > 0)
                Layout.fillWidth: true; spacing: 4
                InfoText {
                    visible: !root.wideLayout
                    Layout.maximumWidth: root.trackAlbum.length > 0 ? parent.width * 0.5 : parent.width
                    text: root.trackArtist; font.pixelSize: 11
                }
                Text {
                    visible: !root.wideLayout && root.trackAlbum.length > 0
                    text: "—"; color: Theme.labelSecondary; font.pixelSize: 11
                }
                InfoText {
                    visible: root.trackAlbum.length > 0
                    Layout.fillWidth: true; album: true
                    text: root.trackAlbum; font.pixelSize: 11
                }
            }
        }

        // Dedicated Artist column (wide layout)
        InfoText {
            visible: root.wideLayout
            Layout.preferredWidth: Math.min(240, Math.max(110, Math.round(root.width * 0.24)))
            text: root.trackArtist; font.pixelSize: 13
        }

        // Dedicated Album column (wide layout + showAlbumColumn)
        InfoText {
            visible: root.wideLayout && root.showAlbum
            Layout.preferredWidth: Math.min(260, Math.max(110, Math.round(root.width * 0.26)))
            text: root.trackAlbum; font.pixelSize: 13; album: true
        }

        // Micro source tag (understated at rest, crisp on hover/active)
        Rectangle {
            visible: root.trackSource.length > 0
            Layout.preferredWidth: sourceTagText.implicitWidth + 8; Layout.preferredHeight: 15
            radius: 4; color: Theme.dark ? "#14FFFFFF" : "#0A000000"
            border.width: 1; border.color: Theme.hairline
            opacity: (root.hovered || root.isCurrent) ? 0.85 : 0.45
            Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro } }

            Text {
                id: sourceTagText
                anchors.centerIn: parent
                text: root.trackSource.toUpperCase(); color: Theme.labelSecondary
                font.family: Theme.fontMono; font.pixelSize: 9; font.weight: Font.DemiBold
            }
        }

        // Tabular duration
        Text {
            Layout.preferredWidth: 42; horizontalAlignment: Text.AlignRight
            text: root.trackDuration; color: Theme.labelSecondary
            font.family: Theme.fontMono; font.pixelSize: 12
        }

        // Compact download / downloaded trigger
        SpringButton {
            id: downloadBtn
            Layout.preferredWidth: 26; Layout.preferredHeight: 26
            horizontalPadding: 0; variant: "ghost"
            iconName: root.dlCompleted ? "check" : "download"
            iconSize: 14
            loading: root.dlBusy
            iconColor: root.dlCompleted ? Theme.success
                : (root.dlFailed ? Theme.danger
                : (root.dlBusy ? Theme.accent : Theme.labelSecondary))
            opacity: (root.dlBusy || root.dlCompleted || root.dlFailed || root.hovered) ? 1.0 : 0.0
            enabled: root.hasMedia && opacity > 0.1
            tooltipText: root.dlBusy ? "正在下载…"
                : (root.dlCompleted ? "已下载（点击打开目录）"
                : (root.dlFailed ? "下载失败（点击重新下载）"
                : (root.cachedLocally ? "下载到本地（已有播放缓存）" : "下载歌曲")))
            Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro } }
            onClicked: {
                if (root.dlCompleted)
                    root.openDownloadedLocation()
                else if (!root.dlBusy)
                    root.downloadRequested()
            }
        }

        // Context menu trigger (...)
        SpringButton {
            id: moreBtn
            Layout.preferredWidth: 28; Layout.preferredHeight: 28
            horizontalPadding: 0; variant: "ghost"
            iconName: "more"; iconSize: 15
            iconColor: root.hovered ? Theme.labelPrimary : Theme.labelTertiary
            tooltipText: "更多操作"
            onClicked: contextMenu.popup(moreBtn, -148, moreBtn.height + 4)
        }
    }

    // Apple Music style track context menu
    component RowMenuItem: IrisonicMenuItem {
        implicitWidth: 174
        implicitHeight: visible ? 32 : 0
        height: implicitHeight
    }

    Menu {
        id: artistMenu
        width: 200; padding: 5
        delegate: RowMenuItem {}
        palette.mid: Theme.dark ? "#3DFFFFFF" : "#30000000"
        background: Rectangle { radius: 10; color: Theme.elevatedSurface; border.width: 1; border.color: Theme.cardBorder }
        Instantiator {
            model: root.artistCredits.length > 1 ? root.artistCredits : []
            delegate: RowMenuItem {
                required property string modelData
                text: modelData
                onTriggered: root.openInfo(false, modelData)
            }
            onObjectAdded: function(index, item) { artistMenu.insertItem(index, item) }
            onObjectRemoved: function(index, item) { artistMenu.removeItem(item) }
        }
    }

    Menu {
        id: contextMenu
        width: 184; padding: 5
        delegate: RowMenuItem {}
        palette.mid: Theme.dark ? "#3DFFFFFF" : "#30000000"
        background: Rectangle { radius: 10; color: Theme.elevatedSurface; border.width: 1; border.color: Theme.cardBorder }

        RowMenuItem { text: "立即播放"; onTriggered: root.playRequested() }
        RowMenuItem { text: "下一首播放"; onTriggered: root.addNextRequested() }
        RowMenuItem { text: "加入播放队列"; onTriggered: root.appendQueueRequested() }
        RowMenuItem { visible: root.hasBrowse && Boolean(root.track && root.track.singer); text: "查看艺人"; onTriggered: root.openInfo(false) }
        RowMenuItem { visible: root.hasBrowse && root.trackAlbum.length > 0; text: "查看专辑"; onTriggered: root.openInfo(true) }

        MenuSeparator { padding: 4; contentItem: Rectangle { implicitHeight: 1; color: Theme.hairline } }

        RowMenuItem {
            text: root.isFavorited ? "取消喜爱" : "喜爱"
            onTriggered: {
                root.favBurstArmed = !root.isFavorited
                root.favoriteToggled()
            }
        }
        RowMenuItem { text: "添加到歌单…"; onTriggered: root.addToPlaylistRequested() }
        RowMenuItem { text: "分享给亲友"; onTriggered: root.shareRequested() }
        RowMenuItem {
            enabled: root.hasMedia && !root.dlBusy
            text: root.dlBusy ? "正在下载…"
                : (root.dlCompleted ? "已下载（打开目录）"
                : (root.dlFailed ? "重新下载" : "下载歌曲"))
            onTriggered: {
                if (root.dlCompleted)
                    root.openDownloadedLocation()
                else if (!root.dlBusy)
                    root.downloadRequested()
            }
        }

        MenuSeparator {
            visible: root.allowRemoveFromPlaylist
            height: visible ? 9 : 0; padding: visible ? 4 : 0
            contentItem: Rectangle { implicitHeight: 1; color: Theme.hairline }
        }

        RowMenuItem {
            destructive: true; visible: root.allowRemoveFromPlaylist
            text: "从歌单移除"; onTriggered: root.removeFromPlaylistRequested()
        }
    }
}
