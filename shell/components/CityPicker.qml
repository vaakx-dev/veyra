pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "../config"
import "../ui" as Ui

ColumnLayout {
    id: picker
    required property var weather
    property bool editing: false
    spacing: 5
    Layout.fillWidth: true

    Connections {
        target: picker.weather
        function onSaved() {
            picker.editing = false
            picker.weather.matches = []
            query.setText("")
        }
    }

    RowLayout {
        visible: !!picker.weather.place && !picker.editing
        Text {
            Layout.fillWidth: true
            text: picker.weather.place?.name || ""
            textFormat: Text.PlainText
            elide: Text.ElideRight
            font.family: Theme.fontSans
            font.pixelSize: Theme.sizeLg
            font.weight: Font.DemiBold
            color: Theme.fg
        }
        Ui.Button {
            text: "Change"
            compact: true
            variant: "ghost"
            onClicked: {
                picker.editing = true
                query.inputItem.forceActiveFocus()
            }
        }
    }
    ColumnLayout {
        visible: !picker.weather.place || picker.editing
        Layout.fillWidth: true
        RowLayout {
            Ui.TextField {
                id: query
                placeholder: "City or suburb"
                onAccepted: picker.weather.search(text)
                inputEnabled: !picker.weather.busy
                onEdited: { picker.weather.matches = []; picker.weather.searchError = "" }
            }
            Ui.Button {
                text: picker.weather.busy ? "Wait…" : "Search"
                enabled: !picker.weather.busy && !!query.text.trim()
                onClicked: picker.weather.search(query.text)
            }
        }
        Text {
            text: picker.weather.searchError || "City search and forecast by Open-Meteo"
            color: Theme.fgMuted
            font.family: Theme.fontSans
            font.pixelSize: Theme.sizeXs
        }
        Repeater {
            model: picker.weather.matches
            Ui.Button {
                required property var modelData
                Layout.fillWidth: true
                text: [modelData.name, modelData.admin1, modelData.country_code].filter(Boolean).join(", ")
                enabled: !picker.weather.busy
                onClicked: picker.weather.choose(modelData)
            }
        }
        RowLayout {
            visible: !!picker.weather.place
            Ui.Button { text: "Clear city"; variant: "ghost"; onClicked: picker.weather.choose(null) }
            Ui.Button { text: "Cancel"; variant: "ghost"; onClicked: picker.editing = false }
        }
    }
}
