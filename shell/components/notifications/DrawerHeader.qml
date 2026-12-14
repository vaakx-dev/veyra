pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import "../../config"
import "../../ui" as Ui

ColumnLayout {
    id: header

    required property bool hasEntries
    required property bool quiet
    signal clearAll()
    signal closeRequested()
    signal toggleQuiet()

    Layout.fillWidth: true
    spacing: 8

    RowLayout {
        Layout.fillWidth: true

        Ui.Label {
            text: "Notifications"
            font.pixelSize: Theme.sizeLg
            font.weight: Font.DemiBold
            Layout.fillWidth: true
        }

        Ui.Button {
            variant: "ghost"
            text: "Clear all"
            compact: true
            enabled: header.hasEntries
            onClicked: header.clearAll()
        }

        Ui.CloseButton {
            buttonSize: 26
            Accessible.name: "Dismiss"
            onClicked: header.closeRequested()
        }
    }

    RowLayout {
        Layout.fillWidth: true

        Ui.Label {
            text: "Do not disturb"
            Layout.fillWidth: true
        }

        Controls.Switch {
            id: quietToggle
            Accessible.name: "Do not disturb"
            checked: header.quiet
            onClicked: header.toggleQuiet()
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
}
