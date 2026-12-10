import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: niri

    property var _workspaces: []
    readonly property var workspaces: _workspaces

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
            _workspaces = sortWorkspaces(ev.WorkspacesChanged.workspaces)
        } else if (ev.WorkspaceActivated) {
            const actId = ev.WorkspaceActivated.id
            const actFocused = !!ev.WorkspaceActivated.focused
            const next = []
            for (let i = 0; i < _workspaces.length; i++) {
                const ws = Object.assign({}, _workspaces[i])
                if (ws.id === actId) {
                    ws.is_active = true
                    ws.is_focused = actFocused
                } else if (actFocused) {
                    ws.is_focused = false
                }
                next.push(ws)
            }
            _workspaces = next
        }
    }

    function focusWorkspace(idx) {
        Quickshell.execDetached(["niri", "msg", "action", "focus-workspace", String(idx)])
    }

    Component.onCompleted: {
        workspacesProc.running = true
        niriStream.running = true
    }

    Process {
        id: workspacesProc
        command: ["niri", "msg", "-j", "workspaces"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text)
                    if (Array.isArray(parsed)) {
                        niri._workspaces = niri.sortWorkspaces(parsed)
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
                niri.handleNiriEvent(data)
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
}
