import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Irisonic

Item {
    id: root

    property Item blurSource: null
    property real layoutEpoch: 0
    property bool rightPanelOpen: false
    property string rightPanelTab: "lyrics"
    property bool audioFxOpen: false
    property bool miniPlayerOpen: false
    property bool desktopLyricsOpen: false
    property bool volumePopoverOpen: false

    signal openImmersiveRequested()
    signal toggleRightPanelRequested(string tab)
    signal toggleAudioFxRequested()
    signal toggleMiniPlayerRequested()
    signal toggleDesktopLyricsRequested()

    height: Theme.playbackBarHeight

    readonly property bool hasCtrl: typeof appController !== "undefined" && appController !== null
    readonly property bool hasFx: typeof audioFxController !== "undefined" && audioFxController !== null
    readonly property bool hasTrack: hasCtrl && appController.hasCurrentTrack
    readonly property var track: hasCtrl ? appController.currentTrack : ({})
    readonly property bool playing: hasCtrl && appController.isPlaying
    readonly property bool buffering: hasCtrl && appController.isBuffering
    readonly property bool isFav: hasCtrl && appController.currentTrackFavorited
    readonly property string playMode: hasCtrl ? (appController.playMode || "repeatAll") : "repeatAll"
    readonly property bool shuffleOn: playMode === "shuffle"
    readonly property bool repeatOn: playMode === "repeatAll" || playMode === "repeatOne"
    readonly property real posMs: hasCtrl ? appController.positionMs : 0
    readonly property real durMs: hasCtrl ? Math.max(0, appController.durationMs) : 0
    readonly property int vol: hasCtrl ? appController.volume : 80
    readonly property string trackSwapKey: hasTrack ? (String(track.id || "") + ":" + String(track.name || "")) : ""
    readonly property string subtitleText: {
        if (!hasTrack) return "选择一首歌曲开始播放"
        var artist = track.artist || track.singer || ""
        var album = track.album || ""
        if (artist.length > 0 && album.length > 0) return artist + " — " + album
        return artist.length > 0 ? artist : album
    }

    property bool scrubbing: false
    property real scrubRatio: 0
    property int preMuteVolume: 80
    property bool favPopArmed: false

    readonly property real progressRatio: scrubbing ? scrubRatio : (durMs > 0 ? Math.max(0, Math.min(1, posMs / durMs)) : 0)
    readonly property string timeDisplay: (hasCtrl && hasTrack)
        ? (appController.formatTime(scrubbing ? Math.round(scrubRatio * durMs) : posMs) + " / " + appController.formatTime(durMs)) : ""
    readonly property bool centerHovered: coverMouse.containsMouse || trackInfoMouse.containsMouse || seekMouse.containsMouse || favBtn.hovered
    readonly property bool showScrubTime: root.hasTrack && (seekTrack.activeHover || root.scrubbing)

    function stepVolume(deltaY) { if (root.hasCtrl) appController.setVolume(Math.max(0, Math.min(100, root.vol + (deltaY > 0 ? 5 : -5)))) }
    function toggleMute() {
        if (!root.hasCtrl) return
        if (root.vol > 0) { root.preMuteVolume = root.vol; appController.setVolume(0) }
        else appController.setVolume(Math.max(20, root.preMuteVolume))
    }

    onTrackSwapKeyChanged: { favPopArmed = false; if (trackSwapKey.length > 0) trackSwapAnim.restart() }
    onIsFavChanged: { if (isFav && favPopArmed) favPopAnim.restart(); favPopArmed = false }
    onAudioFxOpenChanged: if (audioFxOpen) volumePopoverOpen = false
    onRightPanelOpenChanged: volumePopoverOpen = false
    onMiniPlayerOpenChanged: if (miniPlayerOpen) volumePopoverOpen = false

    component MorphGlyph: SpringButton {
        property bool activeGlyph: false
        property real hiddenRotation: 0
        anchors.centerIn: parent; enabled: false; variant: "ghost"
        iconSize: 17; customIconColor: Theme.labelPrimary; implicitWidth: 30; implicitHeight: 30; horizontalPadding: 0
        opacity: activeGlyph ? 1.0 : 0.0; scale: activeGlyph ? 1.0 : 0.65; rotation: activeGlyph ? 0 : hiddenRotation
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro } }
        Behavior on rotation { SpringAnimation { spring: Motion.springMicroK; damping: Motion.springMicroDamp; epsilon: Motion.springMicroEps } }
    }

    component GlowThumb: Item {
        property real ratio: 0; property bool activeHover: false; property bool pressedState: false
        property real thumbSize: 9; property real haloSize: 16; property real pressedScale: 1.20
        width: thumbSize; height: thumbSize; anchors.verticalCenter: parent.verticalCenter
        x: Math.max(0, Math.min(parent.width - width, parent.width * ratio - width / 2))
        scale: activeHover ? (pressedState ? pressedScale : 1.0) : 0.0; visible: scale > 0.04
        Behavior on scale { SpringAnimation { spring: Motion.springMicroK; damping: Motion.springMicroDamp; epsilon: Motion.springMicroEps } }
        Rectangle { anchors.centerIn: parent; width: haloSize; height: haloSize; radius: haloSize / 2; color: Theme.accent; opacity: pressedState ? 0.34 : 0.22 }
        Rectangle { anchors.fill: parent; radius: Math.ceil(thumbSize / 2); color: "#FFFFFF"; border.width: 2; border.color: Theme.accent }
    }

    LiquidGlassSurface {
        anchors.fill: parent; variant: "pill"; radius: 23
        blurSource: root.blurSource
        layoutEpoch: root.layoutEpoch + root.x + root.width

        RowLayout {
            anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
            spacing: 6

            // Left: Compact Apple Music Tahoe transport cluster
            RowLayout {
                spacing: 1

                SpringButton {
                    visible: root.width >= 480
                    iconName: "shuffle"; iconSize: 12; variant: "ghost"
                    implicitWidth: 24; implicitHeight: 24; radius: 12; horizontalPadding: 0
                    active: root.shuffleOn; customIconColor: root.shuffleOn ? Theme.accent : Theme.labelSecondary
                    tooltipText: root.shuffleOn ? "关闭随机播放" : "随机播放"
                    onClicked: if (root.hasCtrl) appController.toggleShuffle()
                }

                SpringButton {
                    iconName: "prev"; iconSize: 14; variant: "ghost"
                    implicitWidth: 26; implicitHeight: 26; radius: 13; horizontalPadding: 0
                    enabled: root.hasTrack; customIconColor: Theme.labelPrimary; tooltipText: "上一首"
                    onClicked: if (root.hasCtrl) appController.previousTrack()
                }

                Item {
                    id: playPauseBtn
                    implicitWidth: 30; implicitHeight: 30
                    scale: playPauseMouse.pressed ? Motion.pressScaleButton : (playPauseMouse.containsMouse ? Motion.hoverScaleButton : 1.0)
                    Behavior on scale { SpringAnimation { spring: Motion.springMicroK; damping: Motion.springMicroDamp; epsilon: Motion.springMicroEps } }

                    Rectangle {
                        anchors.fill: parent; radius: 15
                        color: playPauseMouse.containsMouse ? Theme.rowHover : "transparent"
                        Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro } }
                    }

                    MorphGlyph { iconName: "play"; activeGlyph: !root.playing && !root.buffering; hiddenRotation: -22 }
                    MorphGlyph { iconName: "pause"; activeGlyph: root.playing && !root.buffering; hiddenRotation: 22 }

                    SpringButton {
                        anchors.centerIn: parent; enabled: false; variant: "ghost"
                        loading: root.buffering; iconSize: 16; customIconColor: Theme.labelPrimary
                        implicitWidth: 30; implicitHeight: 30; horizontalPadding: 0
                        opacity: root.buffering ? 1.0 : 0.0; visible: opacity > 0.01
                        Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro } }
                    }

                    MouseArea {
                        id: playPauseMouse
                        anchors.fill: parent; z: 5; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: if (root.hasCtrl && !root.buffering) appController.togglePlayPause()
                    }

                    ToolTip {
                        visible: playPauseMouse.containsMouse; delay: 450
                        text: root.playing ? "暂停 (Space)" : "播放 (Space)"
                        padding: 6; leftPadding: 10; rightPadding: 10
                        contentItem: Text { text: root.playing ? "暂停 (Space)" : "播放 (Space)"; color: Theme.labelPrimary; font.family: Theme.fontFamily; font.pixelSize: 12 }
                        background: Rectangle { radius: 8; color: Theme.elevatedSurface; border.width: 1; border.color: Theme.cardBorder }
                    }
                }

                SpringButton {
                    iconName: "next"; iconSize: 14; variant: "ghost"
                    implicitWidth: 26; implicitHeight: 26; radius: 13; horizontalPadding: 0
                    enabled: root.hasTrack; customIconColor: Theme.labelPrimary; tooltipText: "下一首"
                    onClicked: if (root.hasCtrl) appController.nextTrack()
                }

                SpringButton {
                    visible: root.width >= 480
                    iconName: root.playMode === "repeatOne" ? "repeatOne" : "repeat"; iconSize: 12; variant: "ghost"
                    implicitWidth: 24; implicitHeight: 24; radius: 12; horizontalPadding: 0
                    active: root.repeatOn; customIconColor: root.repeatOn ? Theme.accent : Theme.labelSecondary
                    tooltipText: root.playMode === "repeatOne" ? "单曲循环" : (root.playMode === "repeatAll" ? "列表循环" : "开启循环")
                    onClicked: if (root.hasCtrl) appController.toggleRepeat()
                }
            }

            Rectangle { Layout.preferredWidth: 1; Layout.preferredHeight: 20; color: Theme.hairline }

            // Center: Sleek Now Playing island module (32x32 cover + 2-line meta + tucked bottom scrub bar)
            RowLayout {
                Layout.fillWidth: true; Layout.fillHeight: true; spacing: 8

                Item {
                    Layout.preferredWidth: 32; Layout.preferredHeight: 32; Layout.alignment: Qt.AlignVCenter
                    CoverImage {
                        anchors.fill: parent; radius: 6
                        sourceUrl: root.track.coverImageUrl || ""
                        fallbackSeed: root.track.name || "irisonic"
                        overlayIcon: "expand"
                        hoveredOverlay: root.hasTrack && (coverMouse.containsMouse || trackInfoMouse.containsMouse)
                    }
                    MouseArea {
                        id: coverMouse
                        anchors.fill: parent; hoverEnabled: true
                        cursorShape: root.hasTrack ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: { root.volumePopoverOpen = false; if (root.hasTrack) root.openImmersiveRequested() }
                    }
                    IrisonicToolTip {
                        visible: coverMouse.containsMouse && root.hasTrack
                        delay: 350
                        text: "打开沉浸播放视图"
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true; Layout.fillHeight: true
                    Layout.topMargin: 5; Layout.bottomMargin: 4; spacing: 0

                    Item {
                        Layout.fillWidth: true; Layout.fillHeight: true; clip: true

                        MouseArea {
                            id: trackInfoMouse
                            anchors.fill: parent; z: 0; hoverEnabled: true
                            cursorShape: root.hasTrack ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: { root.volumePopoverOpen = false; if (root.hasTrack) root.openImmersiveRequested() }
                        }

                        ColumnLayout {
                            id: trackMetaCol
                            z: 1
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                            spacing: 1
                            transform: Translate { id: trackMetaSlide; y: 0 }

                            ParallelAnimation {
                                id: trackSwapAnim
                                NumberAnimation { target: trackMetaCol; property: "opacity"; from: 0.0; to: 1.0; duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveFluid }
                                NumberAnimation { target: trackMetaSlide; property: "y"; from: 6; to: 0; duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveFluid }
                            }

                            RowLayout {
                                Layout.fillWidth: true; spacing: 4

                                Text {
                                    Layout.fillWidth: true
                                    text: root.hasTrack ? (root.track.name || "未知曲目") : "未播放歌曲"
                                    color: root.hasTrack ? Theme.labelPrimary : Theme.labelSecondary
                                    font { family: Theme.fontFamily; pixelSize: 12; weight: Font.DemiBold }
                                    elide: Text.ElideRight
                                }

                                // Subtle favorite star (visible when favorited or center hovered)
                                Item {
                                    id: favWrap
                                    visible: root.hasTrack
                                    Layout.preferredWidth: 20; Layout.preferredHeight: 16
                                    opacity: (root.isFav || root.centerHovered) ? 1.0 : 0.0
                                    Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro } }
                                    property real popScale: 1.0

                                    Rectangle {
                                        id: favRing
                                        anchors.centerIn: parent; width: 18; height: 18; radius: 9
                                        color: "transparent"; border.width: 1.5; border.color: Theme.accent
                                        opacity: 0.0; scale: 0.5; visible: opacity > 0.01
                                    }

                                    ParallelAnimation {
                                        id: favPopAnim
                                        SequentialAnimation {
                                            NumberAnimation { target: favWrap; property: "popScale"; from: 1.0; to: 1.32; duration: Motion.dur(110); easing.type: Easing.OutQuad }
                                            NumberAnimation { target: favWrap; property: "popScale"; to: 1.0; duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveOvershoot; easing.overshoot: 1.4 }
                                        }
                                        NumberAnimation { target: favRing; property: "scale"; from: 0.5; to: 1.35; duration: Motion.dur(320); easing.type: Motion.curveMicro }
                                        NumberAnimation { target: favRing; property: "opacity"; from: 0.65; to: 0.0; duration: Motion.dur(320); easing.type: Motion.curveMicro }
                                    }

                                    SpringButton {
                                        id: favBtn
                                        anchors.centerIn: parent
                                        enabled: root.hasTrack && (root.isFav || root.centerHovered)
                                        iconName: root.isFav ? "starFilled" : "star"; iconSize: 11; variant: "ghost"
                                        implicitWidth: 20; implicitHeight: 20; radius: 10; horizontalPadding: 0
                                        customIconColor: root.isFav ? Theme.accent : Theme.labelSecondary
                                        tooltipText: root.isFav ? "取消喜爱" : "喜爱这首歌"
                                        transform: Scale { origin.x: 10; origin.y: 10; xScale: favWrap.popScale; yScale: favWrap.popScale }
                                        onClicked: {
                                            if (!root.hasCtrl) return
                                            root.favPopArmed = !root.isFav
                                            appController.toggleCurrentFavorite()
                                        }
                                    }
                                }
                            }

                            Item {
                                Layout.fillWidth: true; Layout.preferredHeight: 13

                                Text {
                                    anchors.fill: parent; text: root.subtitleText; color: Theme.labelSecondary
                                    font { family: Theme.fontFamily; pixelSize: 11 }
                                    elide: Text.ElideRight; opacity: root.showScrubTime ? 0.0 : 1.0
                                    Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro } }
                                }

                                Text {
                                    anchors.fill: parent; text: root.timeDisplay; color: Theme.labelSecondary
                                    font { family: Theme.fontMono; pixelSize: 10; weight: Font.Medium }
                                    elide: Text.ElideRight; opacity: root.showScrubTime ? 1.0 : 0.0
                                    Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro } }
                                }
                            }
                        }
                    }

                    // Sleek bottom-edge interactive scrub bar (3px resting -> 5px hover/scrub)
                    Item {
                        id: seekTrack
                        Layout.fillWidth: true; Layout.preferredHeight: 6
                        opacity: root.hasTrack ? 1.0 : 0.40
                        readonly property bool activeHover: seekMouse.containsMouse || root.scrubbing

                        Rectangle {
                            anchors { verticalCenter: parent.verticalCenter; left: parent.left; right: parent.right }
                            height: seekTrack.activeHover ? 5 : 3; radius: height / 2
                            color: Theme.dark ? "#26FFFFFF" : "#1A000000"
                            Behavior on height { NumberAnimation { duration: Motion.dur(Motion.durMicroSlow); easing.type: Motion.curveSnappy } }

                            Rectangle {
                                anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                                width: Math.max(0, Math.min(parent.width, parent.width * root.progressRatio))
                                radius: height / 2
                                color: seekTrack.activeHover ? Theme.accent : (Theme.dark ? "#D9FFFFFF" : "#991D1D1F")
                                Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro } }
                            }
                        }

                        GlowThumb {
                            ratio: root.progressRatio; activeHover: root.hasTrack && seekTrack.activeHover
                            pressedState: root.scrubbing; thumbSize: 9; haloSize: 16; pressedScale: 1.20
                        }

                        MouseArea {
                            id: seekMouse
                            anchors { fill: parent; topMargin: -4; bottomMargin: -4 }
                            enabled: root.hasTrack && root.durMs > 0
                            hoverEnabled: true; cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            function updateScrub(mx) { root.scrubRatio = Math.max(0, Math.min(1, mx / Math.max(1, width))) }
                            onPressed: (mouse) => { root.scrubbing = true; updateScrub(mouse.x) }
                            onPositionChanged: (mouse) => { if (root.scrubbing) updateScrub(mouse.x) }
                            onReleased: {
                                if (!root.scrubbing) return
                                root.scrubbing = false
                                if (root.hasCtrl) appController.seekMs(Math.round(root.scrubRatio * root.durMs))
                            }
                        }
                    }
                }
            }

            Rectangle { Layout.preferredWidth: 1; Layout.preferredHeight: 20; color: Theme.hairline }

            // Right: Compact utility cluster + click/wheel Volume Popover trigger
            RowLayout {
                spacing: 2

                SpringButton {
                    iconName: "equalizer"; iconSize: 13; variant: "ghost"; implicitWidth: 26; implicitHeight: 26; radius: 13; horizontalPadding: 0
                    active: root.audioFxOpen || (root.hasFx && audioFxController.enabled)
                    customIconColor: active ? Theme.accent : Theme.labelSecondary; tooltipText: "音效调节"
                    onClicked: { root.volumePopoverOpen = false; root.toggleAudioFxRequested() }
                }

                SpringButton {
                    iconName: "lyrics"; iconSize: 13; variant: "ghost"; implicitWidth: 26; implicitHeight: 26; radius: 13; horizontalPadding: 0
                    active: root.rightPanelOpen && root.rightPanelTab === "lyrics"
                    customIconColor: active ? Theme.accent : Theme.labelSecondary; tooltipText: "歌词面板 (Ctrl+L)"
                    onClicked: { root.volumePopoverOpen = false; root.toggleRightPanelRequested("lyrics") }
                }

                SpringButton {
                    text: "词"; fontSize: 12; variant: "ghost"; implicitWidth: 26; implicitHeight: 26; radius: 13; horizontalPadding: 0
                    active: root.desktopLyricsOpen
                    customTextColor: active ? Theme.accent : Theme.labelSecondary; tooltipText: "桌面歌词 (Ctrl+Shift+L)"
                    onClicked: { root.volumePopoverOpen = false; root.toggleDesktopLyricsRequested() }
                }

                SpringButton {
                    iconName: "queue"; iconSize: 13; variant: "ghost"; implicitWidth: 26; implicitHeight: 26; radius: 13; horizontalPadding: 0
                    active: root.rightPanelOpen && root.rightPanelTab === "queue"
                    customIconColor: active ? Theme.accent : Theme.labelSecondary; tooltipText: "继续播放队列"
                    onClicked: { root.volumePopoverOpen = false; root.toggleRightPanelRequested("queue") }
                }

                SpringButton {
                    iconName: "miniPlayer"; iconSize: 13; variant: "ghost"; implicitWidth: 26; implicitHeight: 26; radius: 13; horizontalPadding: 0
                    active: root.miniPlayerOpen
                    customIconColor: active ? Theme.accent : Theme.labelSecondary; tooltipText: "迷你播放器 (Ctrl+M)"
                    onClicked: { root.volumePopoverOpen = false; root.toggleMiniPlayerRequested() }
                }

                Item {
                    id: volBtnWrap
                    Layout.preferredWidth: 26; Layout.preferredHeight: 26

                    SpringButton {
                        anchors.fill: parent
                        iconName: root.vol <= 0 ? "volumeMute" : "volume"; iconSize: 13; variant: "ghost"
                        radius: 13; horizontalPadding: 0; active: root.volumePopoverOpen
                        opacity: root.vol > 0 && root.vol <= 35 ? 0.78 : 1.0
                        customIconColor: root.volumePopoverOpen ? Theme.accent : (root.vol <= 0 ? Theme.labelTertiary : Theme.labelSecondary)
                        tooltipText: root.vol <= 0 ? "静音 · 点击或滚轮调节" : ("音量 " + root.vol + "% · 滚轮可调")
                        onClicked: root.volumePopoverOpen = !root.volumePopoverOpen
                    }
                    WheelHandler { target: null; onWheel: (event) => root.stepVolume(event.angleDelta.y) }
                }
            }
        }
    }

    // Click-outside dismiss barrier for floating volume popover
    MouseArea {
        visible: root.volumePopoverOpen; z: 25
        x: -root.x; y: -root.y; width: root.parent ? root.parent.width : 2000; height: root.parent ? root.parent.height : 2000
        acceptedButtons: Qt.AllButtons; onClicked: root.volumePopoverOpen = false; onWheel: (wheel) => { wheel.accepted = false }
    }

    // Floating Liquid Glass Volume Popover directly above speaker button
    Item {
        id: volumePopover
        z: 30; width: 146; height: 34; x: Math.max(0, root.width - width - 2); y: -44
        property real openProgress: root.volumePopoverOpen ? 1.0 : 0.0
        Behavior on openProgress { NumberAnimation { duration: root.volumePopoverOpen ? Motion.dur(180) : Motion.dur(130); easing.type: root.volumePopoverOpen ? Motion.curveSnappy : Motion.curveMicro } }
        visible: openProgress > 0.01; opacity: openProgress; scale: 0.90 + 0.10 * openProgress; transformOrigin: Item.BottomRight

        LiquidGlassSurface {
            anchors.fill: parent; variant: "elevated"; radius: 17; blurSource: root.blurSource
            layoutEpoch: root.layoutEpoch + root.x + root.width + (root.volumePopoverOpen ? 1 : 0)

            MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: (wheel) => root.stepVolume(wheel.angleDelta.y) }

            RowLayout {
                anchors { fill: parent; leftMargin: 5; rightMargin: 9 }
                spacing: 6

                SpringButton {
                    iconName: root.vol <= 0 ? "volumeMute" : "volume"; iconSize: 12; variant: "ghost"
                    implicitWidth: 24; implicitHeight: 24; radius: 12; horizontalPadding: 0
                    customIconColor: root.vol <= 0 ? Theme.labelTertiary : Theme.labelPrimary
                    tooltipText: root.vol <= 0 ? "取消静音" : "静音"; onClicked: root.toggleMute()
                }

                Item {
                    id: volTrack
                    Layout.fillWidth: true; Layout.preferredHeight: 22
                    readonly property bool volActive: volMouse.containsMouse || volMouse.pressed
                    readonly property real volRatio: Math.max(0, Math.min(1, root.vol / 100.0))

                    Rectangle {
                        anchors { verticalCenter: parent.verticalCenter; left: parent.left; right: parent.right }
                        height: volTrack.volActive ? 5 : 3; radius: height / 2; color: Theme.dark ? "#29FFFFFF" : "#1F000000"
                        Behavior on height { NumberAnimation { duration: Motion.dur(Motion.durMicroSlow); easing.type: Motion.curveSnappy } }
                        Rectangle {
                            anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                            width: parent.width * volTrack.volRatio; radius: height / 2
                            color: volTrack.volActive ? Theme.accent : Theme.labelPrimary
                            Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro } }
                        }
                    }

                    GlowThumb { ratio: volTrack.volRatio; activeHover: volTrack.volActive; pressedState: volMouse.pressed; thumbSize: 9; haloSize: 16; pressedScale: 1.18 }

                    MouseArea {
                        id: volMouse
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        function applyVol(mx) { if (root.hasCtrl) appController.setVolume(Math.round(Math.max(0, Math.min(1, mx / Math.max(1, width))) * 100)) }
                        onPressed: (mouse) => applyVol(mouse.x); onPositionChanged: (mouse) => { if (pressed) applyVol(mouse.x) }
                        onWheel: (wheel) => root.stepVolume(wheel.angleDelta.y)
                    }
                }

                Text {
                    Layout.preferredWidth: 28; horizontalAlignment: Text.AlignRight
                    text: root.vol + "%"; color: Theme.labelSecondary
                    font { family: Theme.fontMono; pixelSize: 10; weight: Font.Medium }
                }
            }
        }
    }
}
