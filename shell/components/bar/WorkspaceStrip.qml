pragma ComponentBehavior: Bound

import QtQuick
import "../../config"
import "../../services"
import "../../ui" as Ui

ListView {
    id: strip

    required property real barHeight
    required property real availableWidth

    signal hintChanged(var owner, bool active)

    readonly property int cell: 27
    readonly property var workspaceList: niri.workspaces.filter(ws =>
        ws.idx <= Config.nested("desktop", "workspaces", 4) || ws.name || ws.is_active || ws.is_focused || ws.active_window_id != null)
    readonly property int currentWorkspace: {
        const focused = workspaceList.findIndex(ws => ws.is_focused)
        return focused >= 0 ? focused : workspaceList.findIndex(ws => ws.is_active)
    }

    NiriState { id: niri }

    width: Math.min(count * cell, Math.max(0, Math.floor(availableWidth / cell)) * cell)
    height: Math.min(barHeight - 4, 26)
    clip: true
    orientation: ListView.Horizontal
    boundsBehavior: Flickable.StopAtBounds
    model: workspaceList
    currentIndex: currentWorkspace
    onWidthChanged: positionViewAtIndex(currentIndex, ListView.Contain)

    delegate: Item {
        id: ws
        required property var modelData
        required property int index

        width: strip.cell
        height: strip.height

        BarTool {
            id: workspaceButton
            readonly property bool current: ws.index === strip.currentWorkspace

            barHeight: strip.barHeight
            width: parent.width - 3
            label: "Workspace " + ws.modelData.idx
            onHintChanged: (owner, active) => strip.hintChanged(owner, active)
            onClicked: niri.focusWorkspace(ws.modelData.idx)

            background: Rectangle {
                radius: Theme.radiusControl
                color: workspaceButton.current ? Theme.accent : workspaceButton.hovered ? Theme.highlight : "transparent"
            }

            contentItem: Ui.Label {
                text: String(ws.modelData.idx)
                color: workspaceButton.current ? Theme.onAccent : workspaceButton.hovered ? Theme.fg : Theme.fgMuted
                font.weight: Font.Medium
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
        }
    }
}
