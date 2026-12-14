import QtQuick
import Quickshell
import Quickshell.Services.Pipewire
import "../../config"

QtObject {
    id: device

    required property var row
    required property var prefs
    required property var display
    required property var sys
    required property var quick
    required property var controls
    required property var weather
    required property var mic

    signal statusReported(string text)

    function audioRows(sink) {
        const node = sink ? sys.pwSink : mic
        const rows = [row.section(sink ? "Output" : "Input")]
        if (!node?.audio) return rows.concat([row.fact("Device", "Unavailable")])
        const devices = Pipewire.nodes.values.filter(n => n.audio && !n.isStream && n.isSink === sink)
        const name = n => n.description || n.name
        rows.push(row.choice(sink ? "Speakers" : "Microphone", devices.map(name), name(node), value => {
            const next = devices.find(n => name(n) === value)
            if (sink) Pipewire.preferredDefaultAudioSink = next
            else Pipewire.preferredDefaultAudioSource = next
        }))
        rows.push(row.level(sink ? "Volume" : "Input level", Math.round(node.audio.volume * 100), value => {
            node.audio.volume = value / 100
            if (sink && Config.nested("sound", "feedback", false)) {
                Quickshell.execDetached([Config.cliPath, "preferences", "sound"])
            }
        }))
        rows.push(row.toggleRow(sink ? "Mute output" : "Mute microphone", node.audio.muted, value => { node.audio.muted = value }))
        return rows
    }

    function displayRows() {
        const rows = []
        if (display.current) {
            if (display.outputs.length > 1) {
                rows.push(row.choice(
                    "Display",
                    display.outputs.map(o => o.name),
                    display.current.name,
                    value => display.select(display.outputs.findIndex(o => o.name === value))
                ))
            }
            rows.push(row.section("Display settings"))
            const scales = ["100%", "110%", "125%", "150%", "175%", "200%"]
            rows.push(row.choice("Scale", scales, display.percent + "%", value => { display.percent = value.slice(0, -1) }, "Default 100%"))
            const resolutions = [...new Set(display.current.modes.map(m => m.split("@")[0]))]
            const size = display.mode.split("@")[0]
            const rates = display.current.modes.filter(m => m.startsWith(size + "@")).map(m => m.split("@")[1] + " Hz")
            rows.push(row.choice(
                "Resolution",
                resolutions.map(s => s.replace("x", " × ")),
                size.replace("x", " × "),
                value => { display.mode = display.current.modes.find(m => m.startsWith(value.replace(" × ", "x") + "@")) }
            ))
            rows.push(row.choice("Refresh rate", rates, display.mode.split("@")[1] + " Hz", value => { display.mode = size + "@" + value.split(" ")[0] }))
            const turns = { Normal: "normal", Left: "90", Right: "270", Inverted: "180" }
            rows.push(row.choice(
                "Orientation",
                Object.keys(turns),
                Object.keys(turns).find(k => turns[k] === display.rotationName) || "Flipped",
                value => { display.rotationName = turns[value] }
            ))
            rows.push({ kind: "apply", label: "Try changes", hidden: !display.changed })
        } else {
            rows.push(row.link("Display information unavailable", "Retry", () => display.refresh()))
        }
        rows.push(row.section("Brightness and colour"))
        if (quick.brightness >= 0) {
            rows.push(row.level("Brightness", quick.brightness, value => quick.setBrightness(Math.max(1, value))))
        }
        if (prefs.caps.wlsunset) {
            rows.push(
                row.toggleRow("Night light", controls.nightEnabled, () => controls.toggleNight()),
                row.pick("Schedule", "night.schedule", weather.place ? ["Manual", "Sunset", "Custom"] : ["Manual", "Custom"], "Manual")
            )
            if (Config.nested("night", "schedule", "Manual") === "Custom") {
                for (const [key, label, initial] of [["start", "Start", "18:00"], ["end", "End", "06:00"]]) {
                    rows.push(row.edit(label, Config.nested("night", key, initial), value => {
                        if (/^([01]\d|2[0-3]):[0-5]\d$/.test(value)) row.set("night." + key, value)
                        else statusReported("Use 24-hour time, such as 18:30")
                    }, "HH:mm"))
                }
            }
        }
        return rows
    }

    function soundRows() {
        return [
            ...(sys.pwSink?.audio ? audioRows(true) : []),
            ...(mic?.audio ? audioRows(false) : []),
            ...row.schema("System sounds", "systemSounds"),
            ...(prefs.caps["pw-play"] && sys.pwSink?.audio ? [row.toggle("Volume feedback", "sound.feedback")] : [])
        ]
    }

    function bluetoothRows() {
        const adapter = quick.adapter
        if (!adapter) return []
        const rows = [row.section("Radio"), row.toggleRow("Bluetooth", adapter.enabled, value => { adapter.enabled = value })]
        if (adapter.enabled) {
            rows.push(
                row.toggleRow("Discoverable", adapter.discoverable, value => { adapter.discoverable = value }),
                row.link("Nearby devices", "Search and pair", () => quick.openPopover(false, "Bluetooth"))
            )
            for (const d of adapter.devices.values.filter(d => d.paired)) {
                rows.push(
                    row.section(d.name),
                    row.toggleRow("Connected", d.connected, value => { d.connected = value }),
                    { kind: "forget", label: "Remove pairing", value: "Forget", apply: () => d.forget() }
                )
            }
        }
        return rows
    }
}
