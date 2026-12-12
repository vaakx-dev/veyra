import QtQuick
import QtQuick.Layouts
import "../config"

ColumnLayout {
    id: control

    property string title: ""
    property var items: []
    property string activeId: ""
    signal selected(string id)

    Layout.fillWidth: true
    spacing: 4

    Text {
        Layout.leftMargin: 6
        text: control.title
        color: Theme.fgMuted
        font.family: Theme.fontSans
        font.pixelSize: Theme.sizeXs
    }

    Rectangle {
        Layout.fillWidth: true
        height: 28
        radius: Theme.radiusControl
        color: Theme.canvas

        RowLayout {
            anchors.fill: parent
            anchors.margins: 2
            spacing: 2

            Repeater {
                model: control.items

                Rectangle {
                    required property var modelData
                    readonly property bool isActive: control.activeId === modelData.id

                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: Theme.radiusInner
                    color: isActive
                        ? Theme.surfaceAlt
                        : (segArea.containsMouse ? Theme.surface : "transparent")

                    Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                    Text {
                        anchors.centerIn: parent
                        text: modelData.label
                        color: isActive ? Theme.fg : Theme.fgMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.sizeXs
                        font.weight: isActive ? Font.Medium : Font.Normal
                    }

                    MouseArea {
                        id: segArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: control.selected(modelData.id)
                    }
                }
            }
        }
    }
}
