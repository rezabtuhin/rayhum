pragma Singleton
import QtQuick

QtObject {
    // Driven reactively from Main.qml via appSettings & windowHelper
    property bool isDark: true
    property string customAccent: ""
    property bool nativeBlur: true
    property int activeWindowRadius: 0

    // =========================================================================
    // GLASSMORPHIC WINDOW SURFACES (Matched to Smoked Obsidian & Milky Frost)
    // =========================================================================
    // Left frosted sidebar column (deeper translucency so blurred wallpaper breathes through)
    readonly property color sidebarGlass: isDark
        ? (nativeBlur ? "#A6131315" : "#F2151517")
        : (nativeBlur ? "#A6EDF1F5" : "#F2EAEFF4")
    readonly property color sidebarGlassTop: isDark
        ? (nativeBlur ? "#B218181B" : "#F51A1A1D")
        : (nativeBlur ? "#B6F4F7FA" : "#F5F0F4F8")
    readonly property color sidebarGlassBottom: isDark
        ? (nativeBlur ? "#9E101012" : "#F0121214")
        : (nativeBlur ? "#9CE4EAEF" : "#EEE3E9F0")

    // Right main content glass pane (warmer neutral smoked charcoal dark / airy silver frost light)
    readonly property color contentGlass: isDark
        ? (nativeBlur ? "#D2232325" : "#FA232325")
        : (nativeBlur ? "#C8E6EBF1" : "#F8E8ECF2")
    readonly property color contentGlassTop: isDark
        ? (nativeBlur ? "#D8272729" : "#FA272729")
        : (nativeBlur ? "#D4EEF2F7" : "#FAEEF2F7")
    readonly property color contentGlassBottom: isDark
        ? (nativeBlur ? "#CC1F1F21" : "#F81F1F21")
        : (nativeBlur ? "#C2DFE5EC" : "#F5E1E7EE")

    // Vertical split hairline between sidebar glass & content glass
    readonly property color splitDivider: isDark ? "#20FFFFFF" : "#80FFFFFF"
    readonly property color splitDividerShadow: isDark ? "#40000000" : "#12000000"
    readonly property color windowRim: isDark ? "#2BFFFFFF" : "#C8FFFFFF"

    // Sidebar frosted pill selection (outline glass pill matching Finder glassmorphism)
    readonly property color sidebarActiveFill: isDark ? "#15FFFFFF" : "#A6FFFFFF"
    readonly property color sidebarActiveRim: isDark ? "#3CFFFFFF" : "#EEFFFFFF"
    readonly property color sidebarHoverFill: isDark ? "#0CFFFFFF" : "#52FFFFFF"
    readonly property color sidebarHoverRim: isDark ? "#1AFFFFFF" : "#78FFFFFF"

    // Core Adaptive Surface Palette (for inner grouped cards, rows & fallback surfaces)
    readonly property color canvas: isDark ? "#232325" : "#E8ECF2"
    readonly property color chrome: "transparent"
    readonly property color chromeInactive: "transparent"
    readonly property color panel: isDark ? "#12FFFFFF" : "#7CFFFFFF"
    readonly property color panelSolid: isDark ? "#2A2A2D" : "#F1F4F8"
    readonly property color panelHover: isDark ? "#1BFFFFFF" : "#A2FFFFFF"
    readonly property color panelActive: isDark ? "#24FFFFFF" : "#C6FFFFFF"
    readonly property color rowAlt: isDark ? "#09FFFFFF" : "#3EFFFFFF"
    readonly property color hairline: isDark ? "#1AFFFFFF" : "#70FFFFFF"
    readonly property color hairlineSubtle: isDark ? "#12FFFFFF" : "#14000000"
    readonly property color hairlineStrong: isDark ? "#2EFFFFFF" : "#B4FFFFFF"

    // Liquid Glass Capsule & Floating Overlay Materials
    readonly property color capsuleBg: isDark ? "#0FFFFFFF" : "#68FFFFFF"
    readonly property color capsuleHover: isDark ? "#1BFFFFFF" : "#96FFFFFF"
    readonly property color capsulePressed: isDark ? "#26FFFFFF" : "#BCFFFFFF"
    readonly property color capsuleBorder: isDark ? "#26FFFFFF" : "#B8FFFFFF"
    readonly property color capsuleSheen: isDark ? "#18FFFFFF" : "#DDFFFFFF"
    readonly property color glassFill: isDark ? "#DA19191B" : "#E0F2F5F9"
    readonly property color glassFillStrong: isDark ? "#EB1C1C1E" : "#EEF5F7FA"
    readonly property color glassRim: isDark ? "#32FFFFFF" : "#DCFFFFFF"

    // Typography Ink (crisp contrast over smoked dark & frosted silver light glass)
    readonly property color ink: isDark ? "#F5F5F7" : "#141518"
    readonly property color inkSoft: isDark ? "#D0D0D4" : "#34363D"
    readonly property color muted: isDark ? "#8E8E93" : "#606470"
    readonly property color subtle: isDark ? "#66666C" : "#7E8390"

    // Playback & Primary CTA Accent (user-customizable; defaults to luminous Glass Blue)
    readonly property bool hasCustomAccent: customAccent.length > 0
    readonly property color accent: hasCustomAccent ? Qt.color(customAccent) : (isDark ? "#4C8BFF" : "#2E73FF")
    readonly property color accentHover: hasCustomAccent
        ? (isDark ? Qt.lighter(accent, 1.12) : Qt.darker(accent, 1.12))
        : (isDark ? "#669DFF" : "#1E60E8")
    readonly property color accentMuted: Qt.rgba(accent.r, accent.g, accent.b, isDark ? 0.22 : 0.14)
    readonly property color onAccent: (0.299 * accent.r + 0.587 * accent.g + 0.114 * accent.b) > 0.68 ? "#111318" : "#FFFFFF"
    readonly property color closeHover: "#FF3B30"
    readonly property color closePressed: "#D72D23"

    // Title-bar & overlay button surfaces adapted to chrome luminance
    readonly property color chromeBtnHover: isDark ? "#1BFFFFFF" : "#70FFFFFF"
    readonly property color chromeBtnPressed: isDark ? "#28FFFFFF" : "#A2FFFFFF"
    readonly property color dialogBackdrop: isDark ? "#8808080A" : "#3810141C"

    // Scrollbar thumb colors
    readonly property color scrollThumb: isDark ? "#52D4D4D8" : "#34141518"
    readonly property color scrollThumbHover: isDark ? "#86F5F5F7" : "#56141518"
    readonly property color scrollThumbPressed: isDark ? "#B8F5F5F7" : "#7A141518"

    // Scrims for Theater Overlay (always dark cinema scrims over video/album art)
    readonly property color scrimDark: "#E6090A0D"
    readonly property color scrimMid: "#80090A0D"
    readonly property color scrimTransparent: "#00090A0D"

    // Typography Families (unified Inter everywhere)
    readonly property string fontDisplay: "Inter"
    readonly property string fontBody: "Inter"
    readonly property string fontMono: "Inter"

    // Radii Hierarchy (crisp modern concentric geometry)
    readonly property int radiusWindow: 10
    readonly property int radiusSidebar: 10
    readonly property int radiusHero: 14
    readonly property int radiusCard: 10
    readonly property int radiusControl: 10
    readonly property int radiusTrack: 4

    // Layout Metrics
    readonly property int titleBarHeight: 44
    readonly property int sidebarWidth: 236
    readonly property int sidebarCollapsedWidth: 68
    readonly property int miniPlayerHeight: 96
    readonly property int pagePadding: 26
    readonly property int resizeMargin: 5

    // Motion
    readonly property int animFast: 130
    readonly property int animNormal: 220
    readonly property int animSlow: 320
}
