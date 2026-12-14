pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import "../config"
import "./overlays/OverlaySearch.js" as OverlaySearch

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

    function refreshResults() {
        const raw = DesktopEntries.applications ? DesktopEntries.applications.values : []
        const q = query.trim().toLowerCase()
        const scored = []

        for (let i = 0; i < raw.length; i++) {
            const entry = raw[i]
            if (!Config.appVisible(entry)) continue
            const score = OverlaySearch.scoreApp(entry, q)
            if (score > 0) scored.push({ entry: entry, score: score, name: (entry.name || "").toLowerCase() })
        }

        const settings = { name: "Settings", keywords: ["preferences", "displays", "system"] }
        const settingsScore = OverlaySearch.scoreApp(settings, q)
        if (settingsScore > 0) scored.push({ entry: settings, score: settingsScore, name: "settings" })

        OverlaySearch.sortByScoreAndName(scored)

        results = scored.map(row => {
            const app = row.entry
            if (app === settings) return { label: settings.name, glyph: "system/settings", action: "settings" }
            return {
                appId: app.id || "",
                appIcon: app.icon || "",
                label: app.name || "Unnamed",
                category: Config.launcherShowDescriptions ? (app.genericName || app.comment || "") : ""
            }
        })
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
