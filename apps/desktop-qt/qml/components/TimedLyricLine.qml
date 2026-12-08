import QtQuick
import Irisonic

Flow {
    id: root

    property var words: []
    property real positionMs: 0
    property int fontSize: 28
    property int fontWeight: Font.Bold
    property bool compactLayout: false
    property bool centered: false
    property bool outlined: false
    property bool glow: false
    property color sungColor: Theme.labelPrimary
    property color unsungColor: Theme.labelTertiary
    property color sweepUnsungColor: unsungColor
    property color outlineColor: Theme.immersiveBg

    onPositioningComplete: {
        if (!centered) return
        const rowWidths = {}
        for (let i = 0; i < wordRepeater.count; ++i) {
            const cell = wordRepeater.itemAt(i)
            rowWidths[cell.y] = cell.x + cell.width
        }
        for (let i = 0; i < wordRepeater.count; ++i) {
            const cell = wordRepeater.itemAt(i)
            cell.centerOffset = Math.max(0, (width - rowWidths[cell.y]) / 2)
        }
    }

    Repeater {
        id: wordRepeater
        model: root.words
        delegate: Item {
            id: wordCell
            required property var modelData
            property real centerOffset: 0
            readonly property real elapsedMs: root.positionMs - Number(modelData.startMs)
            readonly property real durationMs: Number(modelData.durationMs)
            readonly property real progress: elapsedMs < 0 ? 0 : durationMs > 0 ? Math.min(1, elapsedMs / durationMs) : 1
            readonly property bool activelySinging: progress > 0 && progress < 1
            readonly property real settle: progress === 1 ? Math.min(1, (elapsedMs - durationMs) / 260) : 0
            readonly property real liftPx: activelySinging
                ? (root.compactLayout ? -2.0 : -3.8) * Math.sin(Math.pow(progress, 0.72) * Math.PI)
                : progress === 1 ? -0.8 * (1 - settle) : 0

            width: root.outlined ? Math.min(baseWord.implicitWidth, root.width) : baseWord.implicitWidth
            height: baseWord.implicitHeight
            transformOrigin: Item.Bottom
            transform: Translate {
                x: root.centered ? wordCell.centerOffset : 0
                y: root.outlined ? 0 : wordCell.liftPx
                Behavior on y { SpringAnimation { spring: 5.5; damping: 0.58; epsilon: 0.05 } }
            }
            scale: !root.outlined && activelySinging ? 1 + (root.compactLayout ? 0.015 : 0.025) * Math.sin(progress * Math.PI) : 1
            Behavior on scale { SpringAnimation { spring: 5.5; damping: 0.58; epsilon: Motion.springMicroEps } }

            Text {
                id: baseWord
                visible: root.outlined || !wordCell.activelySinging
                width: parent.width
                text: wordCell.modelData.text || ""
                textFormat: Text.PlainText
                elide: root.outlined ? Text.ElideRight : Text.ElideNone
                color: wordCell.progress === 1 ? root.sungColor : root.unsungColor
                style: root.outlined ? Text.Outline : Text.Normal
                styleColor: root.outlineColor
                font { family: Theme.fontFamily; pixelSize: root.fontSize; weight: root.fontWeight }
            }

            // Keep the outlined glyphs on a transparent desktop, including mid-word.
            Item {
                visible: root.outlined && wordCell.activelySinging
                x: -1; y: -1
                width: (wordCell.width + 2) * wordCell.progress
                height: wordCell.height + 2
                clip: true
                Text {
                    x: 1; y: 1
                    width: wordCell.width
                    text: baseWord.text
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font: baseWord.font
                    color: root.sungColor
                    style: Text.Outline
                    styleColor: root.outlineColor
                }
            }

            Canvas {
                id: feather
                visible: !root.outlined && wordCell.activelySinging
                x: -6; y: -6
                width: Math.ceil(wordCell.width) + 12
                height: Math.ceil(wordCell.height) + 12
                readonly property color sungColor: root.sungColor
                readonly property color unsungColor: root.sweepUnsungColor
                readonly property font textFont: baseWord.font
                onSungColorChanged: if (visible) requestPaint()
                onUnsungColorChanged: if (visible) requestPaint()
                onTextFontChanged: if (visible) requestPaint()
                onVisibleChanged: if (visible) requestPaint()
                onPaint: {
                    const ctx = getContext("2d")
                    ctx.reset()
                    const w = wordCell.width
                    if (w <= 0 || wordCell.height <= 0) return
                    const soft = Math.max(0.18, Math.min(0.42, 22 / Math.max(24, w))) * 0.55
                    const start = Math.max(0, wordCell.progress - soft)
                    const end = Math.min(1, wordCell.progress + soft)
                    const gradient = ctx.createLinearGradient(6, 0, 6 + w, 0)
                    gradient.addColorStop(0, sungColor)
                    gradient.addColorStop(start, sungColor)
                    gradient.addColorStop(end, unsungColor)
                    gradient.addColorStop(1, unsungColor)
                    ctx.font = textFont.weight + " " + textFont.pixelSize + 'px "' + textFont.family + '"'
                    ctx.textBaseline = "middle"
                    if (root.glow) { ctx.shadowColor = "#6BFFFFFF"; ctx.shadowBlur = 10 }
                    ctx.fillStyle = gradient
                    ctx.fillText(baseWord.text, 6, 6 + wordCell.height * 0.52)
                }
                Connections {
                    target: wordCell
                    function onProgressChanged() { if (feather.visible) feather.requestPaint() }
                }
            }
        }
    }
}
