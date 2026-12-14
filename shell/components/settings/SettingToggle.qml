import QtQuick
import QtQuick.Controls.Basic as Controls
import "../../config"
import "../../ui" as Ui

Controls.Button {
    id: button

    required property var entry

    implicitWidth: 34
    implicitHeight: 30
    Accessible.name: entry.label
    Accessible.role: Accessible.CheckBox
    Accessible.checked: !!entry.value
    onClicked: entry.apply(!entry.value)

    background: Item {
        Rectangle {
            anchors.centerIn: parent
            width: 34
            height: 20
            radius: 10
            color: button.entry.value ? Theme.accent : Theme.surfaceHover
            border.color: button.visualFocus ? Theme.fgMuted : "transparent"

            Rectangle {
                x: button.entry.value ? 17 : 3
                y: 3
                width: 14
                height: 14
                radius: 7
                color: button.entry.value ? Theme.onAccent : Theme.fgMuted
                Behavior on x { Ui.SlideMotion {} }
            }
        }
    }
}
