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
            id: state
        }

        Steps.OnboardingRunner {
            id: runner
            state: state
        }

        function focusStep(step) {
            if (step === 3) {
                stepAccount.focusPrimary()
            } else {
                rootScope.forceActiveFocus()
            }
        }

        function setStep(step) {
            state.currentStep = step
            if (state.currentStep === 1 && state.wifiNetworks.length === 0 && !state.wifiScanning) {
                runner.scanWifi()
            }
            Qt.callLater(function() { focusStep(state.currentStep) })
        }

        function goNext() {
            if (state.installState !== "review") return
            if (state.currentStep === 5) {
                runner.startInstall()
                return
            }
            if (!state.canProceedFromStep(state.currentStep)) return
            setStep(state.currentStep + 1)
        }

        function goBack() {
            if (state.installState === "error") {
                state.installState = "review"
                state.installError = ""
                state.showLogs = false
                Qt.callLater(function() { focusStep(state.currentStep) })
                return
            }
            if (state.installState !== "review") return
            if (state.currentStep > 0) setStep(state.currentStep - 1)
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
                    if (state.installState === "error" || (state.installState === "review" && state.currentStep > 0)) {
                        win.goBack()
                        event.accepted = true
                    }
                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    if (state.installState === "review" && state.currentStep !== 5 && state.canProceedFromStep(state.currentStep)) {
                        win.goNext()
                        event.accepted = true
                    }
                }
            }

            Rectangle {
                id: card
                anchors.centerIn: parent
                width: Math.min(760, parent.width - 48)
                height: Math.min(540, parent.height - 96)
                radius: Theme.radius
                color: Theme.surface
                border.color: Theme.border
                border.width: Theme.borderWidth
                clip: true

                ColumnLayout {
                    anchors.fill: parent
                    spacing: 0

                    Steps.OnboardingHeader {
                        stepNames: state.stepNames
                        currentStep: state.currentStep
                        installState: state.installState
                        onStepSelected: function(step) { win.setStep(step) }
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true

                        Steps.WelcomeStep {
                            visible: state.currentStep === 0
                            cpuSummary: state.cpuSummary
                            gpuSummary: state.gpuSummary
                            firmwareSummary: state.firmwareSummary
                            formFactorSummary: state.formFactorSummary
                            probeError: state.probeError
                            onBeginClicked: win.goNext()
                        }

                        Steps.NetworkStep {
                            visible: state.currentStep === 1
                            networkOnline: state.networkOnline
                            networkType: state.networkType
                            networkSsid: state.networkSsid
                            wifiScanning: state.wifiScanning
                            wifiConnecting: state.wifiConnecting
                            wifiStatusMessage: state.wifiStatusMessage
                            wifiStatusError: state.wifiStatusError
                            wifiNetworks: state.wifiNetworks
                            selectedSsid: state.selectedSsid
                            wifiPassword: state.wifiPassword
                            onRefreshRequested: runner.scanWifi()
                            onSsidSelected: function(ssid) { state.selectedSsid = ssid }
                            onWifiPasswordEdited: function(pw) { state.wifiPassword = pw }
                            onConnectRequested: function(ssid, pw) { runner.connectWifi(ssid, pw) }
                        }

                        Steps.DiskStep {
                            visible: state.currentStep === 2
                            diskMode: state.diskMode
                            disks: state.disks
                            partitions: state.partitions
                            selectedDisk: state.selectedDisk
                            selectedEfi: state.selectedEfi
                            selectedRoot: state.selectedRoot
                            onDiskModeSelected: function(mode) { state.diskMode = mode }
                            onDiskSelected: function(path) { state.selectedDisk = path }
                            onEfiSelected: function(path) { state.selectedEfi = path }
                            onRootSelected: function(path) { state.selectedRoot = path }
                        }

                        Steps.AccountStep {
                            id: stepAccount
                            visible: state.currentStep === 3
                            hostnameValue: state.hostnameValue
                            usernameValue: state.usernameValue
                            passwordValue: state.passwordValue
                            confirmPasswordValue: state.confirmPasswordValue
                            timezoneValue: state.timezoneValue
                            timezoneFilter: state.timezoneFilter
                            filteredTimezones: state.filteredTimezones()
                            keymapValue: state.keymapValue
                            keymaps: state.keymaps
                            hostnameInvalid: state.hostnameInvalid()
                            usernameInvalid: state.usernameInvalid()
                            passwordMismatch: state.passwordMismatch()
                            canProceed: state.canProceedFromStep(3)
                            onHostnameEdited: function(v) { state.hostnameValue = v }
                            onUsernameEdited: function(v) { state.usernameValue = v }
                            onPasswordEdited: function(v) { state.passwordValue = v }
                            onConfirmPasswordEdited: function(v) { state.confirmPasswordValue = v }
                            onTimezoneFilterEdited: function(v) { state.timezoneFilter = v }
                            onTimezoneSelected: function(v) { state.timezoneValue = v }
                            onTopTimezoneRequested: state.selectTopTimezone()
                            onKeymapSelected: function(v) { state.keymapValue = v }
                            onSubmitRequested: win.goNext()
                        }

                        Steps.AppsStep {
                            visible: state.currentStep === 4
                            appCatalog: state.appCatalog
                            selectedApps: state.selectedApps
                            onToggleAppRequested: function(id) { state.toggleApp(id) }
                        }

                        Steps.InstallStep {
                            visible: state.currentStep === 5
                            installState: state.installState
                            installPercent: state.installPercent
                            installError: state.installError
                            installSteps: state.installSteps
                            installWarnings: state.installWarnings
                            installLogs: state.installLogs
                            showLogs: state.showLogs
                            diskMode: state.diskMode
                            selectedDisk: state.selectedDisk
                            selectedEfi: state.selectedEfi
                            selectedRoot: state.selectedRoot
                            usernameValue: state.usernameValue
                            hostnameValue: state.hostnameValue
                            timezoneValue: state.timezoneValue
                            keymapValue: state.keymapValue
                            selectedApps: state.selectedApps
                            onToggleLogsRequested: state.showLogs = !state.showLogs
                        }
                    }

                    Steps.OnboardingFooter {
                        currentStep: state.currentStep
                        installState: state.installState
                        networkOnline: state.networkOnline
                        canProceedCurrent: state.canProceedFromStep(state.currentStep)
                        canStartInstall: state.canProceedFromStep(2) && state.canProceedFromStep(3)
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
