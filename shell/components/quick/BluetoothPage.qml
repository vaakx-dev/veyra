pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth
import "../../config"

ColumnLayout {
    id: btPage

    required property var adapter
    required property bool active

    signal errorOccurred(string message)

    property bool showUnnamed: false
    property var discoveryOwner: null

    readonly property bool bluetoothOpen: active && !!adapter && adapter.enabled
    readonly property var discovered: bluetoothOpen ? adapter.devices.values.filter(d => !d.blocked)
        .sort((a, b) => Number(b.connected) - Number(a.connected) || Number(b.paired) - Number(a.paired)
            || Number(unnamed(a)) - Number(unnamed(b)) || a.name.localeCompare(b.name)) : []
    readonly property var namedDevices: discovered.filter(d => !unnamed(d))
    readonly property var devices: showUnnamed ? discovered : namedDevices

    Layout.fillWidth: true
    spacing: 4

    function unnamed(device) {
        return !device.connected && !device.paired && !device.pairing
            && (!device.name || /^([0-9a-f]{2}[:-]){5}[0-9a-f]{2}$/i.test(device.name))
    }

    function updateDiscovery() {
        if (discoveryOwner && (!bluetoothOpen || discoveryOwner !== adapter)) {
            if (!discoveryOwner.discovering && discoveryOwner.enabled) return
            const previous = discoveryOwner
            discoveryOwner = null
            if (previous.discovering) previous.discovering = false
        }
        if (bluetoothOpen && !discoveryOwner && !adapter.discovering) {
            discoveryOwner = adapter
            adapter.discovering = true
        }
    }

    onBluetoothOpenChanged: {
        showUnnamed = false
        Qt.callLater(updateDiscovery)
    }

    onAdapterChanged: Qt.callLater(updateDiscovery)

    Component.onDestruction: if (discoveryOwner?.discovering) discoveryOwner.discovering = false

    Timer {
        running: !!btPage.discoveryOwner && !btPage.discoveryOwner.discovering
        interval: 5000
        onTriggered: btPage.discoveryOwner = null
    }

    Timer {
        id: initialScan
        interval: 5000
        running: btPage.bluetoothOpen
    }

    Connections {
        target: btPage.discoveryOwner
        function onDiscoveringChanged() {
            if (!btPage.discoveryOwner?.discovering) btPage.discoveryOwner = null
            else Qt.callLater(btPage.updateDiscovery)
        }
    }

    QuickLabel {
        Layout.margins: 6
        visible: !btPage.adapter || !btPage.adapter.enabled || !btPage.devices.length
        text: !btPage.adapter ? "Bluetooth unavailable" : !btPage.adapter.enabled
            ? "Bluetooth is off" : initialScan.running ? "Looking for nearby devices…"
            : btPage.adapter.discovering ? "Put your device in pairing mode." : "Discovery stopped. Reopen to retry."
        color: Theme.fgMuted
    }

    QuickAction {
        visible: btPage.discovered.length > btPage.namedDevices.length
        Layout.fillWidth: true
        glyph: btPage.showUnnamed ? "navigation/chevron-up" : "navigation/chevron-down"
        text: (btPage.showUnnamed ? "Hide" : "Show") + " unnamed devices"
        detail: String(btPage.discovered.length - btPage.namedDevices.length)
        onClicked: btPage.showUnnamed = !btPage.showUnnamed
    }

    Repeater {
        model: ScriptModel { values: btPage.devices }
        delegate: QuickAction {
            id: deviceRow
            required property var modelData
            property bool requested: false

            Layout.fillWidth: true
            Layout.minimumWidth: 0
            glyph: modelData.connected ? "actions/check" : "hardware/bluetooth"
            text: modelData.name || modelData.address
            detail: modelData.pairing ? (hovered || visualFocus ? "Cancel" : "Pairing…")
                : !enabled ? "Updating…" : modelData.connected ? (hovered || visualFocus ? "Disconnect" : "Connected")
                : modelData.paired ? "Connect" : "Pair"
            enabled: modelData.pairing || modelData.state === BluetoothDeviceState.Connected
                || modelData.state === BluetoothDeviceState.Disconnected
            chosen: modelData.connected

            onClicked: {
                btPage.errorOccurred("")
                if (modelData.pairing) {
                    requested = false
                    modelData.cancelPair()
                } else if (modelData.paired || modelData.connected) {
                    modelData.connected = !modelData.connected
                } else {
                    requested = true
                    modelData.pair()
                }
            }

            Connections {
                target: deviceRow.modelData
                function onPairingChanged() {
                    if (!deviceRow.requested || deviceRow.modelData.pairing) return
                    deviceRow.requested = false
                    if (!deviceRow.modelData.paired) {
                        btPage.errorOccurred("Couldn’t pair with " + deviceRow.text)
                    }
                }
            }
        }
    }
}
