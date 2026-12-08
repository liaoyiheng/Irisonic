import QtQuick
import QtQuick.Layouts
import Irisonic

Item {
    id: root

    property string eyebrow: ""
    property string title: ""
    property string subtitle: ""
    property string coverUrl: ""
    property string fallbackSeed: ""
    property color tintColor: Theme.accent
    property real cardWidth: 236
    property real cardHeight: 306

    signal clicked()
    signal playClicked()

    implicitWidth: cardWidth
    implicitHeight: cardHeight
    width: cardWidth
    height: cardHeight

    readonly property bool hovered: cardHover.hovered

    HoverHandler {
        id: cardHover
    }

    scale: hovered ? Motion.hoverScaleCard : 1.0
    Behavior on scale {
        SpringAnimation {
            spring: 4.6
            damping: 0.56
            epsilon: Motion.springMicroEps
        }
    }

    transform: Translate {
        y: root.hovered ? -3 : 0
        Behavior on y {
            SpringAnimation {
                spring: 4.6
                damping: 0.56
                epsilon: 0.1
            }
        }
    }

    // Soft ambient shadow bloom beneath editorial card
    Rectangle {
        anchors.fill: parent
        anchors.topMargin: 6
        anchors.leftMargin: 3
        anchors.rightMargin: 3
        anchors.bottomMargin: -7
        radius: 15
        color: Theme.shadowTint
        opacity: root.hovered ? (Theme.dark ? 0.46 : 0.28) : (Theme.dark ? 0.22 : 0.14)
        scale: root.hovered ? 1.025 : 0.98

        Behavior on opacity {
            NumberAnimation { duration: Motion.dur(220); easing.type: Motion.curveMicro }
        }
        Behavior on scale {
            NumberAnimation { duration: Motion.dur(220); easing.type: Motion.curveMicro }
        }
    }

    // Base card body with tint backdrop & full-bleed cover artwork
    Item {
        id: cardSurface
        anchors.fill: parent

        Rectangle {
            anchors.fill: parent
            radius: 14
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.lighter(root.tintColor, 1.15) }
                GradientStop { position: 1.0; color: Qt.darker(root.tintColor, 1.8) }
            }
        }

        CoverImage {
            anchors.fill: parent
            radius: 14
            sourceUrl: root.coverUrl
            fallbackSeed: root.fallbackSeed.length > 0 ? root.fallbackSeed : root.title
            posterEyebrow: root.coverUrl.length === 0 ? "TOP CHARTS" : ""
            posterTitle: root.coverUrl.length === 0 ? root.title : ""
        }

        // Rich bottom dark gradient scrim for crisp editorial legibility
        Rectangle {
            anchors.fill: parent
            radius: 14
            gradient: Gradient {
                GradientStop { position: 0.00; color: "#14000000" }
                GradientStop { position: 0.44; color: "#00000000" }
                GradientStop { position: 0.72; color: "#8C000000" }
                GradientStop { position: 1.00; color: "#DE000000" }
            }
        }

        // Subtle color-matched lower glow wash
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: parent.height * 0.42
            radius: 14
            opacity: 0.22
            gradient: Gradient {
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 1.0; color: root.tintColor }
            }
        }

        // Whole-card click handler (beneath floating play button)
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.clicked()
        }

        // Editorial text hierarchy anchored to bottom-left (static margins — zero hover text reflow)
        ColumnLayout {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            anchors.bottomMargin: 14
            spacing: 3

            Text {
                visible: root.eyebrow.length > 0
                Layout.fillWidth: true
                text: root.eyebrow
                color: "#D9FFFFFF"
                font.family: Theme.fontFamily
                font.pixelSize: 11
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }

            Text {
                Layout.fillWidth: true
                text: root.title
                color: "#FFFFFF"
                font.family: Theme.fontFamily
                font.pixelSize: 17
                font.weight: Font.Bold
                maximumLineCount: 2
                wrapMode: Text.WordWrap
                elide: Text.ElideRight
                lineHeight: 1.15
            }

            Text {
                visible: root.subtitle.length > 0
                Layout.fillWidth: true
                Layout.rightMargin: 42
                text: root.subtitle
                color: "#CCFFFFFF"
                font.family: Theme.fontFamily
                font.pixelSize: 12
                font.weight: Font.Normal
                maximumLineCount: 2
                wrapMode: Text.WordWrap
                elide: Text.ElideRight
                lineHeight: 1.25
            }
        }

        // Floating translucent play badge with spring reveal on hover (bottom-right)
        Item {
            id: playBadgeWrap
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: 12
            width: 36
            height: 36
            opacity: root.hovered ? 1.0 : 0.0
            scale: root.hovered ? 1.0 : 0.76
            visible: opacity > 0.01

            transform: Translate {
                y: root.hovered ? 0 : 8
                Behavior on y {
                    NumberAnimation { duration: Motion.dur(220); easing.type: Motion.curveFluid }
                }
            }

            Behavior on opacity {
                NumberAnimation { duration: Motion.dur(180); easing.type: Motion.curveMicro }
            }
            Behavior on scale {
                SpringAnimation {
                    spring: 5.4
                    damping: 0.52
                    epsilon: Motion.springMicroEps
                }
            }

            SpringButton {
                anchors.fill: parent
                horizontalPadding: 0
                variant: "glass"
                radius: 18
                iconName: "play"
                iconSize: 15
                iconColor: "#FFFFFF"
                hoverBgOverride: Theme.accent
                tooltipText: "播放"
                onClicked: root.playClicked()
            }
        }

        // Crisp 1px inner border rim
        Rectangle {
            anchors.fill: parent
            radius: 14
            color: "transparent"
            border.width: 1
            border.color: Theme.dark ? "#29FFFFFF" : "#1C000000"
        }
    }
}
