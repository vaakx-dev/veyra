pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "../config"

Item {
    id: prefs
    required property var panel
    property var caps: ({})
    property var keys: []
    property var net: ({})
    readonly property var schemas: caps.schemas || {}
    readonly property var networks: (caps.connections || []).filter(item => item.kind.startsWith("802"))
    property string uuid: ""
    readonly property var current: networks.find(item => item.uuid === uuid) || networks[0]
    readonly property string selected: current?.uuid || ""

    onSelectedChanged: refreshNetwork()

    function refreshNetwork() {
        if (!selected || network.running) {
            return
        }
        network.command = [Config.cliPath, "preferences", "network", selected]
        network.running = true
    }

    function refresh() {
        probe.running = true
        shortcuts.running = true
        refreshNetwork()
    }

    Process {
        id: probe
        command: [Config.cliPath, "preferences", "inspect"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    prefs.caps = JSON.parse(text)
                } catch (_) {
                    prefs.panel.report("Couldn’t read device settings")
                }
            }
        }
    }

    Process {
        id: shortcuts
        command: [Config.cliPath, "preferences", "bindings"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    prefs.keys = JSON.parse(text)
                } catch (_) {
                    prefs.panel.report("Couldn’t read shortcuts")
                }
            }
        }
    }

    Process {
        id: network
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    prefs.net = JSON.parse(text)
                } catch (_) {
                    prefs.net = {}
                }
            }
        }
        onExited: {
            if (command[3] !== prefs.selected) {
                Qt.callLater(prefs.refreshNetwork)
            }
        }
    }

    Process {
        id: writer
        stderr: StdioCollector { id: errors }
        onExited: code => {
            prefs.panel.report(code ? errors.text.trim() || "Couldn’t save" : "Saved")
            prefs.refresh()
        }
    }

    function run(...args) {
        if (writer.running) {
            return panel.report("A change is still pending")
        }
        writer.command = [Config.cliPath, "preferences"].concat(args.map(value => String(value)))
        writer.running = true
    }

    function system(key, value) {
        run("system", key, value)
    }

    function edit(label, value, apply, hint, placeholder) {
        return { kind: "edit", label, value, apply, hint, placeholder }
    }

    function get(key, fallback) {
        const [section, field] = key.split(".")
        return Config.nested(section, field, fallback)
    }

    function toggle(label, key, fallback = false) {
        return panel.toggleRow(label, get(key, fallback), value => panel.set(key, value))
    }

    function pick(label, key, options, fallback, hint) {
        return panel.choice(label, options, get(key, fallback), value => panel.set(key, value), hint)
    }

    function minutes(label, key, options, fallback = 0) {
        const format = n => (n ? n + " min" : "Off")
        return panel.choice(
            label,
            options.map(format),
            format(get(key, fallback)),
            value => panel.set(key, parseInt(value) || 0)
        )
    }

    function schema(label, key, invert = false) {
        if (!(key in schemas)) {
            return []
        }
        const active = (schemas[key] === "true") !== invert
        return [panel.toggleRow(label, active, value => system(key, value !== invert))]
    }

    function member(label, key, item, invert = false) {
        const list = get(key, [])
        const active = list.includes(item) !== invert
        return panel.toggleRow(label, active, value => {
            const next = value !== invert
                ? list.concat([item])
                : list.filter(entry => entry !== item)
            panel.set(key, JSON.stringify(next))
        })
    }

    function capitalize(text, fallback) {
        if (!text) {
            return fallback
        }
        return text[0].toUpperCase() + text.slice(1)
    }

    function connections() {
        const rows = []
        const id = selected
        const change = (key, value) => run("modify", id, key, value)

        if (current) {
            const baseLabels = networks.map(item => item.name + (item.device ? " · " + item.device : ""))
            const counts = {}
            for (const base of baseLabels) {
                counts[base] = (counts[base] || 0) + 1
            }
            const byLabel = {}
            const labels = networks.map((item, index) => {
                const base = baseLabels[index]
                let label = counts[base] > 1 ? base + " · " + item.uuid.slice(0, 8) : base
                if (label in byLabel) {
                    label = base + " · " + item.uuid
                }
                byLabel[label] = item.uuid
                return label
            })
            const currentLabel = labels[networks.indexOf(current)]

            rows.push(
                panel.section("Saved connections"),
                panel.choice("Connection", labels, currentLabel, value => {
                    uuid = byLabel[value] || ""
                })
            )

            if (net.uuid === id) {
                const meteredMap = { yes: "Yes", no: "No" }
                const meteredLabel = meteredMap[net.metered] || "Automatic"
                rows.push(
                    panel.toggleRow(
                        "Connect automatically",
                        net.auto === "yes",
                        value => change("auto", value ? "yes" : "no")
                    ),
                    panel.choice(
                        "Metered",
                        ["Automatic", "Yes", "No"],
                        meteredLabel,
                        value => change("metered", value === "Automatic" ? "unknown" : value.toLowerCase())
                    )
                )

                if (current.kind === "802-11-wireless") {
                    rows.push(
                        panel.choice(
                            "Hardware address",
                            ["Permanent", "Stable", "Random"],
                            capitalize(net.private, "Default"),
                            value => change("private", value.toLowerCase())
                        )
                    )
                }

                if (["auto", "manual"].includes(net.method)) {
                    const ipv4Value = net.method === "auto"
                        ? ""
                        : [net.address, net.gateway].filter(Boolean).join(", ")
                    rows.push(
                        edit(
                            "IPv4",
                            ipv4Value,
                            value => change("ip", value),
                            "Address/prefix, gateway · Clear for DHCP",
                            "Automatic"
                        ),
                        edit(
                            "DNS servers",
                            net.dns,
                            value => change("dns", value),
                            "Comma-separated IPv4 addresses",
                            "Automatic"
                        )
                    )
                }

                if (current.device) {
                    rows.push(panel.link("Apply saved changes", "Reapply", () => change("apply", "now")))
                }
            }
        }

        const vpn = (caps.connections || []).filter(item => ["vpn", "wireguard"].includes(item.kind))
        if (vpn.length) {
            rows.push(panel.section("VPN"))
            for (const item of vpn) {
                rows.push(
                    panel.toggleRow(
                        item.name,
                        !!item.device,
                        value => run("modify", item.uuid, "vpn", value ? "up" : "down")
                    )
                )
            }
        }

        if ("proxy" in schemas) {
            rows.push(
                panel.section("Desktop proxy"),
                panel.choice(
                    "Mode",
                    ["None", "Manual", "Auto"],
                    capitalize(schemas.proxy, "None"),
                    value => system("proxy", value.toLowerCase())
                )
            )
            if (schemas.proxy === "manual") {
                rows.push(
                    edit("HTTP host", schemas.proxyHost, value => system("proxyHost", value)),
                    edit("Port", schemas.proxyPort, value => system("proxyPort", value))
                )
            }
            if (schemas.proxy === "auto") {
                rows.push(edit("Configuration URL", schemas.proxyUrl, value => system("proxyUrl", value)))
            }
        }

        return rows
    }

    function power(profiles) {
        const rows = []
        if (caps.profiles) {
            const options = ["Keep current"].concat(Object.keys(profiles))
            if (panel.sys.liveBattery) {
                rows.push(
                    pick("On battery", "power.onBattery", options, options[0]),
                    pick("Plugged in", "power.pluggedIn", options, options[0]),
                    toggle("Automatic power saver", "power.autoSaver")
                )
            }
        }

        if (panel.sys.liveBattery) {
            rows.push(toggle("Low battery warning", "power.warning"))
            if (get("power.warning", false) || get("power.autoSaver", false)) {
                rows.push(
                    panel.choice(
                        "Low battery",
                        ["10%", "15%", "20%", "25%"],
                        get("power.threshold", 20) + "%",
                        value => panel.set("power.threshold", parseInt(value))
                    )
                )
            }
        }

        for (const [name, battery] of Object.entries(caps.thresholds || {})) {
            const limits = [80, 90, 100].filter(value => value >= battery.minimum).map(value => value + "%")
            rows.push(
                panel.choice(
                    "Charge limit · " + name,
                    limits,
                    battery.limit + "%",
                    value => run("limit", name, parseInt(value)),
                    "Requires approval · May reset on restart"
                )
            )
        }

        return rows
    }

    function idle() {
        const rows = [panel.section("Screen and sleep")]
        if (caps.swayidle) {
            rows.push(minutes("Automatic lock", "power.lock", [1, 2, 5, 10, 15, 30, 60], 5))
            if (caps.brightnessctl && panel.quick.brightness >= 0) {
                rows.push(minutes("Dim screen", "power.dim", [0, 1, 2, 5, 10, 15]))
            }
            if (caps.suspend) {
                rows.push(minutes("Suspend", "power.suspend", [0, 5, 10, 15, 30, 60, 120]))
            }
        }
        if (caps.lid) {
            const lidOptions = ["System", "Lock", "Ignore"].concat(caps.suspend ? ["Suspend"] : [])
            rows.push(pick("Close lid", "power.lid", lidOptions, "System"))
        }
        return rows
    }

    function startup() {
        if (!caps.gio) {
            return []
        }
        const apps = DesktopEntries.applications.values
            .filter(app => Config.appVisible(app) && app.id)
            .sort((a, b) => a.name.localeCompare(b.name))
        return [
            panel.section("At sign-in"),
            toggle("Reopen apps from the last session", "startup.restore"),
            ...apps.map(app => member(app.name, "startup.enabled", app.id.replace(/\.desktop$/, "")))
        ]
    }

    function privacy() {
        const rows = []
        if (caps.cliphist) {
            rows.push(
                toggle("Remember new copies", "clipboard.remember", true),
                pick("History limit", "clipboard.limit", ["50", "100", "250", "500", "750", "1000"], 750),
                toggle("Clear history at sign-out", "clipboard.clearOnLogout")
            )
        }
        const access = []
        if (caps.camera) {
            access.push(...schema("Camera", "camera", true))
        }
        if (panel.mic) {
            access.push(...schema("Microphone", "microphone", true))
        }
        access.push(...schema("Location", "location"))
        if (access.length) {
            rows.push(panel.section("Permissions · For apps that follow desktop preferences"), ...access)
        }
        return rows
    }

    function region() {
        const rows = [
            panel.section("Region"),
            panel.fact("System locale", Qt.locale().name)
        ]
        if (caps.localectl && caps.locales?.length > 1) {
            const localeFields = [
                ["LANG", "Language", caps.language],
                ["LC_TIME", "Regional dates", caps.region]
            ]
            for (const [key, label, value] of localeFields) {
                rows.push(
                    panel.choice(
                        label,
                        caps.locales,
                        value,
                        selectedValue => system(key, selectedValue),
                        "Takes effect at next sign-in"
                    )
                )
            }
        }
        if (caps.timezone) {
            rows.push(edit("Time zone", caps.timezone, value => system("timezone", value), "Area/City"))
        }
        if (caps.ntp) {
            rows.push(panel.toggleRow("Automatic time", caps.ntp === "yes", value => system("ntp", value)))
        }
        rows.push(
            pick("Date format", "region.date", ["Long", "Day first", "Month first", "ISO"], "Long"),
            pick("Week starts", "region.week", ["Monday", "Sunday"], "Monday"),
            pick("Temperature", "region.unit", ["°C", "°F"], "°C")
        )
        return rows
    }

    function maintenance() {
        const rows = []
        if (caps.checkupdates) {
            rows.push(
                pick("Check for updates", "maintenance.updates", ["Off", "Daily", "Weekly"], "Off"),
                toggle("Notify when available", "maintenance.notify", true)
            )
        }
        const snapshots = caps.snapshots || []
        for (const name of snapshots) {
            const label = name === "home" ? "Extra home snapshots" : "Extra system snapshots"
            rows.push(pick(label, "maintenance." + name, ["Off", "Hourly", "Daily", "Weekly"], "Off"))
        }
        if (snapshots.some(config => get("maintenance." + config, "Off") !== "Off")) {
            rows.push(
                pick(
                    "Snapshots to keep",
                    "maintenance.keep",
                    ["5", "10", "20", "50"],
                    10,
                    "Only scheduled Veyra snapshots"
                )
            )
        }
        return rows
    }
}
