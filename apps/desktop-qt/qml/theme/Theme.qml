pragma Singleton
import QtQuick

QtObject {
    id: theme

    property bool dark: true

    // Semantic surfaces — aligned with Apple Music macOS Tahoe light & dark
    readonly property color canvasBg: dark ? "#1C1C1E" : "#FFFFFF"
    readonly property color contentBg: dark ? "#1C1C1E" : "#FFFFFF"
    readonly property color sidebarBg: dark ? "#161618" : "#F5F5F7"
    readonly property color canvasBgTop: dark ? "#221D24" : "#FFFFFF"
    readonly property color canvasBgBottom: dark ? "#18181A" : "#FAFAFC"
    readonly property color immersiveBg: "#09090C"

    readonly property color hairline: dark ? "#14FFFFFF" : "#14000000"
    readonly property color rowHover: dark ? "#10FFFFFF" : "#09000000"
    readonly property color rowSelected: dark ? "#24FF375F" : "#12FA2D48"

    // Pill & action controls
    readonly property color pillBg: dark ? "#1FFFFFFF" : "#0D000000"
    readonly property color pillHover: dark ? "#2EFFFFFF" : "#16000000"
    readonly property color pillText: dark ? "#FFFFFF" : "#1D1D1F"
    readonly property color accentPillBg: dark ? "#FF375F" : "#FA2D48"
    readonly property color accentPillText: "#FFFFFF"

    // Backward-compatible layered surface tokens
    readonly property color secondarySurface: dark ? "#242426" : "#F5F5F7"
    readonly property color elevatedSurface: dark ? "#2C2C2E" : "#FFFFFF"
    readonly property color tertiarySurface: dark ? "#363638" : "#EBEBF0"

    readonly property color cardSurface: dark ? "#242426" : "#FFFFFF"
    readonly property color cardHoverSurface: dark ? "#2E2E32" : "#F5F5F7"
    readonly property color cardBorder: dark ? "#1FFFFFFF" : "#14000000"
    readonly property color inputSurface: dark ? "#242426" : "#F2F2F7"
    readonly property color inputBorder: dark ? "#24FFFFFF" : "#1A000000"

    // Typography hierarchy
    readonly property color labelPrimary: dark ? "#FFFFFF" : "#1D1D1F"
    readonly property color labelSecondary: dark ? "#98989F" : "#6E6E73"
    readonly property color labelTertiary: dark ? "#6E6E76" : "#8E8E93"
    readonly property color separator: dark ? "#14FFFFFF" : "#14000000"

    // Brand accent & status
    readonly property color accent: dark ? "#FF375F" : "#FA2D48"
    readonly property color accentHover: dark ? "#FF4F73" : "#E61E3A"
    readonly property color accentSoft: dark ? "#24FF375F" : "#14FA2D48"
    readonly property color accentBorder: dark ? "#59FF375F" : "#42FA2D48"

    readonly property color success: dark ? "#30D158" : "#1E8E3E"
    readonly property color successSoft: dark ? "#2430D158" : "#1A1E8E3E"
    readonly property color warning: dark ? "#FFD60A" : "#C46B00"
    readonly property color warningSoft: dark ? "#26FFD60A" : "#1EC46B00"
    readonly property color danger: dark ? "#FF453A" : "#D92121"
    readonly property color dangerSoft: dark ? "#29FF453A" : "#1AD92121"
    readonly property color info: dark ? "#64D2FF" : "#0A7AFF"
    readonly property color infoSoft: dark ? "#2464D2FF" : "#180A7AFF"

    // Liquid Glass surface tokens — crystal Tahoe glass (GPU blur tier vs Smooth tier)
    readonly property color glassRegularBlurTop: dark ? "#A6242428" : "#B8FFFFFF"
    readonly property color glassRegularBlurBottom: dark ? "#BA1A1A1E" : "#C9F6F6F9"
    readonly property color glassRegularSmoothTop: dark ? "#E8222226" : "#F5FFFFFF"
    readonly property color glassRegularSmoothBottom: dark ? "#EE19191D" : "#F2F4F4F7"

    readonly property color glassElevatedBlurTop: dark ? "#BA2E2E34" : "#CCFFFFFF"
    readonly property color glassElevatedBlurBottom: dark ? "#CC222227" : "#DAF6F6FA"
    readonly property color glassElevatedSmoothTop: dark ? "#F22C2C32" : "#FAFFFFFF"
    readonly property color glassElevatedSmoothBottom: dark ? "#F5212126" : "#F7F5F5F8"

    readonly property color glassClearBlurTop: dark ? "#30FFFFFF" : "#42FFFFFF"
    readonly property color glassClearBlurBottom: dark ? "#1AFFFFFF" : "#26FFFFFF"
    readonly property color glassClearSmoothTop: dark ? "#44282830" : "#52FFFFFF"
    readonly property color glassClearSmoothBottom: dark ? "#2E1A1A22" : "#38FFFFFF"

    // Floating playback capsule ("pill" variant) crystal glass preset
    readonly property color glassPillBlurTop: dark ? "#A32A2A30" : "#B5FFFFFF"
    readonly property color glassPillBlurBottom: dark ? "#BD1B1B20" : "#CCFAFAFD"
    readonly property color glassPillSmoothTop: dark ? "#EB28282E" : "#F2FFFFFF"
    readonly property color glassPillSmoothBottom: dark ? "#F21C1C21" : "#EDF5F5F8"

    // 45-degree Fresnel & specular highlight rims
    readonly property color fresnelBorder: dark ? "#2BFFFFFF" : "#1C000000"
    readonly property color fresnelClearBorder: dark ? "#47FFFFFF" : "#66FFFFFF"
    readonly property color fresnelPillBorder: dark ? "#38FFFFFF" : "#21000000"
    readonly property color specularHighlight: dark ? "#4AFFFFFF" : "#E0FFFFFF"
    readonly property color specularPillHighlight: dark ? "#66FFFFFF" : "#F5FFFFFF"
    readonly property color shadowTint: dark ? "#61000000" : "#1A000000"

    // Font families & integer scale (modern CJK sans-serif first — never fall back to SimSun)
    readonly property string fontFamily: (typeof appFontFamily !== "undefined" && appFontFamily && appFontFamily.length > 0)
        ? appFontFamily : "Microsoft YaHei UI"
    readonly property string fontFallback: "Microsoft YaHei UI"
    readonly property string fontMono: "Consolas"

    readonly property int sizeHero: 30
    readonly property int sizeSection: 19
    readonly property int sizeHeadline: 15
    readonly property int sizeBody: 14
    readonly property int sizeSubhead: 13
    readonly property int sizeCaption: 12

    // Radii & layout geometry
    readonly property real radiusWindow: 14
    readonly property real radiusCard: 14
    readonly property real radiusControl: 10
    readonly property real radiusCover: 10
    readonly property real radiusPill: 999

    readonly property int titleBarHeight: 36
    readonly property int sidebarExpandedWidth: 192
    readonly property int sidebarCollapsedWidth: 60
    readonly property int playbackBarHeight: 46
    readonly property int rightPanelWidth: 256

    function sourceLabel(code) {
        switch (code) {
        case "all": return "全网聚合"
        case "wy":  return "网易云"
        case "tx":  return "QQ音乐"
        case "kg":  return "酷狗"
        case "kw":  return "酷我"
        case "mg":  return "咪咕"
        default:    return code ? code.toUpperCase() : "未知"
        }
    }

    function sourceColor(code) {
        switch (code) {
        case "wy":  return "#E62E2D"
        case "tx":  return "#1EC86B"
        case "kg":  return "#1B8BFF"
        case "kw":  return "#F5A623"
        case "mg":  return "#FF377F"
        default:    return accent
        }
    }
}
