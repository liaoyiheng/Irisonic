pragma Singleton
import QtQuick

QtObject {
    id: motion

    // Global accessibility / smooth-tier multiplier (1.0 normal; 0.01 if reduced motion later added)
    property real scaleFactor: 1.0
    function dur(ms) { return Math.max(1, Math.round(ms * scaleFactor)) }

    // ── Tier 1: MICRO (120-160ms) — hover, press tactile, focus rings, slider height ──
    readonly property int durMicro: 130
    readonly property int durMicroSlow: 160
    readonly property int curveMicro: Easing.OutCubic
    readonly property real springMicroK: 6.2        // SpringAnimation.spring
    readonly property real springMicroDamp: 0.56    // SpringAnimation.damping
    readonly property real springMicroEps: 0.002

    // ── Tier 2: SNAPPY (220-280ms) — sidebar pill glide, segmented tabs, toggles, popovers ──
    readonly property int durSnappy: 240
    readonly property int durSnappySlow: 280
    readonly property int durCoverFade: 260
    readonly property int curveSnappy: Easing.OutQuart
    readonly property int curveOvershoot: Easing.OutBack
    readonly property real overshootSnappy: 1.15    // Easing.overshoot for micro-pop (fav star, badge)
    readonly property real springSnappyK: 4.8
    readonly property real springSnappyDamp: 0.54   // subtle crisp settle (~3% overshoot)
    readonly property real springSnappyEps: 0.002

    // ── Tier 3: FLUID (360-460ms) — route push/pop, right drawer, shelf paging, lyric follow ──
    readonly property int durFluid: 380
    readonly property int durFluidSlow: 450
    readonly property int curveFluid: Easing.OutQuint
    readonly property real springFluidK: 3.6
    readonly property real springFluidDamp: 0.58    // overdamped-feel silky glide, zero oscillation
    readonly property real springFluidEps: 0.001

    // ── Tier 4: CINEMATIC (520-680ms) — immersive player open/close, art breathe, backdrop crossfade ──
    readonly property int durCinematic: 540
    readonly property int durBackdropCrossfade: 680
    readonly property int durThemeCrossfade: 260
    readonly property int curveCinematic: Easing.OutExpo
    readonly property real springArtBreatheK: 3.0
    readonly property real springArtBreatheDamp: 0.44  // Apple Music signature plush album scale bounce
    readonly property real springArtBreatheEps: 0.001

    // ── Press & Hover Scale Tokens ──
    readonly property real pressScaleButton: 0.93
    readonly property real hoverScaleButton: 1.03
    readonly property real pressScaleRow: 0.992
    readonly property real hoverScaleCard: 1.022
    readonly property real artPausedScale: 0.935
    readonly property real artPlayingScale: 1.0
}
