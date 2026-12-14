pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "../../config"

Item {
    id: display
    visible: false
    property var outputs: []
    property int index: 0
    readonly property var current: outputs[index] || null
    property string percent: "100"
    property string mode: ""
    property string rotationName: "normal"
    property int seconds: 0
    property string error: ""
    readonly property bool busy: trial.running
    readonly property bool changed: !!current && (percent !== current.scale || mode !== current.mode || rotationName !== current.transform)
    readonly property string helper: Quickshell.shellPath("services/displays.py")
    readonly property var sizes: mode ? mode.split("@")[0].split("x") : []
    readonly property string workspace: {
        if (!mode) return ""
        const sides = sizes.map(n => Math.round(Number(n) * 100 / Number(percent)))
        if (rotationName.endsWith("90") || rotationName.endsWith("270")) sides.reverse()
        return sides.join(" × ") + " workspace"
    }

    function select(i) {
        index = i
        if (!current) return
        percent = current.scale
        mode = current.mode
        rotationName = current.transform
    }

    function refresh() {
        if (!busy && !probe.running) probe.running = true
    }

    function preview() {
        if (!changed || busy) return
        error = ""
        trial.command = ["python", helper, Config.userDir, current.name, percent, mode, rotationName]
        trial.running = true
    }

    function answer(keep) {
        if (busy) trial.write(keep ? "keep\n" : "revert\n")
        seconds = 0
    }

    Process {
        id: probe
        command: ["python", display.helper]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const name = display.current?.name
                    display.outputs = JSON.parse(text)
                    display.select(Math.max(0, display.outputs.findIndex(o => o.name === name)))
                } catch (_) {
                    display.outputs = []
                }
            }
        }
    }

    Process {
        id: trial
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => { if (line.trim() === "ready") display.seconds = 15 }
        }
        onExited: code => {
            display.seconds = 0
            if (code !== 0) display.error = "Couldn’t apply display settings. Check the display connection."
            Qt.callLater(display.refresh)
        }
    }

    Timer {
        interval: 1000
        running: display.seconds > 0
        repeat: true
        onTriggered: display.seconds--
    }
}
