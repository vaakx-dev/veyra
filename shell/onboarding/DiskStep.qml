import QtQuick
import QtQuick.Layouts
import "../config"
import "../ui" as Ui

ColumnLayout {
    id: root

    property string diskMode: "full-disk"
    property var disks: []
    property var partitions: []
    property string selectedDisk: ""
    property string selectedEfi: ""
    property string selectedRoot: ""

    signal diskModeSelected(string mode)
    signal diskSelected(string path)
    signal efiSelected(string path)
    signal rootSelected(string path)

    function isEfiPartition(part) {
        if (!part) return false
        if (part.is_efi === true) return true
        const fstype = String(part.fstype || "").toLowerCase()
        const ptype = String(part.parttypename || part.label || "").toLowerCase()
        return ptype.indexOf("efi") !== -1 || fstype === "vfat" || fstype === "fat32"
    }

    anchors.fill: parent
    anchors.margins: 24
    spacing: 14

    RowLayout {
        Layout.fillWidth: true
        spacing: 12

        Text {
            text: "Installation target"
            color: Theme.fg
            font.family: Theme.fontSans
            font.pixelSize: Theme.sizeLg
            font.weight: Font.Medium
        }

        Item { Layout.fillWidth: true }

        Ui.SegmentedControl {
            currentId: root.diskMode
            options: [
                { id: "full-disk", label: "Full disk" },
                { id: "dual-boot", label: "Dual-boot" }
            ]
            onSelected: function(id) { root.diskModeSelected(id) }
        }
    }

    Rectangle {
        Layout.fillWidth: true
        Layout.fillHeight: true
        visible: root.diskMode === "full-disk"
        radius: Theme.radiusControl
        color: "transparent"
        border.color: Theme.hairline
        border.width: Theme.borderWidth
        clip: true

        Text {
            anchors.centerIn: parent
            visible: root.disks.length === 0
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
            model: root.disks
            clip: true

            delegate: Rectangle {
                required property var modelData
                readonly property string dpath: String(modelData.path || "")
                readonly property bool selected: root.selectedDisk === dpath
                readonly property string transport: String(modelData.transport || modelData.tran || "")

                width: diskList.width
                height: 48
                radius: Theme.radiusControl
                color: selected ? Theme.selection : (diskArea.containsMouse ? Theme.highlight : "transparent")
                border.color: selected ? Theme.borderFocus : "transparent"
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
                        border.color: selected ? Theme.fg : Theme.fgSubtle
                        border.width: 1

                        Rectangle {
                            anchors.centerIn: parent
                            width: 6
                            height: 6
                            radius: 3
                            color: Theme.fg
                            visible: selected
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        Text {
                            Layout.fillWidth: true
                            text: String(modelData.model || modelData.name || dpath)
                            color: Theme.fg
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.fontSize
                            font.weight: Font.Medium
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.fillWidth: true
                            text: dpath
                            color: Theme.fgMuted
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.sizeXs
                            elide: Text.ElideRight
                        }
                    }

                    Ui.Badge {
                        visible: transport.length > 0
                        text: transport.toUpperCase()
                        badgeHeight: 20
                        fontSize: 10
                        fillColor: Theme.surface
                    }

                    Text {
                        text: String(modelData.size || "")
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
                    onClicked: root.diskSelected(dpath)
                }
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        visible: root.diskMode === "dual-boot"
        spacing: 12

        ColumnLayout {
            Layout.fillWidth: true
            Layout.preferredWidth: 0
            Layout.fillHeight: true
            spacing: 6

            Text {
                text: "Existing EFI partition"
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
                    id: efiList
                    anchors.fill: parent
                    anchors.margins: 6
                    spacing: 4
                    model: root.partitions
                    clip: true

                    delegate: Rectangle {
                        required property var modelData
                        readonly property string ppath: String(modelData.path || "")
                        readonly property bool selected: root.selectedEfi === ppath

                        width: efiList.width
                        height: 40
                        radius: Theme.radiusInner
                        color: selected ? Theme.selection : (efiArea.containsMouse ? Theme.highlight : "transparent")
                        border.color: selected ? Theme.borderFocus : "transparent"
                        border.width: Theme.borderWidth

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 8

                            Text {
                                Layout.fillWidth: true
                                text: ppath
                                color: Theme.fg
                                font.family: Theme.fontMono
                                font.pixelSize: Theme.sizeXs
                                elide: Text.ElideRight
                            }

                            Text {
                                text: String(modelData.fstype || "raw")
                                color: root.isEfiPartition(modelData) ? Theme.fg : Theme.fgSubtle
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                            }

                            Text {
                                text: String(modelData.size || "")
                                color: Theme.fgMuted
                                font.family: Theme.fontMono
                                font.pixelSize: Theme.sizeXs
                            }
                        }

                        MouseArea {
                            id: efiArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.efiSelected(ppath)
                        }
                    }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.preferredWidth: 0
            Layout.fillHeight: true
            spacing: 6

            Text {
                text: "Target root partition (formatted Btrfs)"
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
                    id: rootPartList
                    anchors.fill: parent
                    anchors.margins: 6
                    spacing: 4
                    model: root.partitions
                    clip: true

                    delegate: Rectangle {
                        required property var modelData
                        readonly property string ppath: String(modelData.path || "")
                        readonly property bool selected: root.selectedRoot === ppath
                        readonly property bool conflict: ppath === root.selectedEfi

                        width: rootPartList.width
                        height: 40
                        radius: Theme.radiusInner
                        color: selected ? Theme.selection : (rootArea.containsMouse && !conflict ? Theme.highlight : "transparent")
                        border.color: selected ? Theme.borderFocus : "transparent"
                        border.width: Theme.borderWidth
                        opacity: conflict ? 0.35 : 1.0

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 8

                            Text {
                                Layout.fillWidth: true
                                text: ppath
                                color: Theme.fg
                                font.family: Theme.fontMono
                                font.pixelSize: Theme.sizeXs
                                elide: Text.ElideRight
                            }

                            Text {
                                text: String(modelData.fstype || "raw")
                                color: Theme.fgSubtle
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                            }

                            Text {
                                text: String(modelData.size || "")
                                color: Theme.fgMuted
                                font.family: Theme.fontMono
                                font.pixelSize: Theme.sizeXs
                            }
                        }

                        MouseArea {
                            id: rootArea
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: !conflict
                            cursorShape: conflict ? Qt.ForbiddenCursor : Qt.PointingHandCursor
                            onClicked: root.rootSelected(ppath)
                        }
                    }
                }
            }
        }
    }

    Text {
        text: "Btrfs (@, @home, @snapshots) · Snapper · Limine"
        color: Theme.fgSubtle
        font.family: Theme.fontMono
        font.pixelSize: Theme.sizeXs
    }
}
