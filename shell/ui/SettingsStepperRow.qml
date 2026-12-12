import QtQuick
import QtQuick.Layouts
import "../config"

RowLayout {
    id: row

    property string labelText: ""
    property string valueText: ""
    signal decrement()
    signal increment()

    Layout.fillWidth: true
    Layout.leftMargin: 6
    Layout.rightMargin: 2
    height: Theme.rowHeight
    spacing: 4

    Text {
        text: row.labelText
        color: Theme.fg
        font.family: Theme.fontSans
        font.pixelSize: Theme.sizeSm
    }

    Item { Layout.fillWidth: true }

    Rectangle {
        width: 22
        height: 22
        radius: Theme.radiusInner
        color: minusArea.containsMouse ? Theme.surfaceAlt : Theme.canvas

        Text {
            anchors.centerIn: parent
            text: "-"
            color: Theme.fg
            font.family: Theme.fontMono
            font.pixelSize: Theme.sizeSm
        }

        MouseArea {
            id: minusArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: row.decrement()
        }
    }

    Text {
        Layout.preferredWidth: 38
        horizontalAlignment: Text.AlignHCenter
        text: row.valueText
        color: Theme.fgMuted
        font.family: Theme.fontMono
        font.pixelSize: Theme.sizeXs
    }

    Rectangle {
        width: 22
        height: 22
        radius: Theme.radiusInner
        color: plusArea.containsMouse ? Theme.surfaceAlt : Theme.canvas

        Text {
            anchors.centerIn: parent
            text: "+"
            color: Theme.fg
            font.family: Theme.fontMono
            font.pixelSize: Theme.sizeSm
        }

        MouseArea {
            id: plusArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: row.increment()
        }
    }
}
