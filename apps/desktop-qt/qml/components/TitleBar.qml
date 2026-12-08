import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Window
import Irisonic

Item {
    id: root

    property Window targetWindow: null
    property bool sidebarCollapsed: false
    property string routeTitle: ""

    height: Theme.titleBarHeight

    readonly property bool hasCtrl: typeof appController !== "undefined" && appController !== null
    readonly property bool hasBrowse: typeof browseController !== "undefined" && browseController !== null
    readonly property bool hasCap: typeof renderCapability !== "undefined" && renderCapability !== null
    readonly property bool detailOpen: hasBrowse && browseController.detailOpen
    property bool canGoBack: detailOpen
    property bool canGoForward: false
    signal goBackRequested()
    signal goForwardRequested()
    readonly property string detailTitle: detailOpen ? (browseController.detailHeader.title || "详情") : ""
    readonly property bool showHeaderTitle: detailOpen || sidebarCollapsed
    readonly property string effectiveTitle: detailOpen ? detailTitle : routeTitle

    // Subtle hairline-soft top wash with smooth theme crossfade
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop {
                position: 0.0
                color: Theme.dark ? "#CC1C1C1E" : "#E0FFFFFF"
                Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durThemeCrossfade); easing.type: Motion.curveMicro } }
            }
            GradientStop {
                position: 1.0
                color: Theme.dark ? "#001C1C1E" : "#00FFFFFF"
                Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durThemeCrossfade); easing.type: Motion.curveMicro } }
            }
        }
    }

    // Window drag-to-move + double-click maximize area behind controls
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        onPressed: if (root.targetWindow) root.targetWindow.startSystemMove()
        onDoubleClicked: {
            if (!root.targetWindow) return
            if (root.targetWindow.visibility === Window.Maximized) root.targetWindow.showNormal()
            else root.targetWindow.showMaximized()
        }
    }

    RowLayout {
        anchors {
            fill: parent
            leftMargin: 14
            rightMargin: 12
        }
        spacing: 7

        // Smooth sliding + fading Back button slot
        Item {
            id: backBtnSlot
            Layout.alignment: Qt.AlignVCenter
            Layout.preferredWidth: root.canGoBack ? 26 : 0
            Layout.preferredHeight: 26
            visible: opacity > 0.01 || Layout.preferredWidth > 0.5
            opacity: root.canGoBack ? 1.0 : 0.0

            Behavior on Layout.preferredWidth { NumberAnimation { duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveSnappy } }
            Behavior on opacity { NumberAnimation { duration: Motion.dur(200); easing.type: Motion.curveMicro } }

            transform: Translate {
                x: root.canGoBack ? 0 : -10
                Behavior on x { NumberAnimation { duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveSnappy } }
            }

            SpringButton {
                anchors.centerIn: parent
                enabled: root.canGoBack
                iconName: "back"
                iconSize: 13
                variant: "circle"
                implicitWidth: 26
                implicitHeight: 26
                horizontalPadding: 0
                customIconColor: Theme.labelPrimary
                tooltipText: "返回"
                onClicked: root.goBackRequested()
            }
        }
        SpringButton {
            Layout.alignment: Qt.AlignVCenter
            visible: root.canGoForward
            iconName: "chevronRight"
            iconSize: 13
            variant: "circle"
            implicitWidth: 26
            implicitHeight: 26
            horizontalPadding: 0
            tooltipText: "前进"
            onClicked: root.goForwardRequested()
        }

        // Compact route/detail title when in detail or collapsed sidebar
        Text {
            readonly property bool shown: root.showHeaderTitle && root.effectiveTitle.length > 0
            Layout.alignment: Qt.AlignVCenter
            visible: opacity > 0.01
            opacity: shown ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: Motion.dur(200); easing.type: Motion.curveMicro } }
            text: root.effectiveTitle
            color: root.detailOpen ? Theme.labelPrimary : Theme.labelSecondary
            font {
                family: Theme.fontFamily
                pixelSize: 13
                weight: Font.DemiBold
            }
            elide: Text.ElideRight
            Layout.maximumWidth: 320
        }

        // Subtle SDK warming chip during initial startup
        Rectangle {
            visible: root.hasCtrl && !appController.sdkReady
            Layout.alignment: Qt.AlignVCenter
            Layout.leftMargin: 4
            implicitWidth: sdkWarmLabel.implicitWidth + 14
            implicitHeight: 20
            radius: Theme.radiusPill
            color: Theme.warningSoft

            Text {
                id: sdkWarmLabel
                anchors.centerIn: parent
                text: "初始化曲库..."
                color: Theme.warning
                font {
                    family: Theme.fontFamily
                    pixelSize: 11
                    weight: Font.Medium
                }
            }
        }

        Item { Layout.fillWidth: true }

        // Compact render-tier + live FPS pill
        Rectangle {
            id: tierPill
            Layout.alignment: Qt.AlignVCenter
            readonly property bool glassOn: root.hasCap && renderCapability.glassEffectsEnabled
            readonly property int fpsValue: root.hasCap ? renderCapability.currentFps : 0
            readonly property string modeShort: glassOn ? "GPU" : "流畅"
            readonly property string tierDetail: root.hasCap
                ? (renderCapability.activeTierLabel || (glassOn ? "GPU 液态玻璃" : "流畅模式"))
                : "流畅模式"

            implicitWidth: tierRow.implicitWidth + 14
            implicitHeight: 24
            radius: Theme.radiusPill
            color: tierMouse.containsMouse ? Theme.pillHover : Theme.pillBg
            border.width: 1
            border.color: Theme.hairline

            scale: tierMouse.pressed ? 0.96 : 1.0
            Behavior on scale { SpringAnimation { spring: Motion.springMicroK; damping: Motion.springMicroDamp; epsilon: Motion.springMicroEps } }
            Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro } }

            RowLayout {
                id: tierRow
                anchors.centerIn: parent
                spacing: 5

                Rectangle {
                    width: 6
                    height: 6
                    radius: 3
                    color: tierPill.glassOn ? Theme.accent : Theme.info
                }
                Text {
                    text: tierPill.modeShort + " · " + tierPill.fpsValue + " FPS"
                    color: Theme.labelSecondary
                    font {
                        family: Theme.fontFamily
                        pixelSize: 11
                        weight: Font.DemiBold
                    }
                }
            }

            MouseArea {
                id: tierMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (!root.hasCap) return
                    if (typeof renderCapability.toggleRenderMode === "function") renderCapability.toggleRenderMode()
                    else if (typeof renderCapability.cycleRenderMode === "function") renderCapability.cycleRenderMode()
                }
            }

            IrisonicToolTip {
                visible: tierMouse.containsMouse
                delay: 360
                text: tierPill.tierDetail + " · 点击切换渲染模式"
            }
        }

        // Light / Dark appearance toggle with crisp sun/moon scale + rotation pop
        Item {
            Layout.alignment: Qt.AlignVCenter
            Layout.preferredWidth: 26
            Layout.preferredHeight: 26

            ParallelAnimation {
                id: themePopAnim
                NumberAnimation {
                    target: themeIconRot
                    property: "angle"
                    from: -22
                    to: 0
                    duration: Motion.dur(220)
                    easing.type: Motion.curveOvershoot
                    easing.overshoot: Motion.overshootSnappy
                }
                SequentialAnimation {
                    ParallelAnimation {
                        NumberAnimation { target: themeIconPop; property: "xScale"; from: 0.78; to: 1.14; duration: Motion.dur(95); easing.type: Easing.OutQuad }
                        NumberAnimation { target: themeIconPop; property: "yScale"; from: 0.78; to: 1.14; duration: Motion.dur(95); easing.type: Easing.OutQuad }
                    }
                    ParallelAnimation {
                        NumberAnimation { target: themeIconPop; property: "xScale"; to: 1.0; duration: Motion.dur(170); easing.type: Motion.curveOvershoot; easing.overshoot: 1.25 }
                        NumberAnimation { target: themeIconPop; property: "yScale"; to: 1.0; duration: Motion.dur(170); easing.type: Motion.curveOvershoot; easing.overshoot: 1.25 }
                    }
                }
            }

            Connections {
                target: Theme
                function onDarkChanged() { themePopAnim.restart() }
            }

            SpringButton {
                anchors.fill: parent
                iconName: Theme.dark ? "sun" : "moon"
                iconSize: 13
                variant: "circle"
                horizontalPadding: 0
                customIconColor: Theme.labelSecondary
                tooltipText: Theme.dark ? "切换浅色外观" : "切换深色外观"
                transform: [
                    Rotation { id: themeIconRot; origin.x: 13; origin.y: 13; angle: 0 },
                    Scale { id: themeIconPop; origin.x: 13; origin.y: 13; xScale: 1.0; yScale: 1.0 }
                ]
                onClicked: if (root.hasCtrl) appController.darkMode = !appController.darkMode
            }
        }
    }
}
