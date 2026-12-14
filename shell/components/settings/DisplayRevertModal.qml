import QtQuick
import QtQuick.Layouts
import "../../config"
import "../../ui" as Ui

Rectangle {
    id: overlay

    required property var display

    anchors.fill: parent
    visible: display.busy
    color: Theme.scrim

    MouseArea { anchors.fill: parent }

    Rectangle {
        anchors.centerIn: parent
        width: 362
        height: 146
        radius: Theme.radius
        color: Theme.surface

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 18

            SettingsLabel {
                text: "Keep these display settings?"
                font.pixelSize: Theme.sizeLg
                font.weight: Font.DemiBold
            }

            SettingsLabel {
                text: overlay.display.seconds ? "Reverting in " + overlay.display.seconds + " seconds" : "Updating display…"
                color: Theme.fgMuted
            }

            RowLayout {
                enabled: overlay.display.seconds > 0
                Item { Layout.fillWidth: true }
                Ui.Button { text: "Revert"; onClicked: overlay.display.answer(false) }
                Ui.Button { text: "Keep changes"; variant: "primary"; onClicked: overlay.display.answer(true) }
            }
        }
    }
}
