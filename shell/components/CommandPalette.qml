pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../config"
import "./overlays" as Overlays
import "./overlays/OverlaySearch.js" as OverlaySearch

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
        { category: "Panel", label: "Open App Launcher", glyph: "system/grid", shortcut: "Super+Space", keywords: "apps launch search menu programs", action: "launcher" },
        { category: "Panel", label: "Learn Hotkeys", glyph: "hardware/keyboard", shortcut: "Super+K", keywords: "keybindings shortcuts help cheat sheet learn", action: "keys" },
        { category: "Panel", label: "Toggle Top Bar", glyph: "layout/layout-header", shortcut: "Super+Shift+Space", keywords: "bar waybar panel hide show", action: "toggleBar" },
        { category: "Panel", label: "Settings", glyph: "system/settings", shortcut: "Super+,", keywords: "preferences config desktop notifications weather city bar launcher", action: "settings" },
        { category: "Panel", label: "Appearance", glyph: "system/contrast", keywords: "theme dark dim light density terminal opaque glassy transparent blur text motion spacing", action: "appearance" },
        { category: "Panel", label: "Clipboard History", glyph: "files/clipboard", shortcut: "Super+Ctrl+V", keywords: "search copy paste", action: "history" },
        { category: "Panel", label: "Welcome to Veyra", glyph: "navigation/compass", keywords: "onboarding setup guide shortcuts", action: "welcome" },
        { category: "Panel", label: "Agent Spaces", glyph: "layout/layout-columns", shortcut: "Super+Tab", keywords: "workspace tmux container agents", action: "spaces" },
        { category: "Panel", label: "Quick Settings", glyph: "system/sliders", keywords: "wifi wi-fi bluetooth volume brightness night light do not disturb", action: "quick" },
        { category: "Panel", label: "Notification History", glyph: "communication/bell", keywords: "messages inbox alerts do not disturb", cmd: ["qs", "-c", "veyra", "ipc", "call", "notifications", "toggle"] },
        { category: "Panel", label: "Clear Notifications", glyph: "actions/trash", shortcut: "Super+Shift+N", keywords: "dismiss alerts toast", action: "clearNotifications" },
        { category: "Window", label: "Open Terminal", glyph: "system/terminal", shortcut: "Super+Enter", keywords: "ghostty shell console tty", cmd: ["ghostty"] },
        { category: "Window", label: "Screenshot Region", glyph: "layout/frame-crop", shortcut: "Super+Shift+S", keywords: "capture area screen print", cmd: ["niri", "msg", "action", "screenshot"] },
        { category: "Window", label: "Toggle Overview", glyph: "layout/layout-mosaic", shortcut: "Super+O", keywords: "expose workspaces zoom", cmd: ["niri", "msg", "action", "toggle-overview"] },
        { category: "Window", label: "Toggle Floating", glyph: "layout/layout-floating", shortcut: "Super+T", keywords: "float tile window", cmd: ["niri", "msg", "action", "toggle-window-floating"] },
        { category: "Window", label: "Fullscreen Window", glyph: "navigation/expand", shortcut: "Super+F", keywords: "fullscreen expand window", cmd: ["niri", "msg", "action", "fullscreen-window"] },
        { category: "Window", label: "Maximize Column", glyph: "navigation/maximize", shortcut: "Super+Alt+F", keywords: "expand width full column", cmd: ["niri", "msg", "action", "maximize-column"] },
        { category: "Window", label: "Center Column", glyph: "layout/layout-center", shortcut: "Super+Shift+C", keywords: "align middle focus", cmd: ["niri", "msg", "action", "center-column"] },
        { category: "Window", label: "Reload Niri Config", glyph: "actions/refresh", keywords: "refresh keybinds compositor kdl", cmd: ["niri", "msg", "action", "load-config-file"] },
        { category: "Theme", label: "Dim", glyph: "system/contrast", keywords: "theme dim charcoal preset", veyra: ["theme", "preset", "veyra-dim"] },
        { category: "Theme", label: "Monochrome Dark", glyph: "system/moon", keywords: "dark black obsidian preset", veyra: ["theme", "preset", "monochrome-dark"] },
        { category: "Theme", label: "Monochrome Light", glyph: "system/sun", keywords: "light white paper preset", veyra: ["theme", "preset", "monochrome-light"] },
        { category: "Theme", label: "Slate", glyph: "media/palette", keywords: "dark blue cool preset", veyra: ["theme", "preset", "slate"] },
        { category: "Theme", label: "Warm Mono", glyph: "media/palette", keywords: "dark warm sepia preset", veyra: ["theme", "preset", "warm-mono"] },
        { category: "Layout", label: "Compact", glyph: "navigation/collapse", keywords: "density small tight preset", veyra: ["config", "preset", "compact"] },
        { category: "Layout", label: "Balanced", glyph: "layout/layout-rows", keywords: "density default medium preset", veyra: ["config", "preset", "balanced"] },
        { category: "Layout", label: "Spacious", glyph: "navigation/expand", keywords: "density large hidpi preset", veyra: ["config", "preset", "spacious"] },
        { category: "Snapshot", label: "Create Snapshot", glyph: "files/archive", keywords: "btrfs snapper backup manual rollback", veyra: ["snapshot", "create", "manual"] },
        { category: "System", label: "Lock Screen", glyph: "system/lock", shortcut: "Super+Esc", keywords: "lockscreen security session", action: "lock" },
        { category: "System", label: "Suspend", glyph: "system/moon", keywords: "sleep power hibernate", cmd: ["systemctl", "suspend"] },
        { category: "System", label: "Reboot", glyph: "actions/refresh", confirm: "Reboot now?", keywords: "restart system power", cmd: ["systemctl", "reboot"] },
        { category: "System", label: "Power Off", glyph: "system/power", confirm: "Power Off now?", keywords: "shutdown halt power", cmd: ["systemctl", "poweroff"] }
    ]

    function open(history = false) {
        historyMode = history
        if (history) clipboard.refresh()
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
        opened ? close() : open()
    }

    function matchingApps(q) {
        if (!q || historyMode) return []
        const matches = []
        for (const app of DesktopEntries.applications?.values || []) {
            if (!Config.appVisible(app)) continue
            const name = app.name.toLowerCase()
            if (!name.includes(q)) continue
            matches.push({
                item: { appId: app.id || "", appIcon: app.icon || "", label: app.name, category: "Application" },
                score: name === q ? 101 : name.startsWith(q) ? 82 : 62
            })
        }
        return matches
    }

    function refreshFiltered() {
        const q = query.trim().toLowerCase()
        filtered = OverlaySearch.filterItems(historyMode ? clips : commands, q, matchingApps(q))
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
            clipboard.restore(item.clipId)
            return
        }
        const actions = {
            history: () => open(true),
            welcome: () => triggerWelcome(),
            launcher: () => triggerLauncher(),
            keys: () => triggerKeys(),
            toggleBar: () => triggerToggleBar(),
            quick: () => triggerQuick(),
            appearance: () => triggerAppearance(),
            settings: () => triggerSettings(),
            spaces: () => triggerSpaces(),
            clearNotifications: () => clearNotifications(),
            lock: () => triggerLock()
        }
        if (item.action && actions[item.action]) actions[item.action]()
        else if (item.veyra) runVeyra(item.veyra)
        else if (item.cmd) Quickshell.execDetached(item.cmd)
    }

    onQueryChanged: if (opened) refreshFiltered()
    Component.onCompleted: refreshFiltered()

    visible: opened
    anchors { top: true; bottom: true; left: true; right: true }
    color: Qt.alpha(Theme.scrim, 0.20)
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: opened ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    Overlays.ClipboardHistory {
        id: clipboard
        onLoaded: rows => {
            if (!commandWindow.historyMode) return
            commandWindow.clips = rows
            commandWindow.refreshFiltered()
        }
    }

    Process {
        id: veyraProc
        onExited: {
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
        emptyText: commandWindow.historyMode ? (clipboard.loading ? "Loading…" : "No matching clips") : "No matching commands or apps"
        onActivate: entry => commandWindow.executeItem(entry)
        onDismiss: commandWindow.close()
    }
}
