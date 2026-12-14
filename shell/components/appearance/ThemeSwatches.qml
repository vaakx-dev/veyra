pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import "../../config"
import "../../ui" as Ui

RowLayout {
    id: swatches

    required property var presets
    required property string activeThemeId
    signal selected(string id)

    Layout.fillWidth: true
    spacing: 8

    Repeater {
        model: swatches.presets

        Controls.Button {
            id: swatch
            required property var modelData
            required property int index

            readonly property bool chosen: swatches.activeThemeId === modelData.id

            Layout.fillWidth: true
            Layout.preferredWidth: 1
            implicitHeight: 42
            Accessible.name: modelData.label
            hoverEnabled: true

            background: Rectangle {
                color: ["#101010", "#222325", "#f5f5f3"][swatch.index]
                radius: Theme.radiusControl
                border.color: swatch.chosen || swatch.visualFocus ? Theme.fg : swatch.hovered ? Theme.fgMuted : "transparent"
            }

            contentItem: Ui.Label {
                text: swatch.modelData.label + (swatch.chosen ? "  ✓" : "")
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                color: swatch.index === 2 ? "#181818" : "#f1f1f1"
            }

            onClicked: swatches.selected(modelData.id)
        }
    }
}
