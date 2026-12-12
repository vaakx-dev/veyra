pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic as Controls
import Quickshell.Io
import "../config"

Item {
    id: controls
    implicitHeight: 26
    clip: true
    implicitWidth: expanded ? buttons.implicitWidth : 0
    property bool expanded: false
    property bool quiet: false
    property int light: -1
    readonly property bool nightEnabled: night.running
    readonly property string hint: !expanded ? "" : nightButton.hint || quietButton.hint || keyboardButton.hint
    signal error(string message)
    function toggleNight() { night.running = !night.running }
    function cycleKeyboard() { if (!keyboard.running) keyboard.running = true }

    component Toggle: Controls.Button {
        id: toggle
        required property string label
        required property string glyph
        property bool active: false
        implicitWidth: 28
        implicitHeight: controls.height
        padding: 0
        hoverEnabled: true
        Accessible.name: label
        readonly property string hint: hovered ? label : ""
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
        visible: opacity > 0
        opacity: controls.expanded ? 1 : 0
        enabled: controls.expanded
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
        command: ["sh", "-ec",
            "kbd() { busctl --system call org.freedesktop.UPower /org/freedesktop/UPower/KbdBacklight org.freedesktop.UPower.KbdBacklight \"$@\"; }; " +
            "max=$(kbd GetMaxBrightness); level=$(kbd GetBrightness); " +
            "max=${max#i }; level=${level#i }; [ \"$max\" -gt 0 ]; " +
            "if [ \"$1\" = cycle ]; then level=$(((level + 1) % (max + 1))); kbd SetBrightness i \"$level\"; fi; echo \"$level\"",
            "keyboard", initial ? "read" : "cycle"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (text.trim().length) controls.light = Number(text.trim())
            }
        }
        onExited: function(code) {
            if (!initial && code !== 0) controls.error("Keyboard light unavailable")
            initial = false
        }
    }
}
