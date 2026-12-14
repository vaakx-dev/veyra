import QtQuick
import Quickshell.Services.UPower
import "../../config"

QtObject {
    id: powerInput

    required property var row
    required property var prefs
    required property var sys
    required property var quick
    required property var controls

    signal lockNowRequested()

    function powerRows() {
        const profiles = { "Power saver": PowerProfile.PowerSaver, Balanced: PowerProfile.Balanced }
        if (PowerProfiles.hasPerformanceProfile) profiles.Performance = PowerProfile.Performance
        const rows = [row.section("Power mode")]
        if (prefs.caps.profiles) {
            rows.push(row.choice("Profile", Object.keys(profiles), quick.powerMode, value => { PowerProfiles.profile = profiles[value] }))
            if (sys.liveBattery) {
                const options = ["Keep current"].concat(Object.keys(profiles))
                rows.push(
                    row.pick("On battery", "power.onBattery", options, options[0]),
                    row.pick("Plugged in", "power.pluggedIn", options, options[0]),
                    row.toggle("Automatic power saver", "power.autoSaver")
                )
            }
        }
        if (sys.liveBattery) {
            rows.push(row.toggle("Low battery warning", "power.warning"))
            if (prefs.get("power.warning", false) || prefs.get("power.autoSaver", false)) {
                rows.push(row.choice("Low battery", ["10%", "15%", "20%", "25%"], prefs.get("power.threshold", 20) + "%", value => row.set("power.threshold", parseInt(value))))
            }
        }
        for (const [name, battery] of Object.entries(prefs.caps.thresholds || {})) {
            const limits = [80, 90, 100].filter(value => value >= battery.minimum).map(value => value + "%")
            rows.push(row.choice("Charge limit · " + name, limits, battery.limit + "%", value => prefs.run("limit", name, parseInt(value)), "Requires approval · May reset on restart"))
        }
        if (sys.hasBattery) {
            rows.push(row.section("Battery"), row.fact(sys.batteryState, sys.batteryPercent + "%"), row.fact("Estimated time", sys.batteryEstimate || "—"))
        }
        if (sys.liveBattery) {
            rows.push(
                row.fact("Energy", sys.battery.energy.toFixed(1) + " / " + sys.battery.energyCapacity.toFixed(1) + " Wh"),
                row.fact("Power", Math.abs(sys.battery.changeRate).toFixed(1) + " W")
            )
        }
        if (sys.batteryHealth) rows.push(row.fact("Battery health", sys.batteryHealth.split(" ")[0]))
        rows.push(row.section("Screen and sleep"))
        if (prefs.caps.swayidle) {
            rows.push(row.minutes("Automatic lock", "power.lock", [1, 2, 5, 10, 15, 30, 60], 5))
            if (prefs.caps.brightnessctl && quick.brightness >= 0) {
                rows.push(row.minutes("Dim screen", "power.dim", [0, 1, 2, 5, 10, 15]))
            }
            if (prefs.caps.suspend) {
                rows.push(row.minutes("Suspend", "power.suspend", [0, 5, 10, 15, 30, 60, 120]))
            }
        }
        if (prefs.caps.lid) {
            const lidOptions = ["System", "Lock", "Ignore"].concat(prefs.caps.suspend ? ["Suspend"] : [])
            rows.push(row.pick("Close lid", "power.lid", lidOptions, "System"))
        }
        rows.push(row.link("Lock session", "Lock now", () => lockNowRequested()))
        return rows
    }

    function inputRows() {
        const rows = [
            row.section("Keyboard"),
            row.choice("Layout", ["US", "GB", "DE", "FR", "ES"], Config.nested("input", "layout", "us").toUpperCase(), value => row.set("input.layout", value.toLowerCase())),
            row.choice("Repeat delay", ["250 ms", "500 ms", "750 ms"], Config.nested("input", "repeatDelay", 250) + " ms", value => row.set("input.repeatDelay", parseInt(value))),
            row.choice("Repeat rate", ["20", "35", "50", "75"], Config.nested("input", "repeatRate", 35), value => row.set("input.repeatRate", value))
        ]
        if (controls.light >= 0) {
            rows.push(row.link("Keyboard backlight", "Level " + controls.light, () => controls.cycleKeyboard()))
        }
        if (!prefs.caps.keyboard) rows.length = 0
        if (prefs.caps.mouse || prefs.caps.touchpad) {
            rows.push(row.section("Pointer"), row.level("Pointer speed", Config.nested("input", "pointerSpeed", 50), value => row.set("input.pointerSpeed", value)))
        }
        if (prefs.caps.mouse) {
            rows.push(row.inputToggle("Mouse acceleration", "acceleration"), row.toggle("Left-handed mouse", "input.leftHanded"))
        }
        if (prefs.caps.touchpad) {
            rows.push(
                row.section("Touchpad"),
                row.inputToggle("Tap to click", "tap"),
                row.inputToggle("Natural scrolling", "natural"),
                row.inputToggle("Disable while typing", "dwt")
            )
        }
        return rows
    }
}
