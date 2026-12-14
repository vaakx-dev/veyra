pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic as Controls
import "../../config"
import ".."

Controls.Button {
    id: tool

    required property string label
    property string glyph: ""
    property bool emphasized: false
    property bool showHint: true
    property color ink: Theme.fg
    property real barHeight: 30

    signal hintChanged(var owner, bool active)

    implicitHeight: Math.min(barHeight - 4, 26)
    implicitWidth: 28
    padding: 0
    hoverEnabled: true
    Accessible.name: label

    onHoveredChanged: {
        if (hovered && showHint) hintChanged(tool, true)
        else hintChanged(tool, false)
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
