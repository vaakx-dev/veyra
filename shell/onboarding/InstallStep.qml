import QtQuick
import QtQuick.Layouts
import "../config"
import "../ui" as Ui

ColumnLayout {
    id: root

    property string installState: "review"
    property int installPercent: 0
    property string installError: ""
    property var installSteps: []
    property var installWarnings: []
    property var installLogs: []
    property bool showLogs: false

    property string diskMode: "full-disk"
    property string selectedDisk: ""
    property string selectedEfi: ""
    property string selectedRoot: ""
    property string usernameValue: ""
    property string hostnameValue: ""
    property string timezoneValue: "UTC"
    property string keymapValue: "us"
    property var selectedApps: []

    signal toggleLogsRequested()

    anchors.fill: parent
    anchors.margins: 20
    spacing: 12

    ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 14
        visible: root.installState === "review"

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
                        { k: "Mode", v: root.diskMode === "full-disk" ? "Full disk (erase & format)" : "Dual-boot (preserve EFI)" },
                        { k: "Target", v: root.diskMode === "full-disk" ? root.selectedDisk : ("EFI " + root.selectedEfi + " · Root " + root.selectedRoot) },
                        { k: "Layout", v: "Btrfs (@, @home, @snapshots) · Snapper · Limine" },
                        { k: "Account", v: root.usernameValue.trim() + "@" + root.hostnameValue.trim() },
                        { k: "Region", v: root.timezoneValue + " · keymap " + root.keymapValue },
                        { k: "Opt-in apps", v: root.selectedApps.length > 0 ? root.selectedApps.join(", ") : "None" }
                    ]

                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 12

                        Text {
                            Layout.preferredWidth: 96
                            text: modelData.k
                            color: Theme.fgSubtle
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.sizeSm
                        }

                        Text {
                            Layout.fillWidth: true
                            text: modelData.v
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
            text: root.diskMode === "full-disk"
                ? ("Warning: all data on " + root.selectedDisk + " will be permanently erased.")
                : ("Warning: " + root.selectedRoot + " will be formatted as Btrfs.")
            color: Theme.warning
            font.family: Theme.fontSans
            font.pixelSize: Theme.sizeSm
            wrapMode: Text.WordWrap
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 6
        visible: root.installState !== "review"

        RowLayout {
            Layout.fillWidth: true

            Text {
                text: root.installState === "done"
                    ? "Installation complete"
                    : (root.installState === "error" ? "Installation failed" : "Installing Veyra...")
                color: root.installState === "error" ? Theme.danger : Theme.fg
                font.family: Theme.fontSans
                font.pixelSize: Theme.sizeLg
                font.weight: Font.Medium
            }

            Item { Layout.fillWidth: true }

            Text {
                text: root.installPercent + "%"
                color: Theme.fgMuted
                font.family: Theme.fontMono
                font.pixelSize: Theme.sizeSm
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 4
            Layout.preferredHeight: 4
            radius: 2
            color: Theme.surfaceAlt
            clip: true

            Rectangle {
                height: parent.height
                width: parent.width * (root.installPercent / 100.0)
                radius: 2
                color: root.installState === "error" ? Theme.danger : Theme.fg

                Behavior on width { NumberAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            Repeater {
                model: root.installSteps

                delegate: Ui.StepRow {
                    required property var modelData
                    label: modelData.label
                    status: modelData.status
                }
            }
        }

        Text {
            visible: root.installWarnings.length > 0
            Layout.fillWidth: true
            text: "Warnings: " + root.installWarnings.join(" · ")
            color: Theme.warning
            font.family: Theme.fontSans
            font.pixelSize: Theme.sizeXs
            maximumLineCount: 1
            elide: Text.ElideRight
        }

        Rectangle {
            visible: root.installError.length > 0
            Layout.fillWidth: true
            Layout.maximumHeight: 64
            Layout.preferredHeight: Math.min(64, installErrorText.implicitHeight + 14)
            implicitHeight: Math.min(64, installErrorText.implicitHeight + 14)
            radius: Theme.radiusInner
            color: "transparent"
            border.color: Theme.danger
            border.width: Theme.borderWidth
            clip: true

            Text {
                id: installErrorText
                anchors.fill: parent
                anchors.margins: 7
                text: root.installError
                color: Theme.danger
                font.family: Theme.fontMono
                font.pixelSize: Theme.sizeXs
                wrapMode: Text.Wrap
                maximumLineCount: 3
                elide: Text.ElideRight
            }
        }

        RowLayout {
            Layout.fillWidth: true

            Ui.Button {
                variant: "secondary"
                compact: true
                mono: true
                cornerRadius: Theme.radiusInner
                text: root.showLogs ? "Hide logs" : "Show logs"
                implicitHeight: 24
                Layout.preferredHeight: 24
                onClicked: root.toggleLogsRequested()
            }

            Item { Layout.fillWidth: true }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 100
            visible: root.showLogs
            radius: Theme.radiusControl
            color: "transparent"
            border.color: Theme.hairline
            border.width: Theme.borderWidth
            clip: true

            ListView {
                id: logList
                anchors.fill: parent
                anchors.margins: 8
                model: root.installLogs
                clip: true
                onCountChanged: positionViewAtEnd()

                delegate: Text {
                    required property string modelData
                    width: logList.width
                    text: modelData
                    color: Theme.fgMuted
                    font.family: Theme.fontMono
                    font.pixelSize: 11
                    wrapMode: Text.WrapAnywhere
                }
            }
        }

        Item {
            Layout.fillHeight: true
            visible: !root.showLogs
        }
    }
}
