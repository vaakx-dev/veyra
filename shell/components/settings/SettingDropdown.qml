pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic as Controls
import "../../config"
import ".."

Controls.ComboBox {
    id: combo

    required property var entry
    required property real rowWidth

    implicitWidth: Math.min(270, rowWidth * 0.6)
    implicitHeight: 32
    model: entry.options || []
    currentIndex: model.indexOf(entry.value)
    Accessible.name: entry.label
    onActivated: index => entry.apply(model[index])

    background: Rectangle {
        color: Theme.surface
        radius: Theme.radiusControl
        border.color: combo.visualFocus ? Theme.fgMuted : "transparent"
    }

    contentItem: SettingsLabel {
        leftPadding: 8
        rightPadding: 24
        text: combo.displayText
        font.pixelSize: Theme.sizeSm
    }

    indicator: UiIcon {
        anchors.right: parent.right
        anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        name: "navigation/chevron-down"
    }

    delegate: Controls.ItemDelegate {
        id: option
        required property string modelData
        required property int index
        width: combo.width - 8
        height: 34
        contentItem: SettingsLabel { text: option.modelData; font.pixelSize: Theme.sizeSm }
        background: Rectangle {
            radius: Theme.radiusControl
            color: option.index === combo.currentIndex ? Theme.selection
                : option.hovered || option.index === combo.highlightedIndex ? Theme.highlight : "transparent"
        }
    }

    popup: Controls.Popup {
        y: combo.height + 3
        width: combo.width
        padding: 4
        implicitHeight: Math.min(225, list.contentHeight + 8)
        background: Rectangle { color: Theme.surface; radius: Theme.radius }
        contentItem: ListView {
            id: list
            clip: true
            model: combo.delegateModel
            spacing: 3
            currentIndex: combo.highlightedIndex
        }
    }
}
