pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "../config"

Rectangle {
    id: header

    required property OnboardingState setup

    signal stepSelected(int step)

    Layout.fillWidth: true
    Layout.preferredHeight: 48
    implicitHeight: 48
    color: "transparent"

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 24
        anchors.rightMargin: 24
        spacing: 12

        Text {
            text: "Veyra"
            color: Theme.fg
            font.family: Theme.fontSans
            font.pixelSize: Theme.sizeLg
            font.weight: Font.Medium
        }

        Item { Layout.fillWidth: true }

        RowLayout {
            spacing: 14

            Repeater {
                model: header.setup.stepNames

                delegate: Item {
                    id: stepItem
                    required property int index
                    required property string modelData
                    readonly property bool isCurrent: stepItem.index === header.setup.currentStep
                    readonly property bool isPast: stepItem.index < header.setup.currentStep

                    implicitWidth: stepLabel.implicitWidth
                    implicitHeight: 28
                    Layout.preferredWidth: stepLabel.implicitWidth
                    Layout.preferredHeight: 28

                    Text {
                        id: stepLabel
                        anchors.centerIn: parent
                        text: stepItem.modelData
                        color: stepItem.isCurrent ? Theme.fg : (stepItem.isPast ? Theme.fgMuted : Theme.fgSubtle)
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.sizeSm
                        font.weight: stepItem.isCurrent ? Font.Medium : Font.Normal
                    }

                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: 1
                        color: Theme.fg
                        visible: stepItem.isCurrent
                    }

                    MouseArea {
                        anchors.fill: parent
                        enabled: header.setup.installState === "review" && stepItem.isPast
                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: header.stepSelected(stepItem.index)
                    }
                }
            }
        }
    }

    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 1
        color: Theme.hairline
    }
}
