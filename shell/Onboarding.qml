import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "./config"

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

        readonly property var stepNames: ["Welcome", "Network", "Disk", "Account", "Apps", "Install"]
        property int currentStep: 0

        property bool probing: true
        property string probeError: ""
        property string cpuSummary: "Detecting..."
        property string gpuSummary: "Detecting..."
        property string firmwareSummary: "UEFI"
        property string formFactorSummary: "Desktop"

        property bool networkOnline: false
        property string networkType: ""
        property string networkSsid: ""
        property bool wifiScanning: false
        property bool wifiConnecting: false
        property string wifiStatusMessage: ""
        property bool wifiStatusError: false
        property var wifiNetworks: []
        property string selectedSsid: ""
        property string wifiPassword: ""

        property string diskMode: "full-disk"
        property var disks: []
        property var partitions: []
        property string selectedDisk: ""
        property string selectedEfi: ""
        property string selectedRoot: ""

        property string hostnameValue: "veyra"
        property string usernameValue: ""
        property string passwordValue: ""
        property string confirmPasswordValue: ""
        property string timezoneValue: "UTC"
        property string timezoneFilter: ""
        property var timezones: [
            "UTC",
            "America/New_York",
            "America/Chicago",
            "America/Denver",
            "America/Los_Angeles",
            "America/Toronto",
            "America/Sao_Paulo",
            "Europe/London",
            "Europe/Berlin",
            "Europe/Paris",
            "Europe/Amsterdam",
            "Europe/Stockholm",
            "Europe/Warsaw",
            "Asia/Tokyo",
            "Asia/Seoul",
            "Asia/Singapore",
            "Asia/Kolkata",
            "Australia/Sydney",
            "Australia/Melbourne",
            "Pacific/Auckland"
        ]
        property string keymapValue: "us"
        property var keymaps: [
            "us", "uk", "de", "fr", "es", "it", "pt", "br",
            "se", "no", "dk", "pl", "ru", "jp", "dvorak", "colemak"
        ]

        property var appCatalog: []
        property var selectedApps: []

        property string installState: "review"
        property int installPercent: 0
        property string installError: ""
        property var installSteps: []
        property var installWarnings: []
        property var installLogs: []
        property bool showLogs: false

        function formatVendor(raw) {
            if (!raw) return "Unknown"
            const s = String(raw).toLowerCase()
            if (s === "intel") return "Intel"
            if (s === "amd") return "AMD"
            if (s === "nvidia") return "NVIDIA"
            return String(raw).charAt(0).toUpperCase() + String(raw).slice(1)
        }

        function flattenPartitions(diskList, topPartitions) {
            const out = []
            const seen = ({})
            if (Array.isArray(topPartitions)) {
                for (let i = 0; i < topPartitions.length; i++) {
                    const p = topPartitions[i]
                    if (p && p.path && !seen[p.path]) {
                        seen[p.path] = true
                        out.push(p)
                    }
                }
            }
            if (Array.isArray(diskList)) {
                for (let i = 0; i < diskList.length; i++) {
                    const d = diskList[i]
                    const kids = d && (d.partitions || d.children)
                    if (Array.isArray(kids)) {
                        for (let j = 0; j < kids.length; j++) {
                            const p = kids[j]
                            if (p && p.path && !seen[p.path]) {
                                seen[p.path] = true
                                out.push(p)
                            }
                        }
                    }
                }
            }
            return out
        }

        function isEfiPartition(part) {
            if (!part) return false
            if (part.is_efi === true) return true
            const fstype = String(part.fstype || "").toLowerCase()
            const ptype = String(part.parttypename || part.label || "").toLowerCase()
            return ptype.indexOf("efi") !== -1 || fstype === "vfat" || fstype === "fat32"
        }

        function applyProbeData(data) {
            if (!data || typeof data !== "object") return
            const hw = data.hardware || {}
            cpuSummary = formatVendor(hw.cpu_vendor || data.cpu_vendor || "unknown")
            const gpus = Array.isArray(hw.gpu_vendors) ? hw.gpu_vendors : []
            if (gpus.length > 0) {
                const labels = []
                for (let i = 0; i < gpus.length; i++) labels.push(formatVendor(gpus[i]))
                gpuSummary = labels.join(" + ")
            } else {
                gpuSummary = "Generic"
            }

            if (hw.is_uefi !== undefined) {
                firmwareSummary = hw.is_uefi ? "UEFI" : "BIOS"
            } else if (hw.uefi !== undefined) {
                firmwareSummary = hw.uefi ? "UEFI" : "BIOS"
            } else if (data.is_uefi !== undefined) {
                firmwareSummary = data.is_uefi ? "UEFI" : "BIOS"
            } else if (data.uefi !== undefined) {
                firmwareSummary = data.uefi ? "UEFI" : "BIOS"
            } else if (data.firmware) {
                firmwareSummary = String(data.firmware).toUpperCase()
            } else if (data.boot_mode) {
                firmwareSummary = String(data.boot_mode).toUpperCase()
            }

            formFactorSummary = (hw.is_laptop || data.is_laptop) ? "Laptop" : "Desktop"

            const net = data.network || {}
            if (net.online !== undefined) {
                networkOnline = !!net.online
            } else if (data.online !== undefined) {
                networkOnline = !!data.online
            }
            networkType = String(net.type || net.connection_type || net.mode || "")
            networkSsid = String(net.active_name || net.ssid || net.connection || net.active || "")

            const foundDisks = Array.isArray(data.disks) ? data.disks : []
            disks = foundDisks
            if (selectedDisk.length === 0 && foundDisks.length > 0 && foundDisks[0].path) {
                selectedDisk = String(foundDisks[0].path)
            }

            const foundParts = flattenPartitions(foundDisks, data.partitions)
            partitions = foundParts
            if (selectedEfi.length === 0) {
                for (let i = 0; i < foundParts.length; i++) {
                    if (isEfiPartition(foundParts[i])) {
                        selectedEfi = String(foundParts[i].path)
                        break
                    }
                }
            }
            if (selectedRoot.length === 0) {
                for (let i = 0; i < foundParts.length; i++) {
                    if (String(foundParts[i].path) !== selectedEfi) {
                        selectedRoot = String(foundParts[i].path)
                        break
                    }
                }
            }

            if (Array.isArray(data.timezones) && data.timezones.length > 0) {
                timezones = data.timezones
            }
            if (data.default_timezone && String(data.default_timezone).length > 0) {
                timezoneValue = String(data.default_timezone)
            }
            if (Array.isArray(data.keymaps) && data.keymaps.length > 0) {
                keymaps = data.keymaps
            }

            const rawApps = Array.isArray(data.apps) ? data.apps : (Array.isArray(data.catalog) ? data.catalog : [])
            const normalizedApps = []
            for (let i = 0; i < rawApps.length; i++) {
                const a = rawApps[i]
                if (!a || !a.id) continue
                const src = String(a.source || a.method || "pacman")
                const avail = a.available !== undefined
                    ? !!a.available
                    : (a.status !== "unavailable" && src !== "placeholder")
                normalizedApps.push({
                    id: String(a.id),
                    name: String(a.name || a.id),
                    method: src,
                    category: String(a.category || ""),
                    description: String(a.description || ""),
                    available: avail
                })
            }
            appCatalog = normalizedApps
        }

        function filteredTimezones() {
            const q = timezoneFilter.trim().toLowerCase()
            if (q.length === 0) return timezones.slice(0, 60)
            const out = []
            for (let i = 0; i < timezones.length; i++) {
                const tz = String(timezones[i])
                if (tz.toLowerCase().indexOf(q) !== -1) {
                    out.push(tz)
                    if (out.length >= 60) break
                }
            }
            return out
        }

        function isAppSelected(appId) {
            return selectedApps.indexOf(appId) !== -1
        }

        function toggleApp(appId) {
            const copy = selectedApps.slice()
            const idx = copy.indexOf(appId)
            if (idx === -1) {
                copy.push(appId)
            } else {
                copy.splice(idx, 1)
            }
            selectedApps = copy
        }

        function isValidUsername(name) {
            return /^[a-z_][a-z0-9_-]{0,31}$/.test(name)
        }

        function isValidHostname(host) {
            return /^[a-zA-Z0-9][a-zA-Z0-9-]{0,62}$/.test(host)
        }

        function hostnameInvalid() {
            return !isValidHostname(hostnameValue.trim())
        }

        function usernameInvalid() {
            const u = usernameValue.trim()
            return u.length > 0 && !isValidUsername(u)
        }

        function passwordMismatch() {
            return confirmPasswordValue.length > 0 && passwordValue !== confirmPasswordValue
        }

        function selectTopTimezone() {
            const list = filteredTimezones()
            if (list.length > 0) {
                timezoneValue = list[0]
            }
        }

        function focusStep(step) {
            if (step === 3) {
                usernameInput.forceActiveFocus()
            } else {
                rootScope.forceActiveFocus()
            }
        }

        function setStep(step) {
            currentStep = step
            if (currentStep === 1 && wifiNetworks.length === 0 && !wifiScanning) {
                scanWifi()
            }
            Qt.callLater(function() { focusStep(currentStep) })
        }

        function canProceedFromStep(step) {
            if (step === 0) return true
            if (step === 1) return true
            if (step === 2) {
                if (diskMode === "full-disk") return selectedDisk.length > 0
                return selectedEfi.length > 0 && selectedRoot.length > 0 && selectedEfi !== selectedRoot
            }
            if (step === 3) {
                return isValidHostname(hostnameValue.trim())
                    && isValidUsername(usernameValue.trim())
                    && passwordValue.length > 0
                    && passwordValue === confirmPasswordValue
                    && timezoneValue.trim().length > 0
                    && keymapValue.trim().length > 0
            }
            if (step === 4) return true
            return false
        }

        function goNext() {
            if (installState !== "review") return
            if (currentStep === 5) {
                startInstall()
                return
            }
            if (!canProceedFromStep(currentStep)) return
            setStep(currentStep + 1)
        }

        function goBack() {
            if (installState === "error") {
                installState = "review"
                installError = ""
                showLogs = false
                Qt.callLater(function() { focusStep(currentStep) })
                return
            }
            if (installState !== "review") return
            if (currentStep > 0) {
                setStep(currentStep - 1)
            }
        }

        function scanWifi() {
            if (wifiScanning) return
            wifiScanning = true
            wifiStatusError = false
            wifiStatusMessage = ""
            wifiScanProc.running = true
        }

        function connectWifi(ssid, password) {
            if (wifiConnecting || !ssid) return
            wifiConnecting = true
            wifiStatusError = false
            wifiStatusMessage = "Connecting to " + ssid + "..."
            const args = ["veyra-install", "--wifi-connect", ssid]
            if (password && password.length > 0) {
                args.push("--wifi-password", password)
            }
            wifiConnectProc.command = args
            wifiConnectProc.running = true
        }

        function buildConfigPayload() {
            return {
                mode: diskMode,
                target_disk: diskMode === "full-disk" ? selectedDisk : "",
                efi_partition: diskMode === "dual-boot" ? selectedEfi : "",
                root_partition: diskMode === "dual-boot" ? selectedRoot : "",
                hostname: hostnameValue.trim(),
                username: usernameValue.trim(),
                password: passwordValue,
                timezone: timezoneValue.trim(),
                locale: "en_US.UTF-8",
                keymap: keymapValue.trim(),
                apps: selectedApps
            }
        }

        function startInstall() {
            if (installState === "running") return
            installState = "running"
            installPercent = 2
            installError = ""
            installWarnings = []
            installLogs = []
            installSteps = [
                { id: "1", label: "Partitioning & formatting disk", status: "pending" },
                { id: "2", label: "Installing base system (pacstrap)", status: "pending" },
                { id: "3", label: "Generating filesystem table (fstab)", status: "pending" },
                { id: "4", label: "Writing system configuration", status: "pending" },
                { id: "5", label: "Installing Limine bootloader", status: "pending" },
                { id: "6", label: "Configuring system & user", status: "pending" },
                { id: "7", label: "Installing opt-in applications", status: "pending" },
                { id: "8", label: "Finalizing installation", status: "pending" }
            ]
            const jsonText = JSON.stringify(buildConfigPayload(), null, 2)
            writeConfigProc.command = [
                "python3",
                "-c",
                "import pathlib, sys; pathlib.Path('/tmp/veyra-install-config.json').write_text(sys.argv[1], encoding='utf-8')",
                jsonText
            ]
            writeConfigProc.running = true
        }

        function appendLog(line) {
            if (!line) return
            const next = installLogs.slice()
            next.push(line)
            if (next.length > 300) {
                next.splice(0, next.length - 300)
            }
            installLogs = next
        }

        function updateStepStatus(stepId, stepLabel, status) {
            const copy = installSteps.slice()
            let found = false
            for (let i = 0; i < copy.length; i++) {
                if (copy[i].id === stepId || (stepLabel && copy[i].label === stepLabel)) {
                    copy[i] = {
                        id: copy[i].id,
                        label: stepLabel || copy[i].label,
                        status: status
                    }
                    found = true
                    break
                }
            }
            if (!found && (stepId || stepLabel)) {
                copy.push({
                    id: stepId || String(copy.length),
                    label: stepLabel || stepId,
                    status: status
                })
            }
            installSteps = copy
        }

        function markRunningStepsError() {
            const copy = installSteps.slice()
            let changed = false
            for (let i = 0; i < copy.length; i++) {
                if (copy[i].status === "running") {
                    copy[i] = { id: copy[i].id, label: copy[i].label, status: "error" }
                    changed = true
                }
            }
            if (changed) {
                installSteps = copy
            }
        }

        function handleInstallEvent(rawLine) {
            const trimmed = (rawLine || "").trim()
            if (trimmed.length === 0) return
            let parsed = null
            if (trimmed.charAt(0) === "{") {
                try {
                    parsed = JSON.parse(trimmed)
                } catch (e) {
                    parsed = null
                }
            }
            if (!parsed || typeof parsed !== "object") {
                appendLog(trimmed)
                return
            }

            const kind = String(parsed.event || parsed.type || "").toLowerCase()
            if (parsed.percent !== undefined && !isNaN(Number(parsed.percent))) {
                installPercent = Math.max(0, Math.min(100, Math.round(Number(parsed.percent))))
            } else if (parsed.progress !== undefined && !isNaN(Number(parsed.progress))) {
                const p = Number(parsed.progress)
                installPercent = Math.max(0, Math.min(100, Math.round(p <= 1 ? p * 100 : p)))
            }

            if (kind === "step" || parsed.step || parsed.status) {
                const sid = parsed.index !== undefined
                    ? String(parsed.index)
                    : String(parsed.step || parsed.id || "")
                const slabel = String(parsed.label || parsed.title || parsed.message || sid)
                const st = String(parsed.status || "running").toLowerCase()
                if (sid || slabel) {
                    updateStepStatus(sid, slabel, st)
                }
                if (parsed.index !== undefined && parsed.total !== undefined && Number(parsed.total) > 0) {
                    const idx = Number(parsed.index)
                    const total = Number(parsed.total)
                    const completed = st === "done" ? idx : Math.max(0, idx - 0.5)
                    installPercent = Math.max(2, Math.min(99, Math.round((completed / total) * 100)))
                }
                if (parsed.message) {
                    appendLog(String(parsed.message))
                }
            } else if (kind === "log") {
                appendLog(String(parsed.message || parsed.line || parsed.text || trimmed))
            } else if (kind === "warn" || kind === "warning") {
                const warnMsg = String(parsed.message || parsed.warning || trimmed)
                const nextWarn = installWarnings.slice()
                nextWarn.push(warnMsg)
                installWarnings = nextWarn
                appendLog("[warning] " + warnMsg)
            } else if (kind === "error") {
                const errMsg = String(parsed.message || parsed.error || "Installation failed.")
                installError = errMsg
                installState = "error"
                markRunningStepsError()
                showLogs = true
                appendLog("[error] " + errMsg)
            } else if (kind === "complete" || kind === "done") {
                installPercent = 100
                installState = "done"
                const copy = installSteps.slice()
                for (let i = 0; i < copy.length; i++) {
                    if (copy[i].status !== "error") {
                        copy[i] = { id: copy[i].id, label: copy[i].label, status: "done" }
                    }
                }
                installSteps = copy
                appendLog(String(parsed.message || "Installation complete."))
            } else if (parsed.message) {
                appendLog(String(parsed.message))
            }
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
                    win.probing = false
                    try {
                        const parsed = JSON.parse(text)
                        win.applyProbeData(parsed)
                        win.probeError = ""
                    } catch (e) {
                        win.probeError = "Hardware probe unavailable."
                    }
                }
            }
            onExited: function(code) {
                if (code !== 0) {
                    win.probing = false
                }
            }
        }

        Process {
            id: wifiScanProc
            command: ["veyra-install", "--wifi-scan"]
            stdout: StdioCollector {
                onStreamFinished: {
                    win.wifiScanning = false
                    try {
                        const parsed = JSON.parse(text)
                        const list = Array.isArray(parsed)
                            ? parsed
                            : (Array.isArray(parsed.networks) ? parsed.networks : [])
                        win.wifiNetworks = list
                        if (parsed && parsed.online !== undefined) {
                            win.networkOnline = !!parsed.online
                        }
                    } catch (e) {
                        win.wifiNetworks = []
                    }
                }
            }
            onExited: function(code) {
                win.wifiScanning = false
                if (code !== 0 && win.wifiNetworks.length === 0) {
                    win.wifiStatusError = true
                    win.wifiStatusMessage = "No Wi-Fi adapter or scan failed."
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
                            win.wifiStatusError = true
                            win.wifiStatusMessage = String(parsed.error || parsed.message || "Connection failed.")
                        }
                    } catch (e) {}
                }
            }
            onExited: function(code) {
                win.wifiConnecting = false
                if (code === 0 && !win.wifiStatusError) {
                    win.networkOnline = true
                    win.networkType = "wifi"
                    win.networkSsid = win.selectedSsid
                    win.wifiStatusError = false
                    win.wifiStatusMessage = "Connected to " + win.selectedSsid
                    win.wifiPassword = ""
                    win.selectedSsid = ""
                    probeProc.running = true
                } else {
                    win.wifiStatusError = true
                    if (win.wifiStatusMessage.length === 0) {
                        win.wifiStatusMessage = "Failed to connect. Check password."
                    }
                }
            }
        }

        Process {
            id: writeConfigProc
            onExited: function(code) {
                if (code === 0) {
                    installProc.running = true
                } else {
                    win.installState = "error"
                    win.installError = "Failed to write install config."
                    win.markRunningStepsError()
                    win.showLogs = true
                    win.appendLog("[error] Failed to write install config.")
                }
            }
        }

        Process {
            id: installProc
            command: ["veyra-install", "--apply-config", "/tmp/veyra-install-config.json", "--json-progress"]
            stdout: SplitParser {
                onRead: function(line) {
                    win.handleInstallEvent(line)
                }
            }
            stderr: SplitParser {
                onRead: function(line) {
                    const s = (line || "").trim()
                    if (s.length > 0) {
                        win.appendLog(s)
                    }
                }
            }
            onExited: function(code) {
                if (code === 0) {
                    if (win.installState !== "error") {
                        win.installState = "done"
                        win.installPercent = 100
                        const copy = win.installSteps.slice()
                        for (let i = 0; i < copy.length; i++) {
                            copy[i] = { id: copy[i].id, label: copy[i].label, status: "done" }
                        }
                        win.installSteps = copy
                    }
                } else {
                    win.installState = "error"
                    win.markRunningStepsError()
                    win.showLogs = true
                    if (win.installError.length === 0) {
                        win.installError = "Installer exited with code " + code + "."
                    }
                }
            }
        }

        Process {
            id: tuiFallbackProc
            command: ["sh", "-c", "touch /tmp/veyra-tui-fallback"]
            onExited: function() {
                Qt.quit()
            }
        }

        FocusScope {
            id: rootScope
            anchors.fill: parent
            focus: true

            Keys.onPressed: function(event) {
                if (event.key === Qt.Key_Escape) {
                    if (win.installState === "error" || (win.installState === "review" && win.currentStep > 0)) {
                        win.goBack()
                        event.accepted = true
                    }
                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    if (win.installState === "review" && win.currentStep !== 5) {
                        if (win.canProceedFromStep(win.currentStep)) {
                            win.goNext()
                            event.accepted = true
                        }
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
                                    model: win.stepNames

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
                                            color: index === win.currentStep
                                                ? Theme.fg
                                                : (index < win.currentStep ? Theme.fgMuted : Theme.fgSubtle)
                                            font.family: Theme.fontSans
                                            font.pixelSize: Theme.sizeXs
                                            font.weight: index === win.currentStep ? Font.Medium : Font.Normal
                                        }

                                        Rectangle {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            anchors.bottom: parent.bottom
                                            width: parent.width
                                            height: 1
                                            color: Theme.fg
                                            visible: index === win.currentStep
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            enabled: win.installState === "review" && index < win.currentStep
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

                        Item {
                            id: stepWelcome
                            anchors.fill: parent
                            anchors.margins: 28
                            visible: win.currentStep === 0

                            ColumnLayout {
                                anchors.centerIn: parent
                                width: Math.min(540, parent.width)
                                spacing: 20

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Text {
                                        text: "Veyra"
                                        color: Theme.fg
                                        font.family: Theme.fontSans
                                        font.pixelSize: 28
                                        font.weight: Font.Medium
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: "Minimal Arch Linux workstation with Niri, Btrfs snapshots, and Limine."
                                        color: Theme.fgMuted
                                        font.family: Theme.fontSans
                                        font.pixelSize: Theme.fontSize
                                        wrapMode: Text.WordWrap
                                    }
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Repeater {
                                        model: [
                                            { key: "CPU", val: win.cpuSummary },
                                            { key: "GPU", val: win.gpuSummary },
                                            { key: "BOOT", val: win.firmwareSummary },
                                            { key: "TYPE", val: win.formFactorSummary }
                                        ]

                                        delegate: Rectangle {
                                            required property var modelData
                                            implicitWidth: chipRow.implicitWidth + 18
                                            height: 28
                                            radius: Theme.radiusInner
                                            color: Theme.surfaceAlt
                                            border.color: Theme.border
                                            border.width: Theme.borderWidth

                                            RowLayout {
                                                id: chipRow
                                                anchors.centerIn: parent
                                                spacing: 6

                                                Text {
                                                    text: modelData.key
                                                    color: Theme.fgSubtle
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: Theme.sizeXs
                                                }

                                                Text {
                                                    text: modelData.val
                                                    color: Theme.fg
                                                    font.family: Theme.fontSans
                                                    font.pixelSize: Theme.sizeXs
                                                    font.weight: Font.Medium
                                                }
                                            }
                                        }
                                    }
                                }

                                Text {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 16
                                    implicitHeight: 16
                                    opacity: win.probeError.length > 0 ? 1.0 : 0.0
                                    text: win.probeError
                                    color: Theme.fgMuted
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.sizeXs
                                    elide: Text.ElideRight
                                }

                                Item {
                                    Layout.preferredHeight: 4
                                    implicitHeight: 4
                                }

                                Rectangle {
                                    id: beginBtn
                                    implicitWidth: 160
                                    implicitHeight: 36
                                    Layout.preferredWidth: 160
                                    Layout.preferredHeight: 36
                                    radius: Theme.radiusControl
                                    color: beginArea.containsMouse ? "#ffffff" : Theme.fg
                                    activeFocusOnTab: stepWelcome.visible

                                    Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                                    Text {
                                        anchors.centerIn: parent
                                        text: "Begin setup"
                                        color: Theme.onAccent
                                        font.family: Theme.fontSans
                                        font.pixelSize: Theme.fontSize
                                        font.weight: Font.Medium
                                    }

                                    MouseArea {
                                        id: beginArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: win.goNext()
                                    }
                                }
                            }
                        }

                        ColumnLayout {
                            id: stepNetwork
                            anchors.fill: parent
                            anchors.margins: 24
                            spacing: 14
                            visible: win.currentStep === 1

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        text: "Network"
                                        color: Theme.fg
                                        font.family: Theme.fontSans
                                        font.pixelSize: Theme.sizeLg
                                        font.weight: Font.Medium
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        Rectangle {
                                            implicitWidth: 6
                                            implicitHeight: 6
                                            Layout.preferredWidth: 6
                                            Layout.preferredHeight: 6
                                            radius: 3
                                            color: win.networkOnline ? Theme.success : Theme.fgSubtle
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                            text: win.networkOnline
                                                ? ("Connected" + (win.networkType ? " · " + win.networkType : "") + (win.networkSsid ? " (" + win.networkSsid + ")" : ""))
                                                : "Offline"
                                            color: win.networkOnline ? Theme.fg : Theme.fgMuted
                                            font.family: Theme.fontSans
                                            font.pixelSize: Theme.sizeSm
                                        }
                                    }
                                }

                                Rectangle {
                                    implicitWidth: refreshLabel.implicitWidth + 20
                                    implicitHeight: 30
                                    Layout.preferredWidth: implicitWidth
                                    Layout.preferredHeight: 30
                                    radius: Theme.radiusControl
                                    color: refreshArea.containsMouse ? Theme.surfaceAlt : "transparent"
                                    border.color: Theme.border
                                    border.width: Theme.borderWidth

                                    Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                                    Text {
                                        id: refreshLabel
                                        anchors.centerIn: parent
                                        text: win.wifiScanning ? "Scanning..." : "Refresh"
                                        color: Theme.fg
                                        font.family: Theme.fontSans
                                        font.pixelSize: Theme.sizeSm
                                    }

                                    MouseArea {
                                        id: refreshArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        enabled: !win.wifiScanning
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: win.scanWifi()
                                    }
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 16
                                implicitHeight: 16
                                opacity: win.wifiStatusMessage.length > 0 ? 1.0 : 0.0
                                text: win.wifiStatusMessage
                                color: win.wifiStatusError ? Theme.danger : Theme.fgMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.sizeXs
                                elide: Text.ElideRight
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: Theme.radiusControl
                                color: Theme.bg
                                border.color: Theme.border
                                border.width: Theme.borderWidth
                                clip: true

                                Text {
                                    anchors.centerIn: parent
                                    visible: win.wifiNetworks.length === 0
                                    text: win.wifiScanning ? "Scanning for Wi-Fi networks..." : "No Wi-Fi networks found."
                                    color: Theme.fgMuted
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.sizeSm
                                }

                                ListView {
                                    id: wifiList
                                    anchors.fill: parent
                                    anchors.margins: 6
                                    spacing: 4
                                    model: win.wifiNetworks
                                    clip: true

                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property string ssid: String(modelData.ssid || "")
                                        readonly property int sig: Number(modelData.signal || 0)
                                        readonly property bool secured: modelData.secured !== undefined
                                            ? !!modelData.secured
                                            : (String(modelData.security || "").length > 0 && String(modelData.security || "").toLowerCase() !== "open")
                                        readonly property bool isActive: !!(modelData.active || modelData.connected)
                                        readonly property bool expanded: win.selectedSsid === ssid && ssid.length > 0

                                        width: wifiList.width
                                        height: expanded ? 78 : 38
                                        radius: Theme.radiusControl
                                        color: expanded ? Theme.surfaceAlt : (wifiItemArea.containsMouse ? Theme.surface : "transparent")
                                        border.color: expanded ? Theme.borderFocus : (isActive ? Theme.border : "transparent")
                                        border.width: Theme.borderWidth

                                        Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                                        ColumnLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 12
                                            anchors.rightMargin: 12
                                            anchors.topMargin: 8
                                            anchors.bottomMargin: 8
                                            spacing: 8

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 8

                                                Text {
                                                    Layout.fillWidth: true
                                                    text: ssid || "(Hidden network)"
                                                    color: Theme.fg
                                                    font.family: Theme.fontSans
                                                    font.pixelSize: Theme.fontSize
                                                    font.weight: isActive ? Font.Medium : Font.Normal
                                                    elide: Text.ElideRight
                                                }

                                                Text {
                                                    visible: isActive
                                                    text: "Connected"
                                                    color: Theme.success
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: Theme.sizeXs
                                                }

                                                Text {
                                                    text: secured ? "LOCK" : "OPEN"
                                                    color: Theme.fgSubtle
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: Theme.sizeXs
                                                }

                                                Text {
                                                    text: sig + "%"
                                                    color: Theme.fgMuted
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: Theme.sizeXs
                                                    Layout.preferredWidth: 34
                                                    horizontalAlignment: Text.AlignRight
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                visible: expanded

                                                Rectangle {
                                                    Layout.fillWidth: true
                                                    implicitHeight: 30
                                                    Layout.preferredHeight: 30
                                                    radius: Theme.radiusInner
                                                    color: Theme.bg
                                                    border.color: wifiPwInput.activeFocus ? Theme.borderFocus : Theme.border
                                                    border.width: Theme.borderWidth

                                                    TextInput {
                                                        id: wifiPwInput
                                                        anchors.fill: parent
                                                        anchors.leftMargin: 10
                                                        anchors.rightMargin: 10
                                                        verticalAlignment: Text.AlignVCenter
                                                        color: Theme.fg
                                                        selectionColor: Theme.surfaceAlt
                                                        selectedTextColor: Theme.fg
                                                        font.family: Theme.fontSans
                                                        font.pixelSize: Theme.sizeSm
                                                        echoMode: TextInput.Password
                                                        clip: true
                                                        activeFocusOnTab: stepNetwork.visible && expanded
                                                        Component.onCompleted: text = win.wifiPassword
                                                        onTextEdited: win.wifiPassword = text
                                                        Keys.onReturnPressed: function(event) {
                                                            event.accepted = true
                                                            win.connectWifi(ssid, win.wifiPassword)
                                                        }
                                                        Keys.onEnterPressed: function(event) {
                                                            event.accepted = true
                                                            win.connectWifi(ssid, win.wifiPassword)
                                                        }

                                                        Connections {
                                                            target: win
                                                            function onWifiPasswordChanged() {
                                                                if (wifiPwInput.text !== win.wifiPassword) {
                                                                    wifiPwInput.text = win.wifiPassword
                                                                }
                                                            }
                                                        }

                                                        Text {
                                                            anchors.fill: parent
                                                            verticalAlignment: Text.AlignVCenter
                                                            text: secured ? "Wi-Fi password" : "No password required"
                                                            color: Theme.fgSubtle
                                                            font.family: Theme.fontSans
                                                            font.pixelSize: Theme.sizeSm
                                                            visible: wifiPwInput.text.length === 0
                                                        }
                                                    }
                                                }

                                                Rectangle {
                                                    implicitWidth: 84
                                                    implicitHeight: 30
                                                    Layout.preferredWidth: 84
                                                    Layout.preferredHeight: 30
                                                    radius: Theme.radiusInner
                                                    color: win.wifiConnecting
                                                        ? Theme.surfaceAlt
                                                        : (connectBtnArea.containsMouse ? "#ffffff" : Theme.fg)
                                                    border.color: win.wifiConnecting ? Theme.border : "transparent"
                                                    border.width: Theme.borderWidth

                                                    Text {
                                                        anchors.centerIn: parent
                                                        text: win.wifiConnecting ? "..." : "Connect"
                                                        color: win.wifiConnecting ? Theme.fgSubtle : Theme.onAccent
                                                        font.family: Theme.fontSans
                                                        font.pixelSize: Theme.sizeSm
                                                        font.weight: Font.Medium
                                                    }

                                                    MouseArea {
                                                        id: connectBtnArea
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        enabled: !win.wifiConnecting
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: win.connectWifi(ssid, win.wifiPassword)
                                                    }
                                                }
                                            }
                                        }

                                        MouseArea {
                                            id: wifiItemArea
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            height: 38
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (win.selectedSsid === ssid) {
                                                    win.selectedSsid = ""
                                                } else {
                                                    win.selectedSsid = ssid
                                                    win.wifiPassword = ""
                                                    if (!secured) {
                                                        win.connectWifi(ssid, "")
                                                    } else {
                                                        Qt.callLater(function() { wifiPwInput.forceActiveFocus() })
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        ColumnLayout {
                            id: stepDisk
                            anchors.fill: parent
                            anchors.margins: 24
                            spacing: 14
                            visible: win.currentStep === 2

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12

                                Text {
                                    text: "Disk & Mode"
                                    color: Theme.fg
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.sizeLg
                                    font.weight: Font.Medium
                                }

                                Item { Layout.fillWidth: true }

                                Rectangle {
                                    implicitWidth: segRow.implicitWidth + 6
                                    implicitHeight: 32
                                    Layout.preferredWidth: implicitWidth
                                    Layout.preferredHeight: 32
                                    radius: Theme.radiusControl
                                    color: Theme.bg
                                    border.color: Theme.border
                                    border.width: Theme.borderWidth

                                    RowLayout {
                                        id: segRow
                                        anchors.centerIn: parent
                                        spacing: 2

                                        Repeater {
                                            model: [
                                                { id: "full-disk", label: "Full disk" },
                                                { id: "dual-boot", label: "Dual-boot" }
                                            ]

                                            delegate: Rectangle {
                                                required property var modelData
                                                readonly property bool active: win.diskMode === modelData.id

                                                implicitWidth: segLabel.implicitWidth + 20
                                                implicitHeight: 26
                                                Layout.preferredWidth: implicitWidth
                                                Layout.preferredHeight: 26
                                                radius: Theme.radiusInner
                                                color: active ? Theme.surfaceAlt : "transparent"

                                                Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                                                Text {
                                                    id: segLabel
                                                    anchors.centerIn: parent
                                                    text: modelData.label
                                                    color: active ? Theme.fg : Theme.fgMuted
                                                    font.family: Theme.fontSans
                                                    font.pixelSize: Theme.sizeSm
                                                    font.weight: active ? Font.Medium : Font.Normal
                                                }

                                                MouseArea {
                                                    anchors.fill: parent
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: win.diskMode = modelData.id
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                visible: win.diskMode === "full-disk"
                                radius: Theme.radiusControl
                                color: Theme.bg
                                border.color: Theme.border
                                border.width: Theme.borderWidth
                                clip: true

                                Text {
                                    anchors.centerIn: parent
                                    visible: win.disks.length === 0
                                    text: "No candidate disks detected."
                                    color: Theme.fgMuted
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.sizeSm
                                }

                                ListView {
                                    id: diskList
                                    anchors.fill: parent
                                    anchors.margins: 6
                                    spacing: 4
                                    model: win.disks
                                    clip: true

                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property string dpath: String(modelData.path || "")
                                        readonly property bool selected: win.selectedDisk === dpath

                                        width: diskList.width
                                        height: 48
                                        radius: Theme.radiusControl
                                        color: selected ? Theme.surfaceAlt : (diskArea.containsMouse ? Theme.surface : "transparent")
                                        border.color: selected ? Theme.borderFocus : "transparent"
                                        border.width: Theme.borderWidth

                                        Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 12
                                            anchors.rightMargin: 12
                                            spacing: 12

                                            Rectangle {
                                                implicitWidth: 14
                                                implicitHeight: 14
                                                Layout.preferredWidth: 14
                                                Layout.preferredHeight: 14
                                                radius: 7
                                                color: "transparent"
                                                border.color: selected ? Theme.fg : Theme.fgSubtle
                                                border.width: 1

                                                Rectangle {
                                                    anchors.centerIn: parent
                                                    width: 6
                                                    height: 6
                                                    radius: 3
                                                    color: Theme.fg
                                                    visible: selected
                                                }
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2

                                                Text {
                                                    Layout.fillWidth: true
                                                    text: String(modelData.model || modelData.name || dpath)
                                                    color: Theme.fg
                                                    font.family: Theme.fontSans
                                                    font.pixelSize: Theme.fontSize
                                                    font.weight: Font.Medium
                                                    elide: Text.ElideRight
                                                }

                                                Text {
                                                    Layout.fillWidth: true
                                                    text: dpath
                                                    color: Theme.fgMuted
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: Theme.sizeXs
                                                    elide: Text.ElideRight
                                                }
                                            }

                                            Rectangle {
                                                visible: String(modelData.transport || modelData.tran || "").length > 0
                                                implicitWidth: tranLabel.implicitWidth + 12
                                                implicitHeight: 20
                                                Layout.preferredWidth: implicitWidth
                                                Layout.preferredHeight: 20
                                                radius: Theme.radiusInner
                                                color: Theme.surface
                                                border.color: Theme.border
                                                border.width: Theme.borderWidth

                                                Text {
                                                    id: tranLabel
                                                    anchors.centerIn: parent
                                                    text: String(modelData.transport || modelData.tran || "").toUpperCase()
                                                    color: Theme.fgMuted
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 10
                                                }
                                            }

                                            Text {
                                                text: String(modelData.size || "")
                                                color: Theme.fg
                                                font.family: Theme.fontMono
                                                font.pixelSize: Theme.sizeSm
                                            }
                                        }

                                        MouseArea {
                                            id: diskArea
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: win.selectedDisk = dpath
                                        }
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                visible: win.diskMode === "dual-boot"
                                spacing: 12

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 0
                                    Layout.fillHeight: true
                                    spacing: 6

                                    Text {
                                        text: "Existing EFI partition"
                                        color: Theme.fgMuted
                                        font.family: Theme.fontSans
                                        font.pixelSize: Theme.sizeXs
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        radius: Theme.radiusControl
                                        color: Theme.bg
                                        border.color: Theme.border
                                        border.width: Theme.borderWidth
                                        clip: true

                                        ListView {
                                            id: efiList
                                            anchors.fill: parent
                                            anchors.margins: 6
                                            spacing: 4
                                            model: win.partitions
                                            clip: true

                                            delegate: Rectangle {
                                                required property var modelData
                                                readonly property string ppath: String(modelData.path || "")
                                                readonly property bool selected: win.selectedEfi === ppath

                                                width: efiList.width
                                                height: 40
                                                radius: Theme.radiusInner
                                                color: selected ? Theme.surfaceAlt : (efiArea.containsMouse ? Theme.surface : "transparent")
                                                border.color: selected ? Theme.borderFocus : "transparent"
                                                border.width: Theme.borderWidth

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 10
                                                    anchors.rightMargin: 10
                                                    spacing: 8

                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: ppath
                                                        color: Theme.fg
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: Theme.sizeXs
                                                        elide: Text.ElideRight
                                                    }

                                                    Text {
                                                        text: String(modelData.fstype || "raw")
                                                        color: win.isEfiPartition(modelData) ? Theme.fg : Theme.fgSubtle
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: 10
                                                    }

                                                    Text {
                                                        text: String(modelData.size || "")
                                                        color: Theme.fgMuted
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: Theme.sizeXs
                                                    }
                                                }

                                                MouseArea {
                                                    id: efiArea
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: win.selectedEfi = ppath
                                                }
                                            }
                                        }
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 0
                                    Layout.fillHeight: true
                                    spacing: 6

                                    Text {
                                        text: "Target root partition (formatted Btrfs)"
                                        color: Theme.fgMuted
                                        font.family: Theme.fontSans
                                        font.pixelSize: Theme.sizeXs
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        radius: Theme.radiusControl
                                        color: Theme.bg
                                        border.color: Theme.border
                                        border.width: Theme.borderWidth
                                        clip: true

                                        ListView {
                                            id: rootPartList
                                            anchors.fill: parent
                                            anchors.margins: 6
                                            spacing: 4
                                            model: win.partitions
                                            clip: true

                                            delegate: Rectangle {
                                                required property var modelData
                                                readonly property string ppath: String(modelData.path || "")
                                                readonly property bool selected: win.selectedRoot === ppath
                                                readonly property bool conflict: ppath === win.selectedEfi

                                                width: rootPartList.width
                                                height: 40
                                                radius: Theme.radiusInner
                                                color: selected ? Theme.surfaceAlt : (rootArea.containsMouse && !conflict ? Theme.surface : "transparent")
                                                border.color: selected ? Theme.borderFocus : "transparent"
                                                border.width: Theme.borderWidth
                                                opacity: conflict ? 0.35 : 1.0

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 10
                                                    anchors.rightMargin: 10
                                                    spacing: 8

                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: ppath
                                                        color: Theme.fg
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: Theme.sizeXs
                                                        elide: Text.ElideRight
                                                    }

                                                    Text {
                                                        text: String(modelData.fstype || "raw")
                                                        color: Theme.fgSubtle
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: 10
                                                    }

                                                    Text {
                                                        text: String(modelData.size || "")
                                                        color: Theme.fgMuted
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: Theme.sizeXs
                                                    }
                                                }

                                                MouseArea {
                                                    id: rootArea
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    enabled: !conflict
                                                    cursorShape: conflict ? Qt.ForbiddenCursor : Qt.PointingHandCursor
                                                    onClicked: win.selectedRoot = ppath
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            Text {
                                text: "Btrfs (@, @home, @snapshots) · Snapper · Limine"
                                color: Theme.fgSubtle
                                font.family: Theme.fontMono
                                font.pixelSize: Theme.sizeXs
                            }
                        }

                        ColumnLayout {
                            id: stepAccount
                            anchors.fill: parent
                            anchors.margins: 24
                            spacing: 14
                            visible: win.currentStep === 3

                            Text {
                                text: "Account & Region"
                                color: Theme.fg
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.sizeLg
                                font.weight: Font.Medium
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 20

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 0
                                    Layout.alignment: Qt.AlignTop
                                    spacing: 10

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 4

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 16
                                            implicitHeight: 16
                                            spacing: 8

                                            Text {
                                                text: "Hostname"
                                                color: Theme.fgMuted
                                                font.family: Theme.fontSans
                                                font.pixelSize: Theme.sizeXs
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: 16
                                                implicitHeight: 16
                                                horizontalAlignment: Text.AlignRight
                                                verticalAlignment: Text.AlignVCenter
                                                elide: Text.ElideRight
                                                opacity: win.hostnameInvalid() ? 1.0 : 0.0
                                                text: win.hostnameValue.trim().length === 0 ? "Required" : "Letters, numbers, or -"
                                                color: Theme.danger
                                                font.family: Theme.fontSans
                                                font.pixelSize: Theme.sizeXs
                                            }
                                        }

                                        Rectangle {
                                            Layout.fillWidth: true
                                            implicitHeight: 34
                                            Layout.preferredHeight: 34
                                            radius: Theme.radiusControl
                                            color: Theme.bg
                                            border.color: win.hostnameInvalid()
                                                ? Theme.danger
                                                : (hostnameInput.activeFocus ? Theme.borderFocus : Theme.border)
                                            border.width: Theme.borderWidth

                                            TextInput {
                                                id: hostnameInput
                                                anchors.fill: parent
                                                anchors.leftMargin: 10
                                                anchors.rightMargin: 10
                                                verticalAlignment: Text.AlignVCenter
                                                color: Theme.fg
                                                selectionColor: Theme.surfaceAlt
                                                selectedTextColor: Theme.fg
                                                font.family: Theme.fontSans
                                                font.pixelSize: Theme.fontSize
                                                clip: true
                                                activeFocusOnTab: stepAccount.visible
                                                KeyNavigation.tab: usernameInput
                                                Component.onCompleted: text = win.hostnameValue
                                                onTextEdited: win.hostnameValue = text
                                                Keys.onReturnPressed: function(event) {
                                                    event.accepted = true
                                                    usernameInput.forceActiveFocus()
                                                }
                                                Keys.onEnterPressed: function(event) {
                                                    event.accepted = true
                                                    usernameInput.forceActiveFocus()
                                                }

                                                Connections {
                                                    target: win
                                                    function onHostnameValueChanged() {
                                                        if (hostnameInput.text !== win.hostnameValue) {
                                                            hostnameInput.text = win.hostnameValue
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 4

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 16
                                            implicitHeight: 16
                                            spacing: 8

                                            Text {
                                                text: "Username"
                                                color: Theme.fgMuted
                                                font.family: Theme.fontSans
                                                font.pixelSize: Theme.sizeXs
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: 16
                                                implicitHeight: 16
                                                horizontalAlignment: Text.AlignRight
                                                verticalAlignment: Text.AlignVCenter
                                                elide: Text.ElideRight
                                                opacity: win.usernameInvalid() ? 1.0 : 0.0
                                                text: "Lowercase a-z, 0-9, _ or -"
                                                color: Theme.danger
                                                font.family: Theme.fontSans
                                                font.pixelSize: Theme.sizeXs
                                            }
                                        }

                                        Rectangle {
                                            Layout.fillWidth: true
                                            implicitHeight: 34
                                            Layout.preferredHeight: 34
                                            radius: Theme.radiusControl
                                            color: Theme.bg
                                            border.color: win.usernameInvalid()
                                                ? Theme.danger
                                                : (usernameInput.activeFocus ? Theme.borderFocus : Theme.border)
                                            border.width: Theme.borderWidth

                                            TextInput {
                                                id: usernameInput
                                                anchors.fill: parent
                                                anchors.leftMargin: 10
                                                anchors.rightMargin: 10
                                                verticalAlignment: Text.AlignVCenter
                                                color: Theme.fg
                                                selectionColor: Theme.surfaceAlt
                                                selectedTextColor: Theme.fg
                                                font.family: Theme.fontSans
                                                font.pixelSize: Theme.fontSize
                                                clip: true
                                                activeFocusOnTab: stepAccount.visible
                                                KeyNavigation.tab: passwordInput
                                                KeyNavigation.backtab: hostnameInput
                                                Component.onCompleted: text = win.usernameValue
                                                onTextEdited: win.usernameValue = text
                                                Keys.onReturnPressed: function(event) {
                                                    event.accepted = true
                                                    passwordInput.forceActiveFocus()
                                                }
                                                Keys.onEnterPressed: function(event) {
                                                    event.accepted = true
                                                    passwordInput.forceActiveFocus()
                                                }

                                                Connections {
                                                    target: win
                                                    function onUsernameValueChanged() {
                                                        if (usernameInput.text !== win.usernameValue) {
                                                            usernameInput.text = win.usernameValue
                                                        }
                                                    }
                                                }

                                                Text {
                                                    anchors.fill: parent
                                                    verticalAlignment: Text.AlignVCenter
                                                    text: "lowercase letters, numbers, - or _"
                                                    color: Theme.fgSubtle
                                                    font.family: Theme.fontSans
                                                    font.pixelSize: Theme.sizeSm
                                                    visible: usernameInput.text.length === 0
                                                }
                                            }
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 4

                                        Text {
                                            Layout.preferredHeight: 16
                                            implicitHeight: 16
                                            verticalAlignment: Text.AlignVCenter
                                            text: "Password"
                                            color: Theme.fgMuted
                                            font.family: Theme.fontSans
                                            font.pixelSize: Theme.sizeXs
                                        }

                                        Rectangle {
                                            Layout.fillWidth: true
                                            implicitHeight: 34
                                            Layout.preferredHeight: 34
                                            radius: Theme.radiusControl
                                            color: Theme.bg
                                            border.color: passwordInput.activeFocus ? Theme.borderFocus : Theme.border
                                            border.width: Theme.borderWidth

                                            TextInput {
                                                id: passwordInput
                                                anchors.fill: parent
                                                anchors.leftMargin: 10
                                                anchors.rightMargin: 10
                                                verticalAlignment: Text.AlignVCenter
                                                color: Theme.fg
                                                selectionColor: Theme.surfaceAlt
                                                selectedTextColor: Theme.fg
                                                font.family: Theme.fontSans
                                                font.pixelSize: Theme.fontSize
                                                echoMode: TextInput.Password
                                                clip: true
                                                activeFocusOnTab: stepAccount.visible
                                                KeyNavigation.tab: confirmInput
                                                KeyNavigation.backtab: usernameInput
                                                Component.onCompleted: text = win.passwordValue
                                                onTextEdited: win.passwordValue = text
                                                Keys.onReturnPressed: function(event) {
                                                    event.accepted = true
                                                    confirmInput.forceActiveFocus()
                                                }
                                                Keys.onEnterPressed: function(event) {
                                                    event.accepted = true
                                                    confirmInput.forceActiveFocus()
                                                }

                                                Connections {
                                                    target: win
                                                    function onPasswordValueChanged() {
                                                        if (passwordInput.text !== win.passwordValue) {
                                                            passwordInput.text = win.passwordValue
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 4

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 16
                                            implicitHeight: 16
                                            spacing: 8

                                            Text {
                                                text: "Confirm password"
                                                color: Theme.fgMuted
                                                font.family: Theme.fontSans
                                                font.pixelSize: Theme.sizeXs
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: 16
                                                implicitHeight: 16
                                                horizontalAlignment: Text.AlignRight
                                                verticalAlignment: Text.AlignVCenter
                                                elide: Text.ElideRight
                                                opacity: win.passwordMismatch() ? 1.0 : 0.0
                                                text: "Passwords do not match"
                                                color: Theme.danger
                                                font.family: Theme.fontSans
                                                font.pixelSize: Theme.sizeXs
                                            }
                                        }

                                        Rectangle {
                                            Layout.fillWidth: true
                                            implicitHeight: 34
                                            Layout.preferredHeight: 34
                                            radius: Theme.radiusControl
                                            color: Theme.bg
                                            border.color: win.passwordMismatch()
                                                ? Theme.danger
                                                : (confirmInput.activeFocus ? Theme.borderFocus : Theme.border)
                                            border.width: Theme.borderWidth

                                            TextInput {
                                                id: confirmInput
                                                anchors.fill: parent
                                                anchors.leftMargin: 10
                                                anchors.rightMargin: 10
                                                verticalAlignment: Text.AlignVCenter
                                                color: Theme.fg
                                                selectionColor: Theme.surfaceAlt
                                                selectedTextColor: Theme.fg
                                                font.family: Theme.fontSans
                                                font.pixelSize: Theme.fontSize
                                                echoMode: TextInput.Password
                                                clip: true
                                                activeFocusOnTab: stepAccount.visible
                                                KeyNavigation.tab: tzFilterInput
                                                KeyNavigation.backtab: passwordInput
                                                Component.onCompleted: text = win.confirmPasswordValue
                                                onTextEdited: win.confirmPasswordValue = text
                                                Keys.onReturnPressed: function(event) {
                                                    event.accepted = true
                                                    if (win.canProceedFromStep(3)) {
                                                        win.goNext()
                                                    }
                                                }
                                                Keys.onEnterPressed: function(event) {
                                                    event.accepted = true
                                                    if (win.canProceedFromStep(3)) {
                                                        win.goNext()
                                                    }
                                                }

                                                Connections {
                                                    target: win
                                                    function onConfirmPasswordValueChanged() {
                                                        if (confirmInput.text !== win.confirmPasswordValue) {
                                                            confirmInput.text = win.confirmPasswordValue
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 0
                                    Layout.fillHeight: true
                                    spacing: 10

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        spacing: 4

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 16
                                            implicitHeight: 16
                                            spacing: 8

                                            Text {
                                                text: "Timezone"
                                                color: Theme.fgMuted
                                                font.family: Theme.fontSans
                                                font.pixelSize: Theme.sizeXs
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                horizontalAlignment: Text.AlignRight
                                                elide: Text.ElideRight
                                                text: win.timezoneValue
                                                color: Theme.fg
                                                font.family: Theme.fontMono
                                                font.pixelSize: Theme.sizeXs
                                            }
                                        }

                                        Rectangle {
                                            Layout.fillWidth: true
                                            implicitHeight: 30
                                            Layout.preferredHeight: 30
                                            radius: Theme.radiusControl
                                            color: Theme.bg
                                            border.color: tzFilterInput.activeFocus ? Theme.borderFocus : Theme.border
                                            border.width: Theme.borderWidth

                                            TextInput {
                                                id: tzFilterInput
                                                anchors.fill: parent
                                                anchors.leftMargin: 10
                                                anchors.rightMargin: 10
                                                verticalAlignment: Text.AlignVCenter
                                                color: Theme.fg
                                                selectionColor: Theme.surfaceAlt
                                                selectedTextColor: Theme.fg
                                                font.family: Theme.fontSans
                                                font.pixelSize: Theme.sizeSm
                                                clip: true
                                                activeFocusOnTab: stepAccount.visible
                                                KeyNavigation.backtab: confirmInput
                                                Component.onCompleted: text = win.timezoneFilter
                                                onTextEdited: win.timezoneFilter = text
                                                Keys.onReturnPressed: function(event) {
                                                    event.accepted = true
                                                    win.selectTopTimezone()
                                                }
                                                Keys.onEnterPressed: function(event) {
                                                    event.accepted = true
                                                    win.selectTopTimezone()
                                                }

                                                Connections {
                                                    target: win
                                                    function onTimezoneFilterChanged() {
                                                        if (tzFilterInput.text !== win.timezoneFilter) {
                                                            tzFilterInput.text = win.timezoneFilter
                                                        }
                                                    }
                                                }

                                                Text {
                                                    anchors.fill: parent
                                                    verticalAlignment: Text.AlignVCenter
                                                    text: "Filter timezones..."
                                                    color: Theme.fgSubtle
                                                    font.family: Theme.fontSans
                                                    font.pixelSize: Theme.sizeSm
                                                    visible: tzFilterInput.text.length === 0
                                                }
                                            }
                                        }

                                        Rectangle {
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            radius: Theme.radiusControl
                                            color: Theme.bg
                                            border.color: Theme.border
                                            border.width: Theme.borderWidth
                                            clip: true

                                            ListView {
                                                id: tzList
                                                anchors.fill: parent
                                                anchors.margins: 4
                                                spacing: 2
                                                model: win.filteredTimezones()
                                                clip: true

                                                delegate: Rectangle {
                                                    required property string modelData
                                                    readonly property bool selected: win.timezoneValue === modelData

                                                    width: tzList.width
                                                    height: 26
                                                    radius: Theme.radiusInner
                                                    color: selected ? Theme.surfaceAlt : (tzArea.containsMouse ? Theme.surface : "transparent")

                                                    Text {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        anchors.left: parent.left
                                                        anchors.leftMargin: 8
                                                        anchors.right: parent.right
                                                        anchors.rightMargin: 8
                                                        elide: Text.ElideRight
                                                        text: modelData
                                                        color: selected ? Theme.fg : Theme.fgMuted
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: Theme.sizeXs
                                                    }

                                                    MouseArea {
                                                        id: tzArea
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: win.timezoneValue = modelData
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 4

                                        Text {
                                            text: "Keymap"
                                            color: Theme.fgMuted
                                            font.family: Theme.fontSans
                                            font.pixelSize: Theme.sizeXs
                                        }

                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 4

                                            Repeater {
                                                model: win.keymaps.slice(0, 12)

                                                delegate: Rectangle {
                                                    required property string modelData
                                                    readonly property bool selected: win.keymapValue === modelData

                                                    implicitWidth: kmLabel.implicitWidth + 14
                                                    height: 24
                                                    radius: Theme.radiusInner
                                                    color: selected ? Theme.fg : Theme.bg
                                                    border.color: selected ? Theme.fg : Theme.border
                                                    border.width: Theme.borderWidth

                                                    Text {
                                                        id: kmLabel
                                                        anchors.centerIn: parent
                                                        text: modelData
                                                        color: selected ? Theme.onAccent : Theme.fgMuted
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: Theme.sizeXs
                                                    }

                                                    MouseArea {
                                                        anchors.fill: parent
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: win.keymapValue = modelData
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        ColumnLayout {
                            id: stepApps
                            anchors.fill: parent
                            anchors.margins: 24
                            spacing: 12
                            visible: win.currentStep === 4

                            RowLayout {
                                Layout.fillWidth: true

                                ColumnLayout {
                                    spacing: 2

                                    Text {
                                        text: "Opt-in Apps"
                                        color: Theme.fg
                                        font.family: Theme.fontSans
                                        font.pixelSize: Theme.sizeLg
                                        font.weight: Font.Medium
                                    }

                                    Text {
                                        text: "All optional. Everything else stays clean."
                                        color: Theme.fgMuted
                                        font.family: Theme.fontSans
                                        font.pixelSize: Theme.sizeXs
                                    }
                                }

                                Item { Layout.fillWidth: true }

                                Text {
                                    text: win.selectedApps.length + " selected"
                                    color: Theme.fgMuted
                                    font.family: Theme.fontMono
                                    font.pixelSize: Theme.sizeXs
                                }
                            }

                            Flickable {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                contentWidth: width
                                contentHeight: appsGrid.implicitHeight
                                clip: true

                                GridLayout {
                                    id: appsGrid
                                    width: parent.width
                                    columns: 2
                                    columnSpacing: 8
                                    rowSpacing: 8

                                    Repeater {
                                        model: win.appCatalog

                                        delegate: Rectangle {
                                            required property var modelData
                                            readonly property bool avail: !!modelData.available
                                            readonly property bool checked: avail && win.isAppSelected(modelData.id)

                                            Layout.fillWidth: true
                                            Layout.preferredWidth: 0
                                            Layout.preferredHeight: 50
                                            implicitHeight: 50
                                            radius: Theme.radiusControl
                                            color: checked ? Theme.surfaceAlt : (appArea.containsMouse && avail ? Theme.surfaceHover : Theme.bg)
                                            border.color: checked ? Theme.borderFocus : Theme.border
                                            border.width: Theme.borderWidth
                                            opacity: avail ? 1.0 : 0.42

                                            Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.leftMargin: 12
                                                anchors.rightMargin: 12
                                                spacing: 10

                                                Rectangle {
                                                    implicitWidth: 14
                                                    implicitHeight: 14
                                                    Layout.preferredWidth: 14
                                                    Layout.preferredHeight: 14
                                                    radius: Theme.radiusInner
                                                    color: checked ? Theme.fg : "transparent"
                                                    border.color: checked ? Theme.fg : Theme.fgSubtle
                                                    border.width: 1

                                                    Text {
                                                        anchors.centerIn: parent
                                                        text: "x"
                                                        color: Theme.onAccent
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: 10
                                                        font.weight: Font.Bold
                                                        visible: checked
                                                    }
                                                }

                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 1

                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: modelData.name
                                                        color: Theme.fg
                                                        font.family: Theme.fontSans
                                                        font.pixelSize: Theme.fontSize
                                                        font.weight: Font.Medium
                                                        elide: Text.ElideRight
                                                    }

                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: avail ? modelData.description : "Unavailable"
                                                        color: Theme.fgSubtle
                                                        font.family: Theme.fontSans
                                                        font.pixelSize: 10
                                                        elide: Text.ElideRight
                                                    }
                                                }

                                                Rectangle {
                                                    implicitWidth: srcLabel.implicitWidth + 10
                                                    implicitHeight: 18
                                                    Layout.preferredWidth: implicitWidth
                                                    Layout.preferredHeight: 18
                                                    radius: Theme.radiusInner
                                                    color: Theme.surface
                                                    border.color: Theme.border
                                                    border.width: Theme.borderWidth

                                                    Text {
                                                        id: srcLabel
                                                        anchors.centerIn: parent
                                                        text: avail ? modelData.method : "n/a"
                                                        color: Theme.fgMuted
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: 10
                                                    }
                                                }
                                            }

                                            MouseArea {
                                                id: appArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                enabled: avail
                                                cursorShape: avail ? Qt.PointingHandCursor : Qt.ArrowCursor
                                                onClicked: win.toggleApp(modelData.id)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        ColumnLayout {
                            id: stepInstall
                            anchors.fill: parent
                            anchors.margins: 20
                            spacing: 12
                            visible: win.currentStep === 5

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 14
                                visible: win.installState === "review"

                                Text {
                                    text: "Review & Install"
                                    color: Theme.fg
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.sizeLg
                                    font.weight: Font.Medium
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    radius: Theme.radiusControl
                                    color: Theme.bg
                                    border.color: Theme.border
                                    border.width: Theme.borderWidth

                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 16
                                        spacing: 10

                                        Repeater {
                                            model: [
                                                { k: "Mode", v: win.diskMode === "full-disk" ? "Full disk (erase & format)" : "Dual-boot (preserve EFI)" },
                                                { k: "Target", v: win.diskMode === "full-disk" ? win.selectedDisk : ("EFI " + win.selectedEfi + " · Root " + win.selectedRoot) },
                                                { k: "Layout", v: "Btrfs (@, @home, @snapshots) · Snapper · Limine" },
                                                { k: "Account", v: win.usernameValue.trim() + "@" + win.hostnameValue.trim() },
                                                { k: "Region", v: win.timezoneValue + " · keymap " + win.keymapValue },
                                                { k: "Opt-in apps", v: win.selectedApps.length > 0 ? win.selectedApps.join(", ") : "None" }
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
                                    text: win.diskMode === "full-disk"
                                        ? ("Warning: all data on " + win.selectedDisk + " will be permanently erased.")
                                        : ("Warning: " + win.selectedRoot + " will be formatted as Btrfs.")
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
                                visible: win.installState !== "review"

                                RowLayout {
                                    Layout.fillWidth: true

                                    Text {
                                        text: win.installState === "done"
                                            ? "Installation complete"
                                            : (win.installState === "error" ? "Installation failed" : "Installing Veyra...")
                                        color: win.installState === "error" ? Theme.danger : Theme.fg
                                        font.family: Theme.fontSans
                                        font.pixelSize: Theme.sizeLg
                                        font.weight: Font.Medium
                                    }

                                    Item { Layout.fillWidth: true }

                                    Text {
                                        text: win.installPercent + "%"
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
                                        width: parent.width * (win.installPercent / 100.0)
                                        radius: 2
                                        color: win.installState === "error" ? Theme.danger : Theme.fg

                                        Behavior on width { NumberAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Repeater {
                                        model: win.installSteps

                                        delegate: RowLayout {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 16
                                            implicitHeight: 16
                                            spacing: 8

                                            Text {
                                                Layout.preferredWidth: 14
                                                text: modelData.status === "done"
                                                    ? "+"
                                                    : (modelData.status === "error" ? "!" : (modelData.status === "running" ? ">" : "."))
                                                color: modelData.status === "done"
                                                    ? Theme.success
                                                    : (modelData.status === "error" ? Theme.danger : (modelData.status === "running" ? Theme.fg : Theme.fgSubtle))
                                                font.family: Theme.fontMono
                                                font.pixelSize: Theme.sizeXs
                                                font.weight: Font.Bold
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                text: modelData.label
                                                color: modelData.status === "pending" ? Theme.fgSubtle : Theme.fg
                                                font.family: Theme.fontSans
                                                font.pixelSize: Theme.sizeXs
                                                elide: Text.ElideRight
                                            }

                                            Text {
                                                text: modelData.status
                                                color: modelData.status === "error" ? Theme.danger : Theme.fgSubtle
                                                font.family: Theme.fontMono
                                                font.pixelSize: Theme.sizeXs
                                            }
                                        }
                                    }
                                }

                                Text {
                                    visible: win.installWarnings.length > 0
                                    Layout.fillWidth: true
                                    text: "Warnings: " + win.installWarnings.join(" · ")
                                    color: Theme.warning
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.sizeXs
                                    maximumLineCount: 1
                                    elide: Text.ElideRight
                                }

                                Rectangle {
                                    visible: win.installError.length > 0
                                    Layout.fillWidth: true
                                    Layout.maximumHeight: 64
                                    Layout.preferredHeight: Math.min(64, installErrorText.implicitHeight + 14)
                                    implicitHeight: Math.min(64, installErrorText.implicitHeight + 14)
                                    radius: Theme.radiusInner
                                    color: Theme.bg
                                    border.color: Theme.danger
                                    border.width: Theme.borderWidth
                                    clip: true

                                    Text {
                                        id: installErrorText
                                        anchors.fill: parent
                                        anchors.margins: 7
                                        text: win.installError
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

                                    Rectangle {
                                        implicitWidth: logToggleLabel.implicitWidth + 16
                                        implicitHeight: 24
                                        Layout.preferredWidth: implicitWidth
                                        Layout.preferredHeight: 24
                                        radius: Theme.radiusInner
                                        color: logToggleArea.containsMouse ? Theme.surfaceAlt : "transparent"
                                        border.color: Theme.border
                                        border.width: Theme.borderWidth

                                        Text {
                                            id: logToggleLabel
                                            anchors.centerIn: parent
                                            text: win.showLogs ? "Hide logs" : "Show logs"
                                            color: Theme.fgMuted
                                            font.family: Theme.fontMono
                                            font.pixelSize: Theme.sizeXs
                                        }

                                        MouseArea {
                                            id: logToggleArea
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: win.showLogs = !win.showLogs
                                        }
                                    }

                                    Item { Layout.fillWidth: true }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    Layout.minimumHeight: 100
                                    visible: win.showLogs
                                    radius: Theme.radiusControl
                                    color: Theme.bg
                                    border.color: Theme.border
                                    border.width: Theme.borderWidth
                                    clip: true

                                    ListView {
                                        id: logList
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        model: win.installLogs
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
                                    visible: !win.showLogs
                                }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 56
                        implicitHeight: 56
                        color: "transparent"
                        visible: win.currentStep > 0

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

                            Rectangle {
                                visible: win.installState === "review" || win.installState === "error"
                                implicitWidth: 76
                                implicitHeight: 32
                                Layout.preferredWidth: 76
                                Layout.preferredHeight: 32
                                radius: Theme.radiusControl
                                color: backArea.containsMouse ? Theme.surfaceAlt : "transparent"
                                border.color: Theme.border
                                border.width: Theme.borderWidth

                                Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                                Text {
                                    anchors.centerIn: parent
                                    text: "Back"
                                    color: Theme.fg
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.sizeSm
                                }

                                MouseArea {
                                    id: backArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: win.goBack()
                                }
                            }

                            Item { Layout.fillWidth: true }

                            Rectangle {
                                visible: win.currentStep === 1 && !win.networkOnline && win.installState === "review"
                                implicitWidth: 76
                                implicitHeight: 32
                                Layout.preferredWidth: 76
                                Layout.preferredHeight: 32
                                radius: Theme.radiusControl
                                color: skipArea.containsMouse ? Theme.surfaceAlt : "transparent"
                                border.color: Theme.border
                                border.width: Theme.borderWidth

                                Text {
                                    anchors.centerIn: parent
                                    text: "Skip"
                                    color: Theme.fgMuted
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.sizeSm
                                }

                                MouseArea {
                                    id: skipArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: win.goNext()
                                }
                            }

                            Rectangle {
                                visible: win.currentStep > 0 && win.currentStep < 5 && win.installState === "review"
                                readonly property bool enabledStep: win.canProceedFromStep(win.currentStep)
                                readonly property bool primaryLook: win.currentStep !== 1 || win.networkOnline
                                implicitWidth: 108
                                implicitHeight: 32
                                Layout.preferredWidth: 108
                                Layout.preferredHeight: 32
                                radius: Theme.radiusControl
                                color: !enabledStep
                                    ? Theme.surfaceAlt
                                    : (primaryLook
                                        ? (nextArea.containsMouse ? "#ffffff" : Theme.fg)
                                        : (nextArea.containsMouse ? Theme.surfaceAlt : Theme.bg))
                                border.color: (!enabledStep || !primaryLook) ? Theme.border : "transparent"
                                border.width: Theme.borderWidth

                                Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                                Text {
                                    anchors.centerIn: parent
                                    text: "Continue"
                                    color: !parent.enabledStep
                                        ? Theme.fgSubtle
                                        : (parent.primaryLook ? Theme.onAccent : Theme.fg)
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.sizeSm
                                    font.weight: Font.Medium
                                }

                                MouseArea {
                                    id: nextArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    enabled: parent.enabledStep
                                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                    onClicked: win.goNext()
                                }
                            }

                            Rectangle {
                                visible: win.currentStep === 5 && win.installState === "review"
                                readonly property bool canInstall: win.canProceedFromStep(2) && win.canProceedFromStep(3)
                                implicitWidth: 132
                                implicitHeight: 32
                                Layout.preferredWidth: 132
                                Layout.preferredHeight: 32
                                radius: Theme.radiusControl
                                color: !canInstall
                                    ? Theme.surfaceAlt
                                    : (installBtnArea.containsMouse ? "#ffffff" : Theme.fg)
                                border.color: !canInstall ? Theme.border : "transparent"
                                border.width: Theme.borderWidth

                                Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                                Text {
                                    anchors.centerIn: parent
                                    text: "Install Veyra"
                                    color: parent.canInstall ? Theme.onAccent : Theme.fgSubtle
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.sizeSm
                                    font.weight: Font.Medium
                                }

                                MouseArea {
                                    id: installBtnArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    enabled: parent.canInstall
                                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                    onClicked: win.startInstall()
                                }
                            }

                            Rectangle {
                                visible: win.installState === "error"
                                implicitWidth: 112
                                implicitHeight: 32
                                Layout.preferredWidth: 112
                                Layout.preferredHeight: 32
                                radius: Theme.radiusControl
                                color: openTermArea.containsMouse ? Theme.surfaceAlt : "transparent"
                                border.color: Theme.border
                                border.width: Theme.borderWidth

                                Text {
                                    anchors.centerIn: parent
                                    text: "Open terminal"
                                    color: Theme.fg
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.sizeSm
                                }

                                MouseArea {
                                    id: openTermArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: Quickshell.execDetached(["ghostty"])
                                }
                            }

                            Rectangle {
                                visible: win.installState === "error"
                                implicitWidth: 88
                                implicitHeight: 32
                                Layout.preferredWidth: 88
                                Layout.preferredHeight: 32
                                radius: Theme.radiusControl
                                color: retryArea.containsMouse ? "#ffffff" : Theme.fg

                                Text {
                                    anchors.centerIn: parent
                                    text: "Retry"
                                    color: Theme.onAccent
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.sizeSm
                                    font.weight: Font.Medium
                                }

                                MouseArea {
                                    id: retryArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: win.startInstall()
                                }
                            }

                            Rectangle {
                                visible: win.installState === "done"
                                implicitWidth: 120
                                implicitHeight: 32
                                Layout.preferredWidth: 120
                                Layout.preferredHeight: 32
                                radius: Theme.radiusControl
                                color: rebootNowArea.containsMouse ? "#ffffff" : Theme.fg

                                Text {
                                    anchors.centerIn: parent
                                    text: "Reboot now"
                                    color: Theme.onAccent
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.sizeSm
                                    font.weight: Font.Medium
                                }

                                MouseArea {
                                    id: rebootNowArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: Quickshell.execDetached(["systemctl", "reboot"])
                                }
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

                    delegate: Rectangle {
                        required property var modelData
                        implicitWidth: cornerLabel.implicitWidth + 14
                        implicitHeight: 26
                        Layout.preferredWidth: implicitWidth
                        Layout.preferredHeight: 26
                        radius: Theme.radiusControl
                        color: cornerArea.containsMouse ? Theme.surface : "transparent"
                        border.color: cornerArea.containsMouse ? Theme.border : "transparent"
                        border.width: Theme.borderWidth

                        Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                        Text {
                            id: cornerLabel
                            anchors.centerIn: parent
                            text: modelData.label
                            color: cornerArea.containsMouse ? Theme.fg : Theme.fgMuted
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.sizeXs
                        }

                        MouseArea {
                            id: cornerArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (modelData.id === "terminal") {
                                    Quickshell.execDetached(["ghostty"])
                                } else if (modelData.id === "tui") {
                                    win.launchTuiFallback()
                                } else if (modelData.id === "reboot") {
                                    Quickshell.execDetached(["systemctl", "reboot"])
                                } else if (modelData.id === "poweroff") {
                                    Quickshell.execDetached(["systemctl", "poweroff"])
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
