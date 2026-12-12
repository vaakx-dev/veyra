pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "Source.js" as Source

Singleton {
    id: cfg

    readonly property string homeDir: Quickshell.env("HOME") || "/root"
    readonly property string defaultPath: Quickshell.env("VEYRA_DEFAULT_CONFIG") || Source.root + "/config/veyra/config.json"
    readonly property string userDir: expandHome(Quickshell.env("VEYRA_CONFIG_DIR") || (homeDir + "/.config/veyra"))
    readonly property string userPath: userDir + "/config.json"

    property var baseData: ({})
    property var userData: ({})
    property var data: ({})

    readonly property string cliPath: Quickshell.env("VEYRA_CLI") || Source.root + "/cli/veyra"
    readonly property var bar: (data && data.bar) ? data.bar : ({})
    readonly property var launcher: (data && data.launcher) ? data.launcher : ({})
    readonly property var notifications: (data && data.notifications) ? data.notifications : ({})
    readonly property var osd: (data && data.osd) ? data.osd : ({})
    readonly property var spaces: (data && data.spaces) ? data.spaces : ({})
    readonly property var greeter: (data && data.greeter) ? data.greeter : ({})

    readonly property bool barEnabled: nested("bar", "enabled", true)
    readonly property string barPosition: nested("bar", "position", "top")
    readonly property int barHeight: nested("bar", "height", 30)
    readonly property int barMargin: nested("bar", "margin", 0)

    readonly property int launcherWidth: nested("launcher", "width", 560)
    readonly property int launcherMaxResults: nested("launcher", "maxResults", 8)
    readonly property bool launcherShowDescriptions: nested("launcher", "showDescriptions", true)
    readonly property string terminal: nested("launcher", "terminal", "ghostty")

    readonly property string notificationPosition: nested("notifications", "position", "top-right")
    readonly property int notificationWidth: nested("notifications", "width", 320)
    readonly property int notificationTimeoutMs: nested("notifications", "timeoutMs", 4500)
    readonly property int notificationMaxVisible: nested("notifications", "maxVisible", 4)
    readonly property string osdPosition: nested("osd", "position", "bottom")
    readonly property int osdTimeoutMs: nested("osd", "timeoutMs", 1400)

    readonly property bool spacesEnabled: nested("spaces", "enabled", true)
    readonly property string defaultSpace: nested("spaces", "defaultSpace", "main")
    readonly property string spacesShortcut: nested("spaces", "shortcut", "Mod+Tab")

    readonly property string greeterSession: nested("greeter", "session", "niri-session")
    readonly property bool greeterShowClock: nested("greeter", "showClock", true)
    readonly property bool greeterShowPowerActions: nested("greeter", "showPowerActions", true)
    readonly property bool greeterShowHostname: nested("greeter", "showHostname", true)

    function appVisible(app) {
        if (!app || app.noDisplay || !app.name) return false
        const hidden = launcher.hiddenApps
        return !Array.isArray(hidden) || !hidden.includes(app.id.replace(/\.desktop$/, ""))
    }

    function expandHome(path) {
        if (!path) return ""
        if (path === "~") return homeDir
        if (path.indexOf("~/") === 0) return homeDir + path.slice(1)
        return path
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
        path: cfg.defaultPath
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const raw = text()
                const parsed = raw && raw.trim().length > 0 ? JSON.parse(raw) : {}
                cfg.baseData = (parsed && typeof parsed === "object") ? parsed : {}
                cfg.rebuild()
            } catch (e) {
                console.warn("Config: failed to parse default config.json:", e)
            }
        }
        onLoadFailed: function(error) {
            cfg.baseData = ({})
            cfg.rebuild()
        }
    }

    FileView {
        id: userFile
        path: cfg.userPath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const raw = text()
                const parsed = raw && raw.trim().length > 0 ? JSON.parse(raw) : {}
                cfg.userData = (parsed && typeof parsed === "object") ? parsed : {}
                cfg.rebuild()
            } catch (e) {
                console.warn("Config: failed to parse user config.json:", e)
            }
        }
        onLoadFailed: function(error) {
            cfg.userData = ({})
            cfg.rebuild()
        }
    }
}
