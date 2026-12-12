import QtQuick
import Quickshell.Io
import "../config"

Item {
    id: store
    visible: false

    property string statusText: ""
    signal saved()

    readonly property var presets: [
        { id: "monochrome-dark", label: "Dark" },
        { id: "veyra-dim", label: "Dim" },
        { id: "monochrome-light", label: "Light" },
        { id: "slate", label: "Slate" },
        { id: "warm-mono", label: "Warm" }
    ]

    readonly property var layoutPresets: [
        { id: "compact", label: "Compact", barHeight: 28, gap: 4, radiusControl: 4, fontSize: 12 },
        { id: "balanced", label: "Balanced", barHeight: 30, gap: 8, radiusControl: 4, fontSize: 14 },
        { id: "spacious", label: "Spacious", barHeight: 40, gap: 12, radiusControl: 4, fontSize: 15 }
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

    // Serialize batches so a second click cannot interrupt a multi-key change.
    property var batches: []

    function runVeyra(commands) {
        batches.push(commands)
        if (batches.length === 1) runNext()
    }

    function runNext() {
        writerProc.command = [Config.cliPath || "veyra"].concat(batches[0][0])
        writerProc.running = true
    }

    function setMotion(ms) {
        if (!Number.isInteger(ms) || ms < 0 || ms === Theme.motionMs) return
        runVeyra([["theme", "set", "motion.motionMs", ms]])
    }

    function applyPreset(presetId) {
        runVeyra([["theme", "preset", presetId]])
    }

    function applyLayoutPreset(presetId) {
        runVeyra([["config", "preset", presetId]])
    }

    function setBarPosition(pos) {
        runVeyra([["config", "set", "bar.position", pos]])
    }

    function stepBarHeight(delta) {
        const next = Math.max(24, Math.min(44, Config.barHeight + delta))
        if (next === Config.barHeight) return
        runVeyra([["config", "set", "bar.height", next]])
    }

    function stepCornerRadius(delta) {
        const nextCtrl = Math.max(0, Math.min(12, Theme.radiusControl + delta))
        if (nextCtrl === Theme.radiusControl) return
        const nextInner = Math.max(0, nextCtrl - 1)
        const nextOuter = nextCtrl === 0 ? 0 : nextCtrl + 2
        runVeyra([
            ["theme", "set", "metrics.radiusInner", nextInner],
            ["theme", "set", "metrics.radiusControl", nextCtrl],
            ["theme", "set", "metrics.radius", nextOuter],
            ["theme", "set", "metrics.radiusSm", nextInner],
            ["theme", "set", "metrics.radiusMd", nextCtrl],
            ["theme", "set", "metrics.radiusLg", nextOuter],
            ["theme", "sync"]
        ])
    }

    function stepGaps(delta) {
        const next = Math.max(0, Math.min(16, Theme.gap + delta))
        if (next === Theme.gap) return
        runVeyra([
            ["theme", "set", "metrics.gap", next],
            ["theme", "sync"]
        ])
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
        ])
    }

    function resetDefaults() {
        runVeyra([
            ["theme", "reset"],
            ["config", "reset"]
        ])
    }

    Process {
        id: writerProc
        onExited: function(code, status) {
            const batch = store.batches[0]
            batch.shift()
            if (code !== 0 || batch.length === 0) {
                store.batches.shift()
                Theme.reload()
                Config.reload()
                if (code === 0) store.saved()
                else store.showStatus("Could not save changes. Check the Veyra CLI.")
            }
            if (store.batches.length) Qt.callLater(store.runNext)
        }
    }

    Timer {
        id: statusClearTimer
        interval: 2500
        repeat: false
        onTriggered: store.statusText = ""
    }
}
