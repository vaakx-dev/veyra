import QtQuick
import "../config"

Item {
    id: icon
    required property int percent
    required property bool charging
    required property bool pluggedIn
    readonly property bool critical: !charging && !pluggedIn && percent <= 5
    implicitWidth: 28
    implicitHeight: 26

    UiIcon {
        anchors.centerIn: parent
        visible: icon.charging || icon.pluggedIn || icon.critical
        width: 22
        height: 22
        name: icon.charging ? "hardware/battery-bolt" : icon.pluggedIn ? "hardware/battery-plug" : "hardware/battery-critical"
        color: icon.critical ? Theme.danger : Theme.fg
    }
    Rectangle {
        anchors.centerIn: parent
        anchors.horizontalCenterOffset: -1
        visible: !icon.charging && !icon.pluggedIn && !icon.critical
        width: 16
        height: 10
        color: "transparent"
        radius: 2
        border.color: icon.percent <= 15 ? Theme.warning : Theme.fg
        Rectangle {
            x: 17
            y: 3
            width: 1
            height: 4
            color: parent.border.color
        }
        Rectangle {
            x: 2
            y: 2
            width: Math.max(1, Math.round(12 * icon.percent / 100))
            height: 6
            radius: 1
            color: parent.border.color
        }
    }
}
