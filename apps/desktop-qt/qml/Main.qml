import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Window
import QtCore
import Irisonic

Window {
    id: mainWindow

    flags: Qt.Window | Qt.FramelessWindowHint
    color: Theme.canvasBg
    Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durThemeCrossfade); easing.type: Motion.curveMicro } }

    minimumWidth: 960; minimumHeight: 640
    width: 1280; height: 820
    visible: true
    title: "Irisonic"

    property string activeRoute: "home"; property int routeOrder: 1; property int routeDirection: 1
    property bool sidebarUserCollapsed: false; property bool rightPanelOpen: false; property string rightPanelTab: "lyrics"
    property bool showTranslation: true; property bool showRomaji: true; property bool audioFxOpen: false; property bool miniPlayerOpen: false
    property real layoutEpoch: 0

    readonly property bool hasCtrl: typeof appController !== "undefined" && appController !== null
    readonly property bool hasLib: typeof libraryStore !== "undefined" && libraryStore !== null
    readonly property bool hasBrowse: typeof browseController !== "undefined" && browseController !== null
    readonly property bool hasCap: typeof renderCapability !== "undefined" && renderCapability !== null
    readonly property bool hasCloud: typeof cloudService !== "undefined" && cloudService !== null
    readonly property bool effectiveSidebarCollapsed: sidebarUserCollapsed || width < 1040
    readonly property bool isMaximized: visibility === Window.Maximized
    readonly property bool isEdgeToEdge: isMaximized || visibility === Window.FullScreen
    readonly property bool trayAvailable: typeof systemTrayAvailable !== "undefined" && systemTrayAvailable
    readonly property bool detailOpen: hasBrowse && browseController.detailOpen
    readonly property bool isLibraryRoute: activeRoute.indexOf("library_") === 0 && activeRoute !== "library_downloads"

    property real rightPanelOffset: rightPanelOpen ? Theme.rightPanelWidth : 0
    Behavior on rightPanelOffset {
        NumberAnimation { duration: Motion.dur(400); easing.type: Easing.BezierSpline; easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1] }
    }
    property real rightPanelFade: rightPanelOpen ? 1 : 0
    Behavior on rightPanelFade { NumberAnimation { duration: Motion.dur(280); easing.type: Easing.InOutQuad } }
    onActiveChanged: {
        if (!active || !hasBrowse || detailOpen) return
        if (activeRoute === "home") browseController.loadHome(false)
        else if (activeRoute === "discover") browseController.loadBrowse()
    }

    readonly property string librarySection: activeRoute === "library_artists" ? "artists"
        : (activeRoute === "library_albums" ? "albums" : (activeRoute === "library_songs" ? "songs" : (activeRoute === "library_playlists" ? "playlists" : "recent")))
    readonly property string activeRouteTitle: {
        switch (activeRoute) {
        case "search": return "搜索"; case "discover": return "新发现"; case "shares": return "亲友分享"
        case "library_recent": return "最近添加"; case "library_artists": return "艺人"
        case "library_albums": return "专辑"; case "library_songs": return "歌曲"
        case "library_playlists": return "所有播放列表"; case "library_downloads": return "已下载"
        default: return "主页"
        }
    }
    function routeIndexOf(r) {
        if (r === "search") return 0; if (r === "home") return 1; if (r === "discover") return 2
        if (r === "shares") return 3; if (r.indexOf("library_") === 0) return 4; return 1
    }

    onFrameSwapped: if (hasCap) renderCapability.recordFrameTick()
    onWidthChanged: layoutEpoch += 1
    onHeightChanged: layoutEpoch += 1

    Component.onCompleted: if (hasCtrl) Theme.dark = appController.darkMode
    Binding { target: Theme; property: "dark"; value: mainWindow.hasCtrl ? appController.darkMode : true }

    Settings {
        id: closePreferences
        category: "Window"
        property int closeAction: 0 // 0: ask, 1: tray, 2: quit
    }

    property bool restoreMaximizedFromTray: false
    property bool hiddenInTray: false

    onClosing: event => {
        event.accepted = false
        if (closePreferences.closeAction === 2 || (closePreferences.closeAction === 1 && trayAvailable))
            Qt.callLater(applyCloseAction, closePreferences.closeAction)
        else if (!closeWindowPopup.visible) {
            rememberCloseAction.checked = false
            closeWindowPopup.open()
        }
    }

    function saveCloseAction(action) {
        closePreferences.closeAction = action
        closePreferences.setValue("closeAction", action)
        closePreferences.sync()
    }

    function applyCloseAction(action) {
        if (action === 2) {
            Qt.exit(0)
            return
        }
        if (action !== 1 || !trayAvailable || hiddenInTray) return
        restoreMaximizedFromTray = isMaximized
        hiddenInTray = true
        hide()
    }

    function restoreFromTray() {
        if (hiddenInTray) {
            hiddenInTray = false
            if (restoreMaximizedFromTray) showMaximized()
            else showNormal()
        } else if (!visible || visibility === Window.Minimized) {
            showNormal()
        }
        raise()
        requestActivate()
    }

    function isTextInputFocused() {
        var item = mainWindow.activeFocusItem
        return !!item && item.hasOwnProperty("cursorPosition") && item.hasOwnProperty("text") && !item.readOnly
    }

    function openShareNotification(shareId) {
        restoreFromTray()
        navigateTo("shares", shareId)
    }

    property var routeHistory: ["home"]
    property int routeHistoryIndex: 0

    function navigateTo(routeId, shareId) {
        if (routeId === "sources") {
            settingsPopup.open()
            return
        }
        if (routeId !== activeRoute) {
            routeHistory = routeHistory.slice(0, routeHistoryIndex + 1).concat([routeId])
            routeHistoryIndex = routeHistory.length - 1
        }
        showRoute(routeId, shareId)
    }

    function goBack() {
        if (detailOpen && hasBrowse) browseController.closeDetail()
        else if (routeHistoryIndex > 0) {
            routeHistoryIndex -= 1
            showRoute(routeHistory[routeHistoryIndex])
        }
    }

    function goForward() {
        if (routeHistoryIndex + 1 >= routeHistory.length) return
        routeHistoryIndex += 1
        showRoute(routeHistory[routeHistoryIndex])
    }

    function showRoute(routeId, shareId) {
        if (settingsPopup.visible) settingsPopup.close()
        immersiveOverlay.open = false
        if (hasBrowse && browseController.detailOpen) browseController.closeAllDetails()
        var nextIdx = routeIndexOf(routeId)
        if (nextIdx !== routeOrder) routeDirection = nextIdx > routeOrder ? 1 : -1
        routeOrder = nextIdx
        activeRoute = routeId
        if (routeId === "search") Qt.callLater(function() { searchPage.focusSearchInput() })
        if (routeId === "shares") {
            if (shareId) sharesPage.openAroundShare(shareId)
            else sharesPage.openLatest()
        }
    }

    function toggleRightPanel(tab) {
        if (rightPanelOpen && rightPanelTab === tab) rightPanelOpen = false
        else { rightPanelTab = tab; rightPanelOpen = true }
    }
    function toggleMiniPlayer() {
        if (immersiveOverlay.fullscreenLyricsActive) immersiveOverlay.exitFullscreenLyrics()
        miniPlayerOpen = !miniPlayerOpen
    }
    function toggleFullscreenLyrics() {
        if (immersiveOverlay.fullscreenLyricsActive) immersiveOverlay.exitFullscreenLyrics()
        else {
            miniPlayerOpen = false
            immersiveOverlay.enterFullscreenLyrics()
        }
    }
    function openAddToPlaylistPicker(track) { if (track && hasLib) addToPlaylistPopup.openForTrack(track) }
    function openShareTrack(track) { if (track) shareSheetModal.openForTrack(track) }
    function openSharePlaylist(title, tracks, playlistId) { shareSheetModal.openForPlaylist(title, tracks, playlistId) }

    // Reusable Tahoe modal popup with spring enter/exit transitions
    component ModalPopup: Popup {
        anchors.centerIn: parent; modal: true; focus: true; transformOrigin: Item.Center
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Motion.dur(200); easing.type: Motion.curveMicro }
                NumberAnimation { property: "scale"; from: 0.93; to: 1.0; duration: Motion.dur(260); easing.type: Motion.curveOvershoot; easing.overshoot: 1.1 }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; to: 0.0; duration: Motion.dur(150); easing.type: Easing.InCubic }
                NumberAnimation { property: "scale"; to: 0.96; duration: Motion.dur(150); easing.type: Easing.InCubic }
            }
        }
        Overlay.modal: Rectangle { color: Theme.dark ? "#80000000" : "#40000000" }
        background: Rectangle { radius: 16; color: Theme.elevatedSurface; border.width: 1; border.color: Theme.cardBorder }
    }

    // Reusable Tahoe text field with animated focus ring halo
    component ModalTextField: TextField {
        id: fieldRoot
        property real boxRadius: 10
        color: Theme.labelPrimary; placeholderTextColor: Theme.labelTertiary
        font { family: Theme.fontFamily; pixelSize: 13 }
        leftPadding: 12; rightPadding: 12
        background: Rectangle {
            radius: fieldRoot.boxRadius; color: Theme.inputSurface; border.width: 1
            border.color: fieldRoot.activeFocus ? Theme.accent : Theme.inputBorder
            Behavior on border.color { ColorAnimation { duration: Motion.dur(Motion.durMicro) } }
            Rectangle {
                anchors { fill: parent; margins: -2 }
                radius: fieldRoot.boxRadius + 2
                color: "transparent"; border.width: 2; border.color: Theme.accentSoft
                opacity: fieldRoot.activeFocus ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durMicroSlow); easing.type: Motion.curveMicro } }
            }
        }
    }

    // Global Keyboard Shortcuts
    Shortcut {
        sequence: "Space"; context: Qt.WindowShortcut
        enabled: !closeWindowPopup.visible && !settingsPopup.visible && !mainWindow.audioFxOpen && !immersiveOverlay.trackMenuOpen
            && !mainWindow.isTextInputFocused() && !createPlaylistPopup.opened && !addToPlaylistPopup.opened
            && !accountModal.opened && !syncMergeModal.opened && !shareSheetModal.opened
        onActivated: if (mainWindow.hasCtrl) appController.togglePlayPause()
    }
    Shortcut { sequence: "Ctrl+F"; context: Qt.WindowShortcut; enabled: !settingsPopup.visible; onActivated: mainWindow.navigateTo("search") }
    Shortcut { sequence: "Ctrl+,"; context: Qt.WindowShortcut; enabled: !settingsPopup.visible; onActivated: mainWindow.navigateTo("sources") }
    Shortcut { sequence: "Ctrl+L"; context: Qt.WindowShortcut; enabled: !settingsPopup.visible; onActivated: mainWindow.toggleRightPanel("lyrics") }
    Shortcut { sequence: "Ctrl+M"; context: Qt.WindowShortcut; enabled: !settingsPopup.visible; onActivated: mainWindow.toggleMiniPlayer() }
    Shortcut { sequence: "Ctrl+Shift+L"; context: Qt.WindowShortcut; enabled: !settingsPopup.visible; onActivated: desktopLyrics.open = !desktopLyrics.open }
    Shortcut { sequence: "Ctrl+Shift+F"; context: Qt.WindowShortcut; enabled: !settingsPopup.visible; onActivated: mainWindow.toggleFullscreenLyrics() }
    Shortcut {
        sequence: "Escape"; context: Qt.WindowShortcut
        enabled: !closeWindowPopup.visible && !settingsPopup.visible && !immersiveOverlay.trackMenuOpen && !audioFxPanel.presetMenuOpen
        onActivated: {
            if (shareSheetModal.opened) shareSheetModal.close()
            else if (accountModal.opened) accountModal.close()
            else if (addToPlaylistPopup.opened) addToPlaylistPopup.close()
            else if (createPlaylistPopup.opened) createPlaylistPopup.close()
            else if (mainWindow.audioFxOpen) mainWindow.audioFxOpen = false
            else if (playbackBar.volumePopoverOpen) playbackBar.volumePopoverOpen = false
            else if (immersiveOverlay.fullscreenLyricsActive) immersiveOverlay.exitFullscreenLyrics()
            else if (immersiveOverlay.open) immersiveOverlay.open = false
            else if (mainWindow.detailOpen) browseController.closeDetail()
            else if (mainWindow.hasCtrl && appController.statusBanner.length > 0) appController.clearBanner()
        }
    }

    Timer { id: bannerDismissTimer; repeat: false; onTriggered: if (mainWindow.hasCtrl) appController.clearBanner() }
    Connections {
        target: mainWindow.hasCtrl ? appController : null
        function onStatusBannerChanged() {
            if (appController.statusBanner.length > 0) { bannerDismissTimer.interval = appController.statusIsError ? 7500 : 4500; bannerDismissTimer.restart() }
            else bannerDismissTimer.stop()
        }
    }
    Connections {
        target: mainWindow.hasCloud ? cloudService : null
        function onIncomingShareArrived(item) {
            if (!mainWindow.hasCtrl || !item) return
            var s = item.sender ? String(item.sender.nickname || item.sender.username || "好友") : "好友"
            appController.notifyBanner("收到来自「" + s + "」的分享：" + String(item.title || ""), false)
        }
    }

    // Main Window Shell (radius 0: Win11 DWM provides native hardware rounded corners)
    Rectangle {
        id: windowShell
        anchors.fill: parent; radius: 0; color: Theme.canvasBg; clip: true
        Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durThemeCrossfade); easing.type: Motion.curveMicro } }

        // LAYER 1: Content Backdrop (Sibling blurSource for FloatingPlaybackBar)
        Item {
            id: contentBackdrop
            anchors.fill: parent

            Rectangle {
                anchors.fill: parent; color: Theme.contentBg
                Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durThemeCrossfade); easing.type: Motion.curveMicro } }
            }

            Item {
                id: pageViewport
                anchors { top: parent.top; topMargin: Theme.titleBarHeight; bottom: parent.bottom; left: parent.left; leftMargin: sidebar.width; right: parent.right; rightMargin: mainWindow.rightPanelOffset }
                clip: true

                HomePage {
                    id: homePage
                    readonly property bool shown: !mainWindow.detailOpen && mainWindow.activeRoute === "home"
                    onShownChanged: if (shown && mainWindow.hasBrowse) browseController.loadHome(false)
                    anchors.fill: parent; bottomInset: 96
                    opacity: shown ? 1.0 : 0.0; visible: opacity > 0.01; enabled: shown; scale: mainWindow.detailOpen ? 0.986 : 1.0
                    Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveMicro } }
                    Behavior on scale { NumberAnimation { duration: Motion.dur(340); easing.type: Motion.curveFluid } }
                    transform: Translate { y: homePage.shown ? 0 : (mainWindow.routeDirection * 12); Behavior on y { NumberAnimation { duration: Motion.dur(Motion.durFluid); easing.type: Motion.curveFluid } } }
                    onOpenLibraryRecentRequested: mainWindow.navigateTo("library_recent")
                    onOpenDiscoverRequested: mainWindow.navigateTo("discover")
                    onOpenSearchRequested: (kw) => { mainWindow.navigateTo("search"); searchPage.runSearch(kw) }
                    onAddToPlaylistRequested: (track) => mainWindow.openAddToPlaylistPicker(track)
                }

                DiscoverPage {
                    id: discoverPage
                    readonly property bool shown: !mainWindow.detailOpen && mainWindow.activeRoute === "discover"
                    anchors.fill: parent; bottomInset: 96
                    opacity: shown ? 1.0 : 0.0; visible: opacity > 0.01; enabled: shown; scale: mainWindow.detailOpen ? 0.986 : 1.0
                    Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveMicro } }
                    Behavior on scale { NumberAnimation { duration: Motion.dur(340); easing.type: Motion.curveFluid } }
                    transform: Translate { y: discoverPage.shown ? 0 : (mainWindow.routeDirection * 12); Behavior on y { NumberAnimation { duration: Motion.dur(Motion.durFluid); easing.type: Motion.curveFluid } } }
                    onSearchKeywordRequested: (kw) => { mainWindow.navigateTo("search"); searchPage.runSearch(kw) }
                }

                SearchPage {
                    id: searchPage
                    readonly property bool shown: !mainWindow.detailOpen && mainWindow.activeRoute === "search"
                    anchors.fill: parent; bottomInset: 96
                    opacity: shown ? 1.0 : 0.0; visible: opacity > 0.01; enabled: shown; scale: mainWindow.detailOpen ? 0.986 : 1.0
                    Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveMicro } }
                    Behavior on scale { NumberAnimation { duration: Motion.dur(340); easing.type: Motion.curveFluid } }
                    transform: Translate { y: searchPage.shown ? 0 : (mainWindow.routeDirection * 12); Behavior on y { NumberAnimation { duration: Motion.dur(Motion.durFluid); easing.type: Motion.curveFluid } } }
                    onAddToPlaylistRequested: (track) => mainWindow.openAddToPlaylistPicker(track)
                    onShareTrackRequested: (track) => mainWindow.openShareTrack(track)
                }

                ShareInboxPage {
                    id: sharesPage
                    readonly property bool shown: !mainWindow.detailOpen && mainWindow.activeRoute === "shares"
                    anchors.fill: parent; bottomInset: 96
                    opacity: shown ? 1.0 : 0.0; visible: opacity > 0.01; enabled: shown; scale: mainWindow.detailOpen ? 0.986 : 1.0
                    Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveMicro } }
                    Behavior on scale { NumberAnimation { duration: Motion.dur(340); easing.type: Motion.curveFluid } }
                    transform: Translate { y: sharesPage.shown ? 0 : (mainWindow.routeDirection * 12); Behavior on y { NumberAnimation { duration: Motion.dur(Motion.durFluid); easing.type: Motion.curveFluid } } }
                    onOpenAccountRequested: accountModal.openAccount()
                    onShareCurrentTrackRequested: (track, conversationKey) => shareSheetModal.openForTrack(track, conversationKey)
                }

                LibraryPage {
                    id: libraryPage
                    readonly property bool shown: !mainWindow.detailOpen && mainWindow.isLibraryRoute
                    anchors.fill: parent; section: mainWindow.librarySection; bottomInset: 96
                    opacity: shown ? 1.0 : 0.0; visible: opacity > 0.01; enabled: shown; scale: mainWindow.detailOpen ? 0.986 : 1.0
                    Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveMicro } }
                    Behavior on scale { NumberAnimation { duration: Motion.dur(340); easing.type: Motion.curveFluid } }
                    transform: Translate { y: libraryPage.shown ? 0 : (mainWindow.routeDirection * 12); Behavior on y { NumberAnimation { duration: Motion.dur(Motion.durFluid); easing.type: Motion.curveFluid } } }
                    onAddToPlaylistRequested: (track) => mainWindow.openAddToPlaylistPicker(track)
                    onShareTrackRequested: (track) => mainWindow.openShareTrack(track)
                }

                DownloadsPage {
                    id: downloadsPage
                    readonly property bool shown: !mainWindow.detailOpen && mainWindow.activeRoute === "library_downloads"
                    anchors.fill: parent; bottomInset: 96
                    opacity: shown ? 1.0 : 0.0; visible: opacity > 0.01; enabled: shown
                    Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveMicro } }
                    transform: Translate { y: downloadsPage.shown ? 0 : (mainWindow.routeDirection * 12); Behavior on y { NumberAnimation { duration: Motion.dur(Motion.durFluid); easing.type: Motion.curveFluid } } }
                }

                DetailPage {
                    id: detailPage
                    readonly property bool shown: mainWindow.detailOpen
                    anchors.fill: parent; bottomInset: 96; z: 5
                    opacity: shown ? 1.0 : 0.0; visible: opacity > 0.01; enabled: shown
                    Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveMicro } }
                    transform: Translate { x: detailPage.shown ? 0 : 28; Behavior on x { NumberAnimation { duration: Motion.dur(Motion.durFluid); easing.type: Motion.curveFluid } } }
                    onAddToPlaylistRequested: (track) => mainWindow.openAddToPlaylistPicker(track)
                    onShareTrackRequested: (track) => mainWindow.openShareTrack(track)
                    onSharePlaylistRequested: (title, tracks, pid) => mainWindow.openSharePlaylist(title, tracks, pid)
                }
            }
        }

        // LAYER 2: Full-Height Flush-Left Tahoe Sidebar
        GlassSidebar {
            id: sidebar
            anchors { left: parent.left; top: parent.top; bottom: parent.bottom } z: 10
            targetWindow: mainWindow; activeRoute: mainWindow.activeRoute; collapsed: mainWindow.effectiveSidebarCollapsed
            onRouteSelected: (routeId) => mainWindow.navigateTo(routeId)
            onFavoritesSelected: { immersiveOverlay.open = false; if (mainWindow.hasBrowse) browseController.openFavoritesDetail() }
            onPlaylistSelected: (playlistId) => { immersiveOverlay.open = false; if (mainWindow.hasBrowse) browseController.openLocalPlaylistDetail(playlistId) }
            onCreatePlaylistRequested: createPlaylistPopup.openFresh()
            onToggleCollapsedRequested: mainWindow.sidebarUserCollapsed = !mainWindow.effectiveSidebarCollapsed
            onAccountClicked: accountModal.openAccount()
        }

        // LAYER 3: Minimal Content-Area Header (stops at rightPanel edge so rightPanel runs full-height)
        TitleBar {
            id: titleBar
            anchors { top: parent.top; left: sidebar.right; right: parent.right; rightMargin: mainWindow.rightPanelOffset } z: 12
            targetWindow: mainWindow; sidebarCollapsed: mainWindow.effectiveSidebarCollapsed; routeTitle: mainWindow.activeRouteTitle
            canGoBack: mainWindow.detailOpen || mainWindow.routeHistoryIndex > 0
            canGoForward: mainWindow.routeHistoryIndex + 1 < mainWindow.routeHistory.length
            onGoBackRequested: mainWindow.goBack()
            onGoForwardRequested: mainWindow.goForward()
        }

        // LAYER 4: Full-Height Docked Right Lyrics & Up Next Panel
        RightSidePanel {
            id: rightPanel
            anchors { top: parent.top; bottom: parent.bottom }
            x: windowShell.width - mainWindow.rightPanelOffset
            visible: mainWindow.rightPanelOffset > 1; z: 13
            targetWindow: mainWindow
            activeTab: mainWindow.rightPanelTab; open: mainWindow.rightPanelOpen
            contentFade: mainWindow.rightPanelFade
            showTranslation: mainWindow.showTranslation; showRomaji: mainWindow.showRomaji
            onTabChangedRequested: (tab) => mainWindow.rightPanelTab = tab
            onExpandImmersiveRequested: (tab) => { immersiveOverlay.rightMode = tab; immersiveOverlay.open = true }
            onCloseRequested: mainWindow.rightPanelOpen = false
            onToggleTranslationRequested: mainWindow.showTranslation = !mainWindow.showTranslation
            onToggleRomajiRequested: mainWindow.showRomaji = !mainWindow.showRomaji
        }

        // LAYER 5: Floating Liquid Glass Playback Capsule
        FloatingPlaybackBar {
            id: playbackBar
            readonly property real contentLeft: sidebar.width
            readonly property real availableWidth: Math.max(420, windowShell.width - contentLeft - mainWindow.rightPanelOffset)
            width: Math.min(560, Math.max(430, Math.round(availableWidth * 0.66)))
            x: contentLeft + (availableWidth - width) / 2
            anchors { bottom: parent.bottom; bottomMargin: 12 }
            z: 20
            blurSource: contentBackdrop; layoutEpoch: mainWindow.layoutEpoch + sidebar.width + mainWindow.rightPanelOffset
            rightPanelOpen: mainWindow.rightPanelOpen; rightPanelTab: mainWindow.rightPanelTab
            audioFxOpen: mainWindow.audioFxOpen; miniPlayerOpen: mainWindow.miniPlayerOpen
            onOpenImmersiveRequested: immersiveOverlay.open = true
            onToggleRightPanelRequested: (tab) => mainWindow.toggleRightPanel(tab)
            onToggleAudioFxRequested: mainWindow.audioFxOpen = !mainWindow.audioFxOpen
            onToggleMiniPlayerRequested: mainWindow.toggleMiniPlayer()
            desktopLyricsOpen: desktopLyrics.open
            onToggleDesktopLyricsRequested: desktopLyrics.open = !desktopLyrics.open
        }

        // LAYER 5.5: Floating Cross-Device Playback Handoff Banner
        HandoffBanner {
            id: handoffBanner
            anchors { bottom: playbackBar.top; bottomMargin: 8; horizontalCenter: playbackBar.horizontalCenter }
            z: 21; blurSource: contentBackdrop
            layoutEpoch: mainWindow.layoutEpoch + sidebar.width + mainWindow.rightPanelOffset
        }

        // LAYER 6: Transient Status Banner Toast (above ImmersivePlayerOverlay & AudioFxPanel)
        Item {
            id: statusToast
            readonly property bool hasBanner: !settingsPopup.visible && mainWindow.hasCtrl && appController.statusBanner.length > 0
            readonly property bool isErr: mainWindow.hasCtrl && appController.statusIsError
            readonly property real areaWidth: Math.max(240, windowShell.width - sidebar.width - mainWindow.rightPanelOffset)

            x: immersiveOverlay.open ? (windowShell.width - width) / 2 : (sidebar.width + (areaWidth - width) / 2)
            anchors { top: parent.top; topMargin: immersiveOverlay.open ? 18 : Theme.titleBarHeight + 8 }
            width: Math.min(500, toastRow.implicitWidth + 28); height: 38
            opacity: hasBanner ? 1.0 : 0.0; visible: opacity > 0.01; z: 55
            Behavior on opacity { NumberAnimation { duration: Motion.dur(200); easing.type: Motion.curveMicro } }
            transform: Translate { y: statusToast.hasBanner ? 0 : -14; Behavior on y { SpringAnimation { spring: Motion.springSnappyK; damping: Motion.springSnappyDamp; epsilon: 0.2 } } }

            LiquidGlassSurface {
                anchors.fill: parent; radius: 19; variant: "elevated"
                blurSource: contentBackdrop; layoutEpoch: mainWindow.layoutEpoch + sidebar.width
                RowLayout {
                    id: toastRow
                    anchors { fill: parent; leftMargin: 14; rightMargin: 10 } spacing: 8
                    Rectangle { width: 7; height: 7; radius: 4; color: statusToast.isErr ? Theme.danger : Theme.success }
                    Text { text: mainWindow.hasCtrl ? appController.statusBanner : ""; color: Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: 13; weight: Font.Medium } elide: Text.ElideRight; Layout.fillWidth: true }
                    SpringButton { iconName: "close"; iconSize: 10; variant: "circle"; implicitWidth: 22; implicitHeight: 22; onClicked: if (mainWindow.hasCtrl) appController.clearBanner() }
                }
            }
        }

        // LAYER 7: Settings, playlist and cloud modals
        ModalPopup {
            id: closeWindowPopup
            parent: Overlay.overlay
            width: 386
            padding: 20
            closePolicy: Popup.CloseOnEscape

            function choose(action) {
                if (rememberCloseAction.checked) mainWindow.saveCloseAction(action)
                close()
                Qt.callLater(mainWindow.applyCloseAction, action)
            }

            contentItem: ColumnLayout {
                Accessible.role: Accessible.Dialog
                Accessible.name: "关闭 Irisonic"
                spacing: 12
                Text {
                    text: "关闭 Irisonic"
                    color: Theme.labelPrimary
                    font { family: Theme.fontFamily; pixelSize: 17; weight: Font.DemiBold }
                }
                Text {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: mainWindow.trayAvailable ? "缩小到托盘可继续播放，点击托盘图标即可恢复。" : "系统托盘当前不可用。"
                    color: Theme.labelSecondary
                    font { family: Theme.fontFamily; pixelSize: 13 }
                }
                IrisonicSwitch { id: rememberCloseAction; Layout.fillWidth: true; text: "记住我的选择" }
                RowLayout {
                    Layout.fillWidth: true
                    Item { Layout.fillWidth: true }
                    SpringButton { text: "取消"; onClicked: closeWindowPopup.close() }
                    SpringButton { text: "直接退出"; variant: "pill"; onClicked: closeWindowPopup.choose(2) }
                    SpringButton {
                        text: "缩小到托盘"; variant: "primary"; visible: mainWindow.trayAvailable
                        onClicked: closeWindowPopup.choose(1)
                    }
                }
            }
        }

        ModalPopup {
            id: settingsPopup
            parent: Overlay.overlay
            width: Math.min(760, mainWindow.width - 48)
            height: Math.min(620, mainWindow.height - 48)
            padding: 0

            background: Rectangle {
                radius: 20
                color: Theme.elevatedSurface
                border.color: Theme.cardBorder
            }

            contentItem: SourcesSettingsPage {
                desktopLyricsWindow: desktopLyrics
                windowCloseAction: closePreferences.closeAction
                onWindowCloseActionRequested: action => mainWindow.saveCloseAction(action)
                onCloseRequested: settingsPopup.close()
                onOpenAccountRequested: accountModal.openAccount()
            }
        }

        ModalPopup {
            id: createPlaylistPopup; width: 380; padding: 20
            function openFresh() { newPlaylistNameField.text = ""; newPlaylistDescField.text = ""; open(); Qt.callLater(function() { newPlaylistNameField.forceActiveFocus() }) }
            function submit() {
                var name = newPlaylistNameField.text.trim()
                if (name.length === 0 || !mainWindow.hasLib) return
                var pid = libraryStore.createPlaylist(name, newPlaylistDescField.text.trim()); close()
                if (pid && pid.length > 0 && mainWindow.hasBrowse) browseController.openLocalPlaylistDetail(pid)
                if (mainWindow.hasCtrl) appController.notifyBanner("已创建播放列表「" + name + "」", false)
            }
            ColumnLayout {
                anchors.fill: parent; spacing: 12
                Text { text: "新建播放列表"; color: Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: 17; weight: Font.Bold } }
                ModalTextField { id: newPlaylistNameField; Layout.fillWidth: true; Layout.preferredHeight: 38; placeholderText: "播放列表名称"; font.pixelSize: 14; onAccepted: createPlaylistPopup.submit() }
                ModalTextField { id: newPlaylistDescField; Layout.fillWidth: true; Layout.preferredHeight: 38; placeholderText: "简介（可选）"; onAccepted: createPlaylistPopup.submit() }
                RowLayout {
                    Layout.fillWidth: true; Layout.topMargin: 4; spacing: 8
                    Item { Layout.fillWidth: true }
                    SpringButton { text: "取消"; variant: "pill"; fontSize: 13; onClicked: createPlaylistPopup.close() }
                    SpringButton { text: "创建"; variant: "primary"; fontSize: 13; enabled: newPlaylistNameField.text.trim().length > 0; onClicked: createPlaylistPopup.submit() }
                }
            }
        }

        ModalPopup {
            id: addToPlaylistPopup
            property var pendingTrack: null; width: 400; padding: 18
            function openForTrack(track) { pendingTrack = track; quickPlaylistField.text = ""; open() }
            function addToExisting(playlistId, playlistName) {
                if (!pendingTrack || !mainWindow.hasLib) return
                libraryStore.addTrackToPlaylist(playlistId, pendingTrack); close()
                if (mainWindow.hasCtrl) appController.notifyBanner("已添加到「" + playlistName + "」", false)
            }
            function createAndAdd() {
                var name = quickPlaylistField.text.trim()
                if (name.length === 0 || !pendingTrack || !mainWindow.hasLib) return
                var pid = libraryStore.createPlaylist(name, "")
                if (pid && pid.length > 0) libraryStore.addTrackToPlaylist(pid, pendingTrack)
                close()
                if (mainWindow.hasCtrl) appController.notifyBanner("已新建「" + name + "」并添加歌曲", false)
            }
            ColumnLayout {
                anchors.fill: parent; spacing: 10
                RowLayout {
                    Layout.fillWidth: true
                    Text { text: "添加到播放列表"; color: Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: 16; weight: Font.Bold } Layout.fillWidth: true }
                    SpringButton { iconName: "close"; iconSize: 11; variant: "circle"; implicitWidth: 26; implicitHeight: 26; onClicked: addToPlaylistPopup.close() }
                }
                Text {
                    Layout.fillWidth: true; elide: Text.ElideRight; color: Theme.labelSecondary; font { family: Theme.fontFamily; pixelSize: 12 }
                    text: addToPlaylistPopup.pendingTrack ? ((addToPlaylistPopup.pendingTrack.name || "未知曲目") + " · " + (addToPlaylistPopup.pendingTrack.singer || addToPlaylistPopup.pendingTrack.artist || "")) : ""
                }
                ListView {
                    Layout.fillWidth: true; Layout.preferredHeight: Math.min(200, Math.max(44, count * 44))
                    clip: true; spacing: 2; model: mainWindow.hasLib ? libraryStore.playlists : []
                    delegate: Rectangle {
                        required property var modelData; width: ListView.view.width; height: 42; radius: 9
                        color: plRowMouse.containsMouse ? Theme.rowHover : "transparent"
                        RowLayout {
                            anchors { fill: parent; leftMargin: 8; rightMargin: 10 } spacing: 10
                            CoverImage { Layout.preferredWidth: 28; Layout.preferredHeight: 28; radius: 6; sourceUrl: modelData.coverImageUrl || ""; fallbackSeed: modelData.name || "pl" }
                            Text { text: modelData.name || "未命名歌单"; color: Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: 13; weight: Font.Medium } elide: Text.ElideRight; Layout.fillWidth: true }
                            Text { text: (modelData.trackCount || 0) + " 首"; color: Theme.labelTertiary; font { family: Theme.fontFamily; pixelSize: 11 } }
                        }
                        MouseArea { id: plRowMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: addToPlaylistPopup.addToExisting(modelData.id, modelData.name) }
                    }
                }
                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: Theme.hairline }
                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    ModalTextField { id: quickPlaylistField; Layout.fillWidth: true; Layout.preferredHeight: 34; boxRadius: 9; leftPadding: 10; rightPadding: 10; placeholderText: "新建歌单并添加..."; onAccepted: addToPlaylistPopup.createAndAdd() }
                    SpringButton { iconName: "plus"; text: "添加"; variant: "primary"; fontSize: 12; iconSize: 12; implicitHeight: 34; enabled: quickPlaylistField.text.trim().length > 0; onClicked: addToPlaylistPopup.createAndAdd() }
                }
            }
        }

        AccountModal { id: accountModal; blurSource: contentBackdrop; layoutEpoch: mainWindow.layoutEpoch }
        SyncMergeModal { id: syncMergeModal; blurSource: contentBackdrop; layoutEpoch: mainWindow.layoutEpoch }
        ShareSheetModal { id: shareSheetModal; blurSource: contentBackdrop; layoutEpoch: mainWindow.layoutEpoch; onOpenAccountRequested: accountModal.openAccount() }

        // LAYER 8: Full-Window Immersive Player Overlay
        ImmersivePlayerOverlay {
            id: immersiveOverlay; anchors.fill: parent; z: 40; targetWindow: mainWindow; audioFxOpen: mainWindow.audioFxOpen
            onFullscreenLyricsRequested: mainWindow.toggleFullscreenLyrics()
            showTranslation: mainWindow.showTranslation; showRomaji: mainWindow.showRomaji
            canAddTrackToPlaylist: mainWindow.hasLib
            onAddToPlaylistRequested: (track) => mainWindow.openAddToPlaylistPicker(track)
            onShareTrackRequested: (track) => mainWindow.openShareTrack(track)
            onToggleAudioFxRequested: mainWindow.audioFxOpen = !mainWindow.audioFxOpen
            onToggleMiniPlayerRequested: mainWindow.toggleMiniPlayer()
            onToggleTranslationRequested: mainWindow.showTranslation = !mainWindow.showTranslation
            onToggleRomajiRequested: mainWindow.showRomaji = !mainWindow.showRomaji
        }

        // LAYER 8.5: Equalizer popover for the playback bar and immersive toolbar
        Item {
            anchors.fill: parent; z: 45; visible: mainWindow.audioFxOpen || audioFxPanel.opacity > 0.005
            MouseArea { anchors.fill: parent; visible: mainWindow.audioFxOpen; acceptedButtons: Qt.AllButtons; onClicked: mainWindow.audioFxOpen = false; onWheel: (w) => w.accepted = true }
            AudioFxPanel {
                id: audioFxPanel
                open: mainWindow.audioFxOpen
                opensBelowTrigger: immersiveOverlay.open
                width: Math.min(implicitWidth, windowShell.width - 32)
                x: Math.max(16, Math.min(windowShell.width - 18, rightEdge) - width)
                y: opensBelowTrigger ? 54 : windowShell.height - height - Theme.playbackBarHeight - 24
                readonly property real rightEdge: opensBelowTrigger ? windowShell.width : playbackBar.x + playbackBar.width
                onCloseRequested: mainWindow.audioFxOpen = false
            }
        }

        // Crisp outer window hairline border (hugs 12px rounded window corners when not maximized)
        Rectangle { visible: !mainWindow.isEdgeToEdge && !immersiveOverlay.open; anchors.fill: parent; radius: 12; color: "transparent"; border.width: 1; border.color: Theme.cardBorder; z: 90 }

        // LAYER 9: 6px Native Win32 Frameless Edge & Corner Resize Handles
        Item {
            id: resizeHandles; anchors.fill: parent; visible: !mainWindow.isEdgeToEdge; z: 100; readonly property int e: 6
            MouseArea { anchors { top: parent.top; left: parent.left; right: parent.right; leftMargin: resizeHandles.e; rightMargin: resizeHandles.e } height: resizeHandles.e; cursorShape: Qt.SizeVerCursor; onPressed: mainWindow.startSystemResize(Qt.TopEdge) }
            MouseArea { anchors { bottom: parent.bottom; left: parent.left; right: parent.right; leftMargin: resizeHandles.e; rightMargin: resizeHandles.e } height: resizeHandles.e; cursorShape: Qt.SizeVerCursor; onPressed: mainWindow.startSystemResize(Qt.BottomEdge) }
            MouseArea { anchors { left: parent.left; top: parent.top; bottom: parent.bottom; topMargin: resizeHandles.e; bottomMargin: resizeHandles.e } width: resizeHandles.e; cursorShape: Qt.SizeHorCursor; onPressed: mainWindow.startSystemResize(Qt.LeftEdge) }
            MouseArea { anchors { right: parent.right; top: parent.top; bottom: parent.bottom; topMargin: resizeHandles.e; bottomMargin: resizeHandles.e } width: resizeHandles.e; cursorShape: Qt.SizeHorCursor; onPressed: mainWindow.startSystemResize(Qt.RightEdge) }
            MouseArea { anchors { top: parent.top; left: parent.left } width: resizeHandles.e * 2; height: resizeHandles.e * 2; cursorShape: Qt.SizeFDiagCursor; onPressed: mainWindow.startSystemResize(Qt.TopEdge | Qt.LeftEdge) }
            MouseArea { anchors { top: parent.top; right: parent.right } width: resizeHandles.e * 2; height: resizeHandles.e * 2; cursorShape: Qt.SizeBDiagCursor; onPressed: mainWindow.startSystemResize(Qt.TopEdge | Qt.RightEdge) }
            MouseArea { anchors { bottom: parent.bottom; left: parent.left } width: resizeHandles.e * 2; height: resizeHandles.e * 2; cursorShape: Qt.SizeBDiagCursor; onPressed: mainWindow.startSystemResize(Qt.BottomEdge | Qt.LeftEdge) }
            MouseArea { anchors { bottom: parent.bottom; right: parent.right } width: resizeHandles.e * 2; height: resizeHandles.e * 2; cursorShape: Qt.SizeFDiagCursor; onPressed: mainWindow.startSystemResize(Qt.BottomEdge | Qt.RightEdge) }
        }
    }

    DesktopLyricsWindow { id: desktopLyrics }

    MiniPlayerWindow {
        id: miniPlayerWindow; open: mainWindow.miniPlayerOpen; showTranslation: mainWindow.showTranslation; showRomaji: mainWindow.showRomaji
        onCloseRequested: mainWindow.miniPlayerOpen = false
        onRestoreMainWindowRequested: {
            mainWindow.miniPlayerOpen = false
            mainWindow.restoreFromTray()
        }
        onFullscreenLyricsRequested: {
            mainWindow.restoreFromTray()
            mainWindow.miniPlayerOpen = false
            immersiveOverlay.enterFullscreenLyrics()
        }
        onToggleTranslationRequested: mainWindow.showTranslation = !mainWindow.showTranslation
        onToggleRomajiRequested: mainWindow.showRomaji = !mainWindow.showRomaji
    }
}
