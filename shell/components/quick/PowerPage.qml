pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Services.UPower
import "../../config"

ColumnLayout {
    id: powerPage

    required property var sysStatus
    required property bool active

    signal errorOccurred(string message)

    Layout.fillWidth: true
    spacing: 3

    ColumnLayout {
        visible: powerPage.sysStatus.hasBattery
        Layout.fillWidth: true
        Layout.margins: 7
        spacing: 7

        RowLayout {
            Layout.fillWidth: true
            QuickLabel {
                text: powerPage.sysStatus.batteryPercent + "%"
                font.pixelSize: Theme.sizeXl
                font.weight: Font.DemiBold
            }
            QuickLabel {
                text: powerPage.sysStatus.batteryState
                Layout.fillWidth: true
            }
            QuickLabel {
                color: Theme.fgMuted
                text: powerPage.sysStatus.liveBattery && Math.abs(powerPage.sysStatus.battery.changeRate) > 0
                    ? Math.abs(powerPage.sysStatus.battery.changeRate).toFixed(1) + " W" : ""
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 4
            radius: 2
            color: Theme.surfaceHover
            Rectangle {
                width: parent.width * powerPage.sysStatus.batteryPercent / 100
                height: parent.height
                radius: 2
                color: powerPage.sysStatus.batteryPercent <= 15 ? Theme.warning : Theme.accent
            }
        }

        QuickLabel {
            visible: !!text
            text: powerPage.sysStatus.batteryEstimate
            Layout.fillWidth: true
        }

        RowLayout {
            visible: powerPage.sysStatus.liveBattery
            Layout.fillWidth: true
            QuickLabel {
                Layout.fillWidth: true
                color: Theme.fgMuted
                text: powerPage.sysStatus.battery?.energyCapacity > 0
                    ? powerPage.sysStatus.battery.energy.toFixed(1) + " of " + powerPage.sysStatus.battery.energyCapacity.toFixed(1) + " Wh" : ""
            }
            QuickLabel {
                text: powerPage.sysStatus.batteryHealth
                color: Theme.fgMuted
            }
        }

        QuickLabel {
            text: "Power mode"
            Layout.topMargin: 7
            font.weight: Font.Medium
        }
    }

    Repeater {
        model: [
            { name: "Power saver", value: PowerProfile.PowerSaver },
            { name: "Balanced", value: PowerProfile.Balanced },
            { name: "Performance", value: PowerProfile.Performance }
        ]
        delegate: QuickAction {
            required property var modelData
            visible: modelData.value !== PowerProfile.Performance || PowerProfiles.hasPerformanceProfile
            Layout.fillWidth: true
            text: modelData.name
            chosen: PowerProfiles.profile === modelData.value
            detail: chosen ? "Active" : ""
            onClicked: {
                if (chosen) return
                powerPage.errorOccurred("")
                verifyMode.requested = modelData.value
                PowerProfiles.profile = modelData.value
                verifyMode.restart()
            }
        }
    }

    Timer {
        id: verifyMode
        property int requested
        interval: 1800
        onTriggered: {
            if (powerPage.active && PowerProfiles.profile !== requested) {
                powerPage.errorOccurred("Couldn’t switch power mode.")
            }
        }
    }
}
