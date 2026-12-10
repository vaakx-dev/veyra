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
    property string clockDate: Qt.formatDate(new Date(), "ddd d MMM")

    property var workspaces: []
    property var windowsMap: ({})
    property int focusedWindowId: -1
    property string focusedWindowTitle: ""

    property string volumeText: "--"
    property bool volumeMuted: false
    property string networkText: ""
    property bool hasBattery: false
    property string batteryText: ""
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

    function updateFocusedTitle() {
        if (focusedWindowId >= 0 && windowsMap[focusedWindowId]) {
            const win = windowsMap[focusedWindowId]
            focusedWindowTitle = win.title || win.app_id || ""
            return
        }
        const keys = Object.keys(windowsMap)
        for (let i = 0; i < keys.length; i++) {
            const w = windowsMap[keys[i]]
            if (w && w.is_focused) {
                focusedWindowId = w.id
                focusedWindowTitle = w.title || w.app_id || ""
                return
            }
        }
        focusedWindowTitle = ""
    }

    function applyWindowsList(list) {
        const nextMap = {}
        let nextFocused = -1
        for (let i = 0; i < (list || []).length; i++) {
            const w = list[i]
            if (w && w.id !== undefined) {
                nextMap[w.id] = w
                if (w.is_focused) nextFocused = w.id
            }
        }
        windowsMap = nextMap
        focusedWindowId = nextFocused
        updateFocusedTitle()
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
                } else {
                    if (actFocused) ws.is_focused = false
                }
                next.push(ws)
            }
            workspaces = next
        } else if (ev.WorkspaceActiveWindowChanged) {
            const wsId = ev.WorkspaceActiveWindowChanged.workspace_id
            const winId = ev.WorkspaceActiveWindowChanged.active_window_id
            const next = []
            for (let i = 0; i < workspaces.length; i++) {
                const ws = Object.assign({}, workspaces[i])
                if (ws.id === wsId) {
                    ws.active_window_id = winId
                }
                next.push(ws)
            }
            workspaces = next
        } else if (ev.WindowsChanged && ev.WindowsChanged.windows) {
            applyWindowsList(ev.WindowsChanged.windows)
        } else if (ev.WindowOpenedOrChanged && ev.WindowOpenedOrChanged.window) {
            const win = ev.WindowOpenedOrChanged.window
            const nextMap = Object.assign({}, windowsMap)
            nextMap[win.id] = win
            windowsMap = nextMap
            if (win.is_focused) {
                focusedWindowId = win.id
            }
            updateFocusedTitle()
        } else if (ev.WindowClosed && ev.WindowClosed.id !== undefined) {
            const nextMap = Object.assign({}, windowsMap)
            delete nextMap[ev.WindowClosed.id]
            windowsMap = nextMap
            if (focusedWindowId === ev.WindowClosed.id) {
                focusedWindowId = -1
            }
            updateFocusedTitle()
        } else if (ev.WindowFocusChanged) {
            const nextId = (ev.WindowFocusChanged.id !== null && ev.WindowFocusChanged.id !== undefined)
                ? ev.WindowFocusChanged.id
                : -1
            const nextMap = Object.assign({}, windowsMap)
            const keys = Object.keys(nextMap)
            for (let i = 0; i < keys.length; i++) {
                const w = Object.assign({}, nextMap[keys[i]])
                w.is_focused = (w.id === nextId)
                nextMap[keys[i]] = w
            }
            windowsMap = nextMap
            focusedWindowId = nextId
            updateFocusedTitle()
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
        top: Config.barPosition !== "bottom" ? Config.barMargin : 0
        bottom: Config.barPosition === "bottom" ? Config.barMargin : 0
        left: Config.barMargin
        right: Config.barMargin
    }
    color: "transparent"

    Component.onCompleted: {
        workspacesProc.running = true
        windowsProc.running = true
        niriStream.running = true
        statusProc.running = true
        spacesProc.running = true
    }

    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: {
            const now = new Date()
            bar.clockTime = Qt.formatTime(now, "HH:mm")
            bar.clockDate = Qt.formatDate(now, "ddd d MMM")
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
        id: windowsProc
        command: ["niri", "msg", "-j", "windows"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text)
                    if (Array.isArray(parsed)) {
                        bar.applyWindowsList(parsed)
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
                windowsProc.running = true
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
            "  else echo 'VOL:--:0'; fi; " +
            "else echo 'VOL:--:0'; fi; " +
            "net=''; " +
            "if command -v nmcli >/dev/null 2>&1; then " +
            "  net=$(nmcli -t -f TYPE,STATE,CONNECTION dev 2>/dev/null | awk -F: '$2==\"connected\"{if($1==\"wifi\") print $3; else print $1; exit}'); " +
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
                    bar.volumeMuted = parts[2] === "1"
                    bar.volumeText = (parts[1] === "--" || !parts[1])
                        ? "--"
                        : (bar.volumeMuted ? "MUTE" : (parts[1] + "%"))
                } else if (s.indexOf("NET:") === 0) {
                    bar.networkText = s.slice(4)
                } else if (s.indexOf("BAT:") === 0) {
                    const rest = s.slice(4)
                    if (rest === "NONE") {
                        bar.hasBattery = false
                        bar.batteryText = ""
                    } else {
                        const parts = rest.split(":")
                        bar.hasBattery = true
                        bar.batteryCharging = (parts[1] === "Charging")
                        bar.batteryText = (parts[0] || "0") + "%" + (bar.batteryCharging ? "+" : "")
                    }
                }
            }
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: Theme.radiusMd
        color: Theme.surface
        border.color: Theme.border
        border.width: Theme.borderWidth

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Theme.paddingMd
            anchors.rightMargin: Theme.paddingMd
            spacing: Theme.gap

            Rectangle {
                visible: Config.spacesEnabled
                implicitWidth: spaceRow.implicitWidth + Theme.paddingMd * 2
                height: Math.max(22, bar.implicitHeight - 10)
                radius: Theme.radiusSm
                color: spaceArea.containsMouse ? Theme.surfaceHover : Theme.surfaceElevated
                border.color: Theme.border
                border.width: Theme.borderWidth

                Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                RowLayout {
                    id: spaceRow
                    anchors.centerIn: parent
                    spacing: 5

                    Rectangle {
                        width: 6
                        height: 6
                        radius: 3
                        color: bar.runningSpaceCount > 0 ? Theme.success : Theme.fgSubtle
                    }

                    Text {
                        text: bar.runningSpaceCount > 0 ? ("Spaces " + bar.runningSpaceCount) : "Spaces"
                        color: Theme.fg
                        font.family: Theme.monoFamily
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
                implicitWidth: appsLabel.implicitWidth + Theme.paddingMd * 2
                height: Math.max(22, bar.implicitHeight - 10)
                radius: Theme.radiusSm
                color: appsArea.containsMouse ? Theme.surfaceHover : "transparent"

                Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                Text {
                    id: appsLabel
                    anchors.centerIn: parent
                    text: "Apps"
                    color: appsArea.containsMouse ? Theme.fg : Theme.fgMuted
                    font.family: Theme.uiFamily
                    font.pixelSize: Theme.sizeSm
                    font.weight: Font.Medium
                }

                MouseArea {
                    id: appsArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: bar.toggleLauncher()
                }
            }

            RowLayout {
                visible: bar.workspaces.length > 0
                spacing: 4

                Repeater {
                    model: bar.workspaces

                    Rectangle {
                        readonly property bool isFocused: !!modelData.is_focused
                        readonly property bool isActive: !!modelData.is_active
                        readonly property string wsLabel: modelData.name ? String(modelData.name) : String(modelData.idx)

                        implicitWidth: Math.max(22, wsText.implicitWidth + 12)
                        height: Math.max(20, bar.implicitHeight - 12)
                        radius: Theme.radiusSm
                        color: isFocused
                            ? Theme.accent
                            : (wsArea.containsMouse ? Theme.surfaceHover : (isActive ? Theme.surfaceElevated : "transparent"))
                        border.color: isFocused ? Theme.accent : (isActive ? Theme.border : "transparent")
                        border.width: Theme.borderWidth

                        Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                        Text {
                            id: wsText
                            anchors.centerIn: parent
                            text: wsLabel
                            color: isFocused ? Theme.accentFg : (isActive ? Theme.fg : Theme.fgMuted)
                            font.family: Theme.monoFamily
                            font.pixelSize: Theme.sizeXs
                            font.weight: isFocused ? Font.DemiBold : Font.Medium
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
                visible: bar.focusedWindowTitle.length > 0
                text: bar.focusedWindowTitle
                color: Theme.fgMuted
                font.family: Theme.uiFamily
                font.pixelSize: Theme.sizeSm
                elide: Text.ElideRight
                Layout.maximumWidth: 320
                Layout.fillWidth: false
            }

            Item { Layout.fillWidth: true }

            RowLayout {
                spacing: 6

                Text {
                    text: bar.clockTime
                    color: Theme.fg
                    font.family: Theme.monoFamily
                    font.pixelSize: Theme.sizeSm
                    font.weight: Font.Medium
                }

                Text {
                    text: "·"
                    color: Theme.fgSubtle
                    font.pixelSize: Theme.sizeSm
                }

                Text {
                    text: bar.clockDate
                    color: Theme.fgMuted
                    font.family: Theme.uiFamily
                    font.pixelSize: Theme.sizeXs
                }
            }

            Item { Layout.fillWidth: true }

            RowLayout {
                spacing: Theme.gap

                Rectangle {
                    visible: bar.volumeText !== "--"
                    implicitWidth: volLabel.implicitWidth + 12
                    height: Math.max(22, bar.implicitHeight - 10)
                    radius: Theme.radiusSm
                    color: volArea.containsMouse ? Theme.surfaceHover : "transparent"

                    Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                    Text {
                        id: volLabel
                        anchors.centerIn: parent
                        text: "VOL " + bar.volumeText
                        color: bar.volumeMuted ? Theme.fgSubtle : Theme.fgMuted
                        font.family: Theme.monoFamily
                        font.pixelSize: Theme.sizeXs
                    }

                    MouseArea {
                        id: volArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: bar.toggleMute()
                    }
                }

                Text {
                    visible: bar.networkText.length > 0
                    text: bar.networkText === "offline" ? "NET off" : ("NET " + bar.networkText)
                    color: bar.networkText === "offline" ? Theme.fgSubtle : Theme.fgMuted
                    font.family: Theme.monoFamily
                    font.pixelSize: Theme.sizeXs
                    elide: Text.ElideRight
                    Layout.maximumWidth: 120
                }

                Text {
                    visible: bar.hasBattery
                    text: "BAT " + bar.batteryText
                    color: bar.batteryCharging ? Theme.success : Theme.fgMuted
                    font.family: Theme.monoFamily
                    font.pixelSize: Theme.sizeXs
                }

                Rectangle {
                    width: 1
                    height: 14
                    color: Theme.border
                }

                Rectangle {
                    implicitWidth: settingsLabel.implicitWidth + 12
                    height: Math.max(22, bar.implicitHeight - 10)
                    radius: Theme.radiusSm
                    color: settingsArea.containsMouse ? Theme.surfaceHover : "transparent"

                    Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                    Text {
                        id: settingsLabel
                        anchors.centerIn: parent
                        text: "Settings"
                        color: settingsArea.containsMouse ? Theme.fg : Theme.fgMuted
                        font.family: Theme.uiFamily
                        font.pixelSize: Theme.sizeSm
                    }

                    MouseArea {
                        id: settingsArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: bar.toggleSettings()
                    }
                }

                Rectangle {
                    implicitWidth: lockLabel.implicitWidth + 12
                    height: Math.max(22, bar.implicitHeight - 10)
                    radius: Theme.radiusSm
                    color: lockArea.containsMouse ? Theme.surfaceHover : "transparent"

                    Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                    Text {
                        id: lockLabel
                        anchors.centerIn: parent
                        text: "Lock"
                        color: lockArea.containsMouse ? Theme.fg : Theme.fgMuted
                        font.family: Theme.uiFamily
                        font.pixelSize: Theme.sizeSm
                    }

                    MouseArea {
                        id: lockArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: bar.triggerLock()
                    }
                }
            }
        }
    }
}
