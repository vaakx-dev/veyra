import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import "../../config"

RowLayout {
    id: line

    required property string label
    required property string glyph
    required property int level
    property bool muted: false
    property bool muteable: false

    signal changed(int percent)
    signal muteToggled()

    Layout.fillWidth: true
    spacing: 8

    QuickAction {
        glyph: line.glyph
        enabled: line.muteable
        opacity: 1
        Accessible.name: line.muteable ? (line.muted ? "Unmute" : "Mute") : line.label
        onClicked: line.muteToggled()
    }

    Controls.Slider {
        id: slider
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        implicitHeight: 32
        from: line.muteable ? 0 : 1
        to: 100
        stepSize: 1
        value: line.level
        Accessible.name: line.label
        onMoved: line.changed(Math.round(value))
        padding: 0

        background: Rectangle {
            x: 7
            y: Math.round((slider.height - height) / 2)
            width: slider.availableWidth - 14
            height: 3
            radius: 2
            color: Theme.surfaceHover
            Rectangle {
                radius: 2
                width: slider.visualPosition * parent.width
                height: parent.height
                color: line.muted ? Theme.fgSubtle : Theme.accent
            }
        }

        handle: Rectangle {
            x: slider.visualPosition * (slider.availableWidth - width)
            y: (slider.height - height) / 2
            implicitWidth: 15
            implicitHeight: 15
            radius: 8
            color: line.muted ? Theme.fgMuted : Theme.accent
            scale: slider.pressed || slider.visualFocus ? 1.2 : 1
            Behavior on scale { NumberAnimation { duration: Theme.motionMs } }
        }
    }

    QuickLabel {
        Layout.preferredWidth: 50
        horizontalAlignment: Text.AlignRight
        text: line.muted ? "Muted" : Math.round(slider.value) + "%"
        color: Theme.fgMuted
    }
}
