pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../config"

PanelWindow {
    id: commandWindow

    signal triggerLauncher()
    signal triggerKeys()
    signal triggerToggleBar()
    signal triggerSettings()
    signal triggerAppearance()
    signal triggerQuick()
    signal triggerWelcome()
    signal triggerSpaces()
    signal clearNotifications()
    signal triggerLock()

    property bool opened: false
    readonly property alias query: panel.query
    property var filtered: []
    property bool historyMode: false
    property var clips: []

    readonly property var commands: [
        {
            id: "launcher",
            category: "Panel",
            label: "Open App Launcher",
            glyph: "system/grid",
            shortcut: "Super+Space",
            keywords: "apps launch search menu programs",
            action: "launcher"
        },
        {
            id: "learn-hotkeys",
            category: "Panel",
            label: "Learn Hotkeys",
            glyph: "hardware/keyboard",
            shortcut: "Super+K",
            keywords: "keybindings shortcuts help cheat sheet learn",
            action: "keys"
        },
        {
            id: "toggle-bar",
            category: "Panel",
            label: "Toggle Top Bar",
            glyph: "layout/layout-header",
            shortcut: "Super+Shift+Space",
            keywords: "bar waybar panel hide show",
            action: "toggleBar"
        },
        {
            id: "settings",
            category: "Panel",
            label: "Settings",
            glyph: "system/settings",
            shortcut: "Super+,",
            keywords: "preferences config desktop notifications weather city bar launcher",
            action: "settings"
        },
        {
            id: "appearance",
            category: "Panel",
            label: "Appearance",
            glyph: "system/contrast",
            keywords: "theme dark dim light density terminal opaque glassy transparent blur text motion spacing",
            action: "appearance"
        },
        {
            category: "Panel",
            label: "Clipboard History",
            glyph: "files/clipboard",
            shortcut: "Super+Ctrl+V",
            keywords: "search copy paste",
            action: "history"
        },
        {
            category: "Panel",
            label: "Welcome to Veyra",
            glyph: "navigation/compass",
            keywords: "onboarding setup guide shortcuts",
            action: "welcome"
        },
        {
            id: "spaces",
            category: "Panel",
            label: "Agent Spaces",
            glyph: "layout/layout-columns",
            shortcut: "Super+Tab",
            keywords: "workspace tmux container agents",
            action: "spaces"
        },
        {
            id: "quick",
            category: "Panel",
            label: "Quick Settings",
            glyph: "system/sliders",
            keywords: "wifi wi-fi bluetooth volume brightness night light do not disturb",
            action: "quick"
        },
        {
            id: "notifications",
            category: "Panel",
            label: "Notification History",
            glyph: "communication/bell",
            keywords: "messages inbox alerts do not disturb",
            cmd: ["qs", "-c", "veyra", "ipc", "call", "notifications", "toggle"]
        },
        {
            id: "clear-notifications",
            category: "Panel",
            label: "Clear Notifications",
            glyph: "actions/trash",
            shortcut: "Super+Shift+N",
            keywords: "dismiss alerts toast",
            action: "clearNotifications"
        },
        {
            id: "terminal",
            category: "Window",
            label: "Open Terminal",
            glyph: "system/terminal",
            shortcut: "Super+Enter",
            keywords: "ghostty shell console tty",
            cmd: ["ghostty"]
        },
        {
            id: "screenshot",
            category: "Window",
            label: "Screenshot Region",
            glyph: "layout/frame-crop",
            shortcut: "Super+Shift+S",
            keywords: "capture area screen print",
            cmd: ["niri", "msg", "action", "screenshot"]
        },
        {
            id: "overview",
            category: "Window",
            label: "Toggle Overview",
            glyph: "layout/layout-mosaic",
            shortcut: "Super+O",
            keywords: "expose workspaces zoom",
            cmd: ["niri", "msg", "action", "toggle-overview"]
        },
        {
            id: "floating",
            category: "Window",
            label: "Toggle Floating",
            glyph: "layout/layout-floating",
            shortcut: "Super+T",
            keywords: "float tile window",
            cmd: ["niri", "msg", "action", "toggle-window-floating"]
        },
        {
            id: "fullscreen",
            category: "Window",
            label: "Fullscreen Window",
            glyph: "navigation/expand",
            shortcut: "Super+F",
            keywords: "fullscreen expand window",
            cmd: ["niri", "msg", "action", "fullscreen-window"]
        },
        {
            id: "maximize",
            category: "Window",
            label: "Maximize Column",
            glyph: "navigation/maximize",
            shortcut: "Super+Alt+F",
            keywords: "expand width full column",
            cmd: ["niri", "msg", "action", "maximize-column"]
        },
        {
            id: "center",
            category: "Window",
            label: "Center Column",
            glyph: "layout/layout-center",
            shortcut: "Super+Shift+C",
            keywords: "align middle focus",
            cmd: ["niri", "msg", "action", "center-column"]
        },
        {
            id: "reload-niri",
            category: "Window",
            label: "Reload Niri Config",
            glyph: "actions/refresh",
            shortcut: "",
            keywords: "refresh keybinds compositor kdl",
            cmd: ["niri", "msg", "action", "load-config-file"]
        },
        {
            id: "theme-veyra-dim",
            category: "Theme",
            label: "Dim",
            glyph: "system/contrast",
            shortcut: "",
            keywords: "theme dim charcoal preset",
            veyra: ["theme", "preset", "veyra-dim"]
        },
        {
            id: "theme-monochrome-dark",
            category: "Theme",
            label: "Monochrome Dark",
            glyph: "system/moon",
            shortcut: "",
            keywords: "dark black obsidian preset",
            veyra: ["theme", "preset", "monochrome-dark"]
        },
        {
            id: "theme-monochrome-light",
            category: "Theme",
            label: "Monochrome Light",
            glyph: "system/sun",
            shortcut: "",
            keywords: "light white paper preset",
            veyra: ["theme", "preset", "monochrome-light"]
        },
        {
            id: "theme-slate",
            category: "Theme",
            label: "Slate",
            glyph: "media/palette",
            shortcut: "",
            keywords: "dark blue cool preset",
            veyra: ["theme", "preset", "slate"]
        },
        {
            id: "theme-warm-mono",
            category: "Theme",
            label: "Warm Mono",
            glyph: "media/palette",
            shortcut: "",
            keywords: "dark warm sepia preset",
            veyra: ["theme", "preset", "warm-mono"]
        },
        {
            id: "layout-compact",
            category: "Layout",
            label: "Compact",
            glyph: "navigation/collapse",
            shortcut: "",
            keywords: "density small tight preset",
            veyra: ["config", "preset", "compact"]
        },
        {
            id: "layout-balanced",
            category: "Layout",
            label: "Balanced",
            glyph: "layout/layout-rows",
            shortcut: "",
            keywords: "density default medium preset",
            veyra: ["config", "preset", "balanced"]
        },
        {
            id: "layout-spacious",
            category: "Layout",
            label: "Spacious",
            glyph: "navigation/expand",
            shortcut: "",
            keywords: "density large hidpi preset",
            veyra: ["config", "preset", "spacious"]
        },
        {
            id: "snapshot-create",
            category: "Snapshot",
            label: "Create Snapshot",
            glyph: "files/archive",
            shortcut: "",
            keywords: "btrfs snapper backup manual rollback",
            veyra: ["snapshot", "create", "manual"]
        },
        {
            id: "lock",
            category: "System",
            label: "Lock Screen",
            glyph: "system/lock",
            shortcut: "Super+Esc",
            keywords: "lockscreen security session",
            action: "lock"
        },
        {
            id: "suspend",
            category: "System",
            label: "Suspend",
            glyph: "system/moon",
            shortcut: "",
            keywords: "sleep power hibernate",
            cmd: ["systemctl", "suspend"]
        },
        {
            id: "reboot",
            category: "System",
            label: "Reboot",
            glyph: "actions/refresh",
            confirm: "Reboot now?",
            shortcut: "",
            keywords: "restart system power",
            cmd: ["systemctl", "reboot"]
        },
        {
            id: "poweroff",
            category: "System",
            label: "Power Off",
            glyph: "system/power",
            confirm: "Power Off now?",
            shortcut: "",
            keywords: "shutdown halt power",
            cmd: ["systemctl", "poweroff"]
        }
    ]

    function open(history = false) {
        historyMode = history
        if (history) listing.running = true
        opened = true
        refreshFiltered()
        panel.start()
    }

    function close() {
        opened = false
        historyMode = false
        panel.query = ""
        clips = []
        refreshFiltered()
    }

    function toggle() {
        if (opened) {
            close()
        } else {
            open()
        }
    }

    function scoreItem(item, q) {
        if (!q) return 1
        const label = (item.label || "").toLowerCase()
        const category = (item.category || "").toLowerCase()
        const keywords = (item.keywords || "").toLowerCase()
        const shortcut = (item.shortcut || "").toLowerCase()

        if (label === q) return 100
        if (label.indexOf(q) === 0) return 85
        if (label.indexOf(q) !== -1) return 65
        if (category.indexOf(q) === 0) return 55
        if (category.indexOf(q) !== -1) return 45
        if (keywords.indexOf(q) !== -1) return 35
        if (shortcut.indexOf(q) !== -1) return 25
        return 0
    }

    function refreshFiltered() {
        const q = query.trim().toLowerCase()
        const scored = []

        const entries = historyMode ? clips : commands
        for (let i = 0; i < entries.length; i++) {
            const item = entries[i]
            const s = scoreItem(item, q)
            if (s > 0) {
                scored.push({ item: item, score: s, order: i })
            }
        }

        if (q && !historyMode) {
            for (const app of DesktopEntries.applications?.values || []) {
                if (!Config.appVisible(app)) continue
                const name = app.name.toLowerCase()
                if (!name.includes(q)) continue
                scored.push({
                    item: { appId: app.id || "", appIcon: app.icon || "", label: app.name, category: "Application" },
                    score: name === q ? 101 : name.startsWith(q) ? 82 : 62,
                    order: entries.length + scored.length
                })
            }
        }
        if (q.length > 0) {
            scored.sort(function(a, b) {
                if (a.score !== b.score) return b.score - a.score
                return a.order - b.order
            })
        }

        const out = []
        for (let i = 0; i < scored.length; i++) {
            out.push(scored[i].item)
        }
        filtered = out
    }

    function runVeyra(args) {
        if (veyraProc.running) return
        veyraProc.command = [Config.cliPath].concat(args)
        veyraProc.running = true
    }

    function executeItem(item) {
        if (!item) return
        close()
        if (item.appId) {
            const app = DesktopEntries.byId(item.appId)
                || (DesktopEntries.applications ? DesktopEntries.applications.values.find(a => a.id === item.appId) : null)
            if (app) app.execute()
            return
        }
        if (item.clipId) {
            Quickshell.execDetached(["bash", "-o", "pipefail", "-c",
                "printf '%s\\t\\n' \"$1\" | cliphist decode | wl-copy", "restore", item.clipId])
            return
        }
        if (item.action === "history") {
            open(true)
            return
        }
        if (item.action === "welcome") {
            triggerWelcome()
            return
        }

        if (item.action === "launcher") {
            commandWindow.triggerLauncher()
            return
        }
        if (item.action === "keys") {
            commandWindow.triggerKeys()
            return
        }
        if (item.action === "toggleBar") {
            commandWindow.triggerToggleBar()
            return
        }
        if (item.action === "quick") {
            commandWindow.triggerQuick()
            return
        }
        if (item.action === "appearance") {
            commandWindow.triggerAppearance()
            return
        }
        if (item.action === "settings") {
            commandWindow.triggerSettings()
            return
        }
        if (item.action === "spaces") {
            commandWindow.triggerSpaces()
            return
        }
        if (item.action === "clearNotifications") {
            commandWindow.clearNotifications()
            return
        }
        if (item.action === "lock") {
            commandWindow.triggerLock()
            return
        }
        if (item.veyra) {
            runVeyra(item.veyra)
            return
        }
        if (item.cmd) {
            Quickshell.execDetached(item.cmd)
        }
    }

    onQueryChanged: if (opened) refreshFiltered()

    Component.onCompleted: refreshFiltered()

    visible: opened
    anchors { top: true; bottom: true; left: true; right: true }
    color: Qt.alpha(Theme.scrim, 0.20)
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: opened ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    Process {
        id: listing
        command: ["cliphist", "-preview-width", "300", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!commandWindow.historyMode) return
                const rows = []
                for (const line of text.split("\n")) {
                    const match = /^(\d+)\t(.*)$/.exec(line)
                    if (match) rows.push({clipId: match[1], label: match[2] || "Empty preview"})
                }
                commandWindow.clips = rows
                commandWindow.refreshFiltered()
            }
        }
    }

    Process {
        id: veyraProc
        onExited: function(code, status) {
            Theme.reload()
            Config.reload()
        }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: commandWindow.close()
    }

    SearchPanel {
        id: panel
        entries: commandWindow.filtered
        icon: commandWindow.historyMode ? "actions/copy" : "actions/search"
        placeholder: commandWindow.historyMode ? "Search clipboard · Enter to copy" : "Search commands and apps"
        emptyText: commandWindow.historyMode ? (listing.running ? "Loading…" : "No matching clips") : "No matching commands or apps"
        onActivate: entry => commandWindow.executeItem(entry)
        onDismiss: commandWindow.close()
    }
}
