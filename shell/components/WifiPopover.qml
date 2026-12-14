pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import Quickshell.Networking
import Quickshell.Services.UPower
import Quickshell.Wayland
import "../config"
import "quick"

PanelWindow {
    id: popover

    required property var sysStatus
    required property var controls
    signal toggleSettings(string section)

    property bool open: false
    property bool wifiShortcut: false
    property string page: "Quick settings"
    property string errorText: ""
    property int brightness: -1

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property var wifi: Networking.devices.values.find(d => d.type === DeviceType.Wifi) || null
    readonly property var networks: wifi && Networking.wifiEnabled ? wifi.networks.values
        .filter(n => n.name.length > 0)
        .sort((a, b) => Number(b.connected) - Number(a.connected) || Number(b.known) - Number(a.known)
            || b.signalStrength - a.signalStrength || a.name.localeCompare(b.name)) : []
    readonly property var connected: networks.find(n => n.connected) || null
    readonly property string powerPage: sysStatus.hasBattery ? "Battery" : "Power mode"
    readonly property string powerMode: PowerProfiles.profile === PowerProfile.PowerSaver ? "Power saver"
        : PowerProfiles.profile === PowerProfile.Performance ? "Performance" : "Balanced"

    function refreshBrightness() {
        readBrightness.running = true
    }

    function setBrightness(percent) {
        brightness = percent
        brightnessWriter.update(percent)
    }

    function setVolume(percent) {
        if (sysStatus.pwReady) {
            sysStatus.pwSink.audio.volume = percent / 100
        } else {
            sysStatus.applyVolume(percent, sysStatus.volumeMuted)
            volumeWriter.update(percent)
        }
    }

    function setWifiEnabled(enabled) {
        wifiPage.clearSelection()
        errorText = ""
        Networking.wifiEnabled = enabled
    }

    function setBluetoothEnabled(enabled) {
        if (adapter) adapter.enabled = enabled
    }

    function toggle(directWifi) {
        if (open) close()
        else openPopover(directWifi)
    }

    function togglePower() {
        if (open && page === powerPage) close()
        else openPopover(false, powerPage)
    }

    function openPopover(directWifi, initialPage) {
        wifiShortcut = !!directWifi
        open = true
        showPage(initialPage || (directWifi ? "Wi-Fi" : "Quick settings"))
        readBrightness.running = true
        appear.restart()
    }

    function showPage(next) {
        page = next
        wifiPage.clearSelection()
        errorText = ""
        scroll.contentY = 0
        card.forceActiveFocus()
    }

    function close() {
        open = false
        wifiPage.clearSelection()
    }

    function back() {
        if (wifiPage.hasSelection) {
            wifiPage.clearSelection()
            card.forceActiveFocus()
        } else if (page === "Quick settings" || wifiShortcut) {
            close()
        } else {
            showPage("Quick settings")
        }
    }

    onConnectedChanged: {
        wifiPage.clearIfConnected(connected)
        sysStatus.refreshNetwork()
    }

    visible: open
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"

    Process {
        id: readBrightness
        command: ["brightnessctl", "-c", "backlight", "-m"]
        stdout: StdioCollector {
            onStreamFinished: {
                const value = text.match(/(\d+)%/)
                popover.brightness = value ? Number(value[1]) : -1
            }
        }
    }

    function onLevelFailed() {
        errorText = "Couldn’t apply this level."
        readBrightness.running = true
        sysStatus.refreshVolume()
    }

    LevelWriter {
        id: brightnessWriter
        prefix: ["brightnessctl", "-c", "backlight", "set"]
        onFailed: popover.onLevelFailed()
    }

    LevelWriter {
        id: volumeWriter
        prefix: ["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@"]
        onFailed: popover.onLevelFailed()
    }

    MouseArea { anchors.fill: parent; onClicked: popover.close() }

    Rectangle {
        id: card
        x: parent.width - width - 8
        y: Config.barPosition === "bottom" ? parent.height - height - Config.barHeight - 8 : Config.barHeight + 8
        width: Math.min(352, parent.width - 16)
        height: Math.min(parent.height - Config.barHeight - 16, content.implicitHeight + 24)
        radius: Theme.radius
        color: Theme.surface
        focus: true
        Keys.onEscapePressed: popover.back()

        NumberAnimation {
            id: appear
            target: card
            property: "opacity"
            from: 0.25
            to: 1
            duration: Theme.motionMs
        }

        MouseArea { anchors.fill: parent }

        Flickable {
            id: scroll
            anchors.fill: parent
            anchors.margins: 12
            contentWidth: width
            contentHeight: content.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: content
                width: scroll.width
                spacing: 4

                QuickHeader {
                    page: popover.page
                    wifiShortcut: popover.wifiShortcut
                    powerPage: popover.powerPage
                    hasWifi: !!popover.wifi
                    wifiEnabled: Networking.wifiEnabled
                    wifiHardwareEnabled: Networking.wifiHardwareEnabled
                    wifiScanning: wifiPage.scanning
                    hasAdapter: !!popover.adapter
                    bluetoothEnabled: !!popover.adapter && popover.adapter.enabled
                    onBackRequested: popover.showPage("Quick settings")
                    onWifiToggled: enabled => popover.setWifiEnabled(enabled)
                    onBluetoothToggled: enabled => popover.setBluetoothEnabled(enabled)
                    onSettingsRequested: section => popover.toggleSettings(section)
                    onWifiRescanRequested: wifiPage.rescan()
                    onCloseRequested: popover.close()
                }

                QuickLabel {
                    visible: text.length > 0
                    Layout.fillWidth: true
                    Layout.margins: 6
                    text: popover.errorText
                    wrapMode: Text.Wrap
                    color: Theme.danger
                }

                QuickHomePage {
                    visible: popover.page === "Quick settings"
                    sysStatus: popover.sysStatus
                    controls: popover.controls
                    brightness: popover.brightness
                    wifi: popover.wifi
                    connected: popover.connected
                    adapter: popover.adapter
                    powerMode: popover.powerMode
                    powerPage: popover.powerPage
                    onVolumeRequested: percent => popover.setVolume(percent)
                    onBrightnessRequested: percent => popover.setBrightness(percent)
                    onOpenPage: name => popover.showPage(name)
                    onWifiToggled: enabled => popover.setWifiEnabled(enabled)
                    onBluetoothToggled: enabled => popover.setBluetoothEnabled(enabled)
                }

                PowerPage {
                    visible: popover.page === popover.powerPage
                    sysStatus: popover.sysStatus
                    active: popover.open && popover.page === popover.powerPage
                    onErrorOccurred: message => popover.errorText = message
                }

                WifiPage {
                    id: wifiPage
                    visible: popover.page === "Wi-Fi"
                    wifi: popover.wifi
                    networks: popover.networks
                    active: popover.open && popover.page === "Wi-Fi"
                    errorText: popover.errorText
                    onErrorOccurred: message => popover.errorText = message
                    onScrollTopRequested: scroll.contentY = 0
                }

                BluetoothPage {
                    visible: popover.page === "Bluetooth"
                    adapter: popover.adapter
                    active: popover.open && popover.page === "Bluetooth"
                    onErrorOccurred: message => popover.errorText = message
                }
            }
        }
    }
}
