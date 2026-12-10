import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Notifications
import "../config"

PanelWindow {
    id: notifications

    property var toasts: []
    property int nextUid: 1

    readonly property bool anchorTop: Config.notificationPosition.indexOf("bottom") === -1
    readonly property bool anchorRight: Config.notificationPosition.indexOf("left") === -1

    function normalizeUrgency(u) {
        if (u === NotificationUrgency.Critical || u === "critical" || u === 2) return "critical"
        if (u === NotificationUrgency.Low || u === "low" || u === 0) return "low"
        return "normal"
    }

    function computeExpiryMs(urgency, requestedSec) {
        if (urgency === "critical") return 0
        if (requestedSec !== undefined && requestedSec !== null && requestedSec > 0) {
            return Date.now() + Math.round(requestedSec * 1000)
        }
        return Date.now() + Config.notificationTimeoutMs
    }

    function push(title, body, urgency) {
        const urg = normalizeUrgency(urgency)
        const entry = {
            uid: nextUid++,
            summary: title || "Notification",
            body: body || "",
            appName: "Veyra",
            urgency: urg,
            actions: [],
            notification: null,
            expiresAt: computeExpiryMs(urg, -1)
        }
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
        const entry = {
            uid: uid,
            summary: n.summary || n.appName || "Notification",
            body: n.body || "",
            appName: n.appName || "",
            urgency: urg,
            actions: n.actions ? n.actions : [],
            notification: n,
            expiresAt: computeExpiryMs(urg, n.expireTimeout)
        }

        n.closed.connect(function() {
            notifications.removeByUid(uid, false)
        })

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
        interval: 250
        running: notifications.toasts.length > 0
        repeat: true
        onTriggered: {
            const now = Date.now()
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
        top: anchorTop ? ((Config.barPosition !== "bottom" ? Config.barHeight : 0) + Config.barMargin * 2) : 0
        bottom: !anchorTop ? ((Config.barPosition === "bottom" ? Config.barHeight : 0) + Config.barMargin * 2) : 0
        right: anchorRight ? Config.barMargin : 0
        left: !anchorRight ? Config.barMargin : 0
    }
    implicitWidth: Config.notificationWidth
    implicitHeight: stack.implicitHeight
    color: "transparent"

    ColumnLayout {
        id: stack
        anchors.fill: parent
        spacing: Theme.gap

        RowLayout {
            visible: notifications.toasts.length > 1
            Layout.fillWidth: true

            Item { Layout.fillWidth: true }

            Rectangle {
                implicitWidth: clearAllLabel.implicitWidth + Theme.paddingMd * 2
                height: 24
                radius: Theme.radiusSm
                color: clearAllArea.containsMouse ? Theme.surfaceHover : Theme.surface
                border.color: Theme.border
                border.width: Theme.borderWidth

                Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                Text {
                    id: clearAllLabel
                    anchors.centerIn: parent
                    text: "Clear all (" + notifications.toasts.length + ")"
                    color: Theme.fgMuted
                    font.family: Theme.uiFamily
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
                readonly property bool isLow: modelData.urgency === "low"

                Layout.fillWidth: true
                implicitHeight: toastCol.implicitHeight + Theme.paddingMd * 2
                radius: Theme.radiusMd
                color: Theme.surface
                border.color: isCritical ? Theme.danger : Theme.border
                border.width: Theme.borderWidth
                opacity: isLow ? 0.92 : 1.0

                Rectangle {
                    visible: card.isCritical
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.margins: 1
                    width: 3
                    radius: 2
                    color: Theme.danger
                }

                ColumnLayout {
                    id: toastCol
                    anchors.fill: parent
                    anchors.margins: Theme.paddingMd
                    anchors.leftMargin: card.isCritical ? (Theme.paddingMd + 4) : Theme.paddingMd
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.gap

                        Text {
                            text: modelData.appName ? modelData.appName : (card.isCritical ? "Critical" : "System")
                            color: card.isCritical ? Theme.danger : Theme.fgSubtle
                            font.family: Theme.monoFamily
                            font.pixelSize: Theme.sizeXs
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                        Rectangle {
                            width: 20
                            height: 20
                            radius: Theme.radiusSm
                            color: dismissArea.containsMouse ? Theme.surfaceHover : "transparent"

                            Text {
                                anchors.centerIn: parent
                                text: "×"
                                color: dismissArea.containsMouse ? Theme.fg : Theme.fgMuted
                                font.family: Theme.uiFamily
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
                        font.family: Theme.uiFamily
                        font.pixelSize: Theme.sizeSm
                        font.weight: Font.DemiBold
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }

                    Text {
                        visible: modelData.body && modelData.body.length > 0
                        text: modelData.body
                        color: Theme.fgMuted
                        font.family: Theme.uiFamily
                        font.pixelSize: Theme.sizeXs
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }

                    Flow {
                        visible: modelData.actions && modelData.actions.length > 0
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: modelData.actions || []

                            Rectangle {
                                required property var modelData
                                implicitWidth: actionText.implicitWidth + Theme.paddingMd * 2
                                height: 24
                                radius: Theme.radiusSm
                                color: actionArea.containsMouse ? Theme.surfaceHover : Theme.surfaceElevated
                                border.color: Theme.border
                                border.width: Theme.borderWidth

                                Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                                Text {
                                    id: actionText
                                    anchors.centerIn: parent
                                    text: modelData.text || modelData.identifier || "Action"
                                    color: Theme.fg
                                    font.family: Theme.uiFamily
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
            }
        }
    }
}
