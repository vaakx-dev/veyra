pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: cfg

    readonly property string homeDir: Quickshell.env("HOME") || ""
    readonly property string defaultPath: Qt.resolvedUrl("../../config/veyra/config.json").toString().replace("file://", "")
    readonly property string userPath: (Quickshell.env("VEYRA_CONFIG_DIR") || (homeDir + "/.config/veyra")) + "/config.json"

    property var baseData: ({})
    property var userData: ({})
    property var data: ({})

    // Bar
    readonly property bool barEnabled: nested("bar", "enabled", true)
    readonly property string barPosition: nested("bar", "position", "top")
    readonly property int barHeight: nested("bar", "height", 34)
    readonly property int barMargin: nested("bar", "margin", 8)

    // Launcher
    readonly property int launcherWidth: nested("launcher", "width", 560)
    readonly property int launcherMaxResults: nested("launcher", "maxResults", 8)
    readonly property string terminal: nested("launcher", "terminal", "foot")

    // Notifications & OSD
    readonly property int notificationWidth: nested("notifications", "width", 340)
    readonly property int notificationTimeoutMs: nested("notifications", "timeoutMs", 4500)
    readonly property int osdTimeoutMs: nested("osd", "timeoutMs", 1400)

    // Spaces
    readonly property string defaultSpace: nested("spaces", "defaultSpace", "main")

    // Greeter
    readonly property string greeterSession: nested("greeter", "session", "niri-session")
    readonly property bool greeterShowClock: nested("greeter", "showClock", true)
    readonly property bool greeterShowPowerActions: nested("greeter", "showPowerActions", true)

    function nested(section, key, fallback) {
        return (data[section] && data[section][key] !== undefined) ? data[section][key] : fallback
    }

    function mergeSection(a, b) {
        const out = Object.assign({}, a || {})
        if (!b) return out
        const keys = Object.keys(b)
        for (let i = 0; i < keys.length; i++) {
            const k = keys[i]
            if (b[k] && typeof b[k] === "object" && !Array.isArray(b[k])) {
                out[k] = mergeSection(out[k], b[k])
            } else {
                out[k] = b[k]
            }
        }
        return out
    }

    function rebuild() {
        data = mergeSection(baseData, userData)
    }

    FileView {
        id: baseFile
        path: cfg.defaultPath
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                cfg.baseData = JSON.parse(text())
                cfg.rebuild()
            } catch (e) {
                console.warn("Config: failed to parse default config.json:", e)
            }
        }
    }

    FileView {
        id: userFile
        path: cfg.userPath
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                cfg.userData = JSON.parse(text())
                cfg.rebuild()
            } catch (e) {
                console.warn("Config: failed to parse user config.json:", e)
            }
        }
    }
}
