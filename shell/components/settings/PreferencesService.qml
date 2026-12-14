pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Io
import "../../config"

Item {
    id: prefs
    visible: false

    property var caps: ({})
    property var keys: []
    property var net: ({})
    property string uuid: ""

    readonly property var schemas: caps.schemas || {}
    readonly property var networks: (caps.connections || []).filter(item => item.kind.startsWith("802"))
    readonly property var current: networks.find(item => item.uuid === uuid) || networks[0]
    readonly property string selected: current?.uuid || ""

    signal statusReported(string text)

    onSelectedChanged: refreshNetwork()

    function refreshNetwork() {
        if (!selected || network.running) return
        network.command = [Config.cliPath, "preferences", "network", selected]
        network.running = true
    }

    function refresh() {
        probe.running = true
        shortcuts.running = true
        refreshNetwork()
    }

    function run(...args) {
        if (writer.running) {
            statusReported("A change is still pending")
            return
        }
        writer.command = [Config.cliPath, "preferences"].concat(args.map(value => String(value)))
        writer.running = true
    }

    function system(key, value) {
        run("system", key, value)
    }

    function get(key, fallback) {
        const [section, field] = key.split(".")
        return Config.nested(section, field, fallback)
    }

    function capitalize(text, fallback) {
        if (!text) return fallback
        return text[0].toUpperCase() + text.slice(1)
    }

    Process {
        id: probe
        command: [Config.cliPath, "preferences", "inspect"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    prefs.caps = JSON.parse(text)
                } catch (_) {
                    prefs.statusReported("Couldn’t read device settings")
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
                    prefs.statusReported("Couldn’t read shortcuts")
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
            prefs.statusReported(code ? errors.text.trim() || "Couldn’t save" : "Saved")
            prefs.refresh()
        }
    }
}
