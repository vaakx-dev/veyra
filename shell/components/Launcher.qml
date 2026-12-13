pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import "../config"

PanelWindow {
    id: launcher

    signal settingsRequested()
    property bool open: false
    readonly property alias query: panel.query
    property var results: []

    function toggle() {
        if (open) {
            close()
        } else {
            open = true
            panel.start()
            refreshResults()
        }
    }

    function close() {
        open = false
        results = []
    }

    function launchApp(appId) {
        if (!appId) return
        const app = DesktopEntries.byId(appId)
            || (DesktopEntries.applications ? DesktopEntries.applications.values.find(a => a.id === appId) : null)
        if (app) app.execute()
    }

    function scoreEntry(entry, q) {
        const name = (entry.name || "").toLowerCase()
        const generic = (entry.genericName || "").toLowerCase()
        const comment = (entry.comment || "").toLowerCase()
        const keywords = Array.isArray(entry.keywords)
            ? entry.keywords.join(" ").toLowerCase()
            : ""

        if (!q) return 1
        if (name === q) return 100
        if (name.indexOf(q) === 0) return 80
        if (name.indexOf(q) !== -1) return 60
        if (generic.indexOf(q) !== -1) return 40
        if (keywords.indexOf(q) !== -1) return 30
        if (comment.indexOf(q) !== -1) return 20
        return 0
    }

    function refreshResults() {
        const raw = DesktopEntries.applications ? DesktopEntries.applications.values : []
        const q = query.trim().toLowerCase()
        const scored = []

        for (let i = 0; i < raw.length; i++) {
            const entry = raw[i]
            if (!Config.appVisible(entry)) continue
            const s = scoreEntry(entry, q)
            if (s > 0) {
                scored.push({ entry: entry, score: s, name: (entry.name || "").toLowerCase() })
            }
        }

        const settings = { name: "Settings", keywords: ["preferences", "displays", "system"] }
        const score = scoreEntry(settings, q)
        if (score > 0) scored.push({entry:settings, score, name:"settings"})
        scored.sort(function(a, b) {
            if (a.score !== b.score) return b.score - a.score
            if (a.name < b.name) return -1
            if (a.name > b.name) return 1
            return 0
        })

        const out = []
        for (let i = 0; i < scored.length; i++) {
            const app = scored[i].entry
            if (app === settings) {
                out.push({label: settings.name, glyph: "system/settings", action: "settings"})
                continue
            }
            out.push({
                appId: app.id || "",
                appIcon: app.icon || "",
                label: app.name || "Unnamed",
                category: Config.launcherShowDescriptions ? (app.genericName || app.comment || "") : ""
            })
        }
        results = out
    }

    onQueryChanged: if (open) refreshResults()

    Connections {
        target: DesktopEntries.applications
        function onValuesChanged() {
            if (launcher.open) launcher.refreshResults()
            else launcher.results = []
        }
    }

    visible: open
    anchors { top: true; bottom: true; left: true; right: true }
    color: Qt.alpha(Theme.scrim, 0.20)
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    MouseArea {
        anchors.fill: parent
        onClicked: launcher.close()
    }

    SearchPanel {
        id: panel
        preferredWidth: Config.launcherWidth
        maxRows: Config.launcherMaxResults
        entries: launcher.results
        placeholder: "Search applications"
        emptyAction: launcher.query.trim().length > 0
        emptyText: emptyAction ? "Enter to run in shell · " + launcher.query.trim() : "No applications available"
        onDismiss: launcher.close()
        onActivate: entry => {
            if (entry?.action === "settings") launcher.settingsRequested()
            else if (entry?.appId) launcher.launchApp(entry.appId)
            else if (emptyAction) Quickshell.execDetached(["sh", "-c", launcher.query.trim()])
            launcher.close()
        }
    }
}
