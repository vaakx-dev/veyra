pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "../config"
import "../ui" as Ui

ColumnLayout {
    id: root

    required property OnboardingState setup

    signal refreshRequested()
    signal connectRequested(string ssid, string password)

    anchors.fill: parent
    anchors.margins: 24
    spacing: 14

    RowLayout {
        Layout.fillWidth: true
        spacing: 10

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            Text {
                text: "Network"
                color: Theme.fg
                font.family: Theme.fontSans
                font.pixelSize: Theme.sizeLg
                font.weight: Font.Medium
            }

            Text {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: root.setup.networkOnline
                    ? ("Connected"
                        + (root.setup.networkType ? " · " + root.setup.networkType : "")
                        + (root.setup.networkSsid ? " (" + root.setup.networkSsid + ")" : ""))
                    : "Offline"
                color: root.setup.networkOnline ? Theme.fg : Theme.fgMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.sizeSm
            }
        }

        Ui.Button {
            variant: "secondary"
            text: root.setup.wifiScanning ? "Scanning..." : "Refresh"
            enabled: !root.setup.wifiScanning
            tabFocus: root.visible
            Layout.preferredHeight: 30
            implicitHeight: 30
            onClicked: root.refreshRequested()
        }
    }

    Text {
        Layout.fillWidth: true
        Layout.preferredHeight: 16
        opacity: root.setup.wifiStatusMessage.length > 0 ? 1.0 : 0.0
        text: root.setup.wifiStatusMessage
        color: root.setup.wifiStatusError ? Theme.danger : Theme.fgMuted
        font.family: Theme.fontSans
        font.pixelSize: Theme.sizeXs
        elide: Text.ElideRight
    }

    Rectangle {
        Layout.fillWidth: true
        Layout.fillHeight: true
        radius: Theme.radiusControl
        color: "transparent"
        border.color: Theme.hairline
        border.width: Theme.borderWidth
        clip: true

        Text {
            anchors.centerIn: parent
            visible: root.setup.wifiNetworks.length === 0
            text: root.setup.wifiScanning ? "Scanning for Wi-Fi networks..." : "No Wi-Fi networks found."
            color: Theme.fgMuted
            font.family: Theme.fontSans
            font.pixelSize: Theme.sizeSm
        }

        ListView {
            id: wifiList
            anchors.fill: parent
            anchors.margins: 6
            spacing: 4
            model: root.setup.wifiNetworks
            clip: true

            delegate: WifiNetworkRow {
                required property var modelData
                width: wifiList.width
                network: modelData
                stepVisible: root.visible
                selectedSsid: root.setup.selectedSsid
                wifiPassword: root.setup.wifiPassword
                wifiConnecting: root.setup.wifiConnecting
                onSsidSelected: function(ssid) { root.setup.selectedSsid = ssid }
                onWifiPasswordEdited: function(pw) { root.setup.wifiPassword = pw }
                onConnectRequested: function(ssid, pw) { root.connectRequested(ssid, pw) }
            }
        }
    }
}
