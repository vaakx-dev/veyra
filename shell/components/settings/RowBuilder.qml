import QtQuick
import Quickshell
import "../../config"

QtObject {
    id: builder

    required property var store
    required property var prefs

    function set(key, value) {
        store.runVeyra([["config", "set", key, String(value)]])
    }

    function terminal(args) {
        Quickshell.execDetached(["ghostty", "--wait-after-command", "-e"].concat(args))
    }

    function editFile(path) {
        Quickshell.execDetached(["ghostty", "-e", "micro", path])
    }

    function section(label) {
        return { label, kind: "section" }
    }

    function fact(label, value) {
        return { label, value, kind: "fact" }
    }

    function link(label, value, apply) {
        return { label, value, apply, kind: "link" }
    }

    function toggleRow(label, value, apply) {
        return { label, value, apply, kind: "toggle" }
    }

    function level(label, value, apply) {
        return { label, value, apply, kind: "level" }
    }

    function choice(label, options, value, apply, hint) {
        return { label, options, value: String(value), apply, hint, kind: options.length > 1 ? "choice" : "fact" }
    }

    function edit(label, value, apply, hint, placeholder) {
        return { kind: "edit", label, value, apply, hint, placeholder }
    }

    function step(label, value, min, max, apply) {
        return { kind: "step", label, value, min, max, apply }
    }

    function toggle(label, key, fallback) {
        const initial = fallback === undefined ? false : fallback
        return toggleRow(label, prefs.get(key, initial), value => set(key, value))
    }

    function pick(label, key, options, fallback, hint) {
        return choice(label, options, prefs.get(key, fallback), value => set(key, value), hint)
    }

    function minutes(label, key, options, fallback) {
        const initial = fallback === undefined ? 0 : fallback
        const format = n => (n ? n + " min" : "Off")
        return choice(
            label,
            options.map(format),
            format(prefs.get(key, initial)),
            value => set(key, parseInt(value) || 0)
        )
    }

    function schema(label, key, invert) {
        const flipped = !!invert
        if (!(key in prefs.schemas)) return []
        const active = (prefs.schemas[key] === "true") !== flipped
        return [toggleRow(label, active, value => prefs.system(key, value !== flipped))]
    }

    function member(label, key, item, invert) {
        const flipped = !!invert
        const list = prefs.get(key, [])
        const active = list.includes(item) !== flipped
        return toggleRow(label, active, value => {
            const next = value !== flipped
                ? list.concat([item])
                : list.filter(entry => entry !== item)
            set(key, JSON.stringify(next))
        })
    }

    function inputToggle(label, key) {
        return toggleRow(label, Config.nested("input", key, true), value => set("input." + key, value))
    }

    function clockRow() {
        return choice(
            "Clock format",
            ["12 hour", "24 hour"],
            Config.nested("bar", "clock12", false) ? "12 hour" : "24 hour",
            value => set("bar.clock12", value === "12 hour")
        )
    }
}
