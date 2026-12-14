pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic as Controls
import Quickshell
import Quickshell.Io
import "../config"

Item {
    id: controls

    property bool expanded: false
    property bool quiet: false
    property int light: -1

    readonly property bool nightEnabled: night.running
    readonly property string hint: nightButton.hint || quietButton.hint || keyboardButton.hint
    readonly property string schedule: Config.nested("night", "schedule", "Manual")
    readonly property string city: Config.nested("weather", "location", "")
    readonly property string startTime: Config.nested("night", "start", "18:00")
    readonly property string endTime: Config.nested("night", "end", "06:00")
    readonly property string nightPlan: [schedule, startTime, endTime, schedule === "Sunset" ? city : ""].join("/")

    signal error(string message)

    implicitHeight: 26
    implicitWidth: buttons.implicitWidth
    clip: true

    function toggleNight() {
        if (night.running) night.running = false
        else startNight(false)
    }

    function startNight(automatic) {
        const args = ["sh", "-c", 'PATH="$PATH:$HOME/.local/bin"; exec wlsunset "$@"', "night", "-t", "4000"]
        if (automatic && schedule === "Sunset") {
            let place
            try { place = JSON.parse(city) } catch (_) { return }
            args.push("-T", "6500", "-l", String(place.latitude), "-L", String(place.longitude))
        } else {
            args.push("-T", automatic ? "6500" : "4001", "-S", automatic ? endTime : "06:00", "-s", automatic ? startTime : "18:00")
        }
        night.command = args
        night.running = true
    }

    function cycleKeyboard() {
        if (!keyboard.running) keyboard.running = true
    }

    onNightPlanChanged: {
        if (night.running) night.running = false
        scheduleTimer.restart()
    }

    Timer {
        id: scheduleTimer
        interval: 350
        onTriggered: if (controls.schedule !== "Manual" && !Quickshell.env("VEYRA_SPACE")) controls.startNight(true)
    }

    component Toggle: Controls.Button {
        id: toggle
        required property string label
        required property string glyph
        property bool active: false
        readonly property string hint: hovered ? label : ""

        implicitWidth: 28
        implicitHeight: controls.height
        padding: 0
        hoverEnabled: true
        Accessible.name: label

        contentItem: Item {
            UiIcon {
                anchors.centerIn: parent
                name: toggle.glyph
                color: toggle.active || toggle.hovered ? Theme.fg : Theme.fgMuted
            }
        }

        background: Rectangle {
            radius: Theme.radiusControl
            color: toggle.down ? Theme.surfaceHover : toggle.active ? Theme.selection
                : toggle.hovered ? Theme.highlight : "transparent"
            Behavior on color { ColorAnimation { duration: Theme.motionMs } }
        }
    }

    Row {
        id: buttons
        anchors.right: parent.right
        spacing: 3
        opacity: controls.expanded ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.motionMs } }

        Toggle {
            id: nightButton
            label: "Night light · " + (active ? "On" : "Off")
            glyph: "system/moon"
            active: controls.nightEnabled
            onClicked: controls.toggleNight()
        }

        Toggle {
            id: quietButton
            label: "Do not disturb · " + (active ? "On" : "Off")
            glyph: "system/do-not-disturb"
            active: controls.quiet
            onClicked: controls.quiet = !controls.quiet
        }

        Toggle {
            id: keyboardButton
            visible: controls.light >= 0
            label: "Keyboard light · " + (active ? controls.light : "Off")
            glyph: "hardware/keyboard"
            active: controls.light > 0
            onClicked: controls.cycleKeyboard()
        }
    }

    Process {
        id: night
        command: ["sh", "-c", "PATH=\"$PATH:$HOME/.local/bin\"; exec wlsunset -t 4000 -T 4001 -S 06:00 -s 18:00"]
        onExited: function(code, status) {
            if (status === 0 && code !== 0) controls.error("Night light unavailable")
        }
    }

    Process {
        id: keyboard
        property bool initial: true
        running: true
        command: [
            "sh", "-ec",
            "kbd() { busctl --system call org.freedesktop.UPower /org/freedesktop/UPower/KbdBacklight org.freedesktop.UPower.KbdBacklight \"$@\"; }; " +
            "max=$(kbd GetMaxBrightness); level=$(kbd GetBrightness); " +
            "max=${max#i }; level=${level#i }; [ \"$max\" -gt 0 ]; " +
            "if [ \"$1\" = cycle ]; then level=$(((level + 1) % (max + 1))); kbd SetBrightness i \"$level\"; fi; echo \"$level\"",
            "keyboard", initial ? "read" : "cycle"
        ]
        stdout: StdioCollector {
            onStreamFinished: if (text.trim().length) controls.light = Number(text.trim())
        }
        onExited: function(code) {
            if (!initial && code !== 0) controls.error("Keyboard light unavailable")
            initial = false
        }
    }
}
