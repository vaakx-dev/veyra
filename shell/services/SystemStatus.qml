import QtQuick
import "../config"
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower

Scope {
    id: status
    signal batteryWarning()
    readonly property bool low: liveBattery && !pluggedIn && batteryPercent <= Config.nested("power","threshold",20)
    readonly property bool saving: low && Config.nested("power","autoSaver",false)
    readonly property string policy: Config.nested("power",pluggedIn ? "pluggedIn" : "onBattery","Keep current")
    property int previousMode: -1
    onLowChanged: if (low && Config.nested("power","warning",false)) batteryWarning()
    onSavingChanged: policyTimer.restart()
    onPolicyChanged: policyTimer.restart()
    onPluggedInChanged: policyTimer.restart()
    onLiveBatteryChanged: policyTimer.restart()
    Timer {
        id: policyTimer
        interval: 350
        onTriggered: {
            if (!status.liveBattery || Quickshell.env("VEYRA_SPACE")) return
            if (status.saving) {
                if (status.previousMode<0) status.previousMode=PowerProfiles.profile
                PowerProfiles.profile=PowerProfile.PowerSaver
                return
            }
            const modes={"Power saver":PowerProfile.PowerSaver,Balanced:PowerProfile.Balanced}
            if (PowerProfiles.hasPerformanceProfile) modes.Performance=PowerProfile.Performance
            const next=modes[status.policy] ?? status.previousMode
            if (next>=0) PowerProfiles.profile=next
            status.previousMode=-1
        }
    }

    property string _clockTime: Qt.formatTime(new Date(), Config.nested("bar","clock12",false) ? "h:mm AP" : "HH:mm")
    property int _runningSpaceCount: 0
    property int _volumeLevel: -1
    property bool _volumeMuted: false
    property bool _networkOnline: false
    property bool _networkKnown: false
    property string networkType: ""
    property bool _hasBattery: false
    property int _batteryPercent: 0
    property bool _batteryCharging: false

    readonly property var pwSink: Pipewire.defaultAudioSink
    readonly property bool pwReady: !!(pwSink && pwSink.ready && pwSink.audio)

    readonly property string clockTime: _clockTime
    readonly property int runningSpaceCount: _runningSpaceCount
    readonly property int volumeLevel: pwReady ? Math.max(0, Math.min(100, Math.round(pwSink.audio.volume * 100))) : _volumeLevel
    readonly property bool volumeMuted: pwReady ? !!pwSink.audio.muted : _volumeMuted
    readonly property bool networkOnline: _networkOnline
    readonly property bool networkKnown: _networkKnown
    readonly property var battery: UPower.displayDevice
    readonly property bool liveBattery: !!battery && battery.ready && battery.isPresent && battery.isLaptopBattery
    readonly property bool hasBattery: liveBattery || _hasBattery
    readonly property int batteryPercent: liveBattery ? Math.min(100, Math.round(battery.percentage * 100)) : _batteryPercent
    readonly property bool batteryCharging: liveBattery ? battery.state === UPowerDeviceState.Charging : _batteryCharging
    readonly property bool pluggedIn: liveBattery && !UPower.onBattery && battery.state !== UPowerDeviceState.Discharging
    readonly property string batteryLabel: batteryPercent + "%" + (batteryCharging ? " · Charging"
        : pluggedIn ? " · Plugged in" : batteryPercent <= 5 ? " · Critical" : batteryPercent <= 15 ? " · Low" : "")

    readonly property var packs: UPower.devices.values.filter(d => d.ready && d.isPresent && d.isLaptopBattery)
    readonly property string batteryHealth: packs.length === 1 && packs[0].healthSupported
        ? Math.round(packs[0].healthPercentage) + "% health" : ""
    readonly property string batteryState: batteryCharging ? "Charging"
        : pluggedIn ? (battery.state === UPowerDeviceState.FullyCharged ? "Fully charged" : "Plugged in")
        : "On battery"
    readonly property string batteryEstimate: liveBattery ? estimateTime(battery) : ""

    function estimateTime(device) {
        const charging = device.state === UPowerDeviceState.Charging
        if (!charging && device.state !== UPowerDeviceState.Discharging) return ""
        let seconds = charging ? device.timeToFull : device.timeToEmpty
        if (!(seconds > 0)) {
            const energy = charging ? device.energyCapacity - device.energy : device.energy
            const rate = Math.abs(device.changeRate)
            if (!(energy > 0 && rate > 0)) return "Time estimate unavailable"
            seconds = 3600 * energy / rate
        }
        const minutes = Math.max(1, Math.round(seconds / 60))
        const hours = Math.floor(minutes / 60)
        const duration = [hours ? hours + " h" : "", minutes % 60 ? minutes % 60 + " min" : ""].filter(Boolean).join(" ")
        return "About " + duration + (charging ? " until full" : " remaining")
    }

    PwObjectTracker {
        objects: Pipewire.defaultAudioSink ? [Pipewire.defaultAudioSink] : []
    }

    function applyVolume(pct, muted) {
        if (pct !== undefined && pct !== null && !isNaN(pct)) {
            _volumeLevel = Math.max(0, Math.min(100, Math.round(pct)))
        }
        _volumeMuted = !!muted
    }

    function parseVolumeOutput(raw) {
        const trimmed = (raw || "").trim()
        if (trimmed.length === 0) return false
        const isMuted = trimmed.indexOf("MUTED") !== -1
        const match = trimmed.match(/([0-9]+(?:\.[0-9]+)?)/)
        if (!match) return false
        const ratio = Math.max(0, Math.min(1, parseFloat(match[1])))
        applyVolume(Math.round(ratio * 100), isMuted)
        return true
    }

    function refreshVolume() {
        if (pwReady) return
        if (!volumeProc.running) {
            volumeProc.running = true
        }
    }

    function refreshNetwork() {
        if (!statusProc.running) {
            statusProc.running = true
        }
    }

    function toggleMute() {
        if (pwReady) {
            pwSink.audio.muted = !pwSink.audio.muted
            return
        }
        if (muteProc.running) muteProc.running = false
        muteProc.running = true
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
            status._clockTime = Qt.formatTime(new Date(), Config.nested("bar","clock12",false) ? "h:mm AP" : "HH:mm")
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
        id: volumeProc
        command: ["wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@"]
        stdout: StdioCollector {
            onStreamFinished: {
                status.parseVolumeOutput(text)
            }
        }
    }

    Process {
        id: muteProc
        command: ["sh", "-c", "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle && wpctl get-volume @DEFAULT_AUDIO_SINK@"]
        stdout: StdioCollector {
            onStreamFinished: {
                status.parseVolumeOutput(text)
            }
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
                    status.networkType = val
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
