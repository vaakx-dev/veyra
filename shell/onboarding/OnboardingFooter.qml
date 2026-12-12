import QtQuick
import QtQuick.Layouts
import Quickshell
import "../config"
import "../ui" as Ui

Rectangle {
    id: footer

    required property int currentStep
    required property string installState
    required property bool networkOnline
    required property bool canProceedCurrent
    required property bool canStartInstall

    signal backClicked()
    signal nextClicked()
    signal installClicked()

    Layout.fillWidth: true
    Layout.preferredHeight: 56
    implicitHeight: 56
    color: "transparent"
    visible: footer.currentStep > 0

    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: 1
        color: Theme.hairline
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 24
        anchors.rightMargin: 24
        spacing: 10

        Ui.Button {
            visible: footer.installState === "review" || footer.installState === "error"
            variant: "secondary"
            text: "Back"
            Layout.preferredWidth: 76
            onClicked: footer.backClicked()
        }

        Item { Layout.fillWidth: true }

        Ui.Button {
            visible: footer.currentStep === 1 && !footer.networkOnline && footer.installState === "review"
            variant: "subtle"
            text: "Skip"
            Layout.preferredWidth: 76
            onClicked: footer.nextClicked()
        }

        Ui.Button {
            visible: footer.currentStep > 0 && footer.currentStep < 5 && footer.installState === "review"
            variant: (footer.currentStep !== 1 || footer.networkOnline) ? "primary" : "subtle"
            text: "Continue"
            enabled: footer.canProceedCurrent
            Layout.preferredWidth: 108
            onClicked: footer.nextClicked()
        }

        Ui.Button {
            visible: footer.currentStep === 5 && footer.installState === "review"
            variant: "primary"
            text: "Install Veyra"
            enabled: footer.canStartInstall
            Layout.preferredWidth: 132
            onClicked: footer.installClicked()
        }

        Ui.Button {
            visible: footer.installState === "error"
            variant: "secondary"
            text: "Open terminal"
            Layout.preferredWidth: 112
            onClicked: Quickshell.execDetached(["ghostty"])
        }

        Ui.Button {
            visible: footer.installState === "error"
            variant: "primary"
            text: "Retry"
            Layout.preferredWidth: 88
            onClicked: footer.installClicked()
        }

        Ui.Button {
            visible: footer.installState === "done"
            variant: "primary"
            text: "Reboot now"
            Layout.preferredWidth: 120
            onClicked: Quickshell.execDetached(["systemctl", "reboot"])
        }
    }
}
