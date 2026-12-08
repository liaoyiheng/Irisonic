import QtQuick
import QtQuick.Effects
import Irisonic

Item {
    id: root

    property real radius: 16
    property string variant: "regular" // "regular" | "clear" | "elevated" | "pill"
    property Item blurSource: null
    property real blurAmount: 0.65
    property bool borderVisible: true
    property bool shadowVisible: true
    property real layoutEpoch: 0

    default property alias contentData: contentLayer.data

    readonly property bool isPill: variant === "pill"
    readonly property bool gpuBlurActive: (typeof renderCapability !== "undefined" && renderCapability !== null)
        && renderCapability.glassEffectsEnabled && root.blurSource !== null && root.width > 1 && root.height > 1

    readonly property color surfaceTopColor: variant === "pill"
        ? (gpuBlurActive ? Theme.glassPillBlurTop : Theme.glassPillSmoothTop)
        : (variant === "clear" ? (gpuBlurActive ? Theme.glassClearBlurTop : Theme.glassClearSmoothTop)
        : (variant === "elevated" ? (gpuBlurActive ? Theme.glassElevatedBlurTop : Theme.glassElevatedSmoothTop)
        : (gpuBlurActive ? Theme.glassRegularBlurTop : Theme.glassRegularSmoothTop)))

    readonly property color surfaceBottomColor: variant === "pill"
        ? (gpuBlurActive ? Theme.glassPillBlurBottom : Theme.glassPillSmoothBottom)
        : (variant === "clear" ? (gpuBlurActive ? Theme.glassClearBlurBottom : Theme.glassClearSmoothBottom)
        : (variant === "elevated" ? (gpuBlurActive ? Theme.glassElevatedBlurBottom : Theme.glassElevatedSmoothBottom)
        : (gpuBlurActive ? Theme.glassRegularBlurBottom : Theme.glassRegularSmoothBottom)))

    readonly property color resolvedBorderColor: variant === "pill"
        ? Theme.fresnelPillBorder
        : (variant === "clear" ? Theme.fresnelClearBorder : Theme.fresnelBorder)

    // Two-layer soft ambient drop shadow (zero shader cost)
    Rectangle {
        visible: root.shadowVisible && root.variant !== "clear"
        anchors.fill: parent
        anchors.topMargin: root.isPill ? 7 : 4; anchors.bottomMargin: root.isPill ? -9 : -5
        anchors.leftMargin: root.isPill ? -2 : 1; anchors.rightMargin: root.isPill ? -2 : 1
        radius: root.radius + (root.isPill ? 3 : 1)
        color: Theme.shadowTint
        opacity: root.isPill ? (Theme.dark ? 0.42 : 0.24) : (root.variant === "elevated" ? 0.50 : 0.30)
        Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durThemeCrossfade); easing.type: Motion.curveMicro } }
    }

    Rectangle {
        visible: root.shadowVisible && root.isPill
        anchors.fill: parent
        anchors.topMargin: 2; anchors.bottomMargin: -3; anchors.leftMargin: 1; anchors.rightMargin: 1
        radius: root.radius + 1
        color: Theme.shadowTint
        opacity: Theme.dark ? 0.50 : 0.28
        Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durThemeCrossfade); easing.type: Motion.curveMicro } }
    }

    // Tier 1 (GPU full glass): lazy-loaded ShaderEffectSource + MultiEffect blur
    Loader {
        id: gpuBackdropLoader
        anchors.fill: parent; active: root.gpuBlurActive; asynchronous: false
        sourceComponent: Item {
            id: blurHost
            anchors.fill: parent
            readonly property point mappedPos: {
                var _epoch = root.layoutEpoch + root.x + root.y + root.width + root.height
                    + (root.parent ? (root.parent.x + root.parent.y + root.parent.width) : 0)
                return root.blurSource ? root.mapToItem(root.blurSource, 0, 0) : Qt.point(0, 0)
            }
            ShaderEffectSource {
                id: backdropCapture
                anchors.fill: parent; sourceItem: root.blurSource; live: true; hideSource: false; recursive: false; visible: false
                sourceRect: Qt.rect(blurHost.mappedPos.x, blurHost.mappedPos.y, root.width, root.height)
            }
            Rectangle {
                id: roundedClipMask
                anchors.fill: parent; radius: root.radius; color: "#FFFFFF"; visible: false; layer.enabled: true
            }
            MultiEffect {
                anchors.fill: parent; source: backdropCapture; blurEnabled: true
                blurMax: root.isPill ? 40 : 32
                blur: root.isPill ? Math.max(root.blurAmount, 0.72) : root.blurAmount
                saturation: root.isPill ? 0.26 : 0.20
                autoPaddingEnabled: false; maskEnabled: true; maskSource: roundedClipMask
                maskThresholdMin: 0.35; maskSpreadAtMin: 0.65
            }
        }
    }

    // Translucent crystal glass body with smooth dark/light theme tint crossfade
    Rectangle {
        id: tintPlate
        anchors.fill: parent; radius: root.radius
        gradient: Gradient {
            GradientStop {
                position: 0.0; color: root.surfaceTopColor
                Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durThemeCrossfade); easing.type: Motion.curveMicro } }
            }
            GradientStop {
                position: 1.0; color: root.surfaceBottomColor
                Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durThemeCrossfade); easing.type: Motion.curveMicro } }
            }
        }
    }

    // Subtle diagonal 45-degree Fresnel luminance sheen
    Rectangle {
        anchors.fill: parent; radius: root.radius; visible: root.variant !== "clear" || !Theme.dark
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Theme.dark ? (root.isPill ? "#1EFFFFFF" : "#14FFFFFF") : (root.isPill ? "#48FFFFFF" : "#30FFFFFF") }
            GradientStop { position: 0.48; color: "#00FFFFFF" }
            GradientStop { position: 1.0; color: Theme.dark ? "#0A000000" : "#08000000" }
        }
    }

    // Crisp 1px top specular refraction crease
    Rectangle {
        anchors.top: parent.top; anchors.topMargin: 1; anchors.left: parent.left; anchors.right: parent.right
        anchors.leftMargin: Math.min(root.radius * 0.65, root.width * 0.18)
        anchors.rightMargin: Math.min(root.radius * 0.65, root.width * 0.18)
        height: 1
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 0.24; color: root.isPill ? Theme.specularPillHighlight : Theme.specularHighlight }
            GradientStop { position: 0.76; color: root.isPill ? Theme.specularPillHighlight : Theme.specularHighlight }
            GradientStop { position: 1.0; color: "transparent" }
        }
    }

    // Delicate inner bottom crystal rim reflection for pill variant
    Rectangle {
        visible: root.isPill
        anchors.bottom: parent.bottom; anchors.bottomMargin: 1; anchors.left: parent.left; anchors.right: parent.right
        anchors.leftMargin: Math.min(root.radius * 0.7, root.width * 0.22)
        anchors.rightMargin: Math.min(root.radius * 0.7, root.width * 0.22)
        height: 1
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 0.35; color: Theme.dark ? "#22FFFFFF" : "#55FFFFFF" }
            GradientStop { position: 0.65; color: Theme.dark ? "#22FFFFFF" : "#55FFFFFF" }
            GradientStop { position: 1.0; color: "transparent" }
        }
    }

    Item { id: contentLayer; anchors.fill: parent }

    // Outer 45-degree Fresnel rim border with smooth dark/light crossfade
    Rectangle {
        visible: root.borderVisible
        anchors.fill: parent; z: 10; radius: root.radius; color: "transparent"
        border.width: 1; border.color: root.resolvedBorderColor
        Behavior on border.color { ColorAnimation { duration: Motion.dur(Motion.durThemeCrossfade); easing.type: Motion.curveMicro } }
    }
}
