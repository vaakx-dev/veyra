import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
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
                scanWifi()
            }
            Qt.callLater(function() { focusStep(state.currentStep) })
        }

        function goNext() {
            if (state.installState !== "review") return
            if (state.currentStep === 5) {
                startInstall()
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

        function scanWifi() {
            if (state.wifiScanning) return
            state.wifiScanning = true
            state.wifiStatusError = false
            state.wifiStatusMessage = ""
            wifiScanProc.running = true
        }

        function connectWifi(ssid, password) {
            if (state.wifiConnecting || !ssid) return
            state.wifiConnecting = true
            state.wifiStatusError = false
            state.wifiStatusMessage = "Connecting to " + ssid + "..."
            const args = ["veyra-install", "--wifi-connect", ssid]
            if (password && password.length > 0) args.push("--wifi-password", password)
            wifiConnectProc.command = args
            wifiConnectProc.running = true
        }

        function startInstall() {
            if (state.installState === "running") return
            state.beginInstallState()
            const jsonText = JSON.stringify(state.buildConfigPayload(), null, 2)
            writeConfigProc.command = [
                "python3",
                "-c",
                "import pathlib, sys; pathlib.Path('/tmp/veyra-install-config.json').write_text(sys.argv[1], encoding='utf-8')",
                jsonText
            ]
            writeConfigProc.running = true
        }

        function launchTuiFallback() {
            tuiFallbackProc.running = true
        }

        Component.onCompleted: {
            probeProc.running = true
        }

        Process {
            id: probeProc
            command: ["veyra-install", "--probe-json"]
            stdout: StdioCollector {
                onStreamFinished: {
                    state.probing = false
                    try {
                        state.applyProbeData(JSON.parse(text))
                        state.probeError = ""
                    } catch (e) {
                        state.probeError = "Hardware probe unavailable."
                    }
                }
            }
            onExited: function(code) {
                if (code !== 0) state.probing = false
            }
        }

        Process {
            id: wifiScanProc
            command: ["veyra-install", "--wifi-scan"]
            stdout: StdioCollector {
                onStreamFinished: {
                    state.wifiScanning = false
                    try {
                        const parsed = JSON.parse(text)
                        state.wifiNetworks = Array.isArray(parsed)
                            ? parsed
                            : (Array.isArray(parsed.networks) ? parsed.networks : [])
                        if (parsed && parsed.online !== undefined) state.networkOnline = !!parsed.online
                    } catch (e) {
                        state.wifiNetworks = []
                    }
                }
            }
            onExited: function(code) {
                state.wifiScanning = false
                if (code !== 0 && state.wifiNetworks.length === 0) {
                    state.wifiStatusError = true
                    state.wifiStatusMessage = "No Wi-Fi adapter or scan failed."
                }
            }
        }

        Process {
            id: wifiConnectProc
            stdout: StdioCollector {
                onStreamFinished: {
                    try {
                        const parsed = JSON.parse(text)
                        if (parsed && parsed.ok === false) {
                            state.wifiStatusError = true
                            state.wifiStatusMessage = String(parsed.error || parsed.message || "Connection failed.")
                        }
                    } catch (e) {}
                }
            }
            onExited: function(code) {
                state.wifiConnecting = false
                if (code === 0 && !state.wifiStatusError) {
                    state.networkOnline = true
                    state.networkType = "wifi"
                    state.networkSsid = state.selectedSsid
                    state.wifiStatusError = false
                    state.wifiStatusMessage = "Connected to " + state.selectedSsid
                    state.wifiPassword = ""
                    state.selectedSsid = ""
                    probeProc.running = true
                } else {
                    state.wifiStatusError = true
                    if (state.wifiStatusMessage.length === 0) state.wifiStatusMessage = "Failed to connect. Check password."
                }
            }
        }

        Process {
            id: writeConfigProc
            onExited: function(code) {
                if (code === 0) {
                    installProc.running = true
                } else {
                    state.installState = "error"
                    state.installError = "Failed to write install config."
                    state.markRunningStepsError()
                    state.showLogs = true
                    state.appendLog("[error] Failed to write install config.")
                }
            }
        }

        Process {
            id: installProc
            command: ["veyra-install", "--apply-config", "/tmp/veyra-install-config.json", "--json-progress"]
            stdout: SplitParser {
                onRead: function(line) {
                    state.handleInstallEvent(line)
                }
            }
            stderr: SplitParser {
                onRead: function(line) {
                    const s = (line || "").trim()
                    if (s.length > 0) state.appendLog(s)
                }
            }
            onExited: function(code) {
                if (code === 0) {
                    if (state.installState !== "error") {
                        state.installState = "done"
                        state.installPercent = 100
                        state.markAllStepsDone(false)
                    }
                } else {
                    state.installState = "error"
                    state.markRunningStepsError()
                    state.showLogs = true
                    if (state.installError.length === 0) state.installError = "Installer exited with code " + code + "."
                }
            }
        }

        Process {
            id: tuiFallbackProc
            command: ["sh", "-c", "touch /tmp/veyra-tui-fallback"]
            onExited: function() { Qt.quit() }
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

                    Rectangle {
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
                                text: "veyra"
                                color: Theme.fg
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.sizeLg
                                font.weight: Font.Medium
                            }

                            Item { Layout.fillWidth: true }

                            RowLayout {
                                spacing: 14

                                Repeater {
                                    model: state.stepNames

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
                                            color: index === state.currentStep
                                                ? Theme.fg
                                                : (index < state.currentStep ? Theme.fgMuted : Theme.fgSubtle)
                                            font.family: Theme.fontSans
                                            font.pixelSize: Theme.sizeXs
                                            font.weight: index === state.currentStep ? Font.Medium : Font.Normal
                                        }

                                        Rectangle {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            anchors.bottom: parent.bottom
                                            width: parent.width
                                            height: 1
                                            color: Theme.fg
                                            visible: index === state.currentStep
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            enabled: state.installState === "review" && index < state.currentStep
                                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                            onClicked: win.setStep(index)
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
                            onRefreshRequested: win.scanWifi()
                            onSsidSelected: function(ssid) { state.selectedSsid = ssid }
                            onWifiPasswordEdited: function(pw) { state.wifiPassword = pw }
                            onConnectRequested: function(ssid, pw) { win.connectWifi(ssid, pw) }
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

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 56
                        implicitHeight: 56
                        color: "transparent"
                        visible: state.currentStep > 0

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
                                visible: state.installState === "review" || state.installState === "error"
                                variant: "secondary"
                                text: "Back"
                                Layout.preferredWidth: 76
                                onClicked: win.goBack()
                            }

                            Item { Layout.fillWidth: true }

                            Ui.Button {
                                visible: state.currentStep === 1 && !state.networkOnline && state.installState === "review"
                                variant: "subtle"
                                text: "Skip"
                                Layout.preferredWidth: 76
                                onClicked: win.goNext()
                            }

                            Ui.Button {
                                visible: state.currentStep > 0 && state.currentStep < 5 && state.installState === "review"
                                variant: (state.currentStep !== 1 || state.networkOnline) ? "primary" : "subtle"
                                text: "Continue"
                                enabled: state.canProceedFromStep(state.currentStep)
                                Layout.preferredWidth: 108
                                onClicked: win.goNext()
                            }

                            Ui.Button {
                                visible: state.currentStep === 5 && state.installState === "review"
                                variant: "primary"
                                text: "Install Veyra"
                                enabled: state.canProceedFromStep(2) && state.canProceedFromStep(3)
                                Layout.preferredWidth: 132
                                onClicked: win.startInstall()
                            }

                            Ui.Button {
                                visible: state.installState === "error"
                                variant: "secondary"
                                text: "Open terminal"
                                Layout.preferredWidth: 112
                                onClicked: Quickshell.execDetached(["ghostty"])
                            }

                            Ui.Button {
                                visible: state.installState === "error"
                                variant: "primary"
                                text: "Retry"
                                Layout.preferredWidth: 88
                                onClicked: win.startInstall()
                            }

                            Ui.Button {
                                visible: state.installState === "done"
                                variant: "primary"
                                text: "Reboot now"
                                Layout.preferredWidth: 120
                                onClicked: Quickshell.execDetached(["systemctl", "reboot"])
                            }
                        }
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
                            else if (modelData.id === "tui") win.launchTuiFallback()
                            else if (modelData.id === "reboot") Quickshell.execDetached(["systemctl", "reboot"])
                            else if (modelData.id === "poweroff") Quickshell.execDetached(["systemctl", "poweroff"])
                        }
                    }
                }
            }
        }
    }
}
