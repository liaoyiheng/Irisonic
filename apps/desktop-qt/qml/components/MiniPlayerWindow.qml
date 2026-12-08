import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Window
import Irisonic

Window {
    id: miniWin

    property bool open: false
    property bool showTranslation: true
    property bool showRomaji: true
    property bool alwaysOnTop: true
    property string viewMode: "queue" // "lyrics" | "queue" | "cover" | "compact"
    readonly property bool compactMode: viewMode === "compact"
    readonly property bool lyricsMode: viewMode === "lyrics"
    readonly property bool queueMode: viewMode === "queue"
    readonly property int compactWidth: 360
    readonly property int compactHeight: 56
    readonly property int resizeDuration: Motion.dur(360)
    readonly property int transportHeight: 80
    readonly property int queueHeight: 192
    readonly property int defaultExpandedWidth: 320
    property int expandedWidth: defaultExpandedWidth
    property bool allowCompactHeight: false
    property bool showHistory: false

    function preferredHeight(mode, stageWidth) {
        return stageWidth + transportHeight + (mode === "queue" ? queueHeight : 0)
    }

    function selectMode(mode) {
        if (viewMode === mode) return
        if (!compactMode && !resizeTransition.running) expandedWidth = width
        if (mode === "compact") allowCompactHeight = true
        closeAllPopovers()
        scrubbing = false
        viewMode = mode
        resizeTransition.restart()
    }

    signal closeRequested()
    signal restoreMainWindowRequested()
    signal fullscreenLyricsRequested()
    signal toggleTranslationRequested()
    signal toggleRomajiRequested()

    transientParent: null
    flags: Qt.Window | Qt.FramelessWindowHint | (alwaysOnTop ? Qt.WindowStaysOnTopHint : 0)
    color: "transparent"
    visible: open
    title: "Irisonic MiniPlayer"
    width: defaultExpandedWidth; height: preferredHeight("queue", defaultExpandedWidth)
    minimumWidth: 288
    minimumHeight: allowCompactHeight ? compactHeight : 340
    maximumWidth: 460
    maximumHeight: 860

    ParallelAnimation {
        id: resizeTransition
        NumberAnimation {
            target: miniWin; property: "width"
            to: miniWin.compactMode ? miniWin.compactWidth : miniWin.expandedWidth
            duration: miniWin.resizeDuration; easing.type: Motion.curveFluid
        }
        NumberAnimation {
            target: miniWin; property: "height"
            to: miniWin.compactMode ? miniWin.compactHeight : miniWin.preferredHeight(miniWin.viewMode, miniWin.expandedWidth)
            duration: miniWin.resizeDuration; easing.type: Motion.curveFluid
        }
        onFinished: miniWin.allowCompactHeight = miniWin.compactMode
    }

    property bool moreMenuOpen: false; property bool volumePopoverOpen: false; property bool langPopoverOpen: false
    property bool scrubbing: false; property real scrubRatio: 0; property int preMuteVolume: 80

    readonly property bool hasCtrl: typeof appController !== "undefined" && appController !== null
    readonly property bool hasTrack: hasCtrl && appController.hasCurrentTrack
    readonly property var track: hasCtrl ? appController.currentTrack : ({})
    readonly property string trackName: hasTrack ? String(track.name || "未在播放") : "未在播放"
    readonly property string trackArtist: hasTrack ? String(track.singer || track.artist || "未知艺人") : "选择曲目开始播放"
    readonly property string coverUrl: hasTrack ? String(track.coverImageUrl || "") : ""
    readonly property bool playing: hasCtrl && appController.isPlaying
    readonly property bool buffering: hasCtrl && appController.isBuffering
    readonly property bool favorited: hasCtrl && appController.currentTrackFavorited
    readonly property real posMs: hasCtrl ? appController.positionMs : 0
    readonly property real durMs: hasCtrl ? Math.max(0, appController.durationMs) : 0
    readonly property int vol: hasCtrl ? appController.volume : 80
    readonly property string playMode: hasCtrl ? (appController.playMode || "repeatAll") : "repeatAll"
    readonly property bool shuffleOn: playMode === "shuffle"
    readonly property bool repeatOn: playMode === "repeatAll" || playMode === "repeatOne"
    readonly property var lyricLines: hasCtrl ? appController.lyricLines : []
    readonly property int activeLyricIndex: hasCtrl ? appController.activeLyricIndex : -1
    readonly property var queueItems: hasCtrl ? appController.queue : []
    readonly property int queueIndex: hasCtrl ? appController.queueIndex : -1
    readonly property var recentTracks: typeof libraryStore !== "undefined" && libraryStore !== null ? libraryStore.recentlyPlayed : []
    readonly property var drawerTracks: showHistory ? recentTracks : queueItems
    readonly property real progressRatio: scrubbing ? scrubRatio : (durMs > 0 ? Math.max(0, Math.min(1, posMs / durMs)) : 0)
    readonly property real displayPosMs: scrubbing ? Math.round(scrubRatio * durMs) : posMs
    readonly property bool anyPopoverOpen: moreMenuOpen || volumePopoverOpen || langPopoverOpen
    readonly property bool hasTranslation: hasLyricField("translation")
    readonly property bool hasRomaji: hasLyricField("romaji")
    readonly property bool langAnyActive: (hasTranslation && showTranslation) || (hasRomaji && showRomaji)

    function hasLyricField(field) {
        var list = miniWin.lyricLines
        if (!list) return false
        for (var i = 0; i < list.length; ++i)
            if (list[i] && list[i][field] && String(list[i][field]).length > 0) return true
        return false
    }
    function closeAllPopovers() { moreMenuOpen = false; volumePopoverOpen = false; langPopoverOpen = false }

    onClosing: (close) => { close.accepted = false; closeAllPopovers(); miniWin.closeRequested() }
    onOpenChanged: { if (!open) closeAllPopovers(); else if (lyricsMode) Qt.callLater(miniLyricsView.scrollToActiveLine, false, 0) }
    onLyricsModeChanged: if (lyricsMode) Qt.callLater(miniLyricsView.scrollToActiveLine, false, 0)
    onAlwaysOnTopChanged: if (open) Qt.callLater(function() { if (miniWin.open) { miniWin.visible = true; miniWin.raise() } })

    Shortcut { sequence: "Escape"; context: Qt.WindowShortcut; onActivated: { if (miniWin.anyPopoverOpen) miniWin.closeAllPopovers(); else miniWin.closeRequested() } }
    Shortcut { sequence: "Space"; context: Qt.WindowShortcut; onActivated: if (miniWin.hasCtrl) appController.togglePlayPause() }

    component GlassCircleBtn: Rectangle {
        id: gBtn
        property string iconName: ""; property real iconSize: 15; property bool activeState: false; property string tooltipText: ""
        signal triggered()
        implicitWidth: 30; implicitHeight: 30; radius: 15
        color: gBtn.activeState ? (Theme.dark ? "#3DFFFFFF" : "#FFFFFFFF")
            : (gBtnInner.hovered ? (Theme.dark ? "#33FFFFFF" : "#FFFFFFFF") : (Theme.dark ? "#22FFFFFF" : "#D9FFFFFF"))
        border.width: 1; border.color: gBtn.activeState ? Theme.accentBorder : (Theme.dark ? "#26FFFFFF" : "#18000000")
        Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro } }
        SpringButton {
            id: gBtnInner; anchors.fill: parent; variant: "ghost"; radius: 15; horizontalPadding: 0
            iconName: gBtn.iconName; iconSize: gBtn.iconSize; hoverBgOverride: "transparent"; tooltipText: gBtn.tooltipText
            customIconColor: gBtn.activeState ? Theme.accent : Theme.labelPrimary; onClicked: gBtn.triggered()
        }
    }

    component MoreMenuRow: Rectangle {
        id: mRow
        property string iconName: ""; property string label: ""; property bool checked: false; property bool danger: false
        signal triggered()
        Layout.fillWidth: true; Layout.preferredHeight: 32; radius: 7
        readonly property bool hovered: mRowMouse.containsMouse
        color: hovered ? (danger ? Theme.danger : Theme.accent) : "transparent"
        Behavior on color { ColorAnimation { duration: Motion.dur(100); easing.type: Motion.curveMicro } }
        RowLayout {
            anchors { fill: parent; leftMargin: 9; rightMargin: 9 } spacing: 8
            SpringButton { enabled: false; opacity: 1.0; implicitWidth: 16; implicitHeight: 16; horizontalPadding: 0; variant: "ghost"; iconName: mRow.iconName; iconSize: 14; customIconColor: mRow.hovered ? "#FFFFFF" : (mRow.danger ? Theme.danger : Theme.labelPrimary) }
            Text { Layout.fillWidth: true; text: mRow.label; elide: Text.ElideRight; color: mRow.hovered ? "#FFFFFF" : (mRow.danger ? Theme.danger : Theme.labelPrimary); font { family: Theme.fontFamily; pixelSize: 13; weight: Font.Medium } }
            SpringButton { visible: mRow.checked; enabled: false; opacity: 1.0; implicitWidth: 14; implicitHeight: 14; horizontalPadding: 0; variant: "ghost"; iconName: "check"; iconSize: 13; customIconColor: mRow.hovered ? "#FFFFFF" : Theme.accent }
        }
        MouseArea { id: mRowMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: mRow.triggered() }
    }

    // All four views share this native window and the playback controller.
    Rectangle {
        id: cardShell
        anchors.fill: parent; radius: miniWin.compactMode ? 16 : 22; clip: true
        Behavior on radius { NumberAnimation { duration: miniWin.resizeDuration; easing.type: Motion.curveFluid } }
        color: Theme.dark ? "#1B1B1F" : "#F5F4F7"
        Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durThemeCrossfade); easing.type: Motion.curveMicro } }

        // Soft diffused album artwork glow (GPU SDF rounded mask prevents square corner bleed)
        Image {
            id: ambientCover
            anchors.fill: parent; source: miniWin.coverUrl; fillMode: Image.PreserveAspectCrop
            asynchronous: true; cache: true; smooth: true; mipmap: true; sourceSize: Qt.size(20, 20)
            opacity: status === Image.Ready && miniWin.coverUrl.length > 0 ? (Theme.dark ? 0.34 : 0.24) : 0.0
            visible: opacity > 0.005
            Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durBackdropCrossfade); easing.type: Easing.InOutCubic } }
            layer.enabled: status === Image.Ready && width > 1 && height > 1; layer.smooth: true
            layer.effect: ShaderEffect {
                property vector2d itemSize: Qt.vector2d(Math.max(1, ambientCover.width), Math.max(1, ambientCover.height))
                property real cornerRadius: cardShell.radius
                fragmentShader: "qrc:/shaders/rounded_image.frag.qsb"
            }
        }

        // Frosted Tahoe glass veil (warm milky glass in light mode, deep smoky glass in dark mode)
        Rectangle {
            anchors.fill: parent; radius: cardShell.radius
            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.dark ? "#C4222227" : "#D4FFFFFF" }
                GradientStop { position: 0.45; color: Theme.dark ? "#CC1B1B20" : "#C9F9F7FA" }
                GradientStop { position: 1.0; color: Theme.dark ? "#E316161A" : "#E8F5F5F8" }
            }
        }

        // Top specular refraction crease
        Rectangle {
            anchors { top: parent.top; topMargin: 1; left: parent.left; right: parent.right; leftMargin: 20; rightMargin: 20 }
            height: 1; z: 2
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.28; color: Theme.dark ? "#3DFFFFFF" : "#D8FFFFFF" }
                GradientStop { position: 0.72; color: Theme.dark ? "#3DFFFFFF" : "#D8FFFFFF" }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }

        GridLayout {
            anchors.fill: parent
            columns: 1; rowSpacing: 0
            enabled: !miniWin.compactMode
            visible: opacity > 0.01
            opacity: miniWin.compactMode ? 0.0 : 1.0
            Behavior on opacity { NumberAnimation { duration: Motion.dur(380); easing.type: Motion.curveFluid } }

            FocusScope {
                id: stageHeader
                parent: stage
                anchors { top: parent.top; left: parent.left; right: parent.right }
                height: 48; z: 2
                opacity: miniWin.lyricsMode || miniWin.queueMode || artwork.revealControls || activeFocus ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durMicro) } }
                Rectangle {
                    anchors.fill: parent; anchors.margins: 6; radius: 12
                    color: Theme.dark ? "#CC1B1B1F" : "#E8F5F4F7"
                    visible: !miniWin.lyricsMode
                }
                MouseArea {
                    anchors.fill: parent; acceptedButtons: Qt.LeftButton
                    onPressed: miniWin.startSystemMove()
                    onDoubleClicked: miniWin.restoreMainWindowRequested()
                }
                RowLayout {
                    anchors { fill: parent; leftMargin: 14; rightMargin: 14 } spacing: 8
                    MacTrafficLights {
                        targetWindow: miniWin; darkBackdrop: Theme.dark; customClose: true; customMaximize: true
                        onCloseClicked: miniWin.restoreMainWindowRequested()
                        onMaximizeClicked: miniWin.restoreMainWindowRequested()
                    }
                    Text {
                        Layout.fillWidth: true
                        text: miniWin.lyricsMode ? "逐字歌词" : ""
                        elide: Text.ElideRight
                        color: Theme.accent
                        font { family: Theme.fontFamily; pixelSize: 12; weight: Font.DemiBold }
                    }
                    GlassCircleBtn {
                        iconName: "minimize"; tooltipText: "切换为紧凑条"
                        onTriggered: miniWin.selectMode("compact")
                    }
                    GlassCircleBtn {
                        iconName: "more"; iconSize: 15; activeState: miniWin.moreMenuOpen; tooltipText: "更多选项"
                        onTriggered: { var next = !miniWin.moreMenuOpen; miniWin.closeAllPopovers(); miniWin.moreMenuOpen = next }
                    }
                    // Lyrics and queue switcher
                    Rectangle {
                        Layout.preferredWidth: 66; Layout.preferredHeight: 30; radius: 15
                        color: Theme.dark ? "#24FFFFFF" : "#DBFFFFFF"; border.width: 1; border.color: Theme.dark ? "#26FFFFFF" : "#18000000"
                        Rectangle {
                            width: 30; height: 26; radius: 13; y: 2; color: Theme.accent
                            x: miniWin.viewMode === "queue" ? 34 : 2
                            opacity: miniWin.lyricsMode || miniWin.queueMode ? 1.0 : 0.0
                            scale: miniWin.lyricsMode || miniWin.queueMode ? 1.0 : 0.72
                            Behavior on x { SpringAnimation { spring: Motion.springSnappyK; damping: Motion.springSnappyDamp; epsilon: 0.2 } }
                            Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro } }
                            Behavior on scale { SpringAnimation { spring: Motion.springMicroK; damping: Motion.springMicroDamp; epsilon: Motion.springMicroEps } }
                        }
                        Row {
                            anchors.fill: parent; anchors.margins: 2; spacing: 2
                            SpringButton {
                                width: 30; height: 26; radius: 13; variant: "ghost"; horizontalPadding: 0; hoverBgOverride: "transparent"
                                iconName: miniWin.lyricsMode ? "chevronLeft" : "lyrics"; iconSize: 14
                                customIconColor: miniWin.lyricsMode ? "#FFFFFF" : Theme.labelPrimary
                                tooltipText: miniWin.lyricsMode ? "返回封面" : "显示歌词"
                                onClicked: miniWin.selectMode(miniWin.lyricsMode ? "cover" : "lyrics")
                            }
                            SpringButton {
                                width: 30; height: 26; radius: 13; variant: "ghost"; horizontalPadding: 0; hoverBgOverride: "transparent"
                                iconName: "queue"; iconSize: 14; customIconColor: miniWin.queueMode ? "#FFFFFF" : Theme.labelPrimary
                                tooltipText: miniWin.queueMode ? "收起队列" : "继续播放队列"
                                onClicked: miniWin.selectMode(miniWin.queueMode ? "cover" : "queue")
                            }
                        }
                    }
                    GlassCircleBtn {
                        iconName: miniWin.vol <= 0 ? "volumeMute" : "volume"; iconSize: 15
                        activeState: miniWin.volumePopoverOpen; tooltipText: "音量 " + miniWin.vol + "%"
                        onTriggered: { var next = !miniWin.volumePopoverOpen; miniWin.closeAllPopovers(); miniWin.volumePopoverOpen = next }
                    }
                }
            }

            ColumnLayout {
                Layout.row: 1; Layout.column: 0
                Layout.fillWidth: true
                Layout.minimumHeight: miniWin.transportHeight; Layout.maximumHeight: miniWin.transportHeight
                Layout.leftMargin: 16; Layout.rightMargin: 16; spacing: 0

                RowLayout {
                    Layout.fillWidth: true; Layout.topMargin: 4; spacing: 8
                    Text { text: miniWin.hasCtrl && miniWin.hasTrack ? appController.formatTime(miniWin.displayPosMs) : "0:00"; color: Theme.labelTertiary; font { family: Theme.fontMono; pixelSize: 10; weight: Font.Medium } }
                    Item {
                        id: progressHit
                        Layout.fillWidth: true; Layout.preferredHeight: 16
                        readonly property bool active: progressMouse.containsMouse || miniWin.scrubbing
                        Rectangle {
                            anchors { verticalCenter: parent.verticalCenter; left: parent.left; right: parent.right }
                            height: progressHit.active ? 6 : 4; radius: height / 2; color: Theme.dark ? "#26FFFFFF" : "#1C000000"
                            Behavior on height { NumberAnimation { duration: Motion.dur(Motion.durMicroSlow); easing.type: Motion.curveSnappy } }
                            Rectangle {
                                anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                                width: parent.width * miniWin.progressRatio; radius: height / 2
                                color: progressHit.active ? Theme.accent : (Theme.dark ? "#CCFFFFFF" : "#7D1D1D1F")
                                Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro } }
                            }
                        }
                        MouseArea {
                            id: progressMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            function ratioFor(mx) { return Math.max(0, Math.min(1, mx / Math.max(1, width))) }
                            onPressed: (mouse) => { if (!miniWin.hasTrack || miniWin.durMs <= 0) return; miniWin.scrubbing = true; miniWin.scrubRatio = ratioFor(mouse.x) }
                            onPositionChanged: (mouse) => { if (miniWin.scrubbing) miniWin.scrubRatio = ratioFor(mouse.x) }
                            onReleased: { if (!miniWin.scrubbing) return; var ms = Math.round(miniWin.scrubRatio * miniWin.durMs); miniWin.scrubbing = false; if (miniWin.hasCtrl) appController.seekMs(ms) }
                            onCanceled: miniWin.scrubbing = false
                        }
                    }
                    Text { text: miniWin.hasCtrl && miniWin.hasTrack ? appController.formatTime(miniWin.durMs) : "0:00"; color: Theme.labelTertiary; font { family: Theme.fontMono; pixelSize: 10; weight: Font.Medium } }
                }

                RowLayout {
                    Layout.fillWidth: true; Layout.preferredHeight: 40; Layout.topMargin: 2; Layout.bottomMargin: 4; spacing: 0
                    SpringButton {
                        iconName: "shuffle"; iconSize: 15; variant: "ghost"; implicitWidth: 32; implicitHeight: 32; radius: 16
                        active: miniWin.shuffleOn; customIconColor: miniWin.shuffleOn ? Theme.accent : Theme.labelSecondary
                        tooltipText: miniWin.shuffleOn ? "关闭随机播放" : "随机播放"; onClicked: if (miniWin.hasCtrl) appController.toggleShuffle()
                    }
                    Item { Layout.fillWidth: true }
                    RowLayout {
                        spacing: 14
                        SpringButton { iconName: "prev"; iconSize: 20; variant: "ghost"; implicitWidth: 36; implicitHeight: 36; radius: 18; customIconColor: Theme.labelPrimary; tooltipText: "上一首"; onClicked: if (miniWin.hasCtrl) appController.previousTrack() }
                        SpringButton { iconName: miniWin.playing ? "pause" : "play"; iconSize: 21; variant: "circle"; implicitWidth: 38; implicitHeight: 38; radius: 19; loading: miniWin.buffering; customIconColor: Theme.labelPrimary; tooltipText: miniWin.playing ? "暂停 (Space)" : "播放 (Space)"; onClicked: if (miniWin.hasCtrl) appController.togglePlayPause() }
                        SpringButton { iconName: "next"; iconSize: 20; variant: "ghost"; implicitWidth: 36; implicitHeight: 36; radius: 18; customIconColor: Theme.labelPrimary; tooltipText: "下一首"; onClicked: if (miniWin.hasCtrl) appController.nextTrack() }
                    }
                    Item { Layout.fillWidth: true }
                    SpringButton {
                        iconName: miniWin.playMode === "repeatOne" ? "repeatOne" : "repeat"; iconSize: 15; variant: "ghost"
                        implicitWidth: 32; implicitHeight: 32; radius: 16; active: miniWin.repeatOn
                        customIconColor: miniWin.repeatOn ? Theme.accent : Theme.labelSecondary
                        tooltipText: miniWin.playMode === "repeatOne" ? "单曲循环" : (miniWin.repeatOn ? "列表循环" : "开启循环")
                        onClicked: if (miniWin.hasCtrl) appController.toggleRepeat()
                    }
                }
            }

            Item {
                id: stage
                Layout.row: 0; Layout.column: 0
                Layout.fillWidth: true; Layout.fillHeight: true
                Layout.minimumHeight: 150; Layout.preferredHeight: miniWin.width
                clip: true

                HoverHandler { id: stageHover }
                Rectangle {
                    anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: stageHeader.height }
                    height: 1; color: Theme.hairline; visible: miniWin.lyricsMode
                }

                Item {
                    anchors { fill: parent; topMargin: stageHeader.height + 1 }
                    readonly property bool activeMode: miniWin.lyricsMode
                    opacity: activeMode ? 1.0 : 0.0; visible: opacity > 0.01; enabled: activeMode
                    Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveMicro } }

                    LyricsView {
                        id: miniLyricsView
                        anchors.fill: parent; immersiveStyle: false; compactLayout: true; fontSize: 19
                        lyricLines: miniWin.lyricLines; activeIndex: miniWin.activeLyricIndex
                        positionMs: miniWin.posMs; isPlaying: miniWin.playing
                        showTranslation: miniWin.showTranslation; showRomaji: miniWin.showRomaji
                        onLineClicked: (ms) => { if (miniWin.hasCtrl) appController.seekMs(ms) }
                    }

                    Rectangle {
                        id: langTriggerBtn
                        z: 10; visible: miniWin.lyricLines && miniWin.lyricLines.length > 0
                        anchors { right: parent.right; bottom: parent.bottom; rightMargin: 14; bottomMargin: 14 }
                        width: 30; height: 28; radius: 8
                        color: miniWin.langPopoverOpen ? (Theme.dark ? "#3DFFFFFF" : "#22000000")
                            : (miniWin.langAnyActive ? (Theme.dark ? "#29FFFFFF" : "#14000000") : (langBtnMouse.containsMouse ? Theme.rowHover : (Theme.dark ? "#1CFFFFFF" : "#0F000000")))
                        border.width: 1; border.color: Theme.dark ? "#2BFFFFFF" : "#1A000000"
                        scale: langBtnMouse.pressed ? 0.90 : 1.0
                        Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durMicro) } }
                        Behavior on scale { SpringAnimation { spring: Motion.springMicroK; damping: Motion.springMicroDamp; epsilon: Motion.springMicroEps } }
                        SpringButton { anchors.centerIn: parent; enabled: false; opacity: 1.0; implicitWidth: 20; implicitHeight: 20; horizontalPadding: 0; variant: "ghost"; iconName: "translateLyrics"; iconSize: 16; customIconColor: miniWin.langAnyActive ? Theme.labelPrimary : Theme.labelSecondary }
                        MouseArea { id: langBtnMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { var next = !miniWin.langPopoverOpen; miniWin.closeAllPopovers(); miniWin.langPopoverOpen = next } }
                        IrisonicToolTip {
                            visible: langBtnMouse.containsMouse && !miniWin.langPopoverOpen
                            delay: 420
                            text: "翻译与发音"
                        }
                    }
                }

                FocusScope {
                    id: artwork
                    anchors.fill: parent
                    opacity: miniWin.lyricsMode ? 0 : 1
                    visible: opacity > 0.01; enabled: !miniWin.lyricsMode
                    Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveMicro } }
                    readonly property bool revealControls: stageHover.hovered || miniWin.anyPopoverOpen || !miniWin.hasTrack

                    MouseArea { anchors.fill: parent; onPressed: miniWin.startSystemMove() }
                    CoverImage {
                        anchors.centerIn: parent
                        width: Math.min(parent.width, parent.height); height: width; radius: cardShell.radius
                        sourceUrl: miniWin.coverUrl; fallbackSeed: miniWin.trackName
                    }
                    Rectangle {
                        anchors.fill: metadata; anchors.margins: -8
                        radius: 12; color: Theme.dark ? "#CC1B1B1F" : "#E8F5F4F7"
                        opacity: metadata.opacity
                    }
                    RowLayout {
                        id: metadata
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 18 }
                        spacing: 8
                        opacity: miniWin.queueMode || artwork.revealControls || artwork.activeFocus ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durMicro) } }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 2
                            Text { Layout.fillWidth: true; text: miniWin.trackName; elide: Text.ElideRight; color: Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: 15; weight: Font.Bold } }
                            Text { Layout.fillWidth: true; text: miniWin.trackArtist; elide: Text.ElideRight; color: Theme.labelSecondary; font { family: Theme.fontFamily; pixelSize: 12; weight: Font.Medium } }
                        }
                        SpringButton {
                            iconName: miniWin.favorited ? "starFilled" : "star"; iconSize: 16; variant: "circle"; implicitWidth: 32; implicitHeight: 32
                            customIconColor: miniWin.favorited ? Theme.accent : Theme.labelSecondary; tooltipText: miniWin.favorited ? "取消收藏" : "收藏歌曲"
                            onClicked: if (miniWin.hasCtrl) appController.toggleCurrentFavorite()
                        }
                    }
                }
            }

            ColumnLayout {
                Layout.row: 2; Layout.column: 0
                Layout.fillWidth: true; Layout.fillHeight: true
                Layout.minimumHeight: 100; Layout.preferredHeight: miniWin.queueHeight; Layout.maximumHeight: miniWin.queueHeight
                visible: miniWin.queueMode
                spacing: 0

                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: Theme.hairline }
                RowLayout {
                    Layout.fillWidth: true; Layout.preferredHeight: 36; Layout.leftMargin: 16; Layout.rightMargin: 16; spacing: 6
                    SpringButton { text: "待播清单"; variant: "ghost"; active: !miniWin.showHistory; onClicked: miniWin.showHistory = false }
                    SpringButton { text: "历史"; variant: "ghost"; active: miniWin.showHistory; onClicked: miniWin.showHistory = true }
                    Item { Layout.fillWidth: true }
                    Text { visible: miniWin.drawerTracks.length > 0; text: miniWin.drawerTracks.length + " 首"; color: Theme.labelTertiary; font { family: Theme.fontFamily; pixelSize: 11; weight: Font.Medium } }
                }
                Item {
                    Layout.fillWidth: true; Layout.fillHeight: true
                    Text { anchors.centerIn: parent; visible: miniWin.drawerTracks.length === 0; text: miniWin.showHistory ? "暂无播放历史" : "播放队列为空"; color: Theme.labelTertiary; font { family: Theme.fontFamily; pixelSize: 13; weight: Font.Medium } }
                    ListView {
                        id: miniQueueList
                        anchors.fill: parent; clip: true; bottomMargin: 12; boundsBehavior: Flickable.StopAtBounds; model: miniWin.drawerTracks
                        ScrollBar.vertical: IrisonicScrollBar { width: 4 }
                        delegate: Item {
                            id: qRow
                            required property var modelData; required property int index
                            readonly property bool isCurrent: !miniWin.showHistory && index === miniWin.queueIndex
                            width: miniQueueList.width; height: 46
                            Rectangle {
                                anchors { fill: parent; leftMargin: 10; rightMargin: 10; topMargin: 1; bottomMargin: 1 } radius: 9
                                color: qRow.isCurrent ? Theme.rowSelected : (qRowMouse.containsMouse ? Theme.rowHover : "transparent")
                                Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durMicro) } }
                            }
                            RowLayout {
                                anchors { fill: parent; leftMargin: 16; rightMargin: 16 } spacing: 10
                                CoverImage { Layout.preferredWidth: 32; Layout.preferredHeight: 32; radius: 6; sourceUrl: qRow.modelData.coverImageUrl || ""; fallbackSeed: qRow.modelData.name || "track" }
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 1
                                    Text { Layout.fillWidth: true; text: qRow.modelData.name || "未知曲目"; elide: Text.ElideRight; color: qRow.isCurrent ? Theme.accent : Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: 12; weight: qRow.isCurrent ? Font.DemiBold : Font.Medium } }
                                    Text { Layout.fillWidth: true; text: qRow.modelData.artist || qRow.modelData.singer || "未知艺人"; elide: Text.ElideRight; color: Theme.labelSecondary; font { family: Theme.fontFamily; pixelSize: 11 } }
                                }
                                NowPlayingEqualizer { visible: qRow.isCurrent; active: qRow.isCurrent; playing: qRow.isCurrent && miniWin.playing; barColor: Theme.accent; barWidth: 2.5; barSpacing: 2; maxBarHeight: 11 }
                            }
                            MouseArea {
                                id: qRowMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (!miniWin.hasCtrl) return
                                    if (miniWin.showHistory) appController.playTrackFromList(miniWin.recentTracks, qRow.index)
                                    else appController.playQueueIndex(qRow.index)
                                }
                            }
                        }
                    }
                }
            }
        }

        Item {
            anchors { top: parent.top; left: parent.left; right: parent.right }
            height: miniWin.compactHeight
            enabled: miniWin.compactMode
            visible: opacity > 0.01
            opacity: miniWin.compactMode ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: Motion.dur(380); easing.type: Motion.curveFluid } }

            MouseArea {
                anchors.fill: parent
                onPressed: miniWin.startSystemMove()
            }
            RowLayout {
                anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                spacing: 8
                GlassCircleBtn { iconName: "close"; iconSize: 12; tooltipText: "返回主窗口"; onTriggered: miniWin.restoreMainWindowRequested() }
                CoverImage {
                    Layout.preferredWidth: 34; Layout.preferredHeight: 34
                    radius: 6; sourceUrl: miniWin.coverUrl; fallbackSeed: miniWin.trackName
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1
                    Text { Layout.fillWidth: true; text: miniWin.trackName; elide: Text.ElideRight; color: Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: 13; weight: Font.DemiBold } }
                    Text { Layout.fillWidth: true; text: miniWin.trackArtist; elide: Text.ElideRight; color: Theme.labelSecondary; font { family: Theme.fontFamily; pixelSize: 11 } }
                }
                SpringButton {
                    variant: "ghost"; iconName: miniWin.playing ? "pause" : "play"; iconSize: 17
                    implicitWidth: 32; implicitHeight: 32; horizontalPadding: 0; radius: 16
                    loading: miniWin.buffering; customIconColor: Theme.accent
                    tooltipText: miniWin.playing ? "暂停 (Space)" : "播放 (Space)"
                    onClicked: if (miniWin.hasCtrl) appController.togglePlayPause()
                }
                GlassCircleBtn { iconName: "expandFullscreen"; tooltipText: "展开专辑封面"; onTriggered: miniWin.selectMode("cover") }
            }
            Rectangle {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 1 }
                height: 2; color: Theme.hairline
                Rectangle { width: parent.width * miniWin.progressRatio; height: parent.height; color: Theme.accent }
            }
        }

        // Click-outside dismiss barrier for floating popovers
        MouseArea { anchors.fill: parent; z: 30; visible: miniWin.anyPopoverOpen; acceptedButtons: Qt.AllButtons; onClicked: miniWin.closeAllPopovers() }

        // Floating [···] More Menu Popover
        Rectangle {
            id: morePopover
            z: 35; anchors { top: parent.top; topMargin: 46; right: parent.right; rightMargin: 56 }
            width: 168; height: moreMenuCol.implicitHeight + 10; radius: 12
            enabled: miniWin.moreMenuOpen
            color: Theme.dark ? "#EB26262A" : "#F7FFFFFF"; border.width: 1; border.color: Theme.dark ? "#2EFFFFFF" : "#1F000000"
            property real p: miniWin.moreMenuOpen ? 1.0 : 0.0
            Behavior on p { NumberAnimation { duration: Motion.dur(150); easing.type: Motion.curveSnappy } }
            visible: p > 0.01; opacity: p; scale: 0.92 + 0.08 * p; transformOrigin: Item.TopRight
            MouseArea { anchors.fill: parent }
            ColumnLayout {
                id: moreMenuCol; anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 5 } spacing: 2
                MoreMenuRow { iconName: "pin"; label: "窗口置顶"; checked: miniWin.alwaysOnTop; onTriggered: { miniWin.alwaysOnTop = !miniWin.alwaysOnTop; miniWin.moreMenuOpen = false } }
                MoreMenuRow { iconName: "expandFullscreen"; label: "全屏歌词"; onTriggered: { miniWin.closeAllPopovers(); miniWin.fullscreenLyricsRequested() } }
                MoreMenuRow { iconName: "maximize"; label: "返回主窗口"; onTriggered: { miniWin.moreMenuOpen = false; miniWin.restoreMainWindowRequested() } }
                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; Layout.leftMargin: 6; Layout.rightMargin: 6; color: Theme.hairline }
                MoreMenuRow { iconName: "close"; label: "隐藏迷你播放器"; danger: true; onTriggered: { miniWin.moreMenuOpen = false; miniWin.closeRequested() } }
            }
        }

        // Floating [🔊] Compact Horizontal Volume Popover
        Rectangle {
            id: volPopover
            z: 35; anchors { top: parent.top; topMargin: 46; right: parent.right; rightMargin: 14 }
            width: 196; height: 42; radius: 14
            color: Theme.dark ? "#EB26262A" : "#F7FFFFFF"; border.width: 1; border.color: Theme.dark ? "#2EFFFFFF" : "#1F000000"
            property real p: miniWin.volumePopoverOpen ? 1.0 : 0.0
            Behavior on p { NumberAnimation { duration: Motion.dur(150); easing.type: Motion.curveSnappy } }
            visible: p > 0.01; opacity: p; scale: 0.92 + 0.08 * p; transformOrigin: Item.TopRight
            MouseArea { anchors.fill: parent }
            RowLayout {
                anchors { fill: parent; leftMargin: 8; rightMargin: 12 } spacing: 8
                SpringButton {
                    iconName: miniWin.vol <= 0 ? "volumeMute" : "volume"; iconSize: 14; variant: "ghost"; implicitWidth: 26; implicitHeight: 26; radius: 13; customIconColor: Theme.labelPrimary
                    onClicked: { if (!miniWin.hasCtrl) return; if (miniWin.vol > 0) { miniWin.preMuteVolume = miniWin.vol; appController.setVolume(0) } else appController.setVolume(Math.max(20, miniWin.preMuteVolume)) }
                }
                Item {
                    id: volSlider; Layout.fillWidth: true; Layout.preferredHeight: 24
                    readonly property real ratio: Math.max(0, Math.min(1, miniWin.vol / 100.0))
                    readonly property bool active: volMouse.containsMouse || volMouse.pressed
                    Rectangle {
                        anchors { verticalCenter: parent.verticalCenter; left: parent.left; right: parent.right }
                        height: volSlider.active ? 6 : 4; radius: height / 2; color: Theme.dark ? "#29FFFFFF" : "#1C000000"
                        Behavior on height { NumberAnimation { duration: Motion.dur(Motion.durMicro) } }
                        Rectangle { anchors { left: parent.left; top: parent.top; bottom: parent.bottom } width: parent.width * volSlider.ratio; radius: height / 2; color: volSlider.active ? Theme.accent : Theme.labelPrimary }
                    }
                    MouseArea {
                        id: volMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        function applyVol(mx) { if (miniWin.hasCtrl) appController.setVolume(Math.round(Math.max(0, Math.min(1, mx / Math.max(1, width))) * 100)) }
                        onPressed: (mouse) => applyVol(mouse.x); onPositionChanged: (mouse) => { if (pressed) applyVol(mouse.x) }
                        onWheel: (wheel) => { if (miniWin.hasCtrl) appController.setVolume(Math.max(0, Math.min(100, miniWin.vol + (wheel.angleDelta.y > 0 ? 5 : -5)))) }
                    }
                }
                Text { text: miniWin.vol + "%"; color: Theme.labelSecondary; font { family: Theme.fontMono; pixelSize: 11; weight: Font.Medium } Layout.preferredWidth: 28; horizontalAlignment: Text.AlignRight }
            }
        }

        // Floating [文/A] Translation / Pronunciation Popover
        LyricLangPopover {
            id: miniLangPopover
            z: 35; anchors { right: parent.right; rightMargin: 14; bottom: parent.bottom; bottomMargin: miniWin.transportHeight + 50 }
            open: miniWin.langPopoverOpen; darkSurface: Theme.dark
            hasTranslation: miniWin.hasTranslation; hasRomaji: miniWin.hasRomaji
            showTranslation: miniWin.showTranslation; showRomaji: miniWin.showRomaji
            onToggleTranslationRequested: miniWin.toggleTranslationRequested()
            onToggleRomajiRequested: miniWin.toggleRomajiRequested()
            onCloseRequested: miniWin.langPopoverOpen = false
        }

        // Crisp 1px outer card border
        Rectangle { anchors.fill: parent; radius: cardShell.radius; z: 50; color: "transparent"; border.width: 1; border.color: Theme.dark ? "#2EFFFFFF" : "#22000000" }

        // 6px frameless edge & corner resize handles
        Item {
            id: resizeHandles; anchors.fill: parent; z: 100; readonly property int e: 6
            visible: !miniWin.compactMode && !resizeTransition.running
            MouseArea { anchors { top: parent.top; left: parent.left; right: parent.right; leftMargin: resizeHandles.e; rightMargin: resizeHandles.e } height: resizeHandles.e; cursorShape: Qt.SizeVerCursor; onPressed: miniWin.startSystemResize(Qt.TopEdge) }
            MouseArea { anchors { bottom: parent.bottom; left: parent.left; right: parent.right; leftMargin: resizeHandles.e; rightMargin: resizeHandles.e } height: resizeHandles.e; cursorShape: Qt.SizeVerCursor; onPressed: miniWin.startSystemResize(Qt.BottomEdge) }
            MouseArea { anchors { left: parent.left; top: parent.top; bottom: parent.bottom; topMargin: resizeHandles.e; bottomMargin: resizeHandles.e } width: resizeHandles.e; cursorShape: Qt.SizeHorCursor; onPressed: miniWin.startSystemResize(Qt.LeftEdge) }
            MouseArea { anchors { right: parent.right; top: parent.top; bottom: parent.bottom; topMargin: resizeHandles.e; bottomMargin: resizeHandles.e } width: resizeHandles.e; cursorShape: Qt.SizeHorCursor; onPressed: miniWin.startSystemResize(Qt.RightEdge) }
            MouseArea { anchors { top: parent.top; left: parent.left } width: resizeHandles.e * 2; height: resizeHandles.e * 2; cursorShape: Qt.SizeFDiagCursor; onPressed: miniWin.startSystemResize(Qt.TopEdge | Qt.LeftEdge) }
            MouseArea { anchors { top: parent.top; right: parent.right } width: resizeHandles.e * 2; height: resizeHandles.e * 2; cursorShape: Qt.SizeBDiagCursor; onPressed: miniWin.startSystemResize(Qt.TopEdge | Qt.RightEdge) }
            MouseArea { anchors { bottom: parent.bottom; left: parent.left } width: resizeHandles.e * 2; height: resizeHandles.e * 2; cursorShape: Qt.SizeBDiagCursor; onPressed: miniWin.startSystemResize(Qt.BottomEdge | Qt.LeftEdge) }
            MouseArea { anchors { bottom: parent.bottom; right: parent.right } width: resizeHandles.e * 2; height: resizeHandles.e * 2; cursorShape: Qt.SizeFDiagCursor; onPressed: miniWin.startSystemResize(Qt.BottomEdge | Qt.RightEdge) }
        }
    }
}
