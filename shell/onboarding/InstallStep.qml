pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "../config"

ColumnLayout {
    id: root

    required property OnboardingState setup

    anchors.fill: parent
    anchors.margins: 20
    spacing: 12

    ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 14
        visible: root.setup.installState === "review"

        Text {
            text: "Review and install"
            color: Theme.fg
            font.family: Theme.fontSans
            font.pixelSize: Theme.sizeLg
            font.weight: Font.Medium
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: Theme.radiusControl
            color: "transparent"
            border.color: Theme.hairline
            border.width: Theme.borderWidth

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 10

                Repeater {
                    model: [
                        {
                            k: "Mode",
                            v: root.setup.diskMode === "full-disk" ? "Full disk (erase & format)" : "Dual-boot (preserve EFI)"
                        },
                        {
                            k: "Target",
                            v: root.setup.diskMode === "full-disk"
                                ? root.setup.selectedDisk
                                : ("EFI " + root.setup.selectedEfi + " · Root " + root.setup.selectedRoot)
                        },
                        { k: "Layout", v: "Btrfs (@, @home, @snapshots) · Snapper · Limine" },
                        { k: "Account", v: root.setup.usernameValue.trim() + "@" + root.setup.hostnameValue.trim() },
                        { k: "Region", v: root.setup.timezoneValue + " · keymap " + root.setup.keymapValue },
                        {
                            k: "Opt-in apps",
                            v: root.setup.selectedApps.length > 0 ? root.setup.selectedApps.join(", ") : "None"
                        }
                    ]

                    delegate: RowLayout {
                        id: summaryRow
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 12

                        Text {
                            Layout.preferredWidth: 96
                            text: summaryRow.modelData.k
                            color: Theme.fgSubtle
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.sizeSm
                        }

                        Text {
                            Layout.fillWidth: true
                            text: summaryRow.modelData.v
                            color: Theme.fg
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.sizeSm
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }

        Text {
            Layout.fillWidth: true
            text: root.setup.diskMode === "full-disk"
                ? ("Warning: all data on " + root.setup.selectedDisk + " will be permanently erased.")
                : ("Warning: " + root.setup.selectedRoot + " will be formatted as Btrfs.")
            color: Theme.warning
            font.family: Theme.fontSans
            font.pixelSize: Theme.sizeSm
            wrapMode: Text.WordWrap
        }
    }

    InstallProgressView {
        Layout.fillWidth: true
        Layout.fillHeight: true
        visible: root.setup.installState !== "review"
        setup: root.setup
    }
}
