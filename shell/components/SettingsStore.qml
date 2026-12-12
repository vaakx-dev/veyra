import QtQuick
import Quickshell.Io
import "../config"

Item {
    id: store
    visible: false

    property string statusText: ""

    readonly property var presets: [
        { id: "monochrome-dark", label: "Dark" },
        { id: "monochrome-light", label: "Light" },
        { id: "slate", label: "Slate" },
        { id: "warm-mono", label: "Warm" }
    ]

    readonly property var layoutPresets: [
        { id: "compact", label: "Compact", barHeight: 28, gap: 4, radiusControl: 4, fontSize: 12 },
        { id: "balanced", label: "Balanced", barHeight: 30, gap: 8, radiusControl: 6, fontSize: 13 },
        { id: "spacious", label: "Spacious", barHeight: 40, gap: 12, radiusControl: 8, fontSize: 14 }
    ]

    readonly property var barPositions: [
        { id: "top", label: "Top" },
        { id: "bottom", label: "Bottom" }
    ]

    readonly property string activeThemeId: {
        for (let i = 0; i < presets.length; i++) {
            const id = presets[i].id
            if (Theme.name === ("veyra-" + id) || Theme.name === id) return id
        }
        return ""
    }

    readonly property string activeLayoutId: {
        for (let i = 0; i < layoutPresets.length; i++) {
            const p = layoutPresets[i]
            if (Config.barHeight === p.barHeight
                && Theme.gap === p.gap
                && Theme.radiusControl === p.radiusControl
                && Theme.fontSize === p.fontSize) {
                return p.id
            }
        }
        return ""
    }

    function showStatus(msg) {
        statusText = msg
        statusClearTimer.restart()
    }

    function shellQuote(arg) {
        return "'" + String(arg).replace(/'/g, "'\\''") + "'"
    }

    function runVeyra(commands, okMessage) {
        if (writerProc.running) writerProc.running = false
        writerProc.okMessage = okMessage
        const chain = commands.map(function(args) {
            return "\"$VEYRA\" " + args.map(shellQuote).join(" ") + " >/dev/null 2>&1"
        }).join(" && ")
        writerProc.command = ["sh", "-c", "VEYRA=$(command -v veyra || echo /opt/veyra/cli/veyra); " + chain]
        writerProc.running = true
    }

    function applyPreset(presetId) {
        runVeyra([["theme", "preset", presetId]], "Theme: " + presetId)
    }

    function applyLayoutPreset(presetId) {
        runVeyra([["config", "preset", presetId]], "Density: " + presetId)
    }

    function setBarPosition(pos) {
        runVeyra([["config", "set", "bar.position", pos]], "Bar: " + pos)
    }

    function stepBarHeight(delta) {
        const next = Math.max(24, Math.min(44, Config.barHeight + delta))
        if (next === Config.barHeight) return
        runVeyra([["config", "set", "bar.height", next]], "Bar: " + next + "px")
    }

    function stepCornerRadius(delta) {
        const nextCtrl = Math.max(0, Math.min(12, Theme.radiusControl + delta))
        if (nextCtrl === Theme.radiusControl) return
        const nextInner = Math.max(0, nextCtrl - 2)
        const nextOuter = nextCtrl === 0 ? 0 : nextCtrl + 2
        runVeyra([
            ["theme", "set", "metrics.radiusInner", nextInner],
            ["theme", "set", "metrics.radiusControl", nextCtrl],
            ["theme", "set", "metrics.radius", nextOuter],
            ["theme", "sync"]
        ], "Radius: " + nextOuter + "px")
    }

    function stepGaps(delta) {
        const next = Math.max(0, Math.min(16, Theme.gap + delta))
        if (next === Theme.gap) return
        runVeyra([
            ["theme", "set", "metrics.gap", next],
            ["theme", "sync"]
        ], "Gap: " + next + "px")
    }

    function stepFontSize(delta) {
        const nextMd = Math.max(11, Math.min(16, Theme.fontSize + delta))
        if (nextMd === Theme.fontSize) return
        runVeyra([
            ["theme", "set", "typography.fontSize", nextMd],
            ["theme", "set", "typography.sizeXs", Math.max(9, nextMd - 2)],
            ["theme", "set", "typography.sizeSm", Math.max(10, nextMd - 1)],
            ["theme", "set", "typography.sizeMd", nextMd],
            ["theme", "set", "typography.sizeLg", nextMd + 2],
            ["theme", "set", "typography.sizeXl", nextMd + 9],
            ["theme", "sync"]
        ], "Font: " + nextMd + "px")
    }

    function resetDefaults() {
        runVeyra([
            ["theme", "reset"],
            ["config", "reset"]
        ], "Reset to defaults")
    }

    Process {
        id: writerProc
        property string okMessage: ""
        onExited: function(code, status) {
            Theme.reload()
            Config.reload()
            store.showStatus(code === 0 ? okMessage : "Failed to save")
        }
    }

    Timer {
        id: statusClearTimer
        interval: 2500
        repeat: false
        onTriggered: store.statusText = ""
    }
}
