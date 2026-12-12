pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import Quickshell
import "../config"
import "../services"

PanelWindow {
    id: bar

    required property var weather
    signal showClock(bool forecast)
    required property var sysStatus
    required property bool unread
    required property var indicator
    property alias quiet: quickControls.quiet
    property alias controls: quickControls
    property string activeSpace: Config.defaultSpace
    required property bool pendingRequest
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

    anchors {
        top: Config.barPosition !== "bottom"
        bottom: Config.barPosition === "bottom"
        left: true
        right: true
    }
    implicitHeight: Config.barHeight
    color: Theme.bg

    NiriState { id: niri }

    component Tool: Controls.Button {
        id: tool
        required property string label
        property string glyph: ""
        property bool emphasized: false
        property bool showHint: true
        property color ink: Theme.fg
        implicitHeight: Math.min(bar.height - 4, 26)
        implicitWidth: 28
        padding: 0
        hoverEnabled: true
        Accessible.name: label
        onHoveredChanged: {
            if (hovered && showHint) bar.hintOwner = tool
            else if (bar.hintOwner === tool) bar.hintOwner = null
        }
        contentItem: Item {
            UiIcon {
                anchors.centerIn: parent
                name: tool.glyph
                color: tool.ink
            }
        }
        background: Rectangle {
            radius: Theme.radiusControl
            color: tool.down ? Theme.surfaceHover : tool.emphasized ? Theme.selection
                : tool.hovered ? Theme.highlight : "transparent"
            border.width: tool.visualFocus ? 1 : 0
            border.color: Theme.fgMuted
            Behavior on color { ColorAnimation { duration: Theme.motionMs } }
        }
    }

    property var hintOwner: null
    readonly property real centreWidth: Math.max(0, width - 2 * Math.max(leftGroup.width, rightGroup.width) - 32)
    // Keep the four desks visible. Reveal Niri's spare workspace when used.
    readonly property var workspaceList: niri.workspaces.filter(ws =>
        ws.idx <= Config.nested("desktop","workspaces",4) || ws.name || ws.is_active || ws.is_focused || ws.active_window_id != null)
    readonly property int currentWorkspace: {
        const list = bar.workspaceList
        const focused = list.findIndex(ws => ws.is_focused)
        return focused >= 0 ? focused : list.findIndex(ws => ws.is_active)
    }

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

        Tool {
            label: "Applications · Super+Space"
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
        ListView {
            id: workspaces
            readonly property int cell: 27
            width: Math.min(count * cell, Math.max(0, Math.floor((bar.width / 2 - 78) / cell)) * cell)
            height: Math.min(bar.height - 4, 26)
            clip: true
            orientation: ListView.Horizontal
            boundsBehavior: Flickable.StopAtBounds
            model: bar.workspaceList
            currentIndex: bar.currentWorkspace
            onWidthChanged: positionViewAtIndex(currentIndex, ListView.Contain)
            delegate: Item {
                id: ws
                required property var modelData
                required property int index
                width: workspaces.cell
                height: workspaces.height
                Tool {
                    id: workspaceButton
                    readonly property bool current: ws.index === bar.currentWorkspace
                    width: parent.width - 3
                    label: "Workspace " + ws.modelData.idx
                    onClicked: niri.focusWorkspace(ws.modelData.idx)
                    background: Rectangle {
                        radius: Theme.radiusControl
                        color: workspaceButton.current ? Theme.accent : workspaceButton.hovered ? Theme.highlight : "transparent"
                    }
                    contentItem: Text {
                        text: String(ws.modelData.idx)
                        color: workspaceButton.current ? Theme.onAccent : workspaceButton.hovered ? Theme.fg : Theme.fgMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.sizeSm
                        font.weight: Font.Medium
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                }
            }
        }
    }

    readonly property string activeHint: quickControls.hint || (hintOwner ? hintOwner.label : "")
    Text {
        anchors.centerIn: parent
        visible: !bar.indicator.active && !!bar.activeHint
        text: bar.activeHint
        width: bar.centreWidth
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        textFormat: Text.PlainText
        color: Theme.fg
        font.family: Theme.fontSans
        font.pixelSize: Theme.sizeSm
    }

    Row {
        anchors.centerIn: parent
        visible: !bar.indicator.active && !bar.activeHint && bar.centreWidth >= width
        spacing: 2
        Tool {
            showHint: false
            implicitWidth: Config.nested("bar","clock12",false) ? 80 : 52
            label: "Calendar " + bar.sysStatus.clockTime
            onClicked: bar.showClock(false)
            contentItem: Text {
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: bar.sysStatus.clockTime
                color: Theme.fg
                font.family: Theme.fontSans
                font.weight: Font.Medium
                font.pixelSize: Theme.sizeSm
            }
        }
        Tool {
            showHint: false
            id: weatherButton
            visible: !!bar.weather.place
            implicitWidth: 26
            label: "Weather " + bar.weather.temperature
            onClicked: bar.showClock(true)
            contentItem: Item {
                UiIcon {
                    anchors.centerIn: parent
                    name: bar.weather.current?.weather_code === 0
                        ? (bar.weather.current.is_day ? "system/sun" : "system/moon") : "hardware/cloud"
                }
                Text {
                    anchors.left: parent.right
                    anchors.leftMargin: 5
                    anchors.verticalCenter: parent.verticalCenter
                    visible: weatherButton.hovered || weatherButton.visualFocus
                    text: bar.weather.temperature
                    color: Theme.fg
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.sizeSm
                }
            }
        }
    }

    RowLayout {
        anchors.centerIn: parent
        visible: bar.indicator.active
        width: Math.min(implicitWidth, bar.centreWidth)
        clip: true
        spacing: 8
        UiIcon {
            visible: name.length > 0
            name: bar.indicator.label === "Volume" ? (bar.indicator.muted ? "hardware/mute" : "hardware/volume")
                : bar.indicator.label === "Brightness" ? "system/sun" : ""
        }
        Text {
            visible: bar.indicator.label !== "Volume" && bar.indicator.label !== "Brightness"
            text: bar.indicator.label
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: Theme.fg
            font.family: Theme.fontSans
            font.pixelSize: Theme.sizeSm
        }
        Rectangle {
            visible: bar.indicator.progress >= 0 && bar.centreWidth > 134
            implicitWidth: 92
            implicitHeight: 4
            radius: 2
            color: Theme.surfaceAlt
            Rectangle {
                width: parent.width * Math.max(0, Math.min(1, bar.indicator.progress))
                height: parent.height
                radius: 2
                color: Theme.accent
                Behavior on width { NumberAnimation { duration: Theme.motionMs } }
            }
        }
        Text {
            visible: text.length > 0
            text: bar.indicator.detail
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: Theme.fg
            font.family: Theme.fontSans
            font.pixelSize: Theme.sizeSm
        }
    }

    Row {
        id: rightGroup
        anchors.right: parent.right
        anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        spacing: 3

        Tool {
            id: spacesButton
            opacity: quickControls.expanded ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.motionMs } }
            visible: Config.spacesEnabled && bar.sysStatus.runningSpaceCount > 0 && bar.width >= 500
            label: "Agent spaces · " + bar.sysStatus.runningSpaceCount + " running"
            glyph: "layout/layout-columns"
            onClicked: bar.toggleSpaces()
        }
        QuickControls {
            id: quickControls
            expanded: spacesButton.hovered || (Config.nested("bar","reveal",true) && hint.length > 0)
            visible: bar.width >= 620 && Config.nested("bar","reveal",true)
            height: Math.min(bar.height - 4, 26)
            onError: message => bar.controlError(message)
        }
        Tool {
            visible: bar.pendingRequest
            glyph: "system/shield"
            ink: Theme.warning
            label: "Review administrator request"
            onClicked: bar.toggleRequest()
        }
        Tool {
            id: powerButton
            visible: bar.sysStatus.hasBattery
            contentItem: BatteryIcon {
                percent: bar.sysStatus.batteryPercent
                charging: bar.sysStatus.batteryCharging
                pluggedIn: bar.sysStatus.pluggedIn
            }
            label: "Battery · " + bar.sysStatus.batteryLabel
            onClicked: bar.togglePower()
        }
        Tool {
            label: bar.quiet ? "Notifications · Do not disturb" : bar.unread ? "Unread notifications" : "Notifications"
            glyph: bar.quiet ? "communication/bell-off" : "communication/bell"
            emphasized: bar.unread && !bar.quiet
            ink: emphasized ? Theme.accent : Theme.fgMuted
            onClicked: bar.toggleNotifications()
        }
        Tool {
            label: "Quick settings"
            glyph: "system/sliders"
            onClicked: bar.toggleQuick()
        }
    }
}
