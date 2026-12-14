import QtQuick
import QtQuick.Layouts
import Quickshell.Networking
import "../../config"

ColumnLayout {
    id: home

    required property var sysStatus
    required property var controls
    required property int brightness
    required property var wifi
    required property var connected
    required property var adapter
    required property string powerMode
    required property string powerPage

    signal volumeRequested(int percent)
    signal brightnessRequested(int percent)
    signal openPage(string name)
    signal wifiToggled(bool enabled)
    signal bluetoothToggled(bool enabled)

    Layout.fillWidth: true
    spacing: 4

    ColumnLayout {
        visible: home.sysStatus.volumeLevel >= 0 || home.brightness >= 0
        Layout.fillWidth: true
        spacing: 3

        LevelSlider {
            visible: level >= 0
            label: "Volume"
            muteable: true
            muted: home.sysStatus.volumeMuted
            glyph: muted ? "hardware/mute" : "hardware/volume"
            level: home.sysStatus.volumeLevel
            onMuteToggled: home.sysStatus.toggleMute()
            onChanged: percent => home.volumeRequested(percent)
        }

        LevelSlider {
            visible: level >= 0
            label: "Brightness"
            glyph: "system/sun"
            level: home.brightness
            onChanged: percent => home.brightnessRequested(percent)
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.margins: 6
            color: Theme.hairline
            visible: !!home.wifi || !!home.adapter
            implicitHeight: 1
        }
    }

    RowLayout {
        visible: !!home.wifi
        Layout.fillWidth: true

        QuickAction {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            text: "Wi-Fi"
            glyph: "hardware/wifi"
            more: true
            detail: !home.wifi ? "Unavailable" : !Networking.wifiEnabled ? "Off"
                : home.connected ? home.connected.name : "On"
            onClicked: home.openPage("Wi-Fi")
        }

        QuickToggle {
            Accessible.name: "Wi-Fi"
            enabled: !!home.wifi && Networking.wifiHardwareEnabled
            active: Networking.wifiEnabled && !!home.wifi
            onClicked: home.wifiToggled(!active)
        }
    }

    RowLayout {
        visible: !!home.adapter
        Layout.fillWidth: true

        QuickAction {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            text: "Bluetooth"
            glyph: "hardware/bluetooth"
            more: true
            detail: home.adapter && home.adapter.enabled ? "On" : "Off"
            onClicked: home.openPage("Bluetooth")
        }

        QuickToggle {
            Accessible.name: "Bluetooth"
            active: !!home.adapter && home.adapter.enabled
            onClicked: home.bluetoothToggled(!active)
        }
    }

    QuickAction {
        Layout.fillWidth: true
        glyph: "hardware/battery"
        text: "Power mode"
        detail: home.powerMode
        more: true
        onClicked: home.openPage(home.powerPage)
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 3

        Rectangle {
            Layout.fillWidth: true
            Layout.margins: 6
            color: Theme.hairline
            implicitHeight: 1
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 4

            QuickAction {
                Layout.fillWidth: true
                text: "DND"
                glyph: "system/do-not-disturb"
                chosen: home.controls.quiet
                Accessible.name: "Do not disturb " + (chosen ? "on" : "off")
                onClicked: home.controls.quiet = !home.controls.quiet
            }

            QuickAction {
                Layout.fillWidth: true
                text: "Night light"
                glyph: "system/moon"
                chosen: home.controls.nightEnabled
                Accessible.name: text + (chosen ? " on" : " off")
                onClicked: home.controls.toggleNight()
            }

            QuickAction {
                Layout.fillWidth: true
                visible: home.controls.light >= 0
                text: "Keys"
                glyph: "hardware/keyboard"
                chosen: home.controls.light > 0
                detail: chosen ? String(home.controls.light) : ""
                Accessible.name: "Keyboard light " + (chosen ? detail : "off")
                onClicked: home.controls.cycleKeyboard()
            }
        }
    }
}
