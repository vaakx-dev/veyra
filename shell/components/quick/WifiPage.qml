pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import "../../config"

ColumnLayout {
    id: wifiPage

    required property var wifi
    required property var networks
    required property bool active
    required property string errorText

    property var selected: null
    readonly property bool hasSelection: !!selected
    readonly property bool ready: !!wifi && Networking.wifiEnabled && Networking.wifiHardwareEnabled
    readonly property bool wifiOpen: active && ready
    readonly property bool scanning: scan.running

    signal errorOccurred(string message)
    signal scrollTopRequested()

    Layout.fillWidth: true
    spacing: 4

    function clearSelection() {
        selected = null
        password.clear()
    }

    function clearIfConnected(net) {
        if (net && net === selected) clearSelection()
    }

    function rescan() {
        errorOccurred("")
        scan.running = true
    }

    function choose(net) {
        errorOccurred("")
        clearSelection()
        if (net.connected) {
            net.disconnect()
        } else if (net.known || net.security === WifiSecurityType.Open || net.security === WifiSecurityType.Owe) {
            net.connect()
        } else {
            selected = net
            scrollTopRequested()
            password.forceActiveFocus()
        }
    }

    function connectSelected() {
        if (!selected || !password.length || selected.stateChanging) return
        errorOccurred("")
        selected.connectWithPsk(password.text)
        password.clear()
    }

    Binding {
        target: wifiPage.wifi
        property: "scannerEnabled"
        when: wifiPage.wifiOpen
        value: true
    }

    Timer {
        id: initialScan
        interval: 5000
        running: wifiPage.wifiOpen
    }

    Process {
        id: scan
        command: ["nmcli", "device", "wifi", "rescan"]
        onExited: code => {
            if (code !== 0 && wifiPage.active && Networking.wifiEnabled && !wifiPage.networks.length) {
                wifiPage.errorOccurred("Couldn’t refresh networks. Try again shortly.")
            }
        }
    }

    QuickLabel {
        visible: !wifiPage.ready
        Layout.margins: 6
        text: !wifiPage.wifi ? "Wi-Fi unavailable" : !Networking.wifiHardwareEnabled
            ? "Wi-Fi is blocked by the hardware switch" : "Wi-Fi is off"
        color: Theme.fgMuted
    }

    ColumnLayout {
        visible: wifiPage.ready
        Layout.fillWidth: true
        spacing: 4

        QuickLabel {
            visible: !!wifiPage.selected
            text: wifiPage.selected ? "Password for " + wifiPage.selected.name : ""
            Layout.fillWidth: true
            Layout.leftMargin: 6
            color: Theme.fgMuted
        }

        RowLayout {
            visible: !!wifiPage.selected
            Layout.fillWidth: true

            Controls.TextField {
                id: password
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                implicitHeight: 34
                echoMode: TextInput.Password
                Accessible.name: "Wi-Fi password"
                font.family: Theme.fontSans
                font.pixelSize: Theme.sizeMd
                color: Theme.fg
                onAccepted: wifiPage.connectSelected()
                background: Rectangle {
                    color: "transparent"
                    radius: Theme.radiusControl
                    border.color: password.activeFocus ? Theme.fgMuted : Theme.border
                }
            }

            QuickAction {
                primary: true
                text: "Connect"
                enabled: password.length > 0 && !!wifiPage.selected && !wifiPage.selected.stateChanging
                onClicked: wifiPage.connectSelected()
            }
        }

        QuickLabel {
            visible: !wifiPage.networks.length && !wifiPage.errorText
            Layout.margins: 6
            text: scan.running || initialScan.running ? "Looking for networks…" : "No networks found"
            color: Theme.fgMuted
        }

        Repeater {
            model: ScriptModel { values: wifiPage.active ? wifiPage.networks : [] }
            delegate: QuickAction {
                id: wifiItem
                required property var modelData
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                glyph: modelData.connected ? "actions/check" : modelData.security === WifiSecurityType.Open ? "hardware/wifi" : "system/lock"
                text: modelData.name
                enabled: !modelData.stateChanging
                chosen: modelData === wifiPage.selected || modelData.connected
                detail: modelData.stateChanging ? "Updating…"
                    : modelData.connected ? (hovered || visualFocus ? "Disconnect" : "Connected")
                    : (modelData.known ? "Saved · " : "") + Math.round(modelData.signalStrength * 100) + "%"
                onClicked: wifiPage.choose(modelData)

                Connections {
                    target: wifiItem.modelData
                    function onConnectionFailed(reason) {
                        wifiPage.errorOccurred("Couldn’t connect to " + wifiItem.modelData.name)
                    }
                }
            }
        }
    }
}
