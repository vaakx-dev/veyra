pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "../config"
import "../ui" as Ui
import "./notifications" as Notice

PanelWindow {
    id: notifications

    property bool opened: false
    property bool quiet: false
    property alias nextUid: store.nextUid
    property alias entries: store.entries
    property alias seen: store.seen
    readonly property var blocked: store.blocked
    readonly property var sources: store.sources
    readonly property bool unread: store.unread
    readonly property var urgent: store.urgent
    readonly property bool anchorTop: Config.barPosition !== "bottom"
    signal toggleQuiet()

    function toggle() {
        opened = !opened
        if (opened) {
            store.markAllRead()
            scroll.contentY = 0
        }
    }

    function push(title, body, urgency, source) {
        store.push(title, body, urgency, source)
    }

    function removeEntry(uid) {
        store.removeEntry(uid)
    }

    function dismiss(uid) {
        store.dismiss(uid)
    }

    function clear() {
        store.clear()
    }

    Notice.NotificationStore {
        id: store
        opened: notifications.opened
    }

    visible: opened || (!quiet && Config.nested("notifications", "urgent", true) && urgent.length > 0)
    anchors { top: true; bottom: true; right: true }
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

        Notice.DrawerHeader {
            visible: notifications.opened
            hasEntries: notifications.entries.length > 0
            quiet: notifications.quiet
            onClearAll: notifications.clear()
            onCloseRequested: notifications.opened = false
            onToggleQuiet: notifications.toggleQuiet()
        }

        Ui.Label {
            visible: notifications.opened && !notifications.entries.length
            text: "No notifications"
            muted: true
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

                    Notice.NotificationCard {
                        required property var modelData
                        width: list.width
                        entry: modelData
                        showDivider: notifications.opened
                        onDismissed: uid => notifications.dismiss(uid)
                    }
                }
            }
        }
    }
}
