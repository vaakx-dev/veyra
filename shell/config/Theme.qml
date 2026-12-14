pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "JsonConfig.js" as JsonConfig
import "Source.js" as Source

Singleton {
    id: theme

    readonly property string homeDir: Quickshell.env("HOME") || "/root"
    readonly property string defaultPath: Quickshell.env("VEYRA_DEFAULT_THEME") || Source.root + "/config/veyra/theme.json"
    readonly property string userDir: expandHome(Quickshell.env("VEYRA_CONFIG_DIR") || (homeDir + "/.config/veyra"))
    readonly property string userPath: userDir + "/theme.json"

    property var baseData: ({})
    property var userData: ({})
    property var data: ({})

    readonly property string name: (data && data.name) ? String(data.name) : "veyra-dim"
    readonly property string mode: (data && data.mode) ? String(data.mode) : "dim"

    readonly property bool contrast: Config.nested("accessibility", "contrast", false)
    readonly property color bg: contrast ? (mode === "light" ? "white" : "black") : colorOfKeys(["bg", "frame"], "#222325")
    readonly property color frame: bg
    readonly property color canvas: colorOfKeys(["canvas"], "#222325")
    readonly property color surface: colorOfKeys(["surface"], "#2c2d30")
    readonly property color surfaceAlt: colorOfKeys(["surfaceAlt", "raised", "surfaceElevated"], "#37383c")
    readonly property color raised: surfaceAlt
    readonly property color surfaceElevated: surfaceAlt
    readonly property color surfaceHover: colorOfKeys(["surfaceHover", "surfaceAlt", "raised"], "#424347")
    readonly property color border: colorOfKeys(["border"], "#434447")
    readonly property color hairline: contrast ? (mode === "light" ? "black" : "white") : colorOfKeys(["hairline", "borderAlpha", "border"], "#f2f2f214")
    readonly property color borderFocus: colorOfKeys(["borderFocus"], "#797a7d")
    readonly property color fg: contrast ? (mode === "light" ? "black" : "white") : colorOfKeys(["fg"], "#f1f1f1")
    readonly property color onAccent: colorOfKeys(["onAccent", "accentFg"], "#161616")
    readonly property color accentFg: onAccent
    readonly property color fgMuted: contrast ? (mode === "light" ? "black" : "white") : colorOfKeys(["fgMuted"], "#bdbcbe")
    readonly property color fgSubtle: contrast ? (mode === "light" ? "black" : "white") : colorOfKeys(["fgSubtle"], "#a0a0a4")
    readonly property color accent: colorOfKeys(["accent"], "#eeeeec")
    readonly property color highlight: Qt.rgba(fg.r, fg.g, fg.b, 0.07)
    readonly property color selection: Qt.tint(bg, Qt.rgba(accent.r, accent.g, accent.b, 0.16))
    readonly property color danger: colorOfKeys(["danger"], "#f09595")
    readonly property color warning: colorOfKeys(["warning"], "#e3b379")
    readonly property color success: colorOfKeys(["success"], "#90caa3")
    readonly property color scrim: colorOfKeys(["scrim"], "#00000099")

    readonly property string fontSans: nestedKeys("typography", ["fontSans", "uiFamily"], "Inter")
    readonly property string fontMono: nestedKeys("typography", ["fontMono", "monoFamily"], "JetBrainsMono Nerd Font")
    readonly property string uiFamily: fontSans
    readonly property string monoFamily: fontMono
    readonly property int fontSize: nestedKeys("typography", ["fontSize", "sizeMd"], 14)
    readonly property int sizeXs: nestedKeys("typography", ["sizeXs"], 12)
    readonly property int sizeSm: nestedKeys("typography", ["sizeSm"], 13)
    readonly property int sizeMd: fontSize
    readonly property int sizeLg: nestedKeys("typography", ["sizeLg"], 16)
    readonly property int sizeXl: nestedKeys("typography", ["sizeXl"], 22)
    readonly property int weightRegular: nestedKeys("typography", ["weightRegular"], 400)
    readonly property int weightMedium: nestedKeys("typography", ["weightMedium"], 500)
    readonly property int weightSemibold: nestedKeys("typography", ["weightSemibold"], 600)

    readonly property int radius: nestedKeys("metrics", ["radius", "radiusLg"], 6)
    readonly property int radiusControl: nestedKeys("metrics", ["radiusControl", "radiusMd"], 4)
    readonly property int radiusInner: nestedKeys("metrics", ["radiusInner", "radiusSm"], 3)
    readonly property int radiusLg: radius
    readonly property int radiusMd: radiusControl
    readonly property int radiusSm: radiusInner
    readonly property int panelPadding: nestedKeys("metrics", ["panelPadding"], 4)
    readonly property int itemGap: nestedKeys("metrics", ["itemGap"], 3)
    readonly property int rowHeight: nestedKeys("metrics", ["rowHeight"], 28)
    readonly property int gap: nestedKeys("metrics", ["gap"], 8)
    readonly property int paddingSm: nestedKeys("metrics", ["paddingSm"], 6)
    readonly property int paddingMd: nestedKeys("metrics", ["paddingMd"], 10)
    readonly property int paddingLg: nestedKeys("metrics", ["paddingLg"], 16)
    readonly property int borderWidth: nestedKeys("metrics", ["borderWidth"], 1)

    readonly property int motionMs: nestedKeys("motion", ["motionMs", "durationMs"], 120)
    readonly property string motionEasing: nestedKeys("motion", ["easing"], "OutCubic")

    function expandHome(path) {
        return JsonConfig.expandHome(path, homeDir)
    }

    function toQmlColor(val) {
        return JsonConfig.toQmlColor(val)
    }

    function colorOf(key, fallback) {
        return colorOfKeys([key], fallback)
    }

    function colorOfKeys(keys, fallback) {
        return JsonConfig.toQmlColor(JsonConfig.nestedKeys(data, "colors", keys, fallback))
    }

    function nested(section, key, fallback) {
        return JsonConfig.nestedKeys(data, section, [key], fallback)
    }

    function nestedKeys(section, keys, fallback) {
        return JsonConfig.nestedKeys(data, section, keys, fallback)
    }

    function mergeSection(a, b) {
        return JsonConfig.mergeSection(a, b)
    }

    function rebuild() {
        data = JsonConfig.mergeSection(baseData, userData)
    }

    function reload() {
        baseFile.reload()
        userFile.reload()
    }

    function applyFile(isUser, raw) {
        const label = isUser ? "Theme: failed to parse user theme.json" : "Theme: failed to parse default theme.json"
        const parsed = JsonConfig.parseJsonObject(raw, label)
        if (parsed === null) return
        if (isUser) userData = parsed
        else baseData = parsed
        rebuild()
    }

    FileView {
        id: baseFile
        path: theme.defaultPath
        watchChanges: true
        onFileChanged: reload()
        onLoaded: theme.applyFile(false, text())
        onLoadFailed: {
            theme.baseData = ({})
            theme.rebuild()
        }
    }

    FileView {
        id: userFile
        path: theme.userPath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: theme.applyFile(true, text())
        onLoadFailed: {
            theme.userData = ({})
            theme.rebuild()
        }
    }
}
