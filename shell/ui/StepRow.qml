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
            Layout.preferredWidth: 14
            text: stepRow.status === "done"
                ? "+"
                : (stepRow.status === "error" ? "!" : (stepRow.status === "running" ? ">" : "."))
            color: stepRow.status === "done"
                ? Theme.success
                : (stepRow.status === "error" ? Theme.danger : (stepRow.status === "running" ? Theme.fg : Theme.fgSubtle))
            font.family: Theme.fontMono
            font.pixelSize: Theme.sizeXs
            font.weight: Font.Bold
        }

        Text {
            Layout.fillWidth: true
            text: stepRow.label
            color: stepRow.status === "pending" ? Theme.fgSubtle : Theme.fg
            font.family: Theme.fontSans
            font.pixelSize: Theme.sizeXs
            elide: Text.ElideRight
        }

        Text {
            text: stepRow.status
            color: stepRow.status === "error" ? Theme.danger : Theme.fgSubtle
            font.family: Theme.fontMono
            font.pixelSize: Theme.sizeXs
        }
    }
}
