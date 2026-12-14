pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "../config"
import "OnboardingHelpers.js" as Helpers

RowLayout {
    id: selector

    property var partitions: []
    property string selectedEfi: ""
    property string selectedRoot: ""

    signal efiSelected(string path)
    signal rootSelected(string path)

    spacing: 12

    component PartitionColumn: ColumnLayout {
        id: col
        property string heading: ""
        property var model: []
        property string selectedPath: ""
        property string conflictPath: ""
        property bool highlightEfi: false

        signal pathSelected(string path)

        Layout.fillWidth: true
        Layout.preferredWidth: 0
        Layout.fillHeight: true
        spacing: 6

        Text {
            text: col.heading
            color: Theme.fgMuted
            font.family: Theme.fontSans
            font.pixelSize: Theme.sizeXs
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: Theme.radiusControl
            color: "transparent"
            border.color: Theme.hairline
            border.width: Theme.borderWidth
            clip: true

            ListView {
                id: partList
                anchors.fill: parent
                anchors.margins: 6
                spacing: 4
                model: col.model
                clip: true

                delegate: Rectangle {
                    id: partItem
                    required property var modelData
                    readonly property string ppath: String(partItem.modelData.path || "")
                    readonly property bool selected: col.selectedPath === partItem.ppath
                    readonly property bool conflict: col.conflictPath.length > 0 && partItem.ppath === col.conflictPath

                    width: partList.width
                    height: 40
                    radius: Theme.radiusInner
                    color: partItem.selected
                        ? Theme.selection
                        : (partArea.containsMouse && !partItem.conflict ? Theme.highlight : "transparent")
                    border.color: partItem.selected ? Theme.borderFocus : "transparent"
                    border.width: Theme.borderWidth
                    opacity: partItem.conflict ? 0.35 : 1.0

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 8

                        Text {
                            Layout.fillWidth: true
                            text: partItem.ppath
                            color: Theme.fg
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.sizeXs
                            elide: Text.ElideRight
                        }

                        Text {
                            text: String(partItem.modelData.fstype || "raw")
                            color: col.highlightEfi && Helpers.isEfiPartition(partItem.modelData) ? Theme.fg : Theme.fgSubtle
                            font.family: Theme.fontMono
                            font.pixelSize: 10
                        }

                        Text {
                            text: String(partItem.modelData.size || "")
                            color: Theme.fgMuted
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.sizeXs
                        }
                    }

                    MouseArea {
                        id: partArea
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: !partItem.conflict
                        cursorShape: partItem.conflict ? Qt.ForbiddenCursor : Qt.PointingHandCursor
                        onClicked: col.pathSelected(partItem.ppath)
                    }
                }
            }
        }
    }

    PartitionColumn {
        heading: "Existing EFI partition"
        model: selector.partitions
        selectedPath: selector.selectedEfi
        highlightEfi: true
        onPathSelected: function(path) { selector.efiSelected(path) }
    }

    PartitionColumn {
        heading: "Target root partition (formatted Btrfs)"
        model: selector.partitions
        selectedPath: selector.selectedRoot
        conflictPath: selector.selectedEfi
        onPathSelected: function(path) { selector.rootSelected(path) }
    }
}
