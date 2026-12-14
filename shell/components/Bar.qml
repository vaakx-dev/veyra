pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import "../config"
import "./bar" as BarParts

PanelWindow {
    id: bar

    required property var weather
    required property var sysStatus
    required property bool unread
    required property var indicator
    required property bool pendingRequest

    property alias quiet: quickControls.quiet
    property alias controls: quickControls
    property string activeSpace: Config.defaultSpace
    property var hintOwner: null

    signal showClock(bool forecast)
    signal toggleRequest()
    signal toggleNotifications()
    signal controlError(string message)
    signal toggleLauncher()
    signal toggleSpaces()
    signal toggleSettings()
    signal toggleWifi()
    signal toggleQuick()
    signal togglePower()
    signal triggerLock()

    readonly property real centreWidth: Math.max(0, width - 2 * Math.max(leftGroup.width, rightGroup.width) - 32)
    readonly property string activeHint: quickControls.hint || (hintOwner ? hintOwner.label : "")

    function updateHint(owner, active) {
        if (active) hintOwner = owner
        else if (hintOwner === owner) hintOwner = null
    }

    anchors {
        top: Config.barPosition !== "bottom"
        bottom: Config.barPosition === "bottom"
        left: true
        right: true
    }
    implicitHeight: Config.barHeight
    color: Theme.bg

    Rectangle {
        width: parent.width
        height: 1
        y: Config.barPosition === "bottom" ? 0 : parent.height - height
        color: Theme.hairline
    }

    Row {
        id: leftGroup
        anchors.left: parent.left
        anchors.leftMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        spacing: 3

        BarParts.BarTool {
            barHeight: bar.height
            label: "Applications · Super+Space"
            onHintChanged: (owner, active) => bar.updateHint(owner, active)
            onClicked: bar.toggleLauncher()
            contentItem: Item {
                Image {
                    anchors.centerIn: parent
                    width: 18
                    height: 18
                    source: Theme.mode === "light" ? "../brand/split.svg" : "../brand/split-light.svg"
                    mipmap: true
                }
            }
        }

        Item {
            width: 13
            height: parent.height
            Rectangle {
                anchors.centerIn: parent
                width: 1
                height: 14
                color: Theme.borderFocus
            }
        }

        BarParts.WorkspaceStrip {
            barHeight: bar.height
            availableWidth: bar.width / 2 - 78
            onHintChanged: (owner, active) => bar.updateHint(owner, active)
        }
    }

    BarParts.CenterCluster {
        sysStatus: bar.sysStatus
        weather: bar.weather
        indicator: bar.indicator
        activeHint: bar.activeHint
        availableWidth: bar.centreWidth
        barHeight: bar.height
        onShowClock: forecast => bar.showClock(forecast)
    }

    Row {
        id: rightGroup
        anchors.right: parent.right
        anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        spacing: 3

        BarParts.BarTool {
            id: spacesButton
            barHeight: bar.height
            opacity: quickControls.expanded ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.motionMs } }
            visible: Config.spacesEnabled && bar.sysStatus.runningSpaceCount > 0 && bar.width >= 500
            label: "Agent spaces · " + bar.sysStatus.runningSpaceCount + " running"
            glyph: "layout/layout-columns"
            onHintChanged: (owner, active) => bar.updateHint(owner, active)
            onClicked: bar.toggleSpaces()
        }

        QuickControls {
            id: quickControls
            expanded: spacesButton.hovered || (Config.nested("bar", "reveal", true) && hint.length > 0)
            visible: bar.width >= 620 && Config.nested("bar", "reveal", true)
            height: Math.min(bar.height - 4, 26)
            onError: message => bar.controlError(message)
        }

        BarParts.BarTool {
            barHeight: bar.height
            visible: bar.pendingRequest
            glyph: "system/shield"
            ink: Theme.warning
            label: "Review administrator request"
            onHintChanged: (owner, active) => bar.updateHint(owner, active)
            onClicked: bar.toggleRequest()
        }

        BarParts.BarTool {
            barHeight: bar.height
            visible: bar.sysStatus.hasBattery
            contentItem: BatteryIcon {
                percent: bar.sysStatus.batteryPercent
                charging: bar.sysStatus.batteryCharging
                pluggedIn: bar.sysStatus.pluggedIn
            }
            label: "Battery · " + bar.sysStatus.batteryLabel
            onHintChanged: (owner, active) => bar.updateHint(owner, active)
            onClicked: bar.togglePower()
        }

        BarParts.BarTool {
            barHeight: bar.height
            label: bar.quiet ? "Notifications · Do not disturb" : bar.unread ? "Unread notifications" : "Notifications"
            glyph: bar.quiet ? "communication/bell-off" : "communication/bell"
            emphasized: bar.unread && !bar.quiet
            ink: emphasized ? Theme.accent : Theme.fgMuted
            onHintChanged: (owner, active) => bar.updateHint(owner, active)
            onClicked: bar.toggleNotifications()
        }

        BarParts.BarTool {
            barHeight: bar.height
            label: "Quick settings"
            glyph: "system/sliders"
            onHintChanged: (owner, active) => bar.updateHint(owner, active)
            onClicked: bar.toggleQuick()
        }
    }
}
