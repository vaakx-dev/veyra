pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Notifications
import Quickshell.Wayland
import QtQuick.Controls.Basic as Controls
import "../config"
import "../ui" as Ui

PanelWindow {
    id: notifications

    property bool opened: false
    property bool quiet: false
    property int nextUid: 1
    property var entries: []
    property var seen: []
    readonly property var blocked: Config.nested("notifications","blocked",[])
    readonly property var sources: [...new Set(seen.concat(blocked))].sort()
    Timer {
        interval: 60000
        running: notifications.entries.length>0
        repeat: true
        onTriggered: {
            const hours=({"1 hour":1,"1 day":24,"1 week":168})[Config.nested("notifications","retention","Session")]
            if (hours) for (const entry of notifications.entries)
                if (Date.now()-entry.created>=hours*3600000) notifications.dismiss(entry.uid)
        }
    }
    readonly property bool unread: entries.some(entry => entry.unread)
    readonly property var urgent: entries.filter(entry => entry.critical && entry.unread).slice(0, 1)
    readonly property bool anchorTop: Config.barPosition !== "bottom"
    signal toggleQuiet()

    component CloseButton: Controls.Button {
        id: control
        implicitWidth: 26
        implicitHeight: 26
        padding: 5
        hoverEnabled: true
        Accessible.name: "Dismiss"
        contentItem: UiIcon { name: "actions/close"; color: control.hovered ? Theme.fg : Theme.fgMuted }
        background: Rectangle {
            color: control.hovered ? Theme.highlight : "transparent"
            border.color: control.visualFocus ? Theme.fgMuted : "transparent"
            radius: Theme.radiusControl
        }
    }

    function toggle() {
        opened = !opened
        if (opened) {
            entries = entries.map(entry => Object.assign({}, entry, { unread: false }))
            scroll.contentY = 0
        }
    }

    function push(title, body, urgency, source) {
        const app = source?.appName || "Veyra"
        if (!seen.includes(app)) seen=seen.concat([app]).slice(-100)
        if (blocked.includes(app)) { if (source) source.dismiss(); return }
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
            source.closed.connect(function() { notifications.removeEntry(entry.uid) })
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

    NotificationServer {
        keepOnReload: false
        actionsSupported: true
        bodySupported: true
        bodyMarkupSupported: false
        imageSupported: false
        persistenceSupported: false
        onNotification: function(n) {
            notifications.push(n.summary || n.appName, n.body, n.urgency, n)
        }
    }

    visible: opened || (!quiet && Config.nested("notifications","urgent",true) && urgent.length > 0)
    anchors {
        top: true
        bottom: true
        right: true
    }
    margins {
        top: anchorTop ? Config.barHeight + 8 : 0
        bottom: anchorTop ? 0 : Config.barHeight + 8
        right: 8
    }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: opened ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    implicitWidth: Math.min(Config.notificationWidth, screen.width - 16)
    mask: Region { item: surface }
    color: "transparent"

    Rectangle {
        id: surface
        width: parent.width
        height: layout.implicitHeight + 20
        y: notifications.anchorTop ? 0 : parent.height - height
        color: Theme.surface
        border.color: Theme.hairline
        radius: Theme.radius
    }

    ColumnLayout {
        id: layout
        focus: true
        Keys.onEscapePressed: notifications.opened = false
        anchors.fill: surface
        anchors.margins: 10
        spacing: 8
        RowLayout {
            visible: notifications.opened
            Layout.fillWidth: true
            Text {
                text: "Notifications"
                font.family: Theme.fontSans
                font.pixelSize: Theme.sizeLg
                font.weight: Font.DemiBold
                color: Theme.fg
                Layout.fillWidth: true
            }
            Ui.Button {
                variant: "ghost"
                text: "Clear all"
                compact: true
                enabled: notifications.entries.length > 0
                onClicked: notifications.clear()
            }
            CloseButton { onClicked: notifications.opened = false }
        }

        RowLayout {
            visible: notifications.opened
            Layout.fillWidth: true
            Text {
                text: "Do not disturb"
                color: Theme.fg
                font.family: Theme.fontSans
                font.pixelSize: Theme.sizeSm
                Layout.fillWidth: true
            }
            Controls.Switch {
                id: quietToggle
                Accessible.name: "Do not disturb"
                checked: notifications.quiet
                onClicked: notifications.toggleQuiet()
                indicator: Rectangle {
                    implicitWidth: 34
                    implicitHeight: 20
                    x: quietToggle.leftPadding
                    y: (quietToggle.height - height) / 2
                    radius: 10
                    color: quietToggle.checked ? Theme.accent : Theme.surfaceHover
                    border.color: quietToggle.visualFocus ? Theme.fgMuted : "transparent"
                    Rectangle {
                        x: quietToggle.checked ? 17 : 3
                        y: 3
                        width: 14
                        height: 14
                        radius: 7
                        color: quietToggle.checked ? Theme.onAccent : Theme.fgMuted
                        Behavior on x { NumberAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }
                    }
                }
            }
        }

        Text {
            visible: notifications.opened && !notifications.entries.length
            text: "No notifications"
            color: Theme.fgMuted
            font.family: Theme.fontSans
            font.pixelSize: Theme.sizeSm
            Layout.alignment: Qt.AlignHCenter
            Layout.margins: 16
        }

        Flickable {
            id: scroll
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(360, notifications.screen.height - 160, list.implicitHeight)
            contentHeight: list.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            visible: (notifications.opened ? notifications.entries : notifications.urgent).length > 0
            Column {
                id: list
                width: Math.max(1, notifications.width - 20)
                spacing: Theme.itemGap
                move: Transition {
                    NumberAnimation { property: "y"; duration: Theme.motionMs; easing.type: Easing.OutCubic }
                }
                Repeater {
                    model: ScriptModel {
                        values: notifications.opened ? notifications.entries : notifications.urgent
                    }
                    Rectangle {
                        id: card
                        required property var modelData

                        readonly property bool isCritical: modelData.critical
                        width: list.width
                        implicitHeight: toastCol.implicitHeight + 20
                        radius: Theme.radiusControl
                        color: "transparent"
                        Rectangle {
                            anchors.top: parent.top
                            width: parent.width
                            height: 1
                            color: Theme.hairline
                            visible: notifications.opened
                        }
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
                                    textFormat: Text.PlainText
                                    text: (card.isCritical ? "Urgent · " : "") + (card.modelData.appName || "System")
                                    color: card.isCritical ? Theme.warning : Theme.fgMuted
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.sizeXs
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }

                                CloseButton { onClicked: notifications.dismiss(card.modelData.uid) }
                            }

                            Text {
                                text: card.modelData.summary
                                textFormat: Text.PlainText
                                color: Theme.fg
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.fontSize
                                font.weight: Font.Medium
                                wrapMode: Text.Wrap
                                Layout.fillWidth: true
                            }

                            Text {
                                visible: card.modelData.body.length > 0
                                text: card.modelData.body
                                textFormat: Text.PlainText
                                color: Theme.fgMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.sizeSm
                                wrapMode: Text.Wrap
                                Layout.fillWidth: true
                            }

                            Flow {
                                visible: card.modelData.actions.length > 0
                                Layout.fillWidth: true
                                Layout.topMargin: 2
                                spacing: 4

                                Repeater {
                                    model: card.modelData.actions || []

                                    Ui.Button {
                                        required property var modelData
                                        text: modelData.text || modelData.identifier || "Action"
                                        width: Math.min(implicitWidth, card.width - 20)
                                        compact: true
                                        onClicked: {
                                            const uid = card.modelData.uid
                                            if (modelData.invoke) modelData.invoke()
                                            notifications.dismiss(uid)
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
}
