pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "./config"
import "./ui" as Ui
import "./onboarding" as Steps

ShellRoot {
    id: onboardingRoot

    PanelWindow {
        id: win

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }
        color: Theme.bg
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

        Steps.OnboardingState { id: wizard }

        Steps.OnboardingRunner {
            id: runner
            setupData: wizard
        }

        function focusStep(step) {
            if (step === 3) stepAccount.focusPrimary()
            else rootScope.forceActiveFocus()
        }

        function setStep(step) {
            wizard.currentStep = step
            if (wizard.currentStep === 1 && wizard.wifiNetworks.length === 0 && !wizard.wifiScanning) {
                runner.scanWifi()
            }
            Qt.callLater(function() { win.focusStep(wizard.currentStep) })
        }

        function goNext() {
            if (wizard.installState !== "review") return
            if (wizard.currentStep === 5) {
                runner.startInstall()
                return
            }
            if (!wizard.canProceedFromStep(wizard.currentStep)) return
            win.setStep(wizard.currentStep + 1)
        }

        function goBack() {
            if (wizard.installState === "error") {
                wizard.installState = "review"
                wizard.installError = ""
                wizard.showLogs = false
                Qt.callLater(function() { win.focusStep(wizard.currentStep) })
                return
            }
            if (wizard.installState !== "review") return
            if (wizard.currentStep > 0) win.setStep(wizard.currentStep - 1)
        }

        Component.onCompleted: runner.runProbe()

        FocusScope {
            id: rootScope
            anchors.fill: parent
            focus: true

            Keys.onPressed: function(event) {
                if (event.key === Qt.Key_Escape) {
                    if (wizard.installState === "error" || (wizard.installState === "review" && wizard.currentStep > 0)) {
                        win.goBack()
                        event.accepted = true
                    }
                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    if (wizard.installState === "review" && wizard.currentStep !== 5 && wizard.canProceedFromStep(wizard.currentStep)) {
                        win.goNext()
                        event.accepted = true
                    }
                }
            }

            Rectangle {
                id: card
                anchors.centerIn: parent
                width: Math.min(760, parent.width - 48)
                height: Math.min(wizard.currentStep === 0 ? 410 : 540, parent.height - 96)
                radius: Theme.radius
                color: Theme.surface
                border.color: Theme.hairline
                border.width: Theme.borderWidth
                clip: true

                ColumnLayout {
                    anchors.fill: parent
                    spacing: 0

                    Steps.OnboardingHeader {
                        setup: wizard
                        onStepSelected: function(step) { win.setStep(step) }
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true

                        Steps.WelcomeStep {
                            visible: wizard.currentStep === 0
                            setup: wizard
                            onBeginClicked: win.goNext()
                        }

                        Steps.NetworkStep {
                            visible: wizard.currentStep === 1
                            setup: wizard
                            onRefreshRequested: runner.scanWifi()
                            onConnectRequested: function(ssid, pw) { runner.connectWifi(ssid, pw) }
                        }

                        Steps.DiskStep {
                            visible: wizard.currentStep === 2
                            setup: wizard
                        }

                        Steps.AccountStep {
                            id: stepAccount
                            visible: wizard.currentStep === 3
                            setup: wizard
                            onSubmitRequested: win.goNext()
                        }

                        Steps.AppsStep {
                            visible: wizard.currentStep === 4
                            setup: wizard
                        }

                        Steps.InstallStep {
                            visible: wizard.currentStep === 5
                            setup: wizard
                        }
                    }

                    Steps.OnboardingFooter {
                        setup: wizard
                        onBackClicked: win.goBack()
                        onNextClicked: win.goNext()
                        onInstallClicked: runner.startInstall()
                    }
                }
            }

            RowLayout {
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                anchors.margins: 16
                spacing: 4

                Repeater {
                    model: [
                        { id: "terminal", label: "Terminal" },
                        { id: "tui", label: "TUI" },
                        { id: "reboot", label: "Reboot" },
                        { id: "poweroff", label: "Power off" }
                    ]

                    delegate: Ui.Button {
                        required property var modelData
                        variant: "ghost"
                        compact: true
                        text: modelData.label
                        onClicked: {
                            if (modelData.id === "terminal") Quickshell.execDetached(["ghostty"])
                            else if (modelData.id === "tui") runner.launchTuiFallback()
                            else if (modelData.id === "reboot") Quickshell.execDetached(["systemctl", "reboot"])
                            else if (modelData.id === "poweroff") Quickshell.execDetached(["systemctl", "poweroff"])
                        }
                    }
                }
            }
        }
    }
}
