import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Effects
import QtQuick.Layouts
import QtQuick.Window
import Irisonic

Item {
    id: root

    property bool open: false; property bool audioFxOpen: false
    property bool canAddTrackToPlaylist: false
    readonly property bool trackMenuOpen: trackMenu.visible
    property string rightMode: "lyrics" // "solo" | "lyrics" | "queue"
    property bool showTranslation: true; property bool showRomaji: true
    property Window targetWindow: null
    property bool langPopoverOpen: false
    property int lyricFontSize: 28; property int lastNonZeroVolume: 80
    readonly property bool fullscreenLyricsActive: fullscreenSession.active
    readonly property string displayMode: fullscreenLyricsActive ? "lyrics" : rightMode

    QtObject {
        id: fullscreenSession
        property bool active: false
        property bool returnToOverlay: false
        property int previousVisibility: Window.Windowed
        property bool useFullscreenFade: false
        property real zoom: 1.0
    }

    signal toggleAudioFxRequested()
    signal addToPlaylistRequested(var track)
    signal shareTrackRequested(var track)
    signal closeRequested()
    signal toggleTranslationRequested()
    signal toggleRomajiRequested()
    signal toggleMiniPlayerRequested()
    signal fullscreenLyricsRequested()

    readonly property bool hasCtrl: typeof appController !== "undefined" && appController !== null
    readonly property bool useGlass: typeof renderCapability !== "undefined" && renderCapability !== null && renderCapability.glassEffectsEnabled
    readonly property bool hasTrack: hasCtrl && appController.hasCurrentTrack
    readonly property var track: hasCtrl ? appController.currentTrack : ({})
    readonly property var lyricLinesList: hasCtrl ? appController.lyricLines : []
    readonly property bool hasTranslation: hasLyricField("translation"); readonly property bool hasRomaji: hasLyricField("romaji")
    readonly property bool langAnyActive: (hasTranslation && showTranslation) || (hasRomaji && showRomaji)
    readonly property bool favorited: hasCtrl && appController.currentTrackFavorited
    readonly property bool playing: hasCtrl && appController.isPlaying; readonly property bool buffering: hasCtrl && appController.isBuffering
    readonly property real posMs: hasCtrl ? appController.positionMs : 0; readonly property real durMs: hasCtrl ? Math.max(0, appController.durationMs) : 0
    readonly property int vol: hasCtrl ? appController.volume : 80
    readonly property string playMode: hasCtrl ? (appController.playMode || "repeatAll") : "repeatAll"
    readonly property bool isShuffle: playMode === "shuffle"; readonly property bool isRepeat: playMode === "repeatAll" || playMode === "repeatOne"
    readonly property var queueItems: hasCtrl ? appController.queue : []; readonly property int queueIdx: hasCtrl ? appController.queueIndex : -1
    readonly property string trackCoverUrl: (track.coverImageUrl || "").toString()
    readonly property string trackArtist: (track.singer || track.artist || "").toString(); readonly property string trackAlbum: (track.albumName || "").toString()
    readonly property string trackSubtitle: trackArtist && trackAlbum ? (trackArtist + " — " + trackAlbum) : (trackArtist || trackAlbum || "选择曲目开始播放")
    readonly property string qualityTag: {
        if (!hasTrack) return ""
        if (track.qualityLabel && String(track.qualityLabel).length > 0) return String(track.qualityLabel)
        var qm = track.qualityMap; return qm ? (qm.flac24bit ? "Hi-Res" : (qm.flac ? "无损" : (qm["320k"] ? "HQ" : ""))) : ""
    }
    readonly property string sourceBadgeText: {
        if (!hasTrack || !(track.source || "").length) return qualityTag
        var src = Theme.sourceLabel(track.source); return qualityTag.length > 0 ? (src + " · " + qualityTag) : src
    }
    function hasLyricField(field) {
        var list = root.lyricLinesList; if (!list) return false
        for (var i = 0; i < list.length; ++i) { if (list[i] && list[i][field] && String(list[i][field]).length > 0) return true }
        return false
    }

    property bool scrubbing: false; property real scrubRatio: 0
    readonly property real progressRatio: scrubbing ? scrubRatio : (durMs > 0 ? Math.max(0, Math.min(1, posMs / durMs)) : 0)
    readonly property real displayPosMs: scrubbing ? Math.round(scrubRatio * durMs) : posMs
    property bool volDragging: false; property real volDragRatio: 0.8
    readonly property real volumeRatio: volDragging ? volDragRatio : Math.max(0, Math.min(1, vol / 100))

    function enterFullscreenLyrics() {
        if (!targetWindow || fullscreenLyricsActive) return
        fullscreenSession.returnToOverlay = open
        fullscreenSession.previousVisibility = targetWindow.visibility
        fullscreenSession.active = true
        fullscreenSession.zoom = 1.04
        langPopoverOpen = false
        targetWindow.showFullScreen()
        open = true
        fullscreenZoomIn.restart()
        refocusLyrics()
    }

    function endFullscreenSession(restoreWindow) {
        fullscreenSession.active = false
        fullscreenZoomIn.stop()
        fullscreenSession.zoom = 1.0
        if (!restoreWindow || !targetWindow || targetWindow.visibility !== Window.FullScreen) return
        if (fullscreenSession.previousVisibility === Window.Maximized)
            targetWindow.showMaximized()
        else if (fullscreenSession.previousVisibility !== Window.FullScreen)
            targetWindow.showNormal()
    }

    function exitFullscreenLyrics(restoreWindow = true) {
        if (!fullscreenLyricsActive) return
        langPopoverOpen = false
        if (fullscreenSession.returnToOverlay)
            endFullscreenSession(restoreWindow)
        else
            open = false
    }

    function refocusLyrics() {
        Qt.callLater(function() {
            if (root.open && root.displayMode === "lyrics") lyricsView.scrollToActiveLine(false, 0)
        })
    }

    Connections {
        target: root.targetWindow
        function onVisibilityChanged() {
            if (root.fullscreenLyricsActive && root.targetWindow.visibility !== Window.FullScreen)
                root.exitFullscreenLyrics(false)
        }
    }

    NumberAnimation {
        id: fullscreenZoomIn
        target: fullscreenSession; property: "zoom"; to: 1.0
        duration: Motion.dur(460); easing.type: Motion.curveFluid
    }

    // Fullscreen fade follows the prototype timing. Windowed mode keeps its staggered entrance.
    property real openProgress: 0.0; property real leftProgress: 0.0; property real rightProgress: 0.0; property real chromeProgress: 0.0
    visible: openProgress > 0.004; opacity: openProgress
    enabled: open
    readonly property real leftEntrance: fullscreenSession.useFullscreenFade ? 1.0 : leftProgress
    readonly property real rightEntrance: fullscreenSession.useFullscreenFade ? 1.0 : rightProgress
    readonly property real chromeEntrance: fullscreenSession.useFullscreenFade ? 1.0 : chromeProgress
    ParallelAnimation {
        id: openTransition
        NumberAnimation { target: root; property: "openProgress"; to: root.open ? 1.0 : 0.0; duration: Motion.dur(fullscreenSession.useFullscreenFade ? 400 : (root.open ? 520 : Motion.durSnappySlow)); easing.type: fullscreenSession.useFullscreenFade ? Motion.curveFluid : (root.open ? Motion.curveCinematic : Motion.curveMicro) }
        SequentialAnimation { PauseAnimation { duration: root.open && !fullscreenSession.useFullscreenFade ? Motion.dur(40) : 0 } NumberAnimation { target: root; property: "leftProgress"; to: root.open ? 1.0 : 0.0; duration: fullscreenSession.useFullscreenFade ? 0 : Motion.dur(root.open ? 480 : 220); easing.type: root.open ? Motion.curveFluid : Motion.curveMicro } }
        SequentialAnimation { PauseAnimation { duration: root.open && !fullscreenSession.useFullscreenFade ? Motion.dur(110) : 0 } NumberAnimation { target: root; property: "rightProgress"; to: root.open ? 1.0 : 0.0; duration: fullscreenSession.useFullscreenFade ? 0 : Motion.dur(root.open ? 520 : 200); easing.type: root.open ? Motion.curveFluid : Motion.curveMicro } }
        SequentialAnimation { PauseAnimation { duration: root.open && !fullscreenSession.useFullscreenFade ? Motion.dur(140) : 0 } NumberAnimation { target: root; property: "chromeProgress"; to: root.open ? 1.0 : 0.0; duration: fullscreenSession.useFullscreenFade ? 0 : Motion.dur(root.open ? 320 : 180); easing.type: Motion.curveMicro } }
    }
    onOpenChanged: {
        fullscreenSession.useFullscreenFade = fullscreenLyricsActive
        if (open) {
            refocusLyrics()
        } else {
            langPopoverOpen = false
            trackMenu.close()
            if (fullscreenLyricsActive) endFullscreenSession(true)
        }
        openTransition.restart()
    }
    onDisplayModeChanged: {
        if (displayMode === "lyrics") refocusLyrics()
        else langPopoverOpen = false
    }

    // Dual-buffer A/B ambient backdrop crossfade state
    property bool useSlotA: true; property string slotAUrl: ""; property string slotBUrl: ""; property bool pendingSlotFlip: false
    function syncCoverBackdrop(url) {
        if ((useSlotA && slotAUrl === url) || (!useSlotA && slotBUrl === url)) return
        if (url.length === 0) { pendingSlotFlip = false; slotFlipTimer.stop(); slotAUrl = ""; slotBUrl = ""; return }
        if (slotAUrl.length === 0 && slotBUrl.length === 0) { slotAUrl = url; useSlotA = true; pendingSlotFlip = false; return }
        if (useSlotA) slotBUrl = url; else slotAUrl = url
        pendingSlotFlip = true; slotFlipTimer.restart()
    }
    onTrackChanged: if (trackMenu.visible) trackMenu.close()
    onTrackCoverUrlChanged: syncCoverBackdrop(trackCoverUrl)
    Component.onCompleted: { if (trackCoverUrl.length > 0) slotAUrl = trackCoverUrl; if (open) { openProgress = 1.0; leftProgress = 1.0; rightProgress = 1.0; chromeProgress = 1.0 } }
    Timer { id: slotFlipTimer; interval: 140; repeat: false; onTriggered: if (root.pendingSlotFlip) { root.pendingSlotFlip = false; root.useSlotA = !root.useSlotA } }

    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; hoverEnabled: true; onWheel: (w) => w.accepted = true }
    property real fluidPhase: 0
    NumberAnimation on fluidPhase { from: 0; to: Math.PI * 2; duration: 28000; loops: Animation.Infinite; running: root.visible && root.playing }

    component AmbientCloudSlot: Item {
        id: slot
        property string coverUrl: ""; property bool activeSlot: false
        readonly property bool ready: primaryCloud.status === Image.Ready
        anchors.fill: parent; opacity: activeSlot && coverUrl.length > 0 && ready ? 1.0 : 0.0; visible: opacity > 0.005
        Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durBackdropCrossfade); easing.type: Easing.InOutCubic } }
        onReadyChanged: if (ready && !activeSlot && root.pendingSlotFlip) { slotFlipTimer.stop(); root.pendingSlotFlip = false; root.useSlotA = !root.useSlotA }
        Image {
            id: primaryCloud
            width: Math.round(parent.width * 1.48); height: Math.round(parent.height * 1.48)
            x: Math.round((parent.width - width) * 0.5 + Math.sin(root.fluidPhase) * parent.width * 0.09)
            y: Math.round((parent.height - height) * 0.5 + Math.cos(root.fluidPhase * 0.85) * parent.height * 0.08)
            rotation: Math.sin(root.fluidPhase * 0.5) * 14
            source: slot.coverUrl; fillMode: Image.PreserveAspectCrop; asynchronous: true; smooth: true; mipmap: true; sourceSize: Qt.size(24, 24); opacity: 0.72
        }
        Image {
            width: Math.round(parent.width * 1.56); height: Math.round(parent.height * 1.56)
            x: Math.round((parent.width - width) * 0.5 + Math.cos(root.fluidPhase * 1.15 + 1.4) * parent.width * 0.11)
            y: Math.round((parent.height - height) * 0.5 + Math.sin(root.fluidPhase * 0.9 + 2.1) * parent.height * 0.10)
            rotation: 180 + Math.cos(root.fluidPhase * 0.6) * 18
            source: slot.coverUrl; fillMode: Image.PreserveAspectCrop; asynchronous: true; smooth: true; mipmap: true; sourceSize: Qt.size(18, 18); opacity: 0.44
        }
    }

    component FrostedCircleBtn: Rectangle {
        id: fcb
        property string iconName: ""; property real iconSize: 14; property color iconColor: "#E6FFFFFF"; property bool active: false; property string tooltipText: ""
        signal triggered()
        implicitWidth: 30; implicitHeight: 30; radius: 15; opacity: enabled ? 1.0 : 0.42
        color: active ? "#42FFFFFF" : (fcbBtn.hovered ? "#38FFFFFF" : "#26FFFFFF")
        border { width: 1; color: active ? "#4DFFFFFF" : "#24FFFFFF" }
        Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durMicro) } }
        SpringButton { id: fcbBtn; anchors.fill: parent; opacity: 1.0; variant: "ghost"; horizontalPadding: 0; radius: 15; hoverBgOverride: "transparent"; iconName: fcb.iconName; iconSize: fcb.iconSize; customIconColor: fcb.iconColor; tooltipText: fcb.tooltipText; onClicked: if (fcb.enabled) fcb.triggered() }
    }

    Menu {
        id: trackMenu
        width: 184; padding: 5
        delegate: IrisonicMenuItem {}
        palette.mid: Theme.dark ? "#3DFFFFFF" : "#30000000"
        background: Rectangle { radius: 10; color: Theme.elevatedSurface; border.width: 1; border.color: Theme.cardBorder }

        IrisonicMenuItem {
            text: "添加到歌单…"
            enabled: root.canAddTrackToPlaylist
            onTriggered: root.addToPlaylistRequested(root.track)
        }
        IrisonicMenuItem { text: "分享给亲友"; onTriggered: root.shareTrackRequested(root.track) }
        IrisonicMenuItem {
            text: root.favorited ? "取消收藏" : "收藏歌曲"
            onTriggered: appController.toggleCurrentFavorite()
        }
    }

    component QueueModePill: Rectangle {
        id: qmp
        property string iconName: ""; property string label: ""; property bool active: false
        signal triggered()
        Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.preferredHeight: 32; radius: 16
        color: active ? (qmpMouse.pressed ? "#D6FFFFFF" : (qmpMouse.containsMouse ? "#F5FFFFFF" : "#EBFFFFFF")) : (qmpMouse.pressed ? "#38FFFFFF" : (qmpMouse.containsMouse ? "#33FFFFFF" : "#26FFFFFF"))
        border { width: 1; color: active ? "#45FFFFFF" : "#24FFFFFF" }
        scale: qmpMouse.pressed ? 0.97 : 1.0
        Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durMicro) } }
        Behavior on scale { SpringAnimation { spring: Motion.springMicroK; damping: Motion.springMicroDamp; epsilon: Motion.springMicroEps } }
        RowLayout {
            anchors.centerIn: parent; spacing: 7
            SpringButton { enabled: false; opacity: 1.0; Layout.alignment: Qt.AlignVCenter; implicitWidth: 16; implicitHeight: 16; horizontalPadding: 0; variant: "ghost"; iconName: qmp.iconName; iconSize: 14; customIconColor: qmp.active ? "#1D1D1F" : "#F2FFFFFF" }
            Text { Layout.alignment: Qt.AlignVCenter; text: qmp.label; color: qmp.active ? "#1D1D1F" : "#F2FFFFFF"; font { family: Theme.fontFamily; pixelSize: 12; weight: Font.DemiBold } }
        }
        MouseArea { id: qmpMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: qmp.triggered() }
    }

    component DockCircleBtn: Rectangle {
        id: dcb
        property string iconName: ""; property bool active: false; property string tooltipText: ""
        signal triggered()
        Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 15
        color: active ? (dcbBtn.pressed ? "#D6FFFFFF" : (dcbBtn.hovered ? "#F5FFFFFF" : "#EBFFFFFF")) : (dcbBtn.pressed ? "#30FFFFFF" : (dcbBtn.hovered ? "#22FFFFFF" : "transparent"))
        scale: dcbBtn.pressed ? 0.94 : 1.0
        Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durMicro) } }
        Behavior on scale { SpringAnimation { spring: Motion.springMicroK; damping: Motion.springMicroDamp; epsilon: Motion.springMicroEps } }
        SpringButton {
            id: dcbBtn; anchors.fill: parent; opacity: 1.0; variant: "ghost"; horizontalPadding: 0; radius: 15
            hoverBgOverride: "transparent"; iconName: dcb.iconName; iconSize: 15
            customIconColor: dcb.active ? "#1D1D1F" : "#E6FFFFFF"
            tooltipText: dcb.tooltipText; onClicked: dcb.triggered()
        }
    }

    // Two-Tier Slowly Flowing Cover Ambient Background with A/B Crossfade
    Item {
        id: ambientBackdrop; anchors.fill: parent; clip: true
        Rectangle { anchors.fill: parent; color: Theme.immersiveBg; gradient: Gradient { GradientStop { position: 0.0; color: "#26142A" } GradientStop { position: 0.50; color: "#141324" } GradientStop { position: 1.0; color: "#09090D" } } }
        Item { id: flowingCoverClouds; anchors.fill: parent; AmbientCloudSlot { id: cloudSlotA; coverUrl: root.slotAUrl; activeSlot: root.useSlotA } AmbientCloudSlot { id: cloudSlotB; coverUrl: root.slotBUrl; activeSlot: !root.useSlotA } }
        Loader { anchors.fill: parent; active: root.visible && root.useGlass && (cloudSlotA.ready || cloudSlotB.ready); sourceComponent: MultiEffect { source: flowingCoverClouds; blurEnabled: true; blurMax: 48; blur: 0.85; saturation: 0.35; autoPaddingEnabled: false } }
        Rectangle { anchors.fill: parent; gradient: Gradient { GradientStop { position: 0.0; color: "#5C09090F" } GradientStop { position: 0.50; color: "#700A0A12" } GradientStop { position: 1.0; color: "#A807070B" } } }
    }

    // Window controls and playback actions
    Item {
        id: topBar
        anchors { top: parent.top; left: parent.left; right: parent.right }
        height: 54; z: 10; opacity: root.chromeEntrance
        transform: Translate { y: (1.0 - root.chromeEntrance) * -10 }

        MouseArea {
            anchors.fill: parent; acceptedButtons: Qt.LeftButton
            enabled: !root.fullscreenLyricsActive
            onPressed: if (root.targetWindow) root.targetWindow.startSystemMove()
            onDoubleClicked: { if (!root.targetWindow) return; if (root.targetWindow.visibility === Window.Maximized) root.targetWindow.showNormal(); else root.targetWindow.showMaximized() }
        }

        RowLayout {
            anchors { fill: parent; leftMargin: 18; rightMargin: 18; topMargin: 10; bottomMargin: 6 }
            spacing: 12
            MacTrafficLights {
                visible: !root.fullscreenLyricsActive
                targetWindow: root.targetWindow; darkBackdrop: true; Layout.alignment: Qt.AlignVCenter
            }

            Rectangle {
                implicitWidth: topActionRow.implicitWidth + 8; implicitHeight: 30; radius: 15
                color: "#26FFFFFF"; border { width: 1; color: "#2EFFFFFF" }
                Rectangle { anchors { top: parent.top; topMargin: 1; left: parent.left; right: parent.right; leftMargin: 12; rightMargin: 12 } height: 1; color: "#24FFFFFF" }
                RowLayout {
                    id: topActionRow; anchors.centerIn: parent; spacing: 2
                    SpringButton { iconName: "close"; visible: !root.fullscreenLyricsActive; variant: "ghost"; customIconColor: "#F2FFFFFF"; hoverBgOverride: "#29FFFFFF"; implicitWidth: 28; implicitHeight: 24; radius: 12; horizontalPadding: 0; iconSize: 12; tooltipText: "关闭沉浸播放器"; onClicked: { root.open = false; root.closeRequested() } }
                    SpringButton {
                        visible: root.targetWindow !== null
                        iconName: root.fullscreenLyricsActive ? "restore" : "expandFullscreen"
                        variant: "ghost"; customIconColor: "#F2FFFFFF"; hoverBgOverride: "#29FFFFFF"
                        implicitWidth: 28; implicitHeight: 24; radius: 12; horizontalPadding: 0; iconSize: 14
                        tooltipText: root.fullscreenLyricsActive ? "退出全屏 (Esc)" : "全屏歌词"
                        onClicked: {
                            if (root.fullscreenLyricsActive) root.exitFullscreenLyrics()
                            else root.fullscreenLyricsRequested()
                        }
                    }
                    SpringButton { iconName: "miniPlayer"; variant: "ghost"; customIconColor: "#F2FFFFFF"; hoverBgOverride: "#29FFFFFF"; implicitWidth: 28; implicitHeight: 24; radius: 12; horizontalPadding: 0; iconSize: 14; tooltipText: "迷你播放器"; onClicked: { root.open = false; root.toggleMiniPlayerRequested() } }
                }
            }

            Item { Layout.fillWidth: true }

            FrostedCircleBtn {
                iconName: "equalizer"; iconSize: 14
                active: root.audioFxOpen
                tooltipText: "均衡器"
                onTriggered: root.toggleAudioFxRequested()
            }

            // Compact Volume Capsule (slider left + always-visible white thumb, speaker mute right)
            Rectangle {
                implicitWidth: volRow.implicitWidth + 18; implicitHeight: 30; radius: 15
                color: "#26FFFFFF"; border { width: 1; color: "#2EFFFFFF" }
                Rectangle { anchors { top: parent.top; topMargin: 1; left: parent.left; right: parent.right; leftMargin: 14; rightMargin: 14 } height: 1; color: "#24FFFFFF" }
                RowLayout {
                    id: volRow; spacing: 8
                    anchors { verticalCenter: parent.verticalCenter; left: parent.left; right: parent.right; leftMargin: 12; rightMargin: 6 }
                    Item {
                        id: volBar; Layout.preferredWidth: 92; Layout.preferredHeight: 22
                        readonly property bool active: volMouse.containsMouse || root.volDragging
                        Rectangle {
                            anchors { verticalCenter: parent.verticalCenter; left: parent.left; right: parent.right }
                            height: volBar.active ? 5 : 4; radius: height / 2; color: "#3DFFFFFF"
                            Behavior on height { NumberAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveSnappy } }
                            Rectangle { anchors { left: parent.left; top: parent.top; bottom: parent.bottom } width: parent.width * root.volumeRatio; radius: height / 2; color: "#FFFFFF" }
                        }
                        Rectangle {
                            width: 12; height: 12; radius: 6; color: "#FFFFFF"; anchors.verticalCenter: parent.verticalCenter
                            x: Math.max(0, Math.min(parent.width - width, parent.width * root.volumeRatio - width / 2))
                            scale: root.volDragging ? 1.18 : (volBar.active ? 1.08 : 1.0)
                            Behavior on scale { SpringAnimation { spring: Motion.springMicroK; damping: Motion.springMicroDamp; epsilon: Motion.springMicroEps } }
                        }
                        MouseArea {
                            id: volMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onPressed: (m) => { root.volDragging = true; root.volDragRatio = Math.max(0, Math.min(1, m.x / Math.max(1, width))); if (root.hasCtrl) appController.setVolume(Math.round(root.volDragRatio * 100)) }
                            onPositionChanged: (m) => { if (!root.volDragging) return; root.volDragRatio = Math.max(0, Math.min(1, m.x / Math.max(1, width))); if (root.hasCtrl) appController.setVolume(Math.round(root.volDragRatio * 100)) }
                            onReleased: root.volDragging = false
                        }
                    }
                    SpringButton {
                        iconName: root.vol <= 0 ? "volumeMute" : "volume"; variant: "ghost"; customIconColor: "#F2FFFFFF"; hoverBgOverride: "#29FFFFFF"
                        implicitWidth: 24; implicitHeight: 24; radius: 12; horizontalPadding: 0; iconSize: 14; tooltipText: root.vol <= 0 ? "取消静音" : "静音"
                        onClicked: { if (!root.hasCtrl) return; if (root.vol > 0) { root.lastNonZeroVolume = root.vol; appController.setVolume(0) } else appController.setVolume(Math.max(15, root.lastNonZeroVolume)) }
                    }
                }
            }
        }
    }

    // Main Responsive Full-Bleed Stage (Apple Music Golden Two-Column Proportion)
    Item {
        id: stageContainer
        anchors.fill: parent
        scale: fullscreenSession.useFullscreenFade || root.fullscreenLyricsActive ? fullscreenSession.zoom : 0.965 + 0.035 * root.openProgress
        transform: Translate { y: fullscreenSession.useFullscreenFade ? 0 : (1.0 - root.openProgress) * 32 }

        readonly property bool soloMode: root.displayMode !== "lyrics" && root.displayMode !== "queue"
        readonly property int artSize: soloMode
            ? Math.max(280, Math.min(440, Math.round(root.height * 0.52), Math.round(stageContainer.width * 0.42)))
            : Math.max(270, Math.min(410, Math.round(root.height * 0.475), Math.round(stageContainer.width * 0.315)))
        readonly property int leftX: Math.max(56, Math.round(stageContainer.width * 0.11))
        readonly property int colGap: Math.max(68, Math.round(stageContainer.width * 0.095))
        readonly property int rightX: leftX + artSize + colGap
        readonly property int rightMargin: Math.max(56, Math.round(stageContainer.width * 0.068))
        readonly property int rightWidth: Math.max(260, stageContainer.width - rightX - rightMargin)

        // Left Stage: Breathing Artwork + Dual Shadow + Title + Scrubber + Transport
        ColumnLayout {
            id: leftStage
            width: stageContainer.artSize
            x: stageContainer.soloMode ? Math.round((stageContainer.width - width) * 0.5) : stageContainer.leftX
            anchors { verticalCenter: parent.verticalCenter; verticalCenterOffset: 8 }
            spacing: 0; opacity: root.leftEntrance
            transform: Translate { y: (1.0 - root.leftEntrance) * 24 }
            Behavior on x { NumberAnimation { duration: Motion.dur(Motion.durFluid); easing.type: Motion.curveFluid } }

            Item {
                id: artStage
                Layout.alignment: Qt.AlignHCenter; Layout.preferredWidth: stageContainer.artSize; Layout.preferredHeight: stageContainer.artSize
                scale: root.playing ? Motion.artPlayingScale : Motion.artPausedScale
                Behavior on scale { SpringAnimation { spring: Motion.springArtBreatheK; damping: Motion.springArtBreatheDamp; epsilon: Motion.springFluidEps } }
                Rectangle {
                    anchors { fill: parent; topMargin: 16; bottomMargin: -22; leftMargin: 12; rightMargin: 12 }
                    radius: 22; color: "#000000"; opacity: root.playing ? 0.52 : 0.28; scale: root.playing ? 1.04 : 0.96
                    Behavior on opacity { NumberAnimation { duration: Motion.dur(420); easing.type: Motion.curveFluid } }
                    Behavior on scale   { NumberAnimation { duration: Motion.dur(420); easing.type: Motion.curveFluid } }
                }
                Rectangle {
                    anchors { fill: parent; topMargin: 5; bottomMargin: -8; leftMargin: 3; rightMargin: 3 }
                    radius: 15; color: "#000000"; opacity: root.playing ? 0.42 : 0.24
                    Behavior on opacity { NumberAnimation { duration: Motion.dur(420); easing.type: Motion.curveFluid } }
                }
                CoverImage { anchors.fill: parent; radius: 12; sourceUrl: root.trackCoverUrl; fallbackSeed: root.track.name || "irisonic" }
            }

            Item { Layout.preferredHeight: 18 }

            RowLayout {
                Layout.fillWidth: true; spacing: 10
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 3
                    Text { Layout.fillWidth: true; elide: Text.ElideRight; maximumLineCount: 1; text: root.hasTrack ? (root.track.name || "未知曲目") : "尚未播放音乐"; color: "#FFFFFF"; font { family: Theme.fontFamily; pixelSize: 18; weight: Font.Bold } }
                    Text { Layout.fillWidth: true; elide: Text.ElideRight; maximumLineCount: 1; text: root.trackSubtitle; color: "#ADFFFFFF"; font { family: Theme.fontFamily; pixelSize: 14; weight: Font.Normal } }
                }
                RowLayout {
                    spacing: 8; Layout.alignment: Qt.AlignVCenter
                    FrostedCircleBtn { iconName: root.favorited ? "starFilled" : "star"; iconSize: 14; iconColor: root.favorited ? Theme.accent : "#E6FFFFFF"; enabled: root.hasTrack; tooltipText: root.favorited ? "取消收藏" : "收藏歌曲"; onTriggered: if (root.hasCtrl) appController.toggleCurrentFavorite() }
                    FrostedCircleBtn {
                        id: trackMoreButton
                        iconName: "more"; iconSize: 15
                        enabled: root.hasTrack; active: root.trackMenuOpen
                        tooltipText: "更多歌曲操作"
                        onTriggered: trackMenu.popup(trackMoreButton, trackMoreButton.width - trackMenu.width, trackMoreButton.height + 6)
                    }
                }
            }

            Item { Layout.preferredHeight: 14 }

            ColumnLayout {
                Layout.fillWidth: true; spacing: 5
                Item {
                    id: scrubBar; Layout.fillWidth: true; Layout.preferredHeight: 16
                    readonly property bool scrubActive: scrubMouse.containsMouse || root.scrubbing
                    Rectangle {
                        anchors { verticalCenter: parent.verticalCenter; left: parent.left; right: parent.right }
                        height: scrubBar.scrubActive ? 6 : 4; radius: height / 2; color: "#33FFFFFF"
                        Behavior on height { NumberAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveSnappy } }
                        Rectangle { anchors { left: parent.left; top: parent.top; bottom: parent.bottom } width: parent.width * root.progressRatio; radius: height / 2; color: "#FFFFFF" }
                    }
                    Item {
                        width: 18; height: 18; anchors.verticalCenter: parent.verticalCenter
                        x: Math.max(-4, Math.min(parent.width - 14, parent.width * root.progressRatio - 9))
                        visible: root.hasTrack && scale > 0.04; scale: scrubBar.scrubActive ? (root.scrubbing ? 1.18 : 1.0) : 0.0
                        Behavior on scale { SpringAnimation { spring: Motion.springMicroK; damping: Motion.springMicroDamp; epsilon: Motion.springMicroEps } }
                        Rectangle { anchors.fill: parent; radius: 9; color: "#40FFFFFF" }
                        Rectangle { anchors.centerIn: parent; width: 10; height: 10; radius: 5; color: "#FFFFFF" }
                    }
                    MouseArea {
                        id: scrubMouse; anchors.fill: parent; hoverEnabled: true; enabled: root.hasTrack && root.durMs > 0; cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onPressed: (m) => { root.scrubbing = true; root.scrubRatio = Math.max(0, Math.min(1, m.x / Math.max(1, width))) }
                        onPositionChanged: (m) => { if (root.scrubbing) root.scrubRatio = Math.max(0, Math.min(1, m.x / Math.max(1, width))) }
                        onReleased: { if (root.scrubbing) { root.scrubbing = false; if (root.hasCtrl) appController.seekMs(Math.round(root.scrubRatio * root.durMs)) } }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Text { text: root.hasCtrl ? appController.formatTime(root.displayPosMs) : "00:00"; color: "#8CFFFFFF"; font { family: Theme.fontMono; pixelSize: 11 } }
                    Item { Layout.fillWidth: true }
                    Rectangle { visible: root.sourceBadgeText.length > 0; implicitWidth: badgeLabel.implicitWidth + 12; implicitHeight: 17; radius: 4; color: "#1CFFFFFF"; Text { id: badgeLabel; anchors.centerIn: parent; text: root.sourceBadgeText; color: "#B8FFFFFF"; font { family: Theme.fontFamily; pixelSize: 10; weight: Font.DemiBold } } }
                    Item { Layout.fillWidth: true }
                    Text { text: "-" + (root.hasCtrl ? appController.formatTime(Math.max(0, root.durMs - root.displayPosMs)) : "00:00"); color: "#8CFFFFFF"; font { family: Theme.fontMono; pixelSize: 11 } }
                }
            }

            Item { Layout.preferredHeight: 12 }

            RowLayout {
                Layout.fillWidth: true; spacing: 0
                SpringButton { iconName: "shuffle"; variant: "ghost"; iconSize: 16; active: root.isShuffle; customIconColor: root.isShuffle ? Theme.accent : "#A6FFFFFF"; hoverBgOverride: "#1EFFFFFF"; implicitWidth: 34; implicitHeight: 34; radius: 17; horizontalPadding: 0; tooltipText: root.isShuffle ? "关闭随机播放" : "随机播放"; onClicked: if (root.hasCtrl) appController.toggleShuffle() }
                Item { Layout.fillWidth: true }
                RowLayout {
                    spacing: 14
                    SpringButton { iconName: "prev"; variant: "ghost"; iconSize: 22; customIconColor: "#FFFFFF"; hoverBgOverride: "#1EFFFFFF"; implicitWidth: 40; implicitHeight: 40; radius: 20; horizontalPadding: 0; enabled: root.hasTrack; tooltipText: "上一首"; onClicked: if (root.hasCtrl) appController.previousTrack() }
                    SpringButton { iconName: root.playing ? "pause" : "play"; variant: "ghost"; iconSize: 28; customIconColor: "#FFFFFF"; hoverBgOverride: "#24FFFFFF"; implicitWidth: 46; implicitHeight: 46; radius: 23; horizontalPadding: 0; loading: root.buffering; tooltipText: root.playing ? "暂停" : "播放"; onClicked: if (root.hasCtrl) appController.togglePlayPause() }
                    SpringButton { iconName: "next"; variant: "ghost"; iconSize: 22; customIconColor: "#FFFFFF"; hoverBgOverride: "#1EFFFFFF"; implicitWidth: 40; implicitHeight: 40; radius: 20; horizontalPadding: 0; enabled: root.hasTrack; tooltipText: "下一首"; onClicked: if (root.hasCtrl) appController.nextTrack() }
                }
                Item { Layout.fillWidth: true }
                SpringButton { iconName: root.playMode === "repeatOne" ? "repeatOne" : "repeat"; variant: "ghost"; iconSize: 16; active: root.isRepeat; customIconColor: root.isRepeat ? Theme.accent : "#A6FFFFFF"; hoverBgOverride: "#1EFFFFFF"; implicitWidth: 34; implicitHeight: 34; radius: 17; horizontalPadding: 0; tooltipText: root.playMode === "repeatOne" ? "单曲循环" : (root.isRepeat ? "列表循环" : "开启循环"); onClicked: if (root.hasCtrl) appController.toggleRepeat() }
            }
        }

        // Right Stage: Synced Lyrics / Apple Music Up Next Queue
        Item {
            id: rightStage
            x: stageContainer.rightX; width: stageContainer.rightWidth
            anchors { top: parent.top; bottom: parent.bottom }
            opacity: root.rightEntrance; visible: root.rightEntrance > 0.008 && (lyricsView.opacity > 0.01 || queueView.opacity > 0.01)
            transform: Translate { y: (1.0 - root.rightEntrance) * 32 }

            LyricsView {
                id: lyricsView
                readonly property bool activeView: root.displayMode === "lyrics"
                anchors { fill: parent; topMargin: 42; bottomMargin: 42 }
                opacity: activeView ? 1.0 : 0.0; visible: opacity > 0.01; enabled: activeView
                transform: Translate { x: lyricsView.activeView ? 0 : -18; Behavior on x { NumberAnimation { duration: Motion.dur(Motion.durSnappySlow); easing.type: Motion.curveFluid } } }
                Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveMicro } }
                lyricLines: root.hasCtrl ? appController.lyricLines : []; activeIndex: root.hasCtrl ? appController.activeLyricIndex : -1
                positionMs: root.posMs; isPlaying: root.playing; showTranslation: root.showTranslation; showRomaji: root.showRomaji; fontSize: root.lyricFontSize
                onLineClicked: (timeMs) => { if (root.hasCtrl) appController.seekMs(Math.round(timeMs)) }
            }

            ColumnLayout {
                id: queueView
                readonly property bool activeView: root.displayMode === "queue"
                anchors { fill: parent; topMargin: Math.max(54, Math.round((stageContainer.height - (stageContainer.artSize + 150)) / 2)); bottomMargin: 52 }
                spacing: 12
                opacity: activeView ? 1.0 : 0.0; visible: opacity > 0.01; enabled: activeView
                transform: Translate { x: queueView.activeView ? 0 : 18; Behavior on x { NumberAnimation { duration: Motion.dur(Motion.durSnappySlow); easing.type: Motion.curveFluid } } }
                Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveMicro } }

                RowLayout {
                    Layout.fillWidth: true; spacing: 10
                    QueueModePill { iconName: "shuffle"; label: "随机播放"; active: root.isShuffle; onTriggered: if (root.hasCtrl) appController.toggleShuffle() }
                    QueueModePill { iconName: root.playMode === "repeatOne" ? "repeatOne" : "repeat"; label: root.playMode === "repeatOne" ? "单曲循环" : "列表循环"; active: root.isRepeat; onTriggered: if (root.hasCtrl) appController.toggleRepeat() }
                }

                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 2
                        Text { text: "继续播放"; color: "#FFFFFF"; font { family: Theme.fontFamily; pixelSize: 15; weight: Font.Bold } }
                        Text { text: "队列共 " + root.queueItems.length + " 首"; color: "#8CFFFFFF"; font { family: Theme.fontFamily; pixelSize: 12 } }
                    }
                    Text {
                        text: "清除"; opacity: root.queueItems.length > 0 ? (clearMouse.pressed ? 0.72 : 1.0) : 0.35
                        color: clearMouse.containsMouse ? "#FF7591" : "#FF5272"; font { family: Theme.fontFamily; pixelSize: 12; weight: Font.Medium }
                        Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durMicro) } }
                        MouseArea { id: clearMouse; anchors { fill: parent; margins: -6 } hoverEnabled: true; enabled: root.queueItems.length > 0; cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor; onClicked: if (root.hasCtrl) appController.clearQueue() }
                    }
                }

                Item {
                    Layout.fillWidth: true; Layout.fillHeight: true
                    Text { anchors.centerIn: parent; visible: root.queueItems.length === 0; text: "播放队列为空"; color: "#78FFFFFF"; font { family: Theme.fontFamily; pixelSize: 14; weight: Font.Medium } }
                    ListView {
                        id: queueList
                        anchors.fill: parent; visible: root.queueItems.length > 0; clip: true; spacing: 0; bottomMargin: 16; model: root.queueItems
                        ScrollBar.vertical: IrisonicScrollBar { width: 4; thumbColor: "#75FFFFFF" }
                        delegate: Item {
                            id: qRow
                            required property var modelData; required property int index
                            readonly property bool isActive: index === root.queueIdx; readonly property bool hovered: qMouse.containsMouse || removeBtn.hovered
                            width: queueList.width; height: 43
                            Rectangle { anchors.fill: parent; radius: 7; color: qRow.isActive ? "#22FFFFFF" : (qRow.hovered ? "#12FFFFFF" : "transparent"); Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durMicro) } } }
                            MouseArea { id: qMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (root.hasCtrl) appController.playQueueIndex(qRow.index) }
                            RowLayout {
                                anchors { fill: parent; leftMargin: 6; rightMargin: 6 }
                                spacing: 10
                                CoverImage { Layout.preferredWidth: 34; Layout.preferredHeight: 34; radius: 5; sourceUrl: qRow.modelData.coverImageUrl || ""; fallbackSeed: qRow.modelData.name || "track" }
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 1
                                    Text { Layout.fillWidth: true; elide: Text.ElideRight; text: qRow.modelData.name || "未知曲目"; color: "#FFFFFF"; font { family: Theme.fontFamily; pixelSize: 12; weight: qRow.isActive ? Font.DemiBold : Font.Medium } }
                                    Text { Layout.fillWidth: true; elide: Text.ElideRight; text: qRow.modelData.singer || qRow.modelData.artist || "未知艺人"; color: qRow.isActive ? "#CCFFFFFF" : "#8CFFFFFF"; font { family: Theme.fontFamily; pixelSize: 11 } }
                                }
                                NowPlayingEqualizer { visible: qRow.isActive && !qRow.hovered; active: qRow.isActive; playing: qRow.isActive && root.playing; barColor: "#FFFFFF"; barWidth: 2.5; barSpacing: 2; maxBarHeight: 11 }
                                Text { visible: !qRow.isActive && !qRow.hovered; text: qRow.modelData.interval || (root.hasCtrl && (qRow.modelData.durationMs || 0) > 0 ? appController.formatTime(qRow.modelData.durationMs) : ""); color: "#70FFFFFF"; font { family: Theme.fontMono; pixelSize: 11 } }
                                SpringButton { id: removeBtn; visible: qRow.hovered; iconName: "close"; iconSize: 11; variant: "ghost"; implicitWidth: 26; implicitHeight: 26; radius: 13; horizontalPadding: 0; hoverBgOverride: "#29FFFFFF"; customIconColor: "#D9FFFFFF"; tooltipText: "移出队列"; onClicked: if (root.hasCtrl) appController.removeQueueIndex(qRow.index) }
                            }
                            Rectangle { visible: !qRow.isActive && !qRow.hovered; anchors { left: parent.left; leftMargin: 50; right: parent.right; rightMargin: 6; bottom: parent.bottom } height: 1; color: "#14FFFFFF" }
                        }
                    }
                }
            }
        }
    }

    // Click-outside dismiss barrier + Floating Translation/Pronunciation Menu
    MouseArea { anchors.fill: parent; z: 11; visible: root.langPopoverOpen; acceptedButtons: Qt.AllButtons; onClicked: root.langPopoverOpen = false }
    LyricLangPopover {
        id: immersiveLangPopover; z: 14
        anchors { right: controlDock.right; bottom: controlDock.top; rightMargin: 0; bottomMargin: 10 }
        open: root.langPopoverOpen && root.displayMode === "lyrics"; darkSurface: true
        hasTranslation: root.hasTranslation; hasRomaji: root.hasRomaji; showTranslation: root.showTranslation; showRomaji: root.showRomaji
        onToggleTranslationRequested: root.toggleTranslationRequested()
        onToggleRomajiRequested: root.toggleRomajiRequested()
        onCloseRequested: root.langPopoverOpen = false
    }

    // Apple Music Tahoe Bottom-Right Corner Dock ([文/A circle]  [(歌词 | 队列) glass pill])
    RowLayout {
        id: controlDock
        anchors { right: parent.right; bottom: parent.bottom; rightMargin: 22; bottomMargin: 18 }
        spacing: 8; z: 12; opacity: root.chromeEntrance
        transform: Translate { y: (1.0 - root.chromeEntrance) * 12 }

        Rectangle {
            id: langTriggerCircle
            Layout.preferredWidth: 36; Layout.preferredHeight: 36; Layout.alignment: Qt.AlignVCenter; radius: 18
            visible: root.displayMode === "lyrics"
            opacity: (root.hasTranslation || root.hasRomaji) ? 1.0 : 0.65
            color: root.langAnyActive ? (langCircleMouse.pressed ? "#D6FFFFFF" : (langCircleMouse.containsMouse ? "#F5FFFFFF" : "#EBFFFFFF")) : (root.langPopoverOpen ? "#3DFFFFFF" : (langCircleMouse.containsMouse ? "#33FFFFFF" : "#24FFFFFF"))
            border { width: 1; color: root.langAnyActive ? "#47FFFFFF" : "#2EFFFFFF" }
            scale: langCircleMouse.pressed ? 0.92 : 1.0
            Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durMicro) } }
            Behavior on scale { SpringAnimation { spring: Motion.springMicroK; damping: Motion.springMicroDamp; epsilon: Motion.springMicroEps } }
            SpringButton { anchors.centerIn: parent; enabled: false; opacity: 1.0; implicitWidth: 18; implicitHeight: 18; horizontalPadding: 0; variant: "ghost"; iconName: "translateLyrics"; iconSize: 16; customIconColor: root.langAnyActive ? "#1D1D1F" : "#E6FFFFFF" }
            MouseArea { id: langCircleMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.langPopoverOpen = !root.langPopoverOpen }
            ToolTip {
                id: langToolTip
                visible: langTriggerCircle.visible && langCircleMouse.containsMouse && !root.langPopoverOpen
                delay: 420
                text: "翻译与发音"
                padding: 6
                horizontalPadding: 10
                contentItem: Text {
                    text: langToolTip.text
                    color: Theme.labelPrimary
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                }
                background: Rectangle {
                    radius: 8
                    color: Theme.elevatedSurface
                    border.width: 1
                    border.color: Theme.cardBorder
                }
            }
        }

        Rectangle {
            visible: !root.fullscreenLyricsActive
            implicitWidth: modePillRow.implicitWidth + 6; implicitHeight: 36; radius: 18
            color: "#24FFFFFF"
            border { width: 1; color: "#2EFFFFFF" }
            RowLayout {
                id: modePillRow; anchors.centerIn: parent; spacing: 2
                DockCircleBtn {
                    iconName: "lyrics"; active: root.rightMode === "lyrics"
                    tooltipText: root.rightMode === "lyrics" ? "隐藏歌词" : "显示歌词"
                    onTriggered: root.rightMode = (root.rightMode === "lyrics" ? "solo" : "lyrics")
                }
                DockCircleBtn {
                    iconName: "queue"; active: root.rightMode === "queue"
                    tooltipText: root.rightMode === "queue" ? "隐藏队列" : "继续播放"
                    onTriggered: root.rightMode = (root.rightMode === "queue" ? "solo" : "queue")
                }
            }
        }
    }
}
