import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Irisonic

Item {
    id: root

    property string text: ""
    property string iconName: ""
    property string variant: "ghost" // "ghost" | "pill" | "primary" | "danger" | "glass" | "circle"
    property bool active: false
    property bool loading: false
    property real radius: variant === "circle" ? width / 2 : (variant === "pill" ? 999 : 10)
    property real iconSize: 16
    property int fontSize: Theme.sizeBody
    property int fontWeight: Font.Medium
    property color iconColor: "transparent"
    property color customIconColor: "transparent"
    property color customTextColor: "transparent"
    property color hoverBgOverride: "transparent"
    property string tooltipText: ""
    property int horizontalPadding: text.length > 0 ? 14 : 8

    signal clicked()

    readonly property bool hovered: mouseArea.containsMouse
    readonly property bool pressed: mouseArea.pressed

    implicitWidth: Math.max(variant === "circle" ? 36 : 32, rowContent.implicitWidth + horizontalPadding * 2)
    implicitHeight: variant === "circle" ? 36 : 34
    opacity: enabled ? 1.0 : 0.42

    scale: pressed ? Motion.pressScaleButton : (hovered && enabled ? Motion.hoverScaleButton : 1.0)
    Behavior on scale {
        SpringAnimation {
            spring: Motion.springMicroK
            damping: Motion.springMicroDamp
            epsilon: Motion.springMicroEps
        }
    }

    readonly property color resolvedBg: {
        if (hoverBgOverride.a > 0 && hovered)
            return hoverBgOverride
        if (variant === "primary")
            return pressed ? Theme.accent : (hovered ? Theme.accentHover : Theme.accent)
        if (variant === "danger")
            return hovered ? Theme.danger : Theme.dangerSoft
        if (active)
            return variant === "pill" ? Theme.accentPillBg : Theme.accentSoft
        if (variant === "glass")
            return hovered ? (Theme.dark ? "#38FFFFFF" : "#24000000") : (Theme.dark ? "#22FFFFFF" : "#12000000")
        if (variant === "pill")
            return hovered ? Theme.pillHover : Theme.pillBg
        if (variant === "circle")
            return hovered ? (Theme.dark ? "#2CFFFFFF" : "#1A000000") : (Theme.dark ? "#18FFFFFF" : "#0D000000")
        return hovered ? Theme.rowHover : "transparent"
    }

    readonly property color resolvedFg: {
        if (customTextColor.a > 0)
            return customTextColor
        if (variant === "primary" || (active && variant === "pill"))
            return Theme.accentPillText
        if (variant === "danger")
            return hovered ? "#FFFFFF" : Theme.danger
        if (active)
            return Theme.accent
        if (variant === "glass")
            return "#FFFFFF"
        if (variant === "pill")
            return Theme.pillText
        return Theme.labelPrimary
    }

    readonly property color resolvedIconColor: iconColor.a > 0
        ? iconColor
        : (customIconColor.a > 0 ? customIconColor : resolvedFg)

    // Apple Music macOS Tahoe SVG icon catalog (24x24 viewBox, uniform stroke)
    readonly property var svgCatalog: ({
        home: "<path d='M3.5 10.8L12 3.8l8.5 7'/><path d='M5.5 9.5v9.8a1.2 1.2 0 0 0 1.2 1.2h10.6a1.2 1.2 0 0 0 1.2-1.2V9.5'/><path d='M9.8 20.5v-5.3a1.2 1.2 0 0 1 1.2-1.2h2a1.2 1.2 0 0 1 1.2 1.2v5.3'/>",
        newBrowse: "<rect x='3.8' y='3.8' width='6.8' height='6.8' rx='1.8'/><rect x='13.4' y='3.8' width='6.8' height='6.8' rx='1.8'/><rect x='3.8' y='13.4' width='6.8' height='6.8' rx='1.8'/><rect x='13.4' y='13.4' width='6.8' height='6.8' rx='1.8'/>",
        search: "<circle cx='10.8' cy='10.8' r='6.6'/><path d='M15.8 15.8L20.5 20.5'/>",
        sources: "<circle cx='12' cy='12' r='1.7' fill='{C}' stroke='none'/><path d='M8.5 8.5a5 5 0 0 0 0 7M15.5 8.5a5 5 0 0 1 0 7'/><path d='M5.6 5.6a9.1 9.1 0 0 0 0 12.8M18.4 5.6a9.1 9.1 0 0 1 0 12.8'/>",
        recent: "<circle cx='12' cy='12' r='8.2'/><path d='M12 7.6v4.6l3.2 2'/>",
        artists: "<circle cx='16' cy='7.6' r='2.9'/><path d='M13.3 9.2l2.1 2.1M13.6 10.1l-6.8 6.8a1.4 1.4 0 0 0 2 2l6.8-6.8'/><path d='M5.0 19.6l1.8-1.8'/>",
        albums: "<rect x='4.2' y='6.4' width='15.6' height='13.6' rx='2.4'/><path d='M7.2 3.8h9.6'/><circle cx='12' cy='13.2' r='2.4'/>",
        songs: "<path d='M10 17.5V6.6l9.5-2.1v10.8'/><circle cx='7.5' cy='17.5' r='2.5' fill='{C}' stroke='none'/><circle cx='17' cy='15.3' r='2.5' fill='{C}' stroke='none'/>",
        playlists: "<path d='M4 6.5h10.5M4 11.5h7.5M4 16.5h6.5'/><path d='M15.5 16.5V9.2l4.5-1.1v6.9'/><circle cx='13.8' cy='16.8' r='1.7' fill='{C}' stroke='none'/><circle cx='18.3' cy='15.4' r='1.7' fill='{C}' stroke='none'/>",
        star: "<path d='M12 3.6l2.45 5.05 5.55.8-4.02 3.92.95 5.53L12 16.3l-4.93 2.6.95-5.53-4.02-3.92 5.55-.8z'/>",
        starFilled: "<path fill='{C}' stroke='{C}' stroke-width='1.15' stroke-linejoin='round' d='M12 3.8l2.42 4.95 5.46.79-3.95 3.85.93 5.43L12 16.25l-4.86 2.57.93-5.43-3.95-3.85 5.46-.79z'/>",
        shuffle: "<path d='M3.5 7.2h3.4c1.6 0 2.7.8 3.8 2.4l2.6 4.8c1.1 1.6 2.2 2.4 3.8 2.4h2.7'/><path d='M17.3 14.3L20 16.8l-2.7 2.5'/><path d='M3.5 16.8h3.4c1.2 0 2.1-.5 3-1.4M13.8 8.7c.9-1 1.9-1.5 3.3-1.5h2.7'/><path d='M17.3 4.7L20 7.2l-2.7 2.5'/>",
        repeat: "<path d='M17.2 4.6L20 7.2l-2.8 2.6'/><path d='M4 11.5V10a2.8 2.8 0 0 1 2.8-2.8H19.6'/><path d='M6.8 19.4L4 16.8l2.8-2.6'/><path d='M20 12.5V14a2.8 2.8 0 0 1-2.8 2.8H4.4'/>",
        repeatOne: "<path d='M17.2 3.8L20 6.4 17.2 9'/><path d='M4 11V9.2a2.8 2.8 0 0 1 2.8-2.8H19.6'/><path d='M6.8 20.2L4 17.6 6.8 15'/><path d='M20 13v1.8a2.8 2.8 0 0 1-2.8 2.8H4.4'/><path d='M11.1 10.3l1.2-.8v4.8'/>",
        prev: "<rect x='4.2' y='6' width='2.4' height='12' rx='1.1' fill='{C}' stroke='none'/><path fill='{C}' stroke='none' d='M18.8 6.4c.7-.4 1.5.1 1.5.9v9.4c0 .8-.8 1.3-1.5.9l-9.2-4.7a1 1 0 0 1 0-1.8z'/>",
        play: "<path fill='{C}' stroke='none' d='M7.2 5.3c0-.9 1-1.5 1.8-1l11.2 6.7c.7.4.7 1.6 0 2L9 19.7c-.8.5-1.8-.1-1.8-1z'/>",
        pause: "<rect x='6.2' y='5' width='4.2' height='14' rx='1.5' fill='{C}' stroke='none'/><rect x='13.6' y='5' width='4.2' height='14' rx='1.5' fill='{C}' stroke='none'/>",
        next: "<rect x='17.4' y='6' width='2.4' height='12' rx='1.1' fill='{C}' stroke='none'/><path fill='{C}' stroke='none' d='M5.2 6.4c-.7-.4-1.5.1-1.5.9v9.4c0 .8.8 1.3 1.5.9l9.2-4.7a1 1 0 0 0 0-1.8z'/>",
        lyrics: "<path d='M6.8 4.2h10.4a3.2 3.2 0 0 1 3.2 3.2v6.4a3.2 3.2 0 0 1-3.2 3.2h-5.8l-3.1 2.7c-.42.36-1.08.06-1.08-.5V17H6.8a3.2 3.2 0 0 1-3.2-3.2V7.4a3.2 3.2 0 0 1 3.2-3.2z'/><circle cx='9.35' cy='9.45' r='1.55' fill='{C}' stroke='none'/><path fill='{C}' stroke='none' d='M10.88 9.55C10.95 11.55 9.95 12.9 8.45 13.45C8.18 13.54 7.98 13.24 8.15 13.02C8.92 12.18 9.38 11.45 9.45 10.55Z'/><circle cx='14.55' cy='9.45' r='1.55' fill='{C}' stroke='none'/><path fill='{C}' stroke='none' d='M16.08 9.55C16.15 11.55 15.15 12.9 13.65 13.45C13.38 13.54 13.18 13.24 13.35 13.02C14.12 12.18 14.58 11.45 14.65 10.55Z'/>",
        queue: "<path fill='{C}' stroke='none' d='M4 5.5c0-.62.68-1 1.2-.68l3.7 2.2c.5.3.5 1.06 0 1.36l-3.7 2.2c-.52.32-1.2-.06-1.2-.68z'/><path d='M11.2 7.7h9M4.2 13.2h16M4.2 18.2h13.2'/>",
        volume: "<path fill='{C}' stroke='none' d='M3.2 9.4h3.3l4.6-3.7c.6-.48 1.4-.05 1.4.72v11.16c0 .77-.8 1.2-1.4.72l-4.6-3.7H3.2a1 1 0 0 1-1-1v-3.2a1 1 0 0 1 1-1z'/><path d='M15.4 9.2a4.0 4.0 0 0 1 0 5.6M18.1 6.7a7.4 7.4 0 0 1 0 10.6'/>",
        volumeMute: "<path fill='{C}' stroke='none' d='M3.2 9.4h3.3l4.6-3.7c.6-.48 1.4-.05 1.4.72v11.16c0 .77-.8 1.2-1.4.72l-4.6-3.7H3.2a1 1 0 0 1-1-1v-3.2a1 1 0 0 1 1-1z'/><path d='M15.8 9.6l4.4 4.8M20.2 9.6l-4.4 4.8'/>",
        sidebar: "<rect x='3.4' y='4.6' width='17.2' height='14.8' rx='2.6'/><path d='M9.4 4.6v14.8M6 8.6h1.2M6 12h1.2M6 15.4h1.2'/>",
        back: "<path d='M15 5.5L8.5 12 15 18.5'/>",
        plus: "<path d='M12 5v14M5 12h14'/>",
        more: "<circle cx='6' cy='12' r='1.65' fill='{C}' stroke='none'/><circle cx='12' cy='12' r='1.65' fill='{C}' stroke='none'/><circle cx='18' cy='12' r='1.65' fill='{C}' stroke='none'/>",
        close: "<path d='M6.2 6.2l11.6 11.6M17.8 6.2L6.2 17.8'/>",
        sun: "<circle cx='12' cy='12' r='4.2'/><path d='M12 3.2v2.2M12 18.6v2.2M3.2 12h2.2M18.6 12h2.2M5.8 5.8l1.6 1.6M16.6 16.6l1.6 1.6M18.2 5.8l-1.6 1.6M7.4 16.6l-1.6 1.6'/>",
        moon: "<path fill='{C}' stroke='none' d='M19.8 14.9A7.8 7.8 0 0 1 9.1 4.2a8.2 8.2 0 1 0 10.7 10.7z'/>",
        check: "<path d='M5 12.6l4.6 4.8L19.2 7'/>",
        trash: "<path d='M4.8 6.8h14.4M9.4 4.2h5.2M7 6.8l.9 12a1.6 1.6 0 0 0 1.6 1.4h5a1.6 1.6 0 0 0 1.6-1.4l.9-12'/>",
        chevronLeft: "<path d='M14.8 5.8L8.6 12l6.2 6.2'/>",
        chevronRight: "<path d='M9.2 5.8L15.4 12l-6.2 6.2'/>",
        filter: "<path d='M4.2 7h15.6M7 12h10M9.8 17h4.4'/>",
        chevronDown: "<path d='M6 9.2L12 15.2l6-6'/>",
        discover: "<circle cx='12' cy='12' r='8.4'/><path fill='{C}' stroke='none' d='M9 15l1.6-4.4L15 9l-1.6 4.4z'/>",
        minimize: "<path d='M5.5 12h13'/>",
        maximize: "<rect x='5.5' y='5.5' width='13' height='13' rx='2'/>",
        restore: "<rect x='5' y='7.5' width='10.5' height='10.5' rx='1.6'/><path d='M8.5 7.5V6a1.5 1.5 0 0 1 1.5-1.5h7.5A1.5 1.5 0 0 1 19 6v7.5a1.5 1.5 0 0 1-1.5 1.5H16'/>",
        collapse: "<path d='M6 9.2L12 15.2l6-6'/>",
        expand: "<path d='M6 14.8L12 8.8l6 6'/>",
        upload: "<path d='M12 16.5V5.5M7.5 9.8L12 5.2l4.5 4.6M5 19.2h14'/>",
        globe: "<circle cx='12' cy='12' r='8.4'/><path d='M3.8 12h16.4M12 3.6c2.6 2.6 2.6 14.2 0 16.8M12 3.6c-2.6 2.6-2.6 14.2 0 16.8'/>",
        refresh: "<path d='M19.2 12a7.2 7.2 0 1 1-2.1-5.1'/><path d='M17.4 3.8v3.6h-3.6'/>",
        equalizer: "<path d='M6 4.5v8.2M6 16.9v2.6'/><circle cx='6' cy='14.8' r='2.1'/><path d='M12 4.5v2.2M12 10.9v8.6'/><circle cx='12' cy='8.8' r='2.1'/><path d='M18 4.5v7.0M18 15.7v3.8'/><circle cx='18' cy='13.6' r='2.1'/>",
        expandFullscreen: "<path d='M14.5 4.8h4.7v4.7M19.2 4.8l-5.6 5.6M9.5 19.2H4.8v-4.7M4.8 19.2l5.6-5.6'/>",
        translateLyrics: "<path d='M4.2 5.2h9.2a2.4 2.4 0 0 1 2.4 2.4v5.2a2.4 2.4 0 0 1-2.4 2.4H8.6l-2.6 2.1c-.34.28-.85.04-.85-.4V15.2H4.2a2.4 2.4 0 0 1-2.4-2.4V7.6a2.4 2.4 0 0 1 2.4-2.4z'/><path d='M6.2 8.4h5.2M8.8 7.3v1.1M10.4 8.4c-.3 1.8-1.4 3.1-3.4 4.0M7.4 9.7c.7 1.0 1.7 1.9 3.0 2.6'/><path d='M15.8 10.2h4.0a2.2 2.2 0 0 1 2.2 2.2v4.4a2.2 2.2 0 0 1-2.2 2.2h-.9v1.5c0 .4-.48.62-.8.36l-2.1-1.86h-3.6a2.2 2.2 0 0 1-2.2-2.2v-.6'/><path d='M15.1 17.0l1.9-4.6 1.9 4.6M15.7 15.6h2.6'/>",
        translateDoc: "<rect x='3.6' y='4.2' width='16.8' height='15.6' rx='3.2'/><path d='M8.4 15.4l3.6-7.6 3.6 7.6M9.6 13.0h4.8'/>",
        pronunciation: "<path d='M5.6 4.6h12.8a2.8 2.8 0 0 1 2.8 2.8v6.8a2.8 2.8 0 0 1-2.8 2.8h-6.4l-3.4 2.8c-.4.32-1.0.04-1.0-.48V17H5.6a2.8 2.8 0 0 1-2.8-2.8V7.4a2.8 2.8 0 0 1 2.8-2.8z'/><path d='M7.8 9.8h8.4M7.8 13.0h5.2'/>",
        miniPlayer: "<rect x='3.2' y='4.6' width='17.6' height='14.8' rx='2.8'/><rect x='11.2' y='11.2' width='6.8' height='5.4' rx='1.4' fill='{C}' stroke='none'/>",
        pin: "<path d='M14.4 4.4l5.2 5.2'/><path d='M15.4 5.4l-4 4c-1.6-.6-3.2-.3-4.2.7l6.7 6.7c1-1 1.3-2.6.7-4.2l4-4'/><path d='M10.5 13.5l-5.3 5.3'/>",
        download: "<path d='M12 4.6v10.2M7.8 10.8L12 15l4.2-4.2'/><path d='M4.8 16.4v1.4a1.6 1.6 0 0 0 1.6 1.6h11.2a1.6 1.6 0 0 0 1.6-1.6v-1.4'/>",
        folder: "<path d='M3.6 7.4a2 2 0 0 1 2-2h4.1l1.8 2h6.9a2 2 0 0 1 2 2v7.2a2 2 0 0 1-2 2H5.6a2 2 0 0 1-2-2z'/>",
        cloud: "<path d='M7.2 18.6h10.2a4.2 4.2 0 0 0 .8-8.3A5.8 5.8 0 0 0 6.8 8.6a4.5 4.5 0 0 0 .4 10z'/>",
        share: "<path d='M12 14.8V4.4M8.2 8.2L12 4.4l3.8 3.8'/><path d='M5.5 11.4v6.4a2 2 0 0 0 2 2h9a2 2 0 0 0 2-2v-6.4'/>",
        inbox: "<path d='M4.2 13.2l2.1-6.8A2 2 0 0 1 8.2 5h7.6a2 2 0 0 1 1.9 1.4l2.1 6.8'/><path d='M4.2 13.2v4.6a2 2 0 0 0 2 2h11.6a2 2 0 0 0 2-2v-4.6h-4.6l-1.4 2.4h-3.6l-1.4-2.4z'/>",
        user: "<circle cx='12' cy='8.2' r='3.6'/><path d='M4.8 19.6a7.2 7.2 0 0 1 14.4 0'/>",
        users: "<circle cx='9.2' cy='8.6' r='3.1'/><path d='M3.6 19.2a5.8 5.8 0 0 1 11.2 0'/><circle cx='16.4' cy='9.4' r='2.4'/><path d='M16.8 14.4a4.6 4.6 0 0 1 3.8 4.8'/>",
        device: "<rect x='4.2' y='4.6' width='15.6' height='11.2' rx='2'/><path d='M8.8 19.4h6.4M12 15.8v3.6'/>",
        logout: "<path d='M10.2 5H6.8a2 2 0 0 0-2 2v10a2 2 0 0 0 2 2h3.4'/><path d='M15.6 8.4L19.4 12l-3.8 3.6M19 12H9.6'/>",
        send: "<path d='M20.2 4.2L10.4 14'/><path d='M20.2 4.2l-5.6 15.6-4.2-5.8-5.8-4.2z'/>",
        heart: "<path d='M12 19.4s-7.4-4.5-7.4-9.6A4.2 4.2 0 0 1 12 6.8a4.2 4.2 0 0 1 7.4 3c0 5.1-7.4 9.6-7.4 9.6z'/>",
        heartFilled: "<path fill='{C}' stroke='{C}' stroke-width='1.1' d='M12 19.4s-7.4-4.5-7.4-9.6A4.2 4.2 0 0 1 12 6.8a4.2 4.2 0 0 1 7.4 3c0 5.1-7.4 9.6-7.4 9.6z'/>",
        laptop: "<rect x='4.4' y='5.4' width='15.2' height='10.4' rx='1.8'/><path d='M2.8 18.6h18.4'/>",
        phone: "<rect x='7.2' y='3.6' width='9.6' height='16.8' rx='2.2'/><path d='M10.8 17.2h2.4'/>",
        power: "<path d='M12 3.8v7.6'/><path d='M7.2 6.6a7.4 7.4 0 1 0 9.6 0'/>"
    })

    function buildSvgUri(name, c) {
        if (!name || name.length === 0)
            return ""
        var body = svgCatalog[name] || "<circle cx='12' cy='12' r='4' fill='{C}' stroke='none'/>"
        var rgb = "rgb(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255) + ")"
        var alpha = Math.max(0, Math.min(1, c.a)).toFixed(3)
        var resolvedBody = body.split("{C}").join(rgb)
        var svg = "<svg xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24'>"
            + "<g fill='none' stroke='" + rgb + "' stroke-width='1.85' stroke-linecap='round' stroke-linejoin='round' opacity='" + alpha + "'>"
            + resolvedBody + "</g></svg>"
        return "data:image/svg+xml;utf8," + encodeURIComponent(svg)
    }

    Rectangle {
        anchors.fill: parent
        radius: root.radius
        color: root.resolvedBg
        border.width: (root.variant === "pill" && !root.active) || root.variant === "glass" ? 1 : 0
        border.color: root.variant === "glass" ? Theme.fresnelClearBorder : Theme.hairline

        Behavior on color {
            ColorAnimation { duration: Motion.dur(Motion.durMicro); easing.type: Motion.curveMicro }
        }
    }

    RowLayout {
        id: rowContent
        anchors.centerIn: parent
        spacing: root.text.length > 0 && (root.iconName.length > 0 || root.loading) ? 7 : 0

        Canvas {
            id: spinnerCanvas
            visible: root.loading
            Layout.preferredWidth: root.iconSize
            Layout.preferredHeight: root.iconSize
            onPaint: {
                var ctx = getContext("2d")
                ctx.reset()
                ctx.lineWidth = 2.0
                ctx.lineCap = "round"
                ctx.strokeStyle = root.resolvedIconColor
                var r = Math.min(width, height) * 0.38
                ctx.beginPath()
                ctx.arc(width / 2, height / 2, r, 0, Math.PI * 1.45)
                ctx.stroke()
            }
            RotationAnimator on rotation {
                running: root.loading && root.visible && Window.visibility !== Window.Minimized
                from: 0
                to: 360
                duration: 820
                loops: Animation.Infinite
            }
            onVisibleChanged: if (visible) requestPaint()
        }

        Image {
            id: vectorIcon
            visible: !root.loading && root.iconName.length > 0
            Layout.preferredWidth: root.iconSize
            Layout.preferredHeight: root.iconSize
            source: root.buildSvgUri(root.iconName, root.resolvedIconColor)
            sourceSize: Qt.size(Math.max(24, Math.round(root.iconSize * 2)), Math.max(24, Math.round(root.iconSize * 2)))
            fillMode: Image.PreserveAspectFit
            smooth: true
            mipmap: true
            cache: true
        }

        Text {
            visible: root.text.length > 0
            text: root.text
            color: root.resolvedFg
            font.family: Theme.fontFamily
            font.pixelSize: root.fontSize
            font.weight: root.fontWeight
            verticalAlignment: Text.AlignVCenter
        }
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: if (root.enabled && !root.loading) root.clicked()
    }

    IrisonicToolTip {
        visible: root.hovered && root.tooltipText.length > 0
        text: root.tooltipText
    }
}
