import QtQuick
import Quickshell
import "../../config"

QtObject {
    id: desktop

    required property var row
    required property var prefs
    required property var store
    required property var controls
    required property var notices
    required property var apps

    signal shortcutsRequested()
    signal historyRequested()

    function shortcutRows() {
        return [
            row.link("Search all shortcuts", "Open guide", () => shortcutsRequested()),
            row.section("Mod is Super · Clear to restore the default"),
            ...prefs.keys.map(binding => row.edit(
                binding.label,
                binding.value,
                value => prefs.run("shortcut", binding.default, value),
                binding.default !== binding.value ? binding.default : ""
            ))
        ]
    }

    function desktopRows() {
        return [
            row.section("Bar"),
            row.choice("Position", ["Top", "Bottom"], Config.barPosition === "top" ? "Top" : "Bottom", value => store.setBarPosition(value.toLowerCase())),
            row.step("Bar height", Config.barHeight, 24, 44, delta => store.stepBarHeight(delta * 2)),
            row.clockRow(),
            row.toggleRow("Reveal extra controls on hover", Config.nested("bar", "reveal", true), value => row.set("bar.reveal", value)),
            row.section("Weather"),
            { kind: "city", label: "Weather location" },
            row.section("Launcher"),
            row.toggleRow("Show app descriptions", Config.launcherShowDescriptions, value => row.set("launcher.showDescriptions", value)),
            row.section("Workspaces"),
            row.pick("Ready workspaces", "desktop.workspaces", ["1", "2", "3", "4", "5", "6", "7", "8", "9"], 4),
            row.toggle("Focus follows mouse", "desktop.focus", true),
            row.pick("Centre focused window", "desktop.center", ["never", "on-overflow", "always"], "never"),
            row.link("Layout and window rules", "Edit niri.kdl", () => row.editFile(Config.userDir + "/niri.kdl"))
        ]
    }

    function notificationRows() {
        return [
            row.section("Delivery"),
            row.toggleRow("Do not disturb", controls.quiet, value => { controls.quiet = value }),
            row.choice("Panel width", ["300 px", "340 px", "400 px"], Config.notificationWidth + " px", value => row.set("notifications.width", parseInt(value))),
            row.link("Notification history", "Open", () => historyRequested()),
            row.pick("Keep notifications", "notifications.retention", ["1 hour", "1 day", "1 week", "Session"], "Session"),
            row.toggle("Show urgent popups", "notifications.urgent", true),
            row.toggle("Show latest title on lock screen", "notifications.preview"),
            ...notices.sources.map(app => row.member(app, "notifications.blocked", app, true))
        ]
    }

    function appRows() {
        const rows = [
            row.section("Applications"),
            row.link("Installed applications", "List packages", () => row.terminal(["pacman", "-Qe"])),
            row.link("Veyra app catalog", "View catalog", () => row.terminal([Config.cliPath, "apps", "list"])),
            row.section("Defaults"),
            ...apps.defaults.map(group => {
                const names = Object.keys(group.apps)
                if (names.length === 1 && group.current === "Unset") {
                    return row.link(group.label, "Use " + names[0], () => apps.changeApp(group, names[0]))
                }
                return row.choice(group.label, names, group.current, value => apps.changeApp(group, value))
            })
        ]
        if (prefs.caps.gio) {
            const installed = DesktopEntries.applications.values
                .filter(app => Config.appVisible(app) && app.id)
                .sort((a, b) => a.name.localeCompare(b.name))
            rows.push(
                row.section("At sign-in"),
                row.toggle("Reopen apps from the last session", "startup.restore"),
                ...installed.map(app => row.member(app.name, "startup.enabled", app.id.replace(/\.desktop$/, "")))
            )
        }
        return rows
    }
}
