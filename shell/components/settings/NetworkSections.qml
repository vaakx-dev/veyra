import QtQuick
import Quickshell.Networking

QtObject {
    id: network

    required property var row
    required property var prefs
    required property var quick

    function networkRows() {
        const rows = []
        if (quick.wifi && Networking.wifiHardwareEnabled) {
            rows.push(
                row.section("Wireless"),
                row.toggleRow("Wi-Fi", Networking.wifiEnabled, value => { Networking.wifiEnabled = value }),
                row.link("Available networks", quick.connected?.name || "Browse", () => quick.openPopover(false, "Wi-Fi"))
            )
        }

        const id = prefs.selected
        const change = (key, value) => prefs.run("modify", id, key, value)
        const current = prefs.current
        const networks = prefs.networks
        const net = prefs.net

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
                if (label in byLabel) label = base + " · " + item.uuid
                byLabel[label] = item.uuid
                return label
            })
            const currentLabel = labels[networks.indexOf(current)]

            rows.push(
                row.section("Saved connections"),
                row.choice("Connection", labels, currentLabel, value => { prefs.uuid = byLabel[value] || "" })
            )

            if (net.uuid === id) {
                const meteredMap = { yes: "Yes", no: "No" }
                const meteredLabel = meteredMap[net.metered] || "Automatic"
                rows.push(
                    row.toggleRow("Connect automatically", net.auto === "yes", value => change("auto", value ? "yes" : "no")),
                    row.choice("Metered", ["Automatic", "Yes", "No"], meteredLabel, value => change("metered", value === "Automatic" ? "unknown" : value.toLowerCase()))
                )

                if (current.kind === "802-11-wireless") {
                    rows.push(row.choice(
                        "Hardware address",
                        ["Permanent", "Stable", "Random"],
                        prefs.capitalize(net.private, "Default"),
                        value => change("private", value.toLowerCase())
                    ))
                }

                if (["auto", "manual"].includes(net.method)) {
                    const ipv4Value = net.method === "auto"
                        ? ""
                        : [net.address, net.gateway].filter(Boolean).join(", ")
                    rows.push(
                        row.edit("IPv4", ipv4Value, value => change("ip", value), "Address/prefix, gateway · Clear for DHCP", "Automatic"),
                        row.edit("DNS servers", net.dns, value => change("dns", value), "Comma-separated IPv4 addresses", "Automatic")
                    )
                }

                if (current.device) {
                    rows.push(row.link("Apply saved changes", "Reapply", () => change("apply", "now")))
                }
            }
        }

        const vpn = (prefs.caps.connections || []).filter(item => ["vpn", "wireguard"].includes(item.kind))
        if (vpn.length) {
            rows.push(row.section("VPN"))
            for (const item of vpn) {
                rows.push(row.toggleRow(item.name, !!item.device, value => prefs.run("modify", item.uuid, "vpn", value ? "up" : "down")))
            }
        }

        const schemas = prefs.schemas
        if ("proxy" in schemas) {
            rows.push(
                row.section("Desktop proxy"),
                row.choice("Mode", ["None", "Manual", "Auto"], prefs.capitalize(schemas.proxy, "None"), value => prefs.system("proxy", value.toLowerCase()))
            )
            if (schemas.proxy === "manual") {
                rows.push(
                    row.edit("HTTP host", schemas.proxyHost, value => prefs.system("proxyHost", value)),
                    row.edit("Port", schemas.proxyPort, value => prefs.system("proxyPort", value))
                )
            }
            if (schemas.proxy === "auto") {
                rows.push(row.edit("Configuration URL", schemas.proxyUrl, value => prefs.system("proxyUrl", value)))
            }
        }

        if (prefs.caps.nmcli) {
            rows.push(row.link("Network devices", "View status", () => row.terminal(["nmcli", "device", "status"])))
        }

        return rows
    }
}
