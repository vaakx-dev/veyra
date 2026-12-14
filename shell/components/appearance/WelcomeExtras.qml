pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import "../../ui" as Ui
import ".."

ColumnLayout {
    id: extras

    required property var weather

    Layout.fillWidth: true
    spacing: 16

    ColumnLayout {
        Layout.fillWidth: true
        Ui.Label { text: "Weather  ·  Optional"; muted: true }
        CityPicker { weather: extras.weather }
    }

    Ui.Rule {}

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 10

        Repeater {
            model: [
                ["Open terminal", "Super+Enter"],
                ["Open apps", "Super+Space"],
                ["Command palette", "Super+Alt+Space"],
                ["Search clipboard", "Super+Ctrl+V"],
                ["All shortcuts", "Super+K"]
            ]

            RowLayout {
                required property var modelData
                Layout.fillWidth: true
                Ui.Label { text: parent.modelData[0]; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                Ui.Label { text: parent.modelData[1]; muted: true; mono: true }
            }
        }
    }
}
