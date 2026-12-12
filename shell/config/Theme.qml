pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: theme

    readonly property string homeDir: Quickshell.env("HOME") || "/root"
    readonly property string defaultPath: Quickshell.env("VEYRA_DEFAULT_THEME") || "/opt/veyra/config/veyra/theme.json"
    readonly property string userDir: expandHome(Quickshell.env("VEYRA_CONFIG_DIR") || (homeDir + "/.config/veyra"))
    readonly property string userPath: userDir + "/theme.json"

    property var baseData: ({})
    property var userData: ({})
    property var data: ({})

    readonly property string name: (data && data.name) ? String(data.name) : "veyra-monochrome-dark"
    readonly property string mode: (data && data.mode) ? String(data.mode) : "dark"

    readonly property color bg: colorOfKeys(["bg", "frame"], "#141414")
    readonly property color frame: bg
    readonly property color canvas: colorOfKeys(["canvas"], "#1a1a1a")
    readonly property color surface: colorOfKeys(["surface"], "#1f1f1f")
    readonly property color surfaceAlt: colorOfKeys(["surfaceAlt", "raised", "surfaceElevated"], "#2a2a2a")
    readonly property color raised: surfaceAlt
    readonly property color surfaceElevated: surfaceAlt
    readonly property color surfaceHover: colorOfKeys(["surfaceHover", "surfaceAlt", "raised"], "#2a2a2a")
    readonly property color border: colorOfKeys(["border"], "#f2f2f21a")
    readonly property color hairline: colorOfKeys(["hairline", "border"], "#f2f2f214")
    readonly property color borderFocus: colorOfKeys(["borderFocus"], "#f2f2f238")
    readonly property color fg: colorOfKeys(["fg"], "#f2f2f2")
    readonly property color onAccent: colorOfKeys(["onAccent", "accentFg"], "#141414")
    readonly property color accentFg: onAccent
    readonly property color fgMuted: colorOfKeys(["fgMuted"], "#969696")
    readonly property color fgSubtle: colorOfKeys(["fgSubtle"], "#6b6b6b")
    readonly property color accent: colorOfKeys(["accent"], "#f2f2f2")
    readonly property color danger: colorOfKeys(["danger"], "#d96b6b")
    readonly property color warning: colorOfKeys(["warning"], "#d6a45b")
    readonly property color success: colorOfKeys(["success"], "#6ec28b")
    readonly property color scrim: colorOfKeys(["scrim"], "#00000099")

    readonly property string fontSans: nestedKeys("typography", ["fontSans", "uiFamily"], "Inter")
    readonly property string fontMono: nestedKeys("typography", ["fontMono", "monoFamily"], "JetBrainsMono Nerd Font")
    readonly property string uiFamily: fontSans
    readonly property string monoFamily: fontMono
    readonly property int fontSize: nestedKeys("typography", ["fontSize", "sizeMd"], 13)
    readonly property int sizeXs: nestedKeys("typography", ["sizeXs"], 11)
    readonly property int sizeSm: nestedKeys("typography", ["sizeSm"], 12)
    readonly property int sizeMd: fontSize
    readonly property int sizeLg: nestedKeys("typography", ["sizeLg"], 15)
    readonly property int sizeXl: nestedKeys("typography", ["sizeXl"], 22)
    readonly property int weightRegular: nestedKeys("typography", ["weightRegular"], 400)
    readonly property int weightMedium: nestedKeys("typography", ["weightMedium"], 500)
    readonly property int weightSemibold: nestedKeys("typography", ["weightSemibold"], 600)

    readonly property int radius: nestedKeys("metrics", ["radius", "radiusLg"], 8)
    readonly property int radiusControl: nestedKeys("metrics", ["radiusControl", "radiusMd"], 6)
    readonly property int radiusInner: nestedKeys("metrics", ["radiusInner", "radiusSm"], 4)
    readonly property int radiusLg: radius
    readonly property int radiusMd: radiusControl
    readonly property int radiusSm: radiusInner
    readonly property int panelPadding: nestedKeys("metrics", ["panelPadding"], 4)
    readonly property int itemGap: nestedKeys("metrics", ["itemGap"], 2)
    readonly property int rowHeight: nestedKeys("metrics", ["rowHeight"], 28)
    readonly property int gap: nestedKeys("metrics", ["gap"], 8)
    readonly property int paddingSm: nestedKeys("metrics", ["paddingSm"], 4)
    readonly property int paddingMd: nestedKeys("metrics", ["paddingMd"], 8)
    readonly property int paddingLg: nestedKeys("metrics", ["paddingLg"], 16)
    readonly property int borderWidth: nestedKeys("metrics", ["borderWidth"], 1)

    readonly property int motionMs: nestedKeys("motion", ["motionMs", "durationMs"], 150)
    readonly property string motionEasing: nestedKeys("motion", ["easing"], "OutCubic")

    function expandHome(path) {
        if (!path) return ""
        if (path === "~") return homeDir
        if (path.indexOf("~/") === 0) return homeDir + path.slice(1)
        return path
    }

    function toQmlColor(val) {
        if (typeof val !== "string") return val
        if (val.length === 9 && val.charAt(0) === "#") {
            return "#" + val.slice(7, 9) + val.slice(1, 7)
        }
        return val
    }

    function colorOf(key, fallback) {
        return colorOfKeys([key], fallback)
    }

    function colorOfKeys(keys, fallback) {
        if (data && data.colors) {
            for (let i = 0; i < keys.length; i++) {
                const v = data.colors[keys[i]]
                if (v !== undefined && v !== null) return toQmlColor(v)
            }
        }
        return toQmlColor(fallback)
    }

    function nested(section, key, fallback) {
        return nestedKeys(section, [key], fallback)
    }

    function nestedKeys(section, keys, fallback) {
        if (data && data[section]) {
            for (let i = 0; i < keys.length; i++) {
                const v = data[section][keys[i]]
                if (v !== undefined && v !== null) return v
            }
        }
        return fallback
    }

    function mergeSection(a, b) {
        const out = Object.assign({}, a || {})
        if (!b || typeof b !== "object") return out
        const keys = Object.keys(b)
        for (let i = 0; i < keys.length; i++) {
            const k = keys[i]
            const v = b[k]
            if (v !== null && v !== undefined && typeof v === "object" && !Array.isArray(v)) {
                out[k] = mergeSection(out[k], v)
            } else if (v !== undefined) {
                out[k] = v
            }
        }
        return out
    }

    function rebuild() {
        data = mergeSection(baseData, userData)
    }

    function reload() {
        baseFile.reload()
        userFile.reload()
    }

    FileView {
        id: baseFile
        path: theme.defaultPath
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const raw = text()
                const parsed = raw && raw.trim().length > 0 ? JSON.parse(raw) : {}
                theme.baseData = (parsed && typeof parsed === "object") ? parsed : {}
                theme.rebuild()
            } catch (e) {
                console.warn("Theme: failed to parse default theme.json:", e)
            }
        }
        onLoadFailed: function(error) {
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
        onLoaded: {
            try {
                const raw = text()
                const parsed = raw && raw.trim().length > 0 ? JSON.parse(raw) : {}
                theme.userData = (parsed && typeof parsed === "object") ? parsed : {}
                theme.rebuild()
            } catch (e) {
                console.warn("Theme: failed to parse user theme.json:", e)
            }
        }
        onLoadFailed: function(error) {
            theme.userData = ({})
            theme.rebuild()
        }
    }
}
