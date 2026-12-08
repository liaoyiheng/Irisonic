import QtQuick
import QtQuick.Layouts
import Irisonic

ColumnLayout {
    id: root

    property string title: ""
    property bool showChevron: true
    property var items: []
    property string cardKind: "square" // "square" | "editorial"
    property int squareSize: 164
    property real editorialWidth: 236
    property real editorialHeight: 306
    property int itemSpacing: 16

    signal headerClicked()
    signal itemClicked(var item, int index)
    signal itemPlayClicked(var item, int index)

    spacing: 12

    readonly property int cardBlockHeight: cardKind === "editorial"
        ? Math.round(editorialHeight) : (squareSize + 48)
    readonly property bool canScrollLeft: shelfView.contentX > 2
    readonly property bool canScrollRight: shelfView.contentWidth > shelfView.width + 2
        && shelfView.contentX < (shelfView.contentWidth - shelfView.width - 2)

    function scrollByPage(direction) {
        var step = Math.max(240, Math.round(shelfView.width * 0.72))
        var maxX = Math.max(0, shelfView.contentWidth - shelfView.width)
        var targetX = Math.max(0, Math.min(maxX, shelfView.contentX + direction * step))
        scrollAnim.stop()
        scrollAnim.from = shelfView.contentX
        scrollAnim.to = targetX
        scrollAnim.start()
    }

    function itemTitle(data) { return data ? String(data.title || data.name || "") : "" }
    function itemSubtitle(data) { return data ? String(data.subtitle || data.singer || data.author || data.desc || "") : "" }
    function itemCover(data) { return data ? String(data.coverImageUrl || data.coverUrl || data.picUrl || "") : "" }

    component ShelfArrow: Rectangle {
        id: arrowWrap
        property bool shown: false
        property bool isRight: false
        signal triggered()

        width: 34; height: 34; radius: 17
        color: Theme.dark ? "#E02C2C30" : "#ECFFFFFF"
        border.width: 1; border.color: Theme.cardBorder
        opacity: shown ? 1.0 : 0.0
        scale: shown ? 1.0 : 0.85
        visible: opacity > 0.01

        transform: Translate {
            x: arrowBtn.hovered ? (arrowWrap.isRight ? 2 : -2) : 0
            Behavior on x { NumberAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro } }
        }
        Behavior on opacity { NumberAnimation { duration: Motion.dur(180); easing.type: Motion.curveMicro } }
        Behavior on scale { SpringAnimation { spring: Motion.springSnappyK; damping: Motion.springSnappyDamp; epsilon: Motion.springSnappyEps } }

        SpringButton {
            id: arrowBtn
            anchors.fill: parent; horizontalPadding: 0; variant: "ghost"; radius: 17
            iconName: arrowWrap.isRight ? "chevronRight" : "chevronLeft"
            iconSize: 15; iconColor: Theme.labelPrimary
            onClicked: arrowWrap.triggered()
        }
    }

    // Section title + clickable chevron (›) with subtle hover nudge
    Item {
        visible: root.title.length > 0
        Layout.fillWidth: true
        implicitHeight: headerRow.implicitHeight

        MouseArea {
            id: headerMouse
            anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
            width: headerRow.implicitWidth; hoverEnabled: true
            cursorShape: root.showChevron ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: if (root.showChevron) root.headerClicked()
        }

        Row {
            id: headerRow
            spacing: 4

            Text {
                text: root.title; color: Theme.labelPrimary
                font.family: Theme.fontFamily; font.pixelSize: Theme.sizeSection; font.weight: Font.Bold
                anchors.verticalCenter: parent.verticalCenter
            }

            SpringButton {
                visible: root.showChevron
                width: 24; height: 24; horizontalPadding: 0; variant: "ghost"
                iconName: "chevronRight"; iconSize: 15
                iconColor: headerMouse.containsMouse ? Theme.labelPrimary : Theme.labelSecondary
                anchors.verticalCenter: parent.verticalCenter
                onClicked: root.headerClicked()

                transform: Translate {
                    x: headerMouse.containsMouse ? 3 : 0
                    Behavior on x { NumberAnimation { duration: Motion.dur(180); easing.type: Motion.curveMicro } }
                }
            }
        }
    }

    // Horizontal scrolling shelf viewport with smooth OutQuint paging arrows
    Item {
        id: shelfViewport
        Layout.fillWidth: true
        implicitHeight: root.cardBlockHeight + 16
        clip: true

        HoverHandler { id: shelfHover }

        NumberAnimation {
            id: scrollAnim
            target: shelfView
            property: "contentX"
            duration: Motion.dur(Motion.durFluid)
            easing.type: Motion.curveFluid
        }

        ListView {
            id: shelfView
            anchors.fill: parent; anchors.topMargin: 6; anchors.bottomMargin: 10
            orientation: ListView.Horizontal
            spacing: root.itemSpacing
            boundsBehavior: Flickable.StopAtBounds
            flickDeceleration: 3000
            model: root.items

            delegate: Item {
                id: slot
                required property var modelData
                required property int index

                width: root.cardKind === "editorial" ? root.editorialWidth : root.squareSize
                height: root.cardBlockHeight

                Loader {
                    anchors.fill: parent
                    sourceComponent: root.cardKind === "editorial" ? editorialDelegate : squareDelegate
                    onLoaded: {
                        item.itemData = Qt.binding(function() { return slot.modelData })
                        item.itemIndex = Qt.binding(function() { return slot.index })
                    }
                }
            }
        }

        ShelfArrow {
            id: leftArrowWrap
            anchors.left: parent.left; anchors.leftMargin: 6
            y: Math.round((root.cardKind === "editorial" ? root.editorialHeight : root.squareSize) * 0.5) - 12
            isRight: false
            shown: shelfHover.hovered && root.canScrollLeft
            onTriggered: root.scrollByPage(-1)
        }

        ShelfArrow {
            anchors.right: parent.right; anchors.rightMargin: 6
            y: leftArrowWrap.y
            isRight: true
            shown: shelfHover.hovered && root.canScrollRight
            onTriggered: root.scrollByPage(1)
        }
    }

    // Editorial tall card delegate
    Component {
        id: editorialDelegate

        EditorialCard {
            property var itemData: ({})
            property int itemIndex: 0

            cardWidth: root.editorialWidth
            cardHeight: root.editorialHeight
            eyebrow: itemData && itemData.eyebrow
                ? String(itemData.eyebrow)
                : (itemData && itemData.source ? Theme.sourceLabel(String(itemData.source)) : "")
            title: root.itemTitle(itemData)
            subtitle: root.itemSubtitle(itemData)
            coverUrl: root.itemCover(itemData)
            fallbackSeed: itemData && itemData.id ? String(itemData.id) : title
            tintColor: itemData && itemData.tintColor ? itemData.tintColor : Theme.accent
            onClicked: root.itemClicked(itemData, itemIndex)
            onPlayClicked: root.itemPlayClicked(itemData, itemIndex)
        }
    }

    // Square Apple Music cover card delegate with GPU hover lift & play-badge spring reveal
    Component {
        id: squareDelegate

        Item {
            id: sqCard
            property var itemData: ({})
            property int itemIndex: 0
            readonly property bool hovered: sqHover.hovered

            HoverHandler { id: sqHover }

            ColumnLayout {
                anchors.fill: parent
                spacing: 7

                Item {
                    Layout.preferredWidth: root.squareSize
                    Layout.preferredHeight: root.squareSize

                    scale: sqCard.hovered ? Motion.hoverScaleCard : 1.0
                    Behavior on scale { SpringAnimation { spring: 4.6; damping: 0.56; epsilon: Motion.springMicroEps } }

                    transform: Translate {
                        y: sqCard.hovered ? -3 : 0
                        Behavior on y { SpringAnimation { spring: 4.6; damping: 0.56; epsilon: 0.1 } }
                    }

                    // Soft ambient cover shadow bloom
                    Rectangle {
                        anchors.fill: parent
                        anchors.topMargin: 4; anchors.leftMargin: 2; anchors.rightMargin: 2; anchors.bottomMargin: -5
                        radius: 11; color: Theme.shadowTint
                        opacity: sqCard.hovered ? (Theme.dark ? 0.44 : 0.26) : (Theme.dark ? 0.22 : 0.12)
                        scale: sqCard.hovered ? 1.025 : 0.98
                        Behavior on opacity { NumberAnimation { duration: Motion.dur(220); easing.type: Motion.curveMicro } }
                        Behavior on scale { NumberAnimation { duration: Motion.dur(220); easing.type: Motion.curveMicro } }
                    }

                    CoverImage {
                        anchors.fill: parent; radius: 10
                        sourceUrl: root.itemCover(sqCard.itemData)
                        fallbackSeed: sqCard.itemData && sqCard.itemData.id
                            ? String(sqCard.itemData.id) : root.itemTitle(sqCard.itemData)
                        posterEyebrow: (sqCard.itemData && String(sqCard.itemData.kind || "") === "leaderboard") ? "TOP CHARTS" : ""
                        posterTitle: (sqCard.itemData && String(sqCard.itemData.kind || "") === "leaderboard") ? root.itemTitle(sqCard.itemData) : ""
                    }

                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: root.itemClicked(sqCard.itemData, sqCard.itemIndex)
                    }

                    // Play badge spring reveal (opacity + scale + Translate.y)
                    Item {
                        anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 8
                        width: 34; height: 34
                        opacity: sqCard.hovered ? 1.0 : 0.0
                        scale: sqCard.hovered ? 1.0 : 0.76
                        visible: opacity > 0.01

                        transform: Translate {
                            y: sqCard.hovered ? 0 : 8
                            Behavior on y { NumberAnimation { duration: Motion.dur(220); easing.type: Motion.curveFluid } }
                        }
                        Behavior on opacity { NumberAnimation { duration: Motion.dur(180); easing.type: Motion.curveMicro } }
                        Behavior on scale { SpringAnimation { spring: 5.4; damping: 0.52; epsilon: Motion.springMicroEps } }

                        SpringButton {
                            anchors.fill: parent; horizontalPadding: 0; variant: "glass"; radius: 17
                            iconName: "play"; iconSize: 14; iconColor: "#FFFFFF"
                            hoverBgOverride: Theme.accent; tooltipText: "播放"
                            onClicked: root.itemPlayClicked(sqCard.itemData, sqCard.itemIndex)
                        }
                    }
                }

                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 38

                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: root.itemClicked(sqCard.itemData, sqCard.itemIndex)
                    }

                    ColumnLayout {
                        anchors.fill: parent; spacing: 2
                        Text {
                            Layout.fillWidth: true; text: root.itemTitle(sqCard.itemData)
                            color: Theme.labelPrimary; font.family: Theme.fontFamily
                            font.pixelSize: 13; font.weight: Font.Medium; elide: Text.ElideRight
                        }
                        Text {
                            Layout.fillWidth: true; text: root.itemSubtitle(sqCard.itemData)
                            color: Theme.labelSecondary; font.family: Theme.fontFamily
                            font.pixelSize: 12; elide: Text.ElideRight
                        }
                    }
                }
            }
        }
    }
}
