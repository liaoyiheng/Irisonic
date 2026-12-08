import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Window
import Irisonic

Item {
    id: root

    property Window targetWindow: null
    property string activeTab: "lyrics" // "lyrics" | "queue"
    property bool open: false
    property real contentFade: 1.0
    property bool showTranslation: true
    property bool showRomaji: true
    property bool langPopoverOpen: false

    signal tabChangedRequested(string tab)
    signal expandImmersiveRequested(string tab)
    signal closeRequested()
    signal toggleTranslationRequested()
    signal toggleRomajiRequested()

    width: Theme.rightPanelWidth

    readonly property bool hasCtrl: typeof appController !== "undefined" && appController !== null
    readonly property var lyricLines: hasCtrl ? appController.lyricLines : []
    readonly property int activeLyricIndex: hasCtrl ? appController.activeLyricIndex : -1
    readonly property real positionMs: hasCtrl ? appController.positionMs : 0
    readonly property var queueItems: hasCtrl ? appController.queue : []
    readonly property int queueIndex: hasCtrl ? appController.queueIndex : -1
    readonly property bool playing: hasCtrl && appController.isPlaying
    readonly property string playMode: hasCtrl ? (appController.playMode || "repeatAll") : "repeatAll"
    readonly property bool shuffleOn: playMode === "shuffle"
    readonly property bool repeatOn: playMode === "repeatAll" || playMode === "repeatOne"

    readonly property bool hasTranslation: {
        var list = root.lyricLines
        if (!list) return false
        for (var i = 0; i < list.length; ++i) {
            if (list[i] && list[i].translation && String(list[i].translation).length > 0) return true
        }
        return false
    }
    readonly property bool hasRomaji: {
        var list = root.lyricLines
        if (!list) return false
        for (var i = 0; i < list.length; ++i) {
            if (list[i] && list[i].romaji && String(list[i].romaji).length > 0) return true
        }
        return false
    }
    readonly property bool langAnyActive: (hasTranslation && showTranslation) || (hasRomaji && showRomaji)

    onOpenChanged: if (!open) langPopoverOpen = false
    onActiveTabChanged: langPopoverOpen = false

    // Clean Apple Music Tahoe docked right surface (bright airy canvas + 1px left hairline)
    Rectangle {
        anchors.fill: parent
        color: Theme.dark ? "#1B1B1E" : "#FAFAFC"
        Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durThemeCrossfade); easing.type: Motion.curveMicro } }
    }
    Rectangle {
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
        width: 1; color: Theme.hairline; z: 5
    }

    // Invisible 34px top window drag / double-click maximize strip (above backdrop, below interactive buttons, never blocks scroll)
    MouseArea {
        anchors { top: parent.top; left: parent.left; right: parent.right; leftMargin: 1 }
        height: 34; z: 1
        acceptedButtons: Qt.LeftButton
        onPressed: if (root.targetWindow) root.targetWindow.startSystemMove()
        onDoubleClicked: {
            if (!root.targetWindow) return
            if (root.targetWindow.visibility === Window.Maximized) root.targetWindow.showNormal()
            else root.targetWindow.showMaximized()
        }
        onWheel: (wheel) => { wheel.accepted = false }
    }

    Item {
        anchors { fill: parent; leftMargin: 1 }
        z: 2
        opacity: root.contentFade
        clip: true

        // TAB 1: Full-Height Minimal Apple Music Tahoe Synced Lyrics Column
        Item {
            id: lyricsTab
            readonly property bool isTabActive: root.activeTab === "lyrics"
            anchors.fill: parent
            opacity: isTabActive ? 1.0 : 0.0
            visible: opacity > 0.01
            enabled: isTabActive
            Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveMicro } }
            transform: Translate {
                x: lyricsTab.isTabActive ? 0 : -14
                Behavior on x { NumberAnimation { duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveFluid } }
            }

            LyricsView {
                id: dockedLyricsView
                anchors {
                    fill: parent
                    topMargin: 22
                }
                immersiveStyle: false
                compactLayout: true
                lyricLines: root.lyricLines
                activeIndex: root.activeLyricIndex
                positionMs: root.positionMs
                isPlaying: root.playing
                showTranslation: root.showTranslation
                showRomaji: root.showRomaji
                fontSize: 18
                onLineClicked: (ms) => { if (root.hasCtrl) appController.seekMs(ms) }
            }

            // Click-outside dismiss barrier for language popover
            MouseArea {
                anchors.fill: parent
                z: 8
                visible: root.langPopoverOpen
                acceptedButtons: Qt.AllButtons
                onClicked: root.langPopoverOpen = false
            }

            // Apple Music Tahoe floating Translation / Pronunciation Popover
            LyricLangPopover {
                id: dockedLangPopover
                z: 10
                anchors {
                    right: langTriggerBtn.right
                    bottom: langTriggerBtn.top
                    bottomMargin: 8
                }
                open: root.langPopoverOpen
                darkSurface: Theme.dark
                hasTranslation: root.hasTranslation
                hasRomaji: root.hasRomaji
                showTranslation: root.showTranslation
                showRomaji: root.showRomaji
                onToggleTranslationRequested: root.toggleTranslationRequested()
                onToggleRomajiRequested: root.toggleRomajiRequested()
                onCloseRequested: root.langPopoverOpen = false
            }

            // Bottom-Right Floating Translation/Pronunciation Circle Button (matches Apple Music Tahoe)
            Rectangle {
                id: langTriggerBtn
                z: 9
                visible: root.lyricLines && root.lyricLines.length > 0
                anchors {
                    right: parent.right
                    bottom: parent.bottom
                    rightMargin: 12
                    bottomMargin: 12
                }
                width: 28
                height: 28
                radius: 14
                color: root.langPopoverOpen
                    ? (Theme.dark ? "#38FFFFFF" : "#1F000000")
                    : (root.langAnyActive
                        ? (Theme.dark ? "#29FFFFFF" : "#14000000")
                        : (langBtnMouse.containsMouse ? Theme.rowHover : (Theme.dark ? "#1AFFFFFF" : "#0D000000")))
                border.width: 1
                border.color: root.langAnyActive ? (Theme.dark ? "#33FFFFFF" : "#1F000000") : Theme.hairline
                scale: langBtnMouse.pressed ? 0.90 : 1.0
                Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durMicro) } }
                Behavior on scale { SpringAnimation { spring: Motion.springMicroK; damping: Motion.springMicroDamp; epsilon: Motion.springMicroEps } }

                SpringButton {
                    anchors.centerIn: parent
                    enabled: false
                    opacity: 1.0
                    implicitWidth: 18
                    implicitHeight: 18
                    horizontalPadding: 0
                    variant: "ghost"
                    iconName: "translateLyrics"
                    iconSize: 14
                    customIconColor: root.langAnyActive ? Theme.labelPrimary : Theme.labelSecondary
                }

                MouseArea {
                    id: langBtnMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.langPopoverOpen = !root.langPopoverOpen
                }

                IrisonicToolTip {
                    visible: langBtnMouse.containsMouse && !root.langPopoverOpen
                    delay: 420
                    text: "翻译与发音"
                }
            }
        }

        // TAB 2: Clean Tahoe Up Next Queue Column
        ColumnLayout {
            id: queueTab
            readonly property bool isTabActive: root.activeTab === "queue"
            anchors.fill: parent
            spacing: 0
            opacity: isTabActive ? 1.0 : 0.0
            visible: opacity > 0.01
            enabled: isTabActive
            Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveMicro } }
            transform: Translate {
                x: queueTab.isTabActive ? 0 : 14
                Behavior on x { NumberAnimation { duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveFluid } }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 38
                Layout.topMargin: 12
                Layout.leftMargin: 14
                Layout.rightMargin: 14
                spacing: 3

                Text {
                    text: "继续播放"
                    color: Theme.labelPrimary
                    font {
                        family: Theme.fontFamily
                        pixelSize: 14
                        weight: Font.Bold
                    }
                }

                Text {
                    visible: root.queueItems && root.queueItems.length > 0
                    text: root.queueItems.length + " 首"
                    color: Theme.labelTertiary
                    font {
                        family: Theme.fontFamily
                        pixelSize: 11
                        weight: Font.Medium
                    }
                    Layout.leftMargin: 3
                }

                Item { Layout.fillWidth: true }

                SpringButton {
                    iconName: "shuffle"
                    iconSize: 12
                    implicitWidth: 24
                    implicitHeight: 24
                    radius: 12
                    horizontalPadding: 0
                    active: root.shuffleOn
                    customIconColor: root.shuffleOn ? Theme.accent : Theme.labelSecondary
                    tooltipText: "随机播放"
                    onClicked: if (root.hasCtrl) appController.toggleShuffle()
                }

                SpringButton {
                    iconName: root.playMode === "repeatOne" ? "repeatOne" : "repeat"
                    iconSize: 12
                    implicitWidth: 24
                    implicitHeight: 24
                    radius: 12
                    horizontalPadding: 0
                    active: root.repeatOn
                    customIconColor: root.repeatOn ? Theme.accent : Theme.labelSecondary
                    tooltipText: "循环模式"
                    onClicked: if (root.hasCtrl) appController.toggleRepeat()
                }

                SpringButton {
                    text: "清空"
                    fontSize: 11
                    fontWeight: Font.Medium
                    horizontalPadding: 6
                    implicitHeight: 24
                    radius: 6
                    enabled: root.queueItems && root.queueItems.length > 0
                    customTextColor: hovered ? Theme.danger : Theme.labelSecondary
                    onClicked: if (root.hasCtrl) appController.clearQueue()
                }
            }

            Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: Theme.hairline }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                ColumnLayout {
                    anchors.centerIn: parent
                    width: parent.width - 32
                    visible: !root.queueItems || root.queueItems.length === 0
                    spacing: 6

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "播放队列为空"
                        color: Theme.labelSecondary
                        font {
                            family: Theme.fontFamily
                            pixelSize: 13
                            weight: Font.DemiBold
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        text: "点击曲库或搜索结果中的歌曲开始播放"
                        color: Theme.labelTertiary
                        font {
                            family: Theme.fontFamily
                            pixelSize: 11
                        }
                    }
                }

                ListView {
                    id: queueListView
                    anchors.fill: parent
                    visible: root.queueItems && root.queueItems.length > 0
                    clip: true
                    topMargin: 6
                    bottomMargin: 24
                    spacing: 2
                    boundsBehavior: Flickable.StopAtBounds
                    model: root.queueItems

                    ScrollBar.vertical: IrisonicScrollBar { width: 4 }

                    delegate: Item {
                        id: queueRow
                        required property var modelData
                        required property int index
                        readonly property bool isCurrent: index === root.queueIndex
                        readonly property bool hovered: queueRowHover.hovered

                        width: queueListView.width
                        height: 44
                        scale: queueRowMouse.pressed ? Motion.pressScaleRow : 1.0
                        Behavior on scale { SpringAnimation { spring: Motion.springMicroK; damping: Motion.springMicroDamp; epsilon: Motion.springMicroEps } }

                        Rectangle {
                            anchors {
                                fill: parent
                                leftMargin: 6
                                rightMargin: 6
                            }
                            radius: 8
                            color: queueRow.isCurrent ? Theme.rowSelected : (queueRow.hovered ? Theme.rowHover : "transparent")
                            Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro } }
                        }

                        HoverHandler { id: queueRowHover }

                        MouseArea {
                            id: queueRowMouse
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: if (root.hasCtrl) appController.playQueueIndex(queueRow.index)
                        }

                        RowLayout {
                            anchors {
                                fill: parent
                                leftMargin: 12
                                rightMargin: 10
                            }
                            spacing: 8

                            CoverImage {
                                Layout.preferredWidth: 34
                                Layout.preferredHeight: 34
                                radius: 6
                                sourceUrl: queueRow.modelData.coverImageUrl || ""
                                fallbackSeed: queueRow.modelData.name || "track"
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                Text {
                                    Layout.fillWidth: true
                                    text: queueRow.modelData.name || "未知曲目"
                                    color: queueRow.isCurrent ? Theme.accent : Theme.labelPrimary
                                    font {
                                        family: Theme.fontFamily
                                        pixelSize: 12
                                        weight: queueRow.isCurrent ? Font.DemiBold : Font.Medium
                                    }
                                    elide: Text.ElideRight
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: queueRow.modelData.artist || queueRow.modelData.singer || "未知艺人"
                                    color: Theme.labelSecondary
                                    font {
                                        family: Theme.fontFamily
                                        pixelSize: 11
                                    }
                                    elide: Text.ElideRight
                                }
                            }

                            NowPlayingEqualizer {
                                visible: queueRow.isCurrent && !queueRow.hovered
                                active: queueRow.isCurrent
                                playing: queueRow.isCurrent && root.playing
                                barColor: Theme.accent
                                barWidth: 2.5
                                barSpacing: 2
                                maxBarHeight: 11
                            }

                            Text {
                                visible: !queueRow.isCurrent && !queueRow.hovered
                                text: queueRow.modelData.interval || (queueRow.modelData.durationMs > 0 && root.hasCtrl ? appController.formatTime(queueRow.modelData.durationMs) : "")
                                color: Theme.labelTertiary
                                font {
                                    family: Theme.fontMono
                                    pixelSize: 10
                                }
                            }

                            Repeater {
                                model: [-1, 1]
                                delegate: SpringButton {
                                    required property int modelData
                                    readonly property int targetIndex: queueRow.index + modelData
                                    visible: queueRow.hovered
                                    readonly property bool canMove: root.hasCtrl && targetIndex >= 0 && targetIndex < root.queueItems.length
                                    opacity: canMove ? 1.0 : 0.42
                                    iconName: modelData < 0 ? "expand" : "chevronDown"
                                    iconSize: 12
                                    variant: "circle"
                                    implicitWidth: 22
                                    implicitHeight: 22
                                    horizontalPadding: 0
                                    customIconColor: Theme.labelSecondary
                                    tooltipText: modelData < 0 ? "上移" : "下移"
                                    onClicked: if (canMove) appController.moveQueueIndex(queueRow.index, modelData)
                                }
                            }

                            SpringButton {
                                visible: queueRow.hovered
                                iconName: "close"
                                iconSize: 10
                                variant: "circle"
                                implicitWidth: 22
                                implicitHeight: 22
                                horizontalPadding: 0
                                customIconColor: Theme.labelSecondary
                                tooltipText: "从队列移除"
                                onClicked: if (root.hasCtrl) appController.removeQueueIndex(queueRow.index)
                            }
                        }
                    }
                }
            }
        }
    }
}
