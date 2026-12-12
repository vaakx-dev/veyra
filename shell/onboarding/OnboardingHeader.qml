import QtQuick
import QtQuick.Layouts
import "../config"

Rectangle {
    id: header

    required property var stepNames
    required property int currentStep
    required property string installState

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
                model: header.stepNames

                delegate: Item {
                    required property int index
                    required property string modelData

                    implicitWidth: stepLabel.implicitWidth
                    implicitHeight: 28
                    Layout.preferredWidth: stepLabel.implicitWidth
                    Layout.preferredHeight: 28

                    Text {
                        id: stepLabel
                        anchors.centerIn: parent
                        text: modelData
                        color: index === header.currentStep
                            ? Theme.fg
                            : (index < header.currentStep ? Theme.fgMuted : Theme.fgSubtle)
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.sizeSm
                        font.weight: index === header.currentStep ? Font.Medium : Font.Normal
                    }

                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: 1
                        color: Theme.fg
                        visible: index === header.currentStep
                    }

                    MouseArea {
                        anchors.fill: parent
                        enabled: header.installState === "review" && index < header.currentStep
                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: header.stepSelected(index)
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
