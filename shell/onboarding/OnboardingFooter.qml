pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import "../config"
import "../ui" as Ui

Rectangle {
    id: footer

    required property OnboardingState setup

    signal backClicked()
    signal nextClicked()
    signal installClicked()

    Layout.fillWidth: true
    Layout.preferredHeight: 56
    implicitHeight: 56
    color: "transparent"
    visible: footer.setup.currentStep > 0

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
            visible: footer.setup.installState === "review" || footer.setup.installState === "error"
            variant: "secondary"
            text: "Back"
            Layout.preferredWidth: 76
            onClicked: footer.backClicked()
        }

        Item { Layout.fillWidth: true }

        Ui.Button {
            visible: footer.setup.currentStep === 1 && !footer.setup.networkOnline && footer.setup.installState === "review"
            variant: "subtle"
            text: "Skip"
            Layout.preferredWidth: 76
            onClicked: footer.nextClicked()
        }

        Ui.Button {
            visible: footer.setup.currentStep > 0 && footer.setup.currentStep < 5 && footer.setup.installState === "review"
            variant: (footer.setup.currentStep !== 1 || footer.setup.networkOnline) ? "primary" : "subtle"
            text: "Continue"
            enabled: footer.setup.canProceedFromStep(footer.setup.currentStep)
            Layout.preferredWidth: 108
            onClicked: footer.nextClicked()
        }

        Ui.Button {
            visible: footer.setup.currentStep === 5 && footer.setup.installState === "review"
            variant: "primary"
            text: "Install Veyra"
            enabled: footer.setup.canProceedFromStep(2) && footer.setup.canProceedFromStep(3)
            Layout.preferredWidth: 132
            onClicked: footer.installClicked()
        }

        Ui.Button {
            visible: footer.setup.installState === "error"
            variant: "secondary"
            text: "Open terminal"
            Layout.preferredWidth: 112
            onClicked: Quickshell.execDetached(["ghostty"])
        }

        Ui.Button {
            visible: footer.setup.installState === "error"
            variant: "primary"
            text: "Retry"
            Layout.preferredWidth: 88
            onClicked: footer.installClicked()
        }

        Ui.Button {
            visible: footer.setup.installState === "done"
            variant: "primary"
            text: "Reboot now"
            Layout.preferredWidth: 120
            onClicked: Quickshell.execDetached(["systemctl", "reboot"])
        }
    }
}
