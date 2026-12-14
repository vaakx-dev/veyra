pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "../config"
import "../ui" as Ui

Rectangle {
    id: selector

    property var disks: []
    property string selectedDisk: ""

    signal diskSelected(string path)

    radius: Theme.radiusControl
    color: "transparent"
    border.color: Theme.hairline
    border.width: Theme.borderWidth
    clip: true

    Text {
        anchors.centerIn: parent
        visible: selector.disks.length === 0
        text: "No candidate disks detected."
        color: Theme.fgMuted
        font.family: Theme.fontSans
        font.pixelSize: Theme.sizeSm
    }

    ListView {
        id: diskList
        anchors.fill: parent
        anchors.margins: 6
        spacing: 4
        model: selector.disks
        clip: true

        delegate: Rectangle {
            id: diskItem
            required property var modelData
            readonly property string dpath: String(diskItem.modelData.path || "")
            readonly property bool selected: selector.selectedDisk === diskItem.dpath
            readonly property string transport: String(diskItem.modelData.transport || diskItem.modelData.tran || "")

            width: diskList.width
            height: 48
            radius: Theme.radiusControl
            color: diskItem.selected ? Theme.selection : (diskArea.containsMouse ? Theme.highlight : "transparent")
            border.color: diskItem.selected ? Theme.borderFocus : "transparent"
            border.width: Theme.borderWidth

            Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                spacing: 12

                Rectangle {
                    implicitWidth: 14
                    implicitHeight: 14
                    Layout.preferredWidth: 14
                    Layout.preferredHeight: 14
                    radius: 7
                    color: "transparent"
                    border.color: diskItem.selected ? Theme.fg : Theme.fgSubtle
                    border.width: 1

                    Rectangle {
                        anchors.centerIn: parent
                        width: 6
                        height: 6
                        radius: 3
                        color: Theme.fg
                        visible: diskItem.selected
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        Layout.fillWidth: true
                        text: String(diskItem.modelData.model || diskItem.modelData.name || diskItem.dpath)
                        color: Theme.fg
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.fontSize
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                    }

                    Text {
                        Layout.fillWidth: true
                        text: diskItem.dpath
                        color: Theme.fgMuted
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.sizeXs
                        elide: Text.ElideRight
                    }
                }

                Ui.Badge {
                    visible: diskItem.transport.length > 0
                    text: diskItem.transport.toUpperCase()
                    badgeHeight: 20
                    fontSize: 10
                    fillColor: Theme.surface
                }

                Text {
                    text: String(diskItem.modelData.size || "")
                    color: Theme.fg
                    font.family: Theme.fontMono
                    font.pixelSize: Theme.sizeSm
                }
            }

            MouseArea {
                id: diskArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: selector.diskSelected(diskItem.dpath)
            }
        }
    }
}
