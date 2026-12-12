import QtQuick
import QtQuick.Layouts
import "../config"

Item {
    id: stepRow

    property string label: ""
    property string status: "pending"

    implicitHeight: 16
    Layout.fillWidth: true
    Layout.preferredHeight: 16

    RowLayout {
        anchors.fill: parent
        spacing: 8

        Text {
            Layout.fillWidth: true
            text: stepRow.label
            color: stepRow.status === "pending" ? Theme.fgSubtle : Theme.fg
            font.family: Theme.fontSans
            font.pixelSize: Theme.sizeXs
            elide: Text.ElideRight
        }

        Text {
            text: stepRow.status === "pending" ? "" : stepRow.status
            color: stepRow.status === "error" ? Theme.danger : Theme.fgSubtle
            font.family: Theme.fontSans
            font.pixelSize: Theme.sizeXs
        }
    }
}
