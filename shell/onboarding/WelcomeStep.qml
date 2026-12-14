pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "../config"
import "../ui" as Ui

Item {
    id: root

    required property OnboardingState setup

    signal beginClicked()

    anchors.fill: parent
    anchors.margins: 28

    ColumnLayout {
        anchors.centerIn: parent
        width: Math.min(460, parent.width)
        spacing: 12

        RowLayout {
            spacing: 12
            Image {
                source: Theme.mode === "light" ? "../brand/split.svg" : "../brand/split-light.svg"
                sourceSize: Qt.size(32, 32)
            }
            Text {
                text: "Welcome to Veyra"
                color: Theme.fg
                font.family: Theme.fontSans
                font.pixelSize: 26
                font.weight: Font.DemiBold
            }
        }

        Text {
            text: "Check your hardware, then set up your workstation."
            color: Theme.fgMuted
            font.family: Theme.fontSans
            font.pixelSize: Theme.fontSize
            wrapMode: Text.Wrap
            Layout.fillWidth: true
            Layout.bottomMargin: 6
        }

        Repeater {
            model: [
                ["Processor", root.setup.cpuSummary],
                ["Graphics", root.setup.gpuSummary],
                ["Firmware", root.setup.firmwareSummary],
                ["Device", root.setup.formFactorSummary]
            ]

            delegate: RowLayout {
                id: specRow
                required property var modelData
                Layout.fillWidth: true

                Text {
                    text: specRow.modelData[0]
                    color: Theme.fgMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.sizeSm
                    Layout.preferredWidth: 100
                }

                Text {
                    text: specRow.modelData[1]
                    color: Theme.fg
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.sizeSm
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }
        }

        Text {
            visible: text.length > 0
            text: root.setup.probeError
            color: Theme.warning
            font.family: Theme.fontSans
            font.pixelSize: Theme.sizeSm
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }

        Ui.Button {
            Layout.topMargin: 8
            variant: "primary"
            text: "Begin setup"
            tabFocus: root.visible
            onClicked: root.beginClicked()
        }
    }
}
