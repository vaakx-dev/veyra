import QtQuick
import Quickshell.Services.Notifications
import "../../config"

Item {
    id: store

    property bool opened: false
    property int nextUid: 1
    property var entries: []
    property var seen: []

    readonly property var blocked: Config.nested("notifications", "blocked", [])
    readonly property var sources: [...new Set(seen.concat(blocked))].sort()
    readonly property bool unread: entries.some(entry => entry.unread)
    readonly property var urgent: entries.filter(entry => entry.critical && entry.unread).slice(0, 1)

    function markAllRead() {
        entries = entries.map(entry => Object.assign({}, entry, { unread: false }))
    }

    function push(title, body, urgency, source) {
        const app = source?.appName || "Veyra"
        if (!seen.includes(app)) seen = seen.concat([app]).slice(-100)
        if (blocked.includes(app)) {
            if (source) source.dismiss()
            return
        }
        const entry = {
            created: Date.now(),
            uid: nextUid++,
            unread: !opened,
            critical: urgency === NotificationUrgency.Critical || urgency === "critical",
            summary: title || "Notification",
            body: body || "",
            appName: source ? source.appName : "Veyra",
            actions: source ? source.actions : [],
            notification: source || null
        }
        if (source) {
            source.tracked = true
            source.closed.connect(function() { store.removeEntry(entry.uid) })
        }
        entries = [entry].concat(entries)
        if (entries.length > 50) dismiss(entries[entries.length - 1].uid)
    }

    function removeEntry(uid) {
        if (entries.some(entry => entry.uid === uid))
            entries = entries.filter(entry => entry.uid !== uid)
    }

    function dismiss(uid) {
        const item = entries.find(entry => entry.uid === uid)
        removeEntry(uid)
        if (item && item.notification) item.notification.dismiss()
    }

    function clear() {
        const previous = entries
        entries = []
        for (const entry of previous) {
            if (entry.notification) entry.notification.dismiss()
        }
    }

    Timer {
        interval: 60000
        running: store.entries.length > 0
        repeat: true
        onTriggered: {
            const hours = ({"1 hour": 1, "1 day": 24, "1 week": 168})[Config.nested("notifications", "retention", "Session")]
            if (!hours) return
            const cutoff = hours * 3600000
            for (const entry of store.entries) {
                if (Date.now() - entry.created >= cutoff) store.dismiss(entry.uid)
            }
        }
    }

    NotificationServer {
        keepOnReload: false
        actionsSupported: true
        bodySupported: true
        bodyMarkupSupported: false
        imageSupported: false
        persistenceSupported: false
        onNotification: function(n) {
            store.push(n.summary || n.appName, n.body, n.urgency, n)
        }
    }
}
