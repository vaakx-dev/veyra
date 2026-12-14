pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "../config"
import "../ui" as Ui

ColumnLayout {
    id: progress

    required property OnboardingState setup

    spacing: 6

    RowLayout {
        Layout.fillWidth: true

        Text {
            text: progress.setup.installState === "done"
                ? "Installation complete"
                : (progress.setup.installState === "error" ? "Installation failed" : "Installing Veyra...")
            color: progress.setup.installState === "error" ? Theme.danger : Theme.fg
            font.family: Theme.fontSans
            font.pixelSize: Theme.sizeLg
            font.weight: Font.Medium
        }

        Item { Layout.fillWidth: true }

        Text {
            text: progress.setup.installPercent + "%"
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
            width: parent.width * (progress.setup.installPercent / 100.0)
            radius: 2
            color: progress.setup.installState === "error" ? Theme.danger : Theme.fg

            Behavior on width { NumberAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 2

        Repeater {
            model: progress.setup.installSteps

            delegate: Ui.StepRow {
                required property var modelData
                label: modelData.label
                status: modelData.status
            }
        }
    }

    Text {
        visible: progress.setup.installWarnings.length > 0
        Layout.fillWidth: true
        text: "Warnings: " + progress.setup.installWarnings.join(" · ")
        color: Theme.warning
        font.family: Theme.fontSans
        font.pixelSize: Theme.sizeXs
        maximumLineCount: 1
        elide: Text.ElideRight
    }

    Rectangle {
        visible: progress.setup.installError.length > 0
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
            text: progress.setup.installError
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
            text: progress.setup.showLogs ? "Hide logs" : "Show logs"
            implicitHeight: 24
            Layout.preferredHeight: 24
            onClicked: progress.setup.showLogs = !progress.setup.showLogs
        }

        Item { Layout.fillWidth: true }
    }

    Rectangle {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: 100
        visible: progress.setup.showLogs
        radius: Theme.radiusControl
        color: "transparent"
        border.color: Theme.hairline
        border.width: Theme.borderWidth
        clip: true

        ListView {
            id: logList
            anchors.fill: parent
            anchors.margins: 8
            model: progress.setup.installLogs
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
        visible: !progress.setup.showLogs
    }
}
