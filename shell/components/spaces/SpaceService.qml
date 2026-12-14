import QtQuick
import Quickshell
import Quickshell.Io
import "../../config"

Item {
    id: service

    property bool active: false
    property var spaces: []
    property bool listError: false
    property string errorText: ""
    property string pendingCreate: ""

    readonly property bool loading: listProc.running
    readonly property bool busy: actionProc.running
    readonly property string cli: Config.cliPath || "veyra"

    signal listChanged()
    signal spaceCreated(string name)

    function refresh() {
        if (!listProc.running && !busy) listProc.running = true
    }

    function runAction(action, name) {
        if (busy) return
        errorText = ""
        pendingCreate = action === "create" ? name : ""
        const args = [cli, "space", action, name]
        if (action === "destroy") args.push("--force")
        actionProc.command = args
        actionProc.running = true
    }

    function attach(name) {
        Quickshell.execDetached([cli, "space", "attach", name])
    }

    Timer {
        interval: 3000
        running: service.active
        repeat: true
        onTriggered: service.refresh()
    }

    Process {
        id: listProc
        command: [service.cli, "space", "list", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text)
                    if (!Array.isArray(parsed)) throw new Error("Invalid spaces list")
                    if (JSON.stringify(parsed) !== JSON.stringify(service.spaces)) {
                        service.spaces = parsed
                        service.listChanged()
                    }
                    service.listError = false
                } catch (e) {
                    service.listError = true
                }
            }
        }
    }

    Process {
        id: actionProc
        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim()) service.errorText = text.trim()
            }
        }
        onExited: function(code, status) {
            if (code === 0 && service.pendingCreate) service.spaceCreated(service.pendingCreate)
            if (code !== 0 && !service.errorText) service.errorText = "The space could not be updated."
            service.pendingCreate = ""
            Qt.callLater(service.refresh)
        }
    }
}
