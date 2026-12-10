import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Notifications
import "../config"

PanelWindow {
    id: notifications

    property var toasts: []
    property int nextUid: 1
    property double nowMs: Date.now()

    readonly property bool anchorTop: Config.notificationPosition.indexOf("bottom") === -1
    readonly property bool anchorRight: Config.notificationPosition.indexOf("left") === -1

    function normalizeUrgency(u) {
        if (u === NotificationUrgency.Critical || u === "critical" || u === 2) return "critical"
        if (u === NotificationUrgency.Low || u === "low" || u === 0) return "low"
        return "normal"
    }

    function computeDurationMs(urgency, requestedSec) {
        if (urgency === "critical") return 0
        if (requestedSec !== undefined && requestedSec !== null && requestedSec > 0) {
            return Math.round(requestedSec * 1000)
        }
        return Config.notificationTimeoutMs
    }

    function push(title, body, urgency) {
        const urg = normalizeUrgency(urgency)
        const now = Date.now()
        const dur = computeDurationMs(urg, -1)
        const entry = {
            uid: nextUid++,
            summary: title || "Notification",
            body: body || "",
            appName: "Veyra",
            urgency: urg,
            actions: [],
            notification: null,
            createdAt: now,
            durationMs: dur,
            expiresAt: dur > 0 ? (now + dur) : 0
        }
        nowMs = now
        const next = [entry].concat(toasts)
        while (next.length > Math.max(1, Config.notificationMaxVisible)) {
            const removed = next.pop()
            if (removed && removed.notification) {
                removed.notification.dismiss()
            }
        }
        toasts = next
    }

    function addServerNotification(n) {
        if (!n) return
        n.tracked = true
        const urg = normalizeUrgency(n.urgency)
        const uid = nextUid++
        const now = Date.now()
        const dur = computeDurationMs(urg, n.expireTimeout)
        const entry = {
            uid: uid,
            summary: n.summary || n.appName || "Notification",
            body: n.body || "",
            appName: n.appName || "",
            urgency: urg,
            actions: n.actions ? n.actions : [],
            notification: n,
            createdAt: now,
            durationMs: dur,
            expiresAt: dur > 0 ? (now + dur) : 0
        }

        n.closed.connect(function() {
            notifications.removeByUid(uid, false)
        })

        nowMs = now
        const next = [entry].concat(toasts)
        while (next.length > Math.max(1, Config.notificationMaxVisible)) {
            const removed = next.pop()
            if (removed && removed.notification) {
                removed.notification.dismiss()
            }
        }
        toasts = next
    }

    function removeByUid(uid, shouldDismiss) {
        const next = []
        for (let i = 0; i < toasts.length; i++) {
            const item = toasts[i]
            if (item.uid === uid) {
                if (shouldDismiss && item.notification) {
                    item.notification.dismiss()
                }
            } else {
                next.push(item)
            }
        }
        toasts = next
    }

    function dismissToast(uid) {
        removeByUid(uid, true)
    }

    function clear() {
        const current = toasts.slice()
        toasts = []
        for (let i = 0; i < current.length; i++) {
            if (current[i].notification) {
                current[i].notification.dismiss()
            }
        }
    }

    NotificationServer {
        id: server
        keepOnReload: false
        actionsSupported: true
        bodySupported: true
        bodyMarkupSupported: false
        imageSupported: false
        persistenceSupported: false

        onNotification: function(notification) {
            notifications.addServerNotification(notification)
        }
    }

    Timer {
        id: expireSweep
        interval: 100
        running: notifications.toasts.length > 0
        repeat: true
        onTriggered: {
            const now = Date.now()
            notifications.nowMs = now
            const expired = []
            for (let i = 0; i < notifications.toasts.length; i++) {
                const item = notifications.toasts[i]
                if (item.expiresAt > 0 && now >= item.expiresAt) {
                    expired.push(item.uid)
                }
            }
            for (let j = 0; j < expired.length; j++) {
                notifications.dismissToast(expired[j])
            }
        }
    }

    visible: toasts.length > 0
    anchors {
        top: anchorTop
        bottom: !anchorTop
        right: anchorRight
        left: !anchorRight
    }
    margins {
        top: anchorTop ? ((Config.barPosition !== "bottom" ? Config.barHeight : 0) + 8) : 0
        bottom: !anchorTop ? ((Config.barPosition === "bottom" ? Config.barHeight : 0) + 8) : 0
        right: anchorRight ? 8 : 0
        left: !anchorRight ? 8 : 0
    }
    implicitWidth: Config.notificationWidth
    implicitHeight: stack.implicitHeight
    color: "transparent"

    ColumnLayout {
        id: stack
        anchors.fill: parent
        spacing: 6

        RowLayout {
            visible: notifications.toasts.length > 1
            Layout.fillWidth: true

            Item { Layout.fillWidth: true }

            Rectangle {
                implicitWidth: clearAllLabel.implicitWidth + 14
                height: 22
                radius: Theme.radiusControl
                color: clearAllArea.containsMouse ? Theme.surfaceAlt : Theme.surface
                border.color: Theme.border
                border.width: Theme.borderWidth

                Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                Text {
                    id: clearAllLabel
                    anchors.centerIn: parent
                    text: "Clear all"
                    color: clearAllArea.containsMouse ? Theme.fg : Theme.fgMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.sizeXs
                }

                MouseArea {
                    id: clearAllArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: notifications.clear()
                }
            }
        }

        Repeater {
            model: notifications.toasts

            Rectangle {
                id: card
                required property var modelData

                readonly property bool isCritical: modelData.urgency === "critical"
                readonly property real remainingRatio: (modelData.durationMs > 0 && modelData.expiresAt > 0)
                    ? Math.max(0, Math.min(1, (modelData.expiresAt - notifications.nowMs) / modelData.durationMs))
                    : 0

                Layout.fillWidth: true
                implicitHeight: toastCol.implicitHeight + 20 + (modelData.durationMs > 0 ? 4 : 0)
                radius: Theme.radius
                color: Theme.surface
                border.color: card.isCritical ? Theme.fg : Theme.border
                border.width: Theme.borderWidth
                clip: true

                ColumnLayout {
                    id: toastCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 10
                    spacing: 4

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.gap

                        Text {
                            text: modelData.appName ? modelData.appName : (card.isCritical ? "Alert" : "System")
                            color: Theme.fgMuted
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.sizeXs
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                        Rectangle {
                            width: 18
                            height: 18
                            radius: Theme.radiusInner
                            color: dismissArea.containsMouse ? Theme.surfaceAlt : "transparent"

                            Text {
                                anchors.centerIn: parent
                                text: "×"
                                color: dismissArea.containsMouse ? Theme.fg : Theme.fgMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.sizeSm
                            }

                            MouseArea {
                                id: dismissArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: notifications.dismissToast(modelData.uid)
                            }
                        }
                    }

                    Text {
                        text: modelData.summary
                        color: Theme.fg
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.fontSize
                        font.weight: Font.Medium
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }

                    Text {
                        visible: modelData.body && modelData.body.length > 0
                        text: modelData.body
                        color: Theme.fgMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.sizeSm
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }

                    Flow {
                        visible: modelData.actions && modelData.actions.length > 0
                        Layout.fillWidth: true
                        Layout.topMargin: 2
                        spacing: 4

                        Repeater {
                            model: modelData.actions || []

                            Rectangle {
                                required property var modelData
                                implicitWidth: actionText.implicitWidth + 14
                                height: 22
                                radius: Theme.radiusInner
                                color: actionArea.containsMouse ? Theme.fg : Theme.surfaceAlt

                                Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                                Text {
                                    id: actionText
                                    anchors.centerIn: parent
                                    text: modelData.text || modelData.identifier || "Action"
                                    color: actionArea.containsMouse ? Theme.onAccent : Theme.fg
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.sizeXs
                                    font.weight: Font.Medium
                                }

                                MouseArea {
                                    id: actionArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (modelData && modelData.invoke) {
                                            modelData.invoke()
                                        }
                                        notifications.dismissToast(card.modelData.uid)
                                    }
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    visible: modelData.durationMs > 0
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 2
                    color: Theme.surfaceAlt

                    Rectangle {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: Math.max(0, Math.min(parent.width, parent.width * card.remainingRatio))
                        color: Theme.fg
                        opacity: 0.7

                        Behavior on width { NumberAnimation { duration: 100; easing.type: Easing.Linear } }
                    }
                }
            }
        }
    }
}
