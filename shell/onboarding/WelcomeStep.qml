import QtQuick
import QtQuick.Layouts
import "../config"
import "../ui" as Ui

Item {
    id: root

    property string cpuSummary: "Detecting..."
    property string gpuSummary: "Detecting..."
    property string firmwareSummary: "UEFI"
    property string formFactorSummary: "Desktop"
    property string probeError: ""

    signal beginClicked()

    anchors.fill: parent
    anchors.margins: 28

    ColumnLayout {
        anchors.centerIn: parent
        width: Math.min(540, parent.width)
        spacing: 20

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8

            Text {
                text: "Veyra"
                color: Theme.fg
                font.family: Theme.fontSans
                font.pixelSize: 28
                font.weight: Font.Medium
            }

            Text {
                Layout.fillWidth: true
                text: "Minimal Arch Linux workstation with Niri, Btrfs snapshots, and Limine."
                color: Theme.fgMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.fontSize
                wrapMode: Text.WordWrap
            }
        }

        Flow {
            Layout.fillWidth: true
            spacing: 8

            Repeater {
                model: [
                    { key: "CPU", val: root.cpuSummary },
                    { key: "GPU", val: root.gpuSummary },
                    { key: "BOOT", val: root.firmwareSummary },
                    { key: "TYPE", val: root.formFactorSummary }
                ]

                delegate: Ui.Badge {
                    required property var modelData
                    label: modelData.key
                    text: modelData.val
                    mono: false
                    badgeHeight: 28
                    horizontalPad: 18
                    textColor: Theme.fg
                }
            }
        }

        Text {
            Layout.fillWidth: true
            Layout.preferredHeight: 16
            opacity: root.probeError.length > 0 ? 1.0 : 0.0
            text: root.probeError
            color: Theme.fgMuted
            font.family: Theme.fontSans
            font.pixelSize: Theme.sizeXs
            elide: Text.ElideRight
        }

        Item {
            Layout.preferredHeight: 4
            implicitHeight: 4
        }

        Ui.Button {
            variant: "primary"
            text: "Begin setup"
            tabFocus: root.visible
            implicitWidth: 160
            implicitHeight: 36
            Layout.preferredWidth: 160
            Layout.preferredHeight: 36
            onClicked: root.beginClicked()
        }
    }
}
