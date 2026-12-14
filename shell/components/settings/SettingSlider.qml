import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import "../../config"

RowLayout {
    id: level

    required property var entry
    required property real rowWidth

    Controls.Slider {
        id: slider
        Accessible.name: level.entry.label
        implicitWidth: Math.min(210, level.rowWidth * 0.4)
        implicitHeight: 30
        from: 0
        to: 100
        stepSize: 1
        value: Number(level.entry.value)
        onPressedChanged: if (!pressed && level.entry.kind === "level") level.entry.apply(Math.round(value))
        onMoved: if (!pressed) level.entry.apply(Math.round(value))

        background: Rectangle {
            x: slider.leftPadding
            y: (slider.height - height) / 2
            width: slider.availableWidth
            height: 4
            radius: 2
            color: Theme.surfaceHover
            Rectangle {
                height: 4
                radius: 2
                width: parent.width * slider.position
                color: Theme.accent
            }
        }

        handle: Rectangle {
            x: slider.leftPadding + slider.position * (slider.availableWidth - width)
            y: (slider.height - height) / 2
            implicitWidth: 15
            implicitHeight: 15
            radius: 8
            color: Theme.accent
            scale: slider.visualFocus || slider.pressed ? 1.15 : 1
        }
    }

    SettingsLabel {
        Layout.preferredWidth: 41
        horizontalAlignment: Text.AlignRight
        color: Theme.fgMuted
        text: Math.round(slider.value) + "%"
        font.pixelSize: Theme.sizeSm
    }
}
