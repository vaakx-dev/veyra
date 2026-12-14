import QtQuick
import QtQuick.Controls.Basic as Controls
import "../../config"

Controls.Switch {
    id: toggle

    required property bool active

    checked: active
    padding: 0
    implicitWidth: 42
    implicitHeight: 32
    opacity: enabled ? 1 : 0.5

    indicator: Rectangle {
        anchors.centerIn: parent
        width: 34
        height: 20
        radius: 10
        color: toggle.active ? Theme.accent : Theme.surfaceHover
        border.color: Theme.fg
        border.width: toggle.visualFocus ? 1 : 0

        Rectangle {
            x: toggle.active ? 17 : 3
            y: 3
            width: 14
            height: 14
            radius: 7
            color: toggle.active ? Theme.onAccent : Theme.fgMuted
            Behavior on x { NumberAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }
        }
    }
}
