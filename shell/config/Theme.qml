pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: theme

    readonly property string homeDir: Quickshell.env("HOME") || ""
    readonly property string defaultPath: Qt.resolvedUrl("../../config/veyra/theme.json").toString().replace(/^file:\/\//, "")
    readonly property string userDir: expandHome(Quickshell.env("VEYRA_CONFIG_DIR") || (homeDir + "/.config/veyra"))
    readonly property string userPath: userDir + "/theme.json"

    property var baseData: ({})
    property var userData: ({})
    property var data: ({})

    readonly property string name: (data && data.name) ? String(data.name) : "veyra-monochrome-dark"
    readonly property string mode: (data && data.mode) ? String(data.mode) : "dark"

    readonly property color bg: colorOf("bg", "#0e0f11")
    readonly property color surface: colorOf("surface", "#15171a")
    readonly property color surfaceElevated: colorOf("surfaceElevated", "#1c1f24")
    readonly property color surfaceHover: colorOf("surfaceHover", "#24282e")
    readonly property color border: colorOf("border", "#2a2f36")
    readonly property color borderFocus: colorOf("borderFocus", "#5a6270")
    readonly property color fg: colorOf("fg", "#eceef2")
    readonly property color fgMuted: colorOf("fgMuted", "#9aa2ae")
    readonly property color fgSubtle: colorOf("fgSubtle", "#666e7a")
    readonly property color accent: colorOf("accent", "#e4e7ec")
    readonly property color accentFg: colorOf("accentFg", "#0e0f11")
    readonly property color danger: colorOf("danger", "#d96b6b")
    readonly property color warning: colorOf("warning", "#d6a45b")
    readonly property color success: colorOf("success", "#6ec28b")

    readonly property string uiFamily: nested("typography", "uiFamily", "Inter")
    readonly property string monoFamily: nested("typography", "monoFamily", "JetBrainsMono Nerd Font")
    readonly property int sizeXs: nested("typography", "sizeXs", 11)
    readonly property int sizeSm: nested("typography", "sizeSm", 12)
    readonly property int sizeMd: nested("typography", "sizeMd", 13)
    readonly property int sizeLg: nested("typography", "sizeLg", 16)
    readonly property int sizeXl: nested("typography", "sizeXl", 22)
    readonly property int weightRegular: nested("typography", "weightRegular", 400)
    readonly property int weightMedium: nested("typography", "weightMedium", 500)
    readonly property int weightSemibold: nested("typography", "weightSemibold", 600)

    readonly property int radiusSm: nested("metrics", "radiusSm", 4)
    readonly property int radiusMd: nested("metrics", "radiusMd", 6)
    readonly property int radiusLg: nested("metrics", "radiusLg", 8)
    readonly property int gap: nested("metrics", "gap", 8)
    readonly property int paddingSm: nested("metrics", "paddingSm", 6)
    readonly property int paddingMd: nested("metrics", "paddingMd", 10)
    readonly property int paddingLg: nested("metrics", "paddingLg", 16)
    readonly property int borderWidth: nested("metrics", "borderWidth", 1)

    readonly property int motionMs: nested("motion", "durationMs", 150)
    readonly property string motionEasing: nested("motion", "easing", "OutCubic")

    function expandHome(path) {
        if (!path) return ""
        if (path === "~") return homeDir
        if (path.indexOf("~/") === 0) return homeDir + path.slice(1)
        return path
    }

    function colorOf(key, fallback) {
        return (data && data.colors && data.colors[key] !== undefined && data.colors[key] !== null)
            ? data.colors[key]
            : fallback
    }

    function nested(section, key, fallback) {
        return (data && data[section] && data[section][key] !== undefined && data[section][key] !== null)
            ? data[section][key]
            : fallback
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
