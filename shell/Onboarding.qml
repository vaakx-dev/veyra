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

        Steps.OnboardingState {
            id: wizard
        }

        Steps.OnboardingRunner {
            id: runner
            setupData: wizard
        }

        function focusStep(step) {
            if (step === 3) {
                stepAccount.focusPrimary()
            } else {
                rootScope.forceActiveFocus()
            }
        }

        function setStep(step) {
            wizard.currentStep = step
            if (wizard.currentStep === 1 && wizard.wifiNetworks.length === 0 && !wizard.wifiScanning) {
                runner.scanWifi()
            }
            Qt.callLater(function() { focusStep(wizard.currentStep) })
        }

        function goNext() {
            if (wizard.installState !== "review") return
            if (wizard.currentStep === 5) {
                runner.startInstall()
                return
            }
            if (!wizard.canProceedFromStep(wizard.currentStep)) return
            setStep(wizard.currentStep + 1)
        }

        function goBack() {
            if (wizard.installState === "error") {
                wizard.installState = "review"
                wizard.installError = ""
                wizard.showLogs = false
                Qt.callLater(function() { focusStep(wizard.currentStep) })
                return
            }
            if (wizard.installState !== "review") return
            if (wizard.currentStep > 0) setStep(wizard.currentStep - 1)
        }

        Component.onCompleted: {
            runner.runProbe()
        }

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
                        stepNames: wizard.stepNames
                        currentStep: wizard.currentStep
                        installState: wizard.installState
                        onStepSelected: function(step) { win.setStep(step) }
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true

                        Steps.WelcomeStep {
                            visible: wizard.currentStep === 0
                            cpuSummary: wizard.cpuSummary
                            gpuSummary: wizard.gpuSummary
                            firmwareSummary: wizard.firmwareSummary
                            formFactorSummary: wizard.formFactorSummary
                            probeError: wizard.probeError
                            onBeginClicked: win.goNext()
                        }

                        Steps.NetworkStep {
                            visible: wizard.currentStep === 1
                            networkOnline: wizard.networkOnline
                            networkType: wizard.networkType
                            networkSsid: wizard.networkSsid
                            wifiScanning: wizard.wifiScanning
                            wifiConnecting: wizard.wifiConnecting
                            wifiStatusMessage: wizard.wifiStatusMessage
                            wifiStatusError: wizard.wifiStatusError
                            wifiNetworks: wizard.wifiNetworks
                            selectedSsid: wizard.selectedSsid
                            wifiPassword: wizard.wifiPassword
                            onRefreshRequested: runner.scanWifi()
                            onSsidSelected: function(ssid) { wizard.selectedSsid = ssid }
                            onWifiPasswordEdited: function(pw) { wizard.wifiPassword = pw }
                            onConnectRequested: function(ssid, pw) { runner.connectWifi(ssid, pw) }
                        }

                        Steps.DiskStep {
                            visible: wizard.currentStep === 2
                            diskMode: wizard.diskMode
                            disks: wizard.disks
                            partitions: wizard.partitions
                            selectedDisk: wizard.selectedDisk
                            selectedEfi: wizard.selectedEfi
                            selectedRoot: wizard.selectedRoot
                            onDiskModeSelected: function(mode) { wizard.diskMode = mode }
                            onDiskSelected: function(path) { wizard.selectedDisk = path }
                            onEfiSelected: function(path) { wizard.selectedEfi = path }
                            onRootSelected: function(path) { wizard.selectedRoot = path }
                        }

                        Steps.AccountStep {
                            id: stepAccount
                            visible: wizard.currentStep === 3
                            hostnameValue: wizard.hostnameValue
                            usernameValue: wizard.usernameValue
                            passwordValue: wizard.passwordValue
                            confirmPasswordValue: wizard.confirmPasswordValue
                            timezoneValue: wizard.timezoneValue
                            timezoneFilter: wizard.timezoneFilter
                            filteredTimezones: wizard.filteredTimezones()
                            keymapValue: wizard.keymapValue
                            keymaps: wizard.keymaps
                            hostnameInvalid: wizard.hostnameInvalid()
                            usernameInvalid: wizard.usernameInvalid()
                            passwordMismatch: wizard.passwordMismatch()
                            canProceed: wizard.canProceedFromStep(3)
                            onHostnameEdited: function(v) { wizard.hostnameValue = v }
                            onUsernameEdited: function(v) { wizard.usernameValue = v }
                            onPasswordEdited: function(v) { wizard.passwordValue = v }
                            onConfirmPasswordEdited: function(v) { wizard.confirmPasswordValue = v }
                            onTimezoneFilterEdited: function(v) { wizard.timezoneFilter = v }
                            onTimezoneSelected: function(v) { wizard.timezoneValue = v }
                            onTopTimezoneRequested: wizard.selectTopTimezone()
                            onKeymapSelected: function(v) { wizard.keymapValue = v }
                            onSubmitRequested: win.goNext()
                        }

                        Steps.AppsStep {
                            visible: wizard.currentStep === 4
                            appCatalog: wizard.appCatalog
                            selectedApps: wizard.selectedApps
                            onToggleAppRequested: function(id) { wizard.toggleApp(id) }
                        }

                        Steps.InstallStep {
                            visible: wizard.currentStep === 5
                            installState: wizard.installState
                            installPercent: wizard.installPercent
                            installError: wizard.installError
                            installSteps: wizard.installSteps
                            installWarnings: wizard.installWarnings
                            installLogs: wizard.installLogs
                            showLogs: wizard.showLogs
                            diskMode: wizard.diskMode
                            selectedDisk: wizard.selectedDisk
                            selectedEfi: wizard.selectedEfi
                            selectedRoot: wizard.selectedRoot
                            usernameValue: wizard.usernameValue
                            hostnameValue: wizard.hostnameValue
                            timezoneValue: wizard.timezoneValue
                            keymapValue: wizard.keymapValue
                            selectedApps: wizard.selectedApps
                            onToggleLogsRequested: wizard.showLogs = !wizard.showLogs
                        }
                    }

                    Steps.OnboardingFooter {
                        currentStep: wizard.currentStep
                        installState: wizard.installState
                        networkOnline: wizard.networkOnline
                        canProceedCurrent: wizard.canProceedFromStep(wizard.currentStep)
                        canStartInstall: wizard.canProceedFromStep(2) && wizard.canProceedFromStep(3)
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
