import QtQuick
import QtQuick.Layouts
import "../../config"

RowLayout {
    id: header

    required property string page
    required property bool wifiShortcut
    required property string powerPage
    required property bool hasWifi
    required property bool wifiEnabled
    required property bool wifiHardwareEnabled
    required property bool wifiScanning
    required property bool hasAdapter
    required property bool bluetoothEnabled

    signal backRequested()
    signal wifiToggled(bool enabled)
    signal bluetoothToggled(bool enabled)
    signal settingsRequested(string section)
    signal wifiRescanRequested()
    signal closeRequested()

    Layout.fillWidth: true
    spacing: 4

    QuickAction {
        visible: header.page !== "Quick settings" && !header.wifiShortcut
        glyph: "navigation/chevron-left"
        Accessible.name: "Back"
        onClicked: header.backRequested()
    }

    QuickLabel {
        Layout.fillWidth: true
        Layout.leftMargin: 6
        text: header.page
        font.pixelSize: Theme.sizeLg
        font.weight: Font.DemiBold
    }

    QuickToggle {
        visible: header.page === "Wi-Fi"
        Accessible.name: "Wi-Fi"
        enabled: header.hasWifi && header.wifiHardwareEnabled
        active: header.wifiEnabled && header.hasWifi
        onClicked: header.wifiToggled(!active)
    }

    QuickToggle {
        visible: header.page === "Bluetooth" && header.hasAdapter
        Accessible.name: "Bluetooth"
        active: header.hasAdapter && header.bluetoothEnabled
        onClicked: header.bluetoothToggled(!active)
    }

    QuickAction {
        glyph: "system/settings"
        Accessible.name: "Settings"
        onClicked: header.settingsRequested(
            header.page === "Wi-Fi" ? "Wi-Fi & network"
                : header.page === header.powerPage ? "Power & battery"
                : header.page === "Bluetooth" ? "Bluetooth" : ""
        )
    }

    QuickAction {
        visible: header.page === "Wi-Fi" && header.hasWifi && header.wifiEnabled
        enabled: !header.wifiScanning
        glyph: "actions/refresh"
        Accessible.name: "Refresh networks"
        onClicked: header.wifiRescanRequested()
    }

    QuickAction {
        glyph: "actions/close"
        Accessible.name: "Close"
        onClicked: header.closeRequested()
    }
}
