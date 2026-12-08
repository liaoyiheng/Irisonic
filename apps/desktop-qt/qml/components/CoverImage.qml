import QtQuick
import Irisonic

Item {
    id: root

    property string sourceUrl: ""
    property string fallbackSeed: ""
    property string posterTitle: ""
    property string posterEyebrow: ""
    property real radius: Theme.radiusCover
    property bool isCurrent: false
    property bool playing: false
    property bool hoveredOverlay: false
    property string overlayIcon: "play"

    property real loadedOpacity: 0.0

    readonly property bool showEqualizer: root.playing || root.isCurrent
    readonly property bool useGpuMask: root.radius > 0.5

    readonly property int paletteIndex: {
        var s = fallbackSeed || sourceUrl || "irisonic"
        var h = 0
        for (var i = 0; i < s.length; i++)
            h = (h * 31 + s.charCodeAt(i)) % 6
        return Math.abs(h)
    }

    readonly property var gradientPalettes: [
        ["#FF375F", "#7A1C46"],
        ["#5E5CE6", "#251F6E"],
        ["#30D158", "#0F4D2A"],
        ["#FF9F0A", "#7A3408"],
        ["#64D2FF", "#164875"],
        ["#BF5AF2", "#4B1C75"]
    ]

    function syncReadyState() {
        if (coverImage.status === Image.Ready && root.sourceUrl.length > 0) {
            if (root.loadedOpacity < 0.99 && !coverFadeIn.running) {
                coverFadeIn.restart()
            }
        } else {
            coverFadeIn.stop()
            root.loadedOpacity = 0.0
        }
    }

    NumberAnimation {
        id: coverFadeIn
        target: root
        property: "loadedOpacity"
        to: 1.0
        duration: Motion.dur(Motion.durCoverFade)
        easing.type: Motion.curveMicro
    }

    onSourceUrlChanged: {
        coverFadeIn.stop()
        loadedOpacity = 0.0
        Qt.callLater(syncReadyState)
    }

    Component.onCompleted: syncReadyState()

    // Curated Apple jewel-tone gradient placeholder (stays visible underneath during 260ms crossfade)
    Rectangle {
        id: placeholderPlate
        anchors.fill: parent
        radius: root.radius
        clip: true
        visible: root.loadedOpacity < 0.99
        gradient: Gradient {
            GradientStop { position: 0.0; color: root.gradientPalettes[root.paletteIndex][0] }
            GradientStop { position: 1.0; color: root.gradientPalettes[root.paletteIndex][1] }
        }

        // Static diagonal luminous highlight wash (0% idle CPU/GPU)
        Rectangle {
            width: parent.width * 1.45
            height: parent.height * 1.45
            anchors.centerIn: parent
            rotation: -28
            visible: root.width >= 48
            gradient: Gradient {
                GradientStop { position: 0.0; color: "#36FFFFFF" }
                GradientStop { position: 0.42; color: "#0DFFFFFF" }
                GradientStop { position: 1.0; color: "#00FFFFFF" }
            }
        }

        // Static diagonal deep jewel vignette wash (0% idle CPU/GPU)
        Rectangle {
            width: parent.width * 1.45
            height: parent.height * 1.45
            anchors.centerIn: parent
            rotation: 32
            visible: root.width >= 48
            gradient: Gradient {
                GradientStop { position: 0.0; color: "#00120C24" }
                GradientStop { position: 0.56; color: "#1C120C24" }
                GradientStop { position: 1.0; color: "#4D120C24" }
            }
        }

        // Crisp vector musical note placeholder glyph (hidden when typographic poster is active)
        Canvas {
            id: noteGlyph
            anchors.centerIn: parent
            width: Math.max(16, Math.min(parent.width, parent.height) * 0.42)
            height: width
            visible: placeholderPlate.visible && root.posterTitle.length === 0
            antialiasing: true
            onPaint: {
                var ctx = getContext("2d")
                ctx.reset()
                var w = width
                var h = height
                ctx.fillStyle = "rgba(255, 255, 255, 0.84)"
                ctx.strokeStyle = "rgba(255, 255, 255, 0.84)"
                ctx.lineWidth = Math.max(1.8, w * 0.09)
                ctx.lineCap = "round"
                ctx.lineJoin = "round"

                // Beam + stems
                ctx.beginPath()
                ctx.moveTo(w * 0.38, h * 0.72)
                ctx.lineTo(w * 0.38, h * 0.24)
                ctx.lineTo(w * 0.80, h * 0.16)
                ctx.lineTo(w * 0.80, h * 0.62)
                ctx.stroke()

                // Left note head
                ctx.beginPath()
                ctx.ellipse(w * 0.18, h * 0.64, w * 0.22, h * 0.17)
                ctx.fill()

                // Right note head
                ctx.beginPath()
                ctx.ellipse(w * 0.60, h * 0.54, w * 0.22, h * 0.17)
                ctx.fill()
            }
        }

        // Apple Music Top Charts typographic poster fallback (for official charts without artwork)
        Item {
            anchors.fill: parent
            visible: placeholderPlate.visible && root.posterTitle.length > 0
            clip: true

            Rectangle {
                width: Math.round(parent.width * 0.78); height: width; radius: width / 2
                anchors.right: parent.right; anchors.top: parent.top
                anchors.rightMargin: -Math.round(width * 0.28); anchors.topMargin: -Math.round(width * 0.28)
                color: "transparent"; border.width: 1; border.color: "#2EFFFFFF"
            }
            Rectangle {
                width: Math.round(parent.width * 0.48); height: width; radius: width / 2
                anchors.right: parent.right; anchors.top: parent.top
                anchors.rightMargin: -Math.round(width * 0.12); anchors.topMargin: -Math.round(width * 0.12)
                color: "#14FFFFFF"
            }

            Column {
                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                anchors.margins: Math.max(12, Math.round(parent.width * 0.09))
                spacing: 5
                Text {
                    visible: root.posterEyebrow.length > 0
                    text: root.posterEyebrow
                    color: "#B8FFFFFF"
                    font.family: Theme.fontFamily
                    font.pixelSize: Math.max(10, Math.round(placeholderPlate.width * 0.062))
                    font.weight: Font.DemiBold
                    font.letterSpacing: 1.1
                }
                Text {
                    width: parent.width
                    text: root.posterTitle
                    color: "#FFFFFF"
                    font.family: Theme.fontFamily
                    font.pixelSize: Math.max(16, Math.min(28, Math.round(placeholderPlate.width * 0.145)))
                    font.weight: Font.Bold
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }
            }
        }
    }

    // Actual artwork image with analytical GPU-antialiased rounded SDF shader
    Image {
        id: coverImage
        anchors.fill: parent
        source: root.sourceUrl
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
        smooth: true
        mipmap: true
        sourceSize: Qt.size(Math.max(128, Math.round(root.width * 2)), Math.max(128, Math.round(root.height * 2)))
        visible: root.loadedOpacity > 0.005
        opacity: root.loadedOpacity
        layer.enabled: root.useGpuMask && status === Image.Ready && width > 1 && height > 1
        layer.smooth: true
        layer.effect: ShaderEffect {
            property vector2d itemSize: Qt.vector2d(Math.max(1, coverImage.width), Math.max(1, coverImage.height))
            property real cornerRadius: root.radius
            fragmentShader: "qrc:/shaders/rounded_image.frag.qsb"
        }

        onStatusChanged: root.syncReadyState()
    }

    // Optional hover dim + play/expand overlay
    Rectangle {
        anchors.fill: parent
        radius: root.radius
        color: "#6B000000"
        opacity: root.hoveredOverlay ? 1.0 : 0.0
        visible: opacity > 0.01

        Behavior on opacity {
            NumberAnimation { duration: Motion.dur(Motion.durMicroSlow); easing.type: Motion.curveMicro }
        }

        Canvas {
            anchors.centerIn: parent
            width: Math.max(16, Math.min(parent.width, parent.height) * 0.38)
            height: width
            antialiasing: true
            onPaint: {
                var ctx = getContext("2d")
                ctx.reset()
                ctx.fillStyle = "#FFFFFF"
                ctx.strokeStyle = "#FFFFFF"
                ctx.lineWidth = Math.max(1.8, width * 0.11)
                ctx.lineCap = "round"
                ctx.lineJoin = "round"
                if (root.overlayIcon === "expand") {
                    ctx.beginPath()
                    ctx.moveTo(width * 0.22, height * 0.62)
                    ctx.lineTo(width * 0.50, height * 0.34)
                    ctx.lineTo(width * 0.78, height * 0.62)
                    ctx.stroke()
                } else {
                    ctx.beginPath()
                    ctx.moveTo(width * 0.30, height * 0.18)
                    ctx.lineTo(width * 0.82, height * 0.50)
                    ctx.lineTo(width * 0.30, height * 0.82)
                    ctx.closePath()
                    ctx.fill()
                }
            }
        }
    }

    // Subtle GPU-scaled equalizer badge when current / playing
    Rectangle {
        id: eqBadge
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 4
        width: 18
        height: 16
        radius: 5
        color: "#B8000000"
        opacity: root.showEqualizer ? 1.0 : 0.0
        visible: opacity > 0.01
        scale: root.showEqualizer ? 1.0 : 0.78

        Behavior on opacity {
            NumberAnimation { duration: Motion.dur(Motion.durMicroSlow); easing.type: Motion.curveMicro }
        }
        Behavior on scale {
            SpringAnimation {
                spring: Motion.springMicroK
                damping: Motion.springMicroDamp
                epsilon: Motion.springMicroEps
            }
        }

        NowPlayingEqualizer {
            anchors.centerIn: parent
            active: root.showEqualizer
            playing: root.playing
            barColor: Theme.accent
            barWidth: 2.5
            barSpacing: 2
            maxBarHeight: 10
        }
    }

    // Crisp hairline border
    Rectangle {
        anchors.fill: parent
        radius: root.radius
        color: "transparent"
        border.width: 1
        border.color: Theme.dark ? "#22FFFFFF" : "#16000000"
    }
}
