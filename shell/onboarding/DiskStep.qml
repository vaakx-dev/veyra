pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "../config"
import "../ui" as Ui

ColumnLayout {
    id: root

    required property OnboardingState setup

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
            currentId: root.setup.diskMode
            options: [
                { id: "full-disk", label: "Full disk" },
                { id: "dual-boot", label: "Dual-boot" }
            ]
            onSelected: function(id) { root.setup.diskMode = id }
        }
    }

    FullDiskSelector {
        Layout.fillWidth: true
        Layout.fillHeight: true
        visible: root.setup.diskMode === "full-disk"
        disks: root.setup.disks
        selectedDisk: root.setup.selectedDisk
        onDiskSelected: function(path) { root.setup.selectedDisk = path }
    }

    DualBootSelector {
        Layout.fillWidth: true
        Layout.fillHeight: true
        visible: root.setup.diskMode === "dual-boot"
        partitions: root.setup.partitions
        selectedEfi: root.setup.selectedEfi
        selectedRoot: root.setup.selectedRoot
        onEfiSelected: function(path) { root.setup.selectedEfi = path }
        onRootSelected: function(path) { root.setup.selectedRoot = path }
    }

    Text {
        text: "Btrfs (@, @home, @snapshots) · Snapper · Limine"
        color: Theme.fgSubtle
        font.family: Theme.fontMono
        font.pixelSize: Theme.sizeXs
    }
}
