import QtQuick
import QtQuick.Layouts
import Quickshell
import "../config"

PanelWindow {
    id: notifications

    property ListModel items: ListModel {}

    function push(title, body) {
        items.insert(0, { title: title, body: body })
        while (items.count > 4) {
            items.remove(items.count - 1)
        }
        dismissTimer.restart()
    }

    function clear() {
        items.clear()
    }

    visible: items.count > 0
    anchors {
        top: true
        right: true
    }
    margins {
        top: Config.barHeight + Config.barMargin * 2
        right: Config.barMargin
    }
    implicitWidth: Config.notificationWidth
    implicitHeight: stack.implicitHeight
    color: "transparent"

    Timer {
        id: dismissTimer
        interval: Config.notificationTimeoutMs
        repeat: false
        onTriggered: {
            if (notifications.items.count > 0) {
                notifications.items.remove(notifications.items.count - 1)
                if (notifications.items.count > 0) restart()
            }
        }
    }

    ColumnLayout {
        id: stack
        anchors.fill: parent
        spacing: Theme.gap

        Repeater {
            model: notifications.items

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: toastCol.implicitHeight + Theme.paddingMd * 2
                radius: Theme.radiusMd
                color: Theme.surface
                border.color: Theme.border
                border.width: Theme.borderWidth

                ColumnLayout {
                    id: toastCol
                    anchors.fill: parent
                    anchors.margins: Theme.paddingMd
                    spacing: 4

                    Text {
                        text: model.title
                        color: Theme.fg
                        font.family: Theme.uiFamily
                        font.pixelSize: Theme.sizeSm
                        font.weight: Font.DemiBold
                    }

                    Text {
                        text: model.body
                        color: Theme.fgMuted
                        font.family: Theme.uiFamily
                        font.pixelSize: Theme.sizeXs
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }
                }
            }
        }
    }
}
