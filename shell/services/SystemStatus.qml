import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: status

    property string _clockTime: Qt.formatTime(new Date(), "HH:mm")
    property int _runningSpaceCount: 0
    property int _volumeLevel: -1
    property bool _volumeMuted: false
    property bool _networkOnline: false
    property bool _networkKnown: false
    property bool _hasBattery: false
    property int _batteryPercent: 0
    property bool _batteryCharging: false

    readonly property string clockTime: _clockTime
    readonly property int runningSpaceCount: _runningSpaceCount
    readonly property int volumeLevel: _volumeLevel
    readonly property bool volumeMuted: _volumeMuted
    readonly property bool networkOnline: _networkOnline
    readonly property bool networkKnown: _networkKnown
    readonly property bool hasBattery: _hasBattery
    readonly property int batteryPercent: _batteryPercent
    readonly property bool batteryCharging: _batteryCharging

    function toggleMute() {
        Quickshell.execDetached(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"])
        statusPollTimer.restart()
        if (!statusProc.running) statusProc.running = true
    }

    Component.onCompleted: {
        statusProc.running = true
        spacesProc.running = true
    }

    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: {
            status._clockTime = Qt.formatTime(new Date(), "HH:mm")
        }
    }

    Timer {
        id: statusPollTimer
        interval: 5000
        running: true
        repeat: true
        onTriggered: {
            if (!statusProc.running) statusProc.running = true
            if (!spacesProc.running) spacesProc.running = true
        }
    }

    Process {
        id: spacesProc
        command: ["veyra", "space", "list", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text)
                    if (Array.isArray(parsed)) {
                        let runningCount = 0
                        for (let i = 0; i < parsed.length; i++) {
                            if (parsed[i] && parsed[i].status === "running") {
                                runningCount += 1
                            }
                        }
                        status._runningSpaceCount = runningCount
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: statusProc
        command: [
            "sh", "-c",
            "if command -v wpctl >/dev/null 2>&1; then " +
            "  v=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null); " +
            "  if [ -n \"$v\" ]; then " +
            "    pct=$(printf '%s' \"$v\" | awk '{printf \"%d\", $2 * 100 + 0.5}'); " +
            "    case \"$v\" in *MUTED*) printf 'VOL:%s:1\\n' \"$pct\" ;; *) printf 'VOL:%s:0\\n' \"$pct\" ;; esac; " +
            "  else echo 'VOL:-1:0'; fi; " +
            "else echo 'VOL:-1:0'; fi; " +
            "net=''; " +
            "if command -v nmcli >/dev/null 2>&1; then " +
            "  net=$(nmcli -t -f TYPE,STATE,CONNECTION dev 2>/dev/null | awk -F: '$2==\"connected\"{print $1; exit}'); " +
            "fi; " +
            "if [ -z \"$net\" ]; then " +
            "  for f in /sys/class/net/*/operstate; do " +
            "    [ -r \"$f\" ] || continue; " +
            "    iface=$(basename \"$(dirname \"$f\")\"); " +
            "    [ \"$iface\" = 'lo' ] && continue; " +
            "    if [ \"$(cat \"$f\" 2>/dev/null)\" = 'up' ]; then net=\"$iface\"; break; fi; " +
            "  done; " +
            "fi; " +
            "printf 'NET:%s\\n' \"${net:-offline}\"; " +
            "bat_dir=''; " +
            "for d in /sys/class/power_supply/BAT*; do [ -d \"$d\" ] && bat_dir=\"$d\" && break; done; " +
            "if [ -n \"$bat_dir\" ] && [ -r \"$bat_dir/capacity\" ]; then " +
            "  cap=$(cat \"$bat_dir/capacity\" 2>/dev/null); " +
            "  st=$(cat \"$bat_dir/status\" 2>/dev/null); " +
            "  printf 'BAT:%s:%s\\n' \"$cap\" \"$st\"; " +
            "else echo 'BAT:NONE'; fi"
        ]
        stdout: SplitParser {
            onRead: function(line) {
                const s = (line || "").trim()
                if (s.indexOf("VOL:") === 0) {
                    const parts = s.split(":")
                    const parsed = parseInt(parts[1], 10)
                    status._volumeLevel = isNaN(parsed) ? -1 : Math.max(0, Math.min(100, parsed))
                    status._volumeMuted = parts[2] === "1"
                } else if (s.indexOf("NET:") === 0) {
                    const val = s.slice(4)
                    status._networkKnown = val.length > 0
                    status._networkOnline = val.length > 0 && val !== "offline"
                } else if (s.indexOf("BAT:") === 0) {
                    const rest = s.slice(4)
                    if (rest === "NONE") {
                        status._hasBattery = false
                        status._batteryPercent = 0
                        status._batteryCharging = false
                    } else {
                        const parts = rest.split(":")
                        const pct = parseInt(parts[0], 10)
                        status._hasBattery = true
                        status._batteryPercent = isNaN(pct) ? 0 : Math.max(0, Math.min(100, pct))
                        status._batteryCharging = (parts[1] === "Charging")
                    }
                }
            }
        }
    }
}
