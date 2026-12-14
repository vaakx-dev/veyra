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

        Label {
            Layout.fillWidth: true
            text: stepRow.label
            subtle: stepRow.status === "pending"
            font.pixelSize: Theme.sizeXs
            elide: Text.ElideRight
        }

        Label {
            text: stepRow.status === "pending" ? "" : stepRow.status
            color: stepRow.status === "error" ? Theme.danger : Theme.fgSubtle
            font.pixelSize: Theme.sizeXs
        }
    }
}
