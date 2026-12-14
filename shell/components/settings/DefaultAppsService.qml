pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: apps
    visible: false

    property var defaults: []

    signal statusReported(string text)

    function refresh() {
        associations.running = true
    }

    function changeApp(group, value) {
        if (changeDefault.running) return
        changeDefault.command = ["python", Quickshell.shellPath("services/defaults.py"), group.label, group.apps[value]]
        changeDefault.running = true
    }

    Process {
        id: associations
        command: ["python", Quickshell.shellPath("services/defaults.py")]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    apps.defaults = JSON.parse(text)
                } catch (_) {
                    apps.defaults = []
                }
            }
        }
        onExited: code => {
            if (code) apps.statusReported("Couldn’t load default applications.")
        }
    }

    Process {
        id: changeDefault
        onExited: code => {
            if (code) apps.statusReported("Couldn’t change the default application.")
            associations.running = true
        }
    }
}
