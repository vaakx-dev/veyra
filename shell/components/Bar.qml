import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../config"

PanelWindow {
    id: bar

    signal toggleLauncher()
    signal toggleSpaces()
    signal toggleSettings()
    signal triggerLock()

    property string activeSpace: Config.defaultSpace
    property int runningSpaceCount: 0
    property string clockTime: Qt.formatTime(new Date(), "HH:mm")

    property var workspaces: []

    property int volumeLevel: -1
    property bool volumeMuted: false
    property bool networkOnline: false
    property bool networkKnown: false
    property bool hasBattery: false
    property int batteryPercent: 0
    property bool batteryCharging: false

    function sortWorkspaces(list) {
        const copy = (list || []).slice()
        copy.sort(function(a, b) {
            const ao = String(a.output || "")
            const bo = String(b.output || "")
            if (ao !== bo) return ao < bo ? -1 : 1
            return (a.idx || 0) - (b.idx || 0)
        })
        return copy
    }

    function handleNiriEvent(line) {
        if (!line || line.trim().length === 0) return
        let ev = null
        try {
            ev = JSON.parse(line)
        } catch (e) {
            return
        }
        if (!ev || typeof ev !== "object") return

        if (ev.WorkspacesChanged && ev.WorkspacesChanged.workspaces) {
            workspaces = sortWorkspaces(ev.WorkspacesChanged.workspaces)
        } else if (ev.WorkspaceActivated) {
            const actId = ev.WorkspaceActivated.id
            const actFocused = !!ev.WorkspaceActivated.focused
            const next = []
            for (let i = 0; i < workspaces.length; i++) {
                const ws = Object.assign({}, workspaces[i])
                if (ws.id === actId) {
                    ws.is_active = true
                    ws.is_focused = actFocused
                } else if (actFocused) {
                    ws.is_focused = false
                }
                next.push(ws)
            }
            workspaces = next
        }
    }

    function focusWorkspace(idx) {
        Quickshell.execDetached(["niri", "msg", "action", "focus-workspace", String(idx)])
    }

    function toggleMute() {
        Quickshell.execDetached(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"])
        statusPollTimer.restart()
        if (!statusProc.running) statusProc.running = true
    }

    anchors {
        top: Config.barPosition !== "bottom"
        bottom: Config.barPosition === "bottom"
        left: true
        right: true
    }

    implicitHeight: Config.barHeight
    margins {
        top: 0
        bottom: 0
        left: 0
        right: 0
    }
    color: "transparent"

    Component.onCompleted: {
        workspacesProc.running = true
        niriStream.running = true
        statusProc.running = true
        spacesProc.running = true
    }

    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: {
            bar.clockTime = Qt.formatTime(new Date(), "HH:mm")
        }
    }

    Process {
        id: workspacesProc
        command: ["niri", "msg", "-j", "workspaces"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text)
                    if (Array.isArray(parsed)) {
                        bar.workspaces = bar.sortWorkspaces(parsed)
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: niriStream
        command: ["niri", "msg", "-j", "event-stream"]
        stdout: SplitParser {
            onRead: function(data) {
                bar.handleNiriEvent(data)
            }
        }
        onExited: function(code, status) {
            niriReconnectTimer.restart()
        }
    }

    Timer {
        id: niriReconnectTimer
        interval: 3000
        repeat: false
        onTriggered: {
            if (!niriStream.running) {
                workspacesProc.running = true
                niriStream.running = true
            }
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
                        bar.runningSpaceCount = runningCount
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
                    bar.volumeLevel = isNaN(parsed) ? -1 : Math.max(0, Math.min(100, parsed))
                    bar.volumeMuted = parts[2] === "1"
                } else if (s.indexOf("NET:") === 0) {
                    const val = s.slice(4)
                    bar.networkKnown = val.length > 0
                    bar.networkOnline = val.length > 0 && val !== "offline"
                } else if (s.indexOf("BAT:") === 0) {
                    const rest = s.slice(4)
                    if (rest === "NONE") {
                        bar.hasBattery = false
                        bar.batteryPercent = 0
                        bar.batteryCharging = false
                    } else {
                        const parts = rest.split(":")
                        const pct = parseInt(parts[0], 10)
                        bar.hasBattery = true
                        bar.batteryPercent = isNaN(pct) ? 0 : Math.max(0, Math.min(100, pct))
                        bar.batteryCharging = (parts[1] === "Charging")
                    }
                }
            }
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.bg

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: Config.barPosition === "bottom" ? parent.top : undefined
            anchors.bottom: Config.barPosition !== "bottom" ? parent.bottom : undefined
            height: 1
            color: Theme.hairline
        }

        RowLayout {
            anchors.left: parent.left
            anchors.leftMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.itemGap

            Repeater {
                model: bar.workspaces

                Rectangle {
                    required property var modelData
                    readonly property bool isCurrent: !!modelData.is_focused || !!modelData.is_active
                    readonly property string wsLabel: String(modelData.idx)

                    width: 20
                    height: 20
                    radius: Theme.radiusInner
                    color: isCurrent
                        ? Theme.surfaceAlt
                        : (wsArea.containsMouse ? Theme.surface : "transparent")

                    Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                    Text {
                        anchors.centerIn: parent
                        text: wsLabel
                        color: isCurrent ? Theme.fg : (wsArea.containsMouse ? Theme.fg : Theme.fgMuted)
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.sizeXs
                        font.weight: isCurrent ? Font.Medium : Font.Normal
                    }

                    MouseArea {
                        id: wsArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: bar.focusWorkspace(modelData.idx)
                    }
                }
            }
        }

        Text {
            anchors.centerIn: parent
            text: bar.clockTime
            color: Theme.fg
            font.family: Theme.fontMono
            font.pixelSize: Theme.sizeSm
            font.weight: Font.Medium
        }

        RowLayout {
            anchors.right: parent.right
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

            Rectangle {
                visible: Config.spacesEnabled
                implicitWidth: spaceIndicatorRow.implicitWidth + (bar.runningSpaceCount > 0 ? 10 : 8)
                height: 20
                radius: Theme.radiusInner
                color: spaceArea.containsMouse ? Theme.surfaceAlt : (bar.runningSpaceCount > 0 ? Theme.surface : "transparent")

                Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                RowLayout {
                    id: spaceIndicatorRow
                    anchors.centerIn: parent
                    spacing: 4

                    Rectangle {
                        width: 5
                        height: 5
                        radius: 1
                        color: bar.runningSpaceCount > 0 ? Theme.fg : Theme.fgMuted
                        opacity: bar.runningSpaceCount > 0 ? 1.0 : 0.6
                    }

                    Text {
                        visible: bar.runningSpaceCount > 0
                        text: String(bar.runningSpaceCount)
                        color: Theme.fg
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.sizeXs
                        font.weight: Font.Medium
                    }
                }

                MouseArea {
                    id: spaceArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: bar.toggleSpaces()
                }
            }

            Rectangle {
                visible: bar.volumeLevel >= 0
                width: 20
                height: 20
                radius: Theme.radiusInner
                color: volArea.containsMouse ? Theme.surfaceAlt : "transparent"

                Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                Row {
                    anchors.centerIn: parent
                    spacing: 2
                    opacity: bar.volumeMuted ? 0.3 : 1.0

                    Rectangle {
                        width: 2
                        height: 4
                        radius: 1
                        anchors.bottom: parent.bottom
                        color: (!bar.volumeMuted && bar.volumeLevel > 0) ? Theme.fg : Theme.fgMuted
                        opacity: bar.volumeLevel > 0 ? 0.9 : 0.35
                    }

                    Rectangle {
                        width: 2
                        height: 7
                        radius: 1
                        anchors.bottom: parent.bottom
                        color: (!bar.volumeMuted && bar.volumeLevel >= 35) ? Theme.fg : Theme.fgMuted
                        opacity: bar.volumeLevel >= 35 ? 0.9 : 0.35
                    }

                    Rectangle {
                        width: 2
                        height: 10
                        radius: 1
                        anchors.bottom: parent.bottom
                        color: (!bar.volumeMuted && bar.volumeLevel >= 70) ? Theme.fg : Theme.fgMuted
                        opacity: bar.volumeLevel >= 70 ? 0.9 : 0.35
                    }
                }

                MouseArea {
                    id: volArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: bar.toggleMute()
                }
            }

            Item {
                visible: bar.networkKnown
                width: 14
                height: 20

                Row {
                    anchors.centerIn: parent
                    spacing: 2
                    opacity: bar.networkOnline ? 0.9 : 0.3

                    Rectangle {
                        width: 2
                        height: 4
                        radius: 1
                        anchors.bottom: parent.bottom
                        color: Theme.fgMuted
                    }

                    Rectangle {
                        width: 2
                        height: 7
                        radius: 1
                        anchors.bottom: parent.bottom
                        color: Theme.fgMuted
                    }

                    Rectangle {
                        width: 2
                        height: 10
                        radius: 1
                        anchors.bottom: parent.bottom
                        color: Theme.fgMuted
                    }
                }
            }

            Item {
                visible: bar.hasBattery
                width: 20
                height: 20

                Row {
                    anchors.centerIn: parent
                    spacing: 1

                    Rectangle {
                        width: 16
                        height: 9
                        radius: 2
                        color: "transparent"
                        border.color: (!bar.batteryCharging && bar.batteryPercent <= 15) ? Theme.danger : Theme.fgMuted
                        border.width: 1

                        Rectangle {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            anchors.margins: 2
                            width: Math.max(1, Math.round((parent.width - 4) * (bar.batteryPercent / 100.0)))
                            radius: 1
                            color: bar.batteryCharging
                                ? Theme.fg
                                : (bar.batteryPercent <= 15 ? Theme.danger : Theme.fgMuted)
                        }
                    }

                    Rectangle {
                        width: 2
                        height: 4
                        radius: 1
                        anchors.verticalCenter: parent.verticalCenter
                        color: Theme.fgMuted
                    }
                }
            }
        }
    }
}
