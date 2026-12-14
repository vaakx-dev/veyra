import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import "../../config"
import ".."

Controls.Button {
    id: action

    property string glyph: ""
    property string detail: ""
    property bool primary: false
    property bool chosen: false
    property bool more: false

    readonly property bool iconOnly: !text && !detail && !!glyph

    hoverEnabled: true
    padding: 7
    horizontalPadding: iconOnly ? padding : padding + 2
    implicitHeight: iconOnly ? 30 : 34
    implicitWidth: iconOnly ? 30 : implicitContentWidth + 14
    opacity: enabled ? 1 : 0.55
    Accessible.name: text + (detail ? " " + detail : "")

    onVisualFocusChanged: {
        if (!visualFocus) return
        let node = parent
        while (node) {
            const flick = node as Flickable
            if (flick) {
                const top = mapToItem(flick.contentItem, 0, 0).y
                if (top < flick.contentY) {
                    flick.contentY = top
                } else if (top + height > flick.contentY + flick.height) {
                    flick.contentY = Math.max(0, top + height - flick.height)
                }
                return
            }
            node = node.parent
        }
    }

    contentItem: RowLayout {
        spacing: 9
        UiIcon {
            visible: name.length > 0
            name: action.glyph
            color: Theme.fg
        }
        QuickLabel {
            visible: text.length > 0
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            text: action.text
            color: action.primary ? Theme.onAccent : Theme.fg
            font.weight: action.primary || action.chosen ? Font.Medium : Font.Normal
        }
        QuickLabel {
            visible: text.length > 0
            Layout.maximumWidth: action.width * 0.47
            text: action.detail
            color: Theme.fgMuted
        }
        UiIcon {
            visible: action.more
            name: "navigation/chevron-right"
            color: Theme.fgMuted
        }
    }

    background: Rectangle {
        radius: Theme.radiusControl
        color: action.primary ? Theme.accent : action.down ? Theme.surfaceHover
            : action.chosen ? Theme.selection : action.hovered ? Theme.highlight : "transparent"
        border.width: action.visualFocus ? 1 : 0
        border.color: Theme.fgMuted
        Behavior on color { ColorAnimation { duration: Theme.motionMs } }
    }
}
