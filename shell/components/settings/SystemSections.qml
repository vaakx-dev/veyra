import QtQuick
import "../../config"

QtObject {
    id: system

    required property var row
    required property var prefs
    required property var store
    required property var weather
    required property var mic
    required property string systemInfo

    signal lockNowRequested()
    signal clipboardRequested()
    signal appearanceRequested()
    signal showSectionRequested(string section)

    function privacyRows() {
        const rows = [
            row.section("Session"),
            row.link("Lock screen", "Lock now", () => lockNowRequested()),
            row.fact("Administrator requests", "Review in the bar"),
            row.section("Clipboard"),
            row.link("Search clipboard history", "Open", () => clipboardRequested())
        ]
        if (prefs.caps.cliphist) {
            rows.push(
                row.toggle("Remember new copies", "clipboard.remember", true),
                row.pick("History limit", "clipboard.limit", ["50", "100", "250", "500", "750", "1000"], 750),
                row.toggle("Clear history at sign-out", "clipboard.clearOnLogout")
            )
        }
        const access = []
        if (prefs.caps.camera) access.push(...row.schema("Camera", "camera", true))
        if (mic) access.push(...row.schema("Microphone", "microphone", true))
        access.push(...row.schema("Location", "location"))
        if (access.length) {
            rows.push(row.section("Permissions · For apps that follow desktop preferences"), ...access)
        }
        rows.push(
            row.section("Location"),
            row.fact("Weather city", weather.place?.name || "Off"),
            row.link("Change or clear location", "Desktop", () => showSectionRequested("Desktop"))
        )
        return rows
    }

    function accessibilityRows() {
        return [
            row.section("Reading"),
            row.step("Text size", Theme.fontSize, 11, 16, delta => store.stepFontSize(delta)),
            row.toggle("High contrast", "accessibility.contrast"),
            row.toggle("Large pointer", "accessibility.cursor"),
            ...row.schema("Sticky keys", "stickykeys-enable"),
            ...row.schema("Slow keys", "slowkeys-enable"),
            row.section("Motion"),
            row.choice("Animation duration", ["Off", "120 ms", "320 ms"], Theme.motionMs ? Theme.motionMs + " ms" : "Off", value => store.setMotion(parseInt(value) || 0)),
            row.link("Contrast and theme", "Appearance", () => appearanceRequested())
        ]
    }

    function regionRows() {
        const rows = [row.section("Region"), row.fact("System locale", Qt.locale().name)]
        if (prefs.caps.localectl && prefs.caps.locales?.length > 1) {
            const localeFields = [
                ["LANG", "Language", prefs.caps.language],
                ["LC_TIME", "Regional dates", prefs.caps.region]
            ]
            for (const [key, label, value] of localeFields) {
                rows.push(row.choice(label, prefs.caps.locales, value, selectedValue => prefs.system(key, selectedValue), "Takes effect at next sign-in"))
            }
        }
        if (prefs.caps.timezone) {
            rows.push(row.edit("Time zone", prefs.caps.timezone, value => prefs.system("timezone", value), "Area/City"))
        }
        if (prefs.caps.ntp) {
            rows.push(row.toggleRow("Automatic time", prefs.caps.ntp === "yes", value => prefs.system("ntp", value)))
        }
        rows.push(
            row.pick("Date format", "region.date", ["Long", "Day first", "Month first", "ISO"], "Long"),
            row.pick("Week starts", "region.week", ["Monday", "Sunday"], "Monday"),
            row.pick("Temperature", "region.unit", ["°C", "°F"], "°C"),
            row.section("Time"),
            row.clockRow(),
            row.link("Keyboard layout", "Keyboard & mouse", () => showSectionRequested("Keyboard & mouse"))
        )
        return rows
    }

    function updateRows() {
        const rows = [
            row.section("Software"),
            row.link("Pending packages", "View local list", () => row.terminal(["pacman", "-Qu"])),
            row.link("Veyra installation", "Run diagnostics", () => row.terminal([Config.cliPath, "doctor"])),
            row.section("Recovery")
        ]
        if (prefs.caps.checkupdates) {
            rows.push(
                row.pick("Check for updates", "maintenance.updates", ["Off", "Daily", "Weekly"], "Off"),
                row.toggle("Notify when available", "maintenance.notify", true)
            )
        }
        const snapshots = prefs.caps.snapshots || []
        for (const name of snapshots) {
            const label = name === "home" ? "Extra home snapshots" : "Extra system snapshots"
            rows.push(row.pick(label, "maintenance." + name, ["Off", "Hourly", "Daily", "Weekly"], "Off"))
        }
        if (snapshots.some(config => prefs.get("maintenance." + config, "Off") !== "Off")) {
            rows.push(row.pick("Snapshots to keep", "maintenance.keep", ["5", "10", "20", "50"], 10, "Only scheduled Veyra snapshots"))
        }
        rows.push(
            row.link("System snapshots", "View snapshots", () => row.terminal([Config.cliPath, "snapshot", "list"])),
            row.link("Home snapshots", "View snapshots", () => row.terminal([Config.cliPath, "snapshot", "list", "--config", "home"]))
        )
        return rows
    }

    function systemRows() {
        const rows = [
            row.section("Device"),
            row.fact("Operating system", "Veyra Linux · Arch"),
            row.fact("Kernel", systemInfo),
            row.fact("Desktop", "Niri · Quickshell"),
            row.link("Storage", "View usage", () => row.terminal(["df", "-h", "/", "/home"]))
        ]
        if (prefs.caps.hostname) {
            rows.push(row.edit("Device name", prefs.caps.hostname, value => prefs.system("hostname", value)))
        }
        if (prefs.caps["trash-empty"]) {
            const trashDays = prefs.get("maintenance.trash", 0)
            rows.push(row.choice(
                "Delete old trash",
                ["Never", "30 days", "90 days"],
                trashDays ? trashDays + " days" : "Never",
                value => row.set("maintenance.trash", parseInt(value) || 0),
                "Permanently removes older items each day"
            ))
        }
        rows.push(
            row.toggle("Record local maintenance diagnostics", "maintenance.diagnostics"),
            row.section("Configuration"),
            row.link("Desktop preferences", "config.json", () => row.editFile(Config.userPath)),
            row.link("Appearance overrides", "theme.json", () => row.editFile(Theme.userPath)),
            row.link("Window manager", "niri.kdl", () => row.editFile(Config.userDir + "/niri.kdl"))
        )
        return rows
    }
}
