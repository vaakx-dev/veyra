import QtQuick
import "OnboardingHelpers.js" as Helpers

QtObject {
    id: state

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
    property var timezones: Helpers.DEFAULT_TIMEZONES
    property string keymapValue: "us"
    property var keymaps: Helpers.DEFAULT_KEYMAPS

    property var appCatalog: []
    property var selectedApps: []

    property string installState: "review"
    property int installPercent: 0
    property string installError: ""
    property var installSteps: []
    property var installWarnings: []
    property var installLogs: []
    property bool showLogs: false

    function isEfiPartition(part) { return Helpers.isEfiPartition(part) }

    function applyProbeData(data) {
        if (!data || typeof data !== "object") return
        const next = Helpers.normalizeProbe(data, state)
        cpuSummary = next.cpuSummary
        gpuSummary = next.gpuSummary
        firmwareSummary = next.firmwareSummary
        formFactorSummary = next.formFactorSummary
        networkOnline = next.networkOnline
        networkType = next.networkType
        networkSsid = next.networkSsid
        disks = next.disks
        selectedDisk = next.selectedDisk
        partitions = next.partitions
        selectedEfi = next.selectedEfi
        selectedRoot = next.selectedRoot
        timezones = next.timezones
        timezoneValue = next.timezoneValue
        keymaps = next.keymaps
        appCatalog = next.appCatalog
    }

    function filteredTimezones() { return Helpers.filterTimezones(timezones, timezoneFilter) }
    function isAppSelected(appId) { return selectedApps.indexOf(appId) !== -1 }

    function toggleApp(appId) {
        const copy = selectedApps.slice()
        const idx = copy.indexOf(appId)
        if (idx === -1) copy.push(appId)
        else copy.splice(idx, 1)
        selectedApps = copy
    }

    function hostnameInvalid() { return !Helpers.isValidHostname(hostnameValue.trim()) }
    function usernameInvalid() {
        const u = usernameValue.trim()
        return u.length > 0 && !Helpers.isValidUsername(u)
    }
    function passwordMismatch() { return confirmPasswordValue.length > 0 && passwordValue !== confirmPasswordValue }

    function selectTopTimezone() {
        const list = filteredTimezones()
        if (list.length > 0) timezoneValue = list[0]
    }

    function canProceedFromStep(step) { return Helpers.canProceedFromStep(step, state) }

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

    function beginInstallState() {
        installState = "running"
        installPercent = 2
        installError = ""
        installWarnings = []
        installLogs = []
        installSteps = Helpers.initialInstallSteps()
    }

    function appendLog(line) {
        if (!line) return
        const next = installLogs.slice()
        next.push(line)
        if (next.length > 300) next.splice(0, next.length - 300)
        installLogs = next
    }

    function updateStepStatus(stepId, stepLabel, status) {
        installSteps = Helpers.updateStepList(installSteps, stepId, stepLabel, status)
    }

    function markRunningStepsError() {
        const res = Helpers.markSteps(installSteps, false, true, "error")
        if (res.changed) installSteps = res.steps
    }

    function markAllStepsDone(skipError) {
        installSteps = Helpers.markSteps(installSteps, skipError, false, "done").steps
    }

    function handleInstallEvent(rawLine) {
        const entry = Helpers.parseJsonLine(rawLine)
        if (!entry) return
        if (!entry.json) {
            appendLog(entry.trimmed)
            return
        }
        const parsed = entry.json
        const pct = Helpers.parsePercent(parsed)
        if (pct > installPercent) installPercent = pct

        const kind = String(parsed.event || parsed.type || "").toLowerCase()
        if (kind === "progress") {
            if (parsed.message) appendLog(String(parsed.message))
            return
        }
        if (kind === "step" || parsed.step || parsed.status) {
            const sid = parsed.index !== undefined ? String(parsed.index) : String(parsed.step || parsed.id || "")
            const slabel = String(parsed.label || parsed.title || parsed.message || sid)
            const st = String(parsed.status || "running").toLowerCase()
            if (sid || slabel) updateStepStatus(sid, slabel, st)
            if (parsed.index !== undefined && parsed.total !== undefined && Number(parsed.total) > 0) {
                const idx = Number(parsed.index)
                const completed = st === "done" ? idx : Math.max(0, idx - 0.5)
                const stepPct = Math.max(2, Math.min(99, Math.round((completed / Number(parsed.total)) * 100)))
                if (stepPct > installPercent) installPercent = stepPct
            }
            if (parsed.message) appendLog(String(parsed.message))
        } else if (kind === "log") {
            appendLog(String(parsed.message || parsed.line || parsed.text || entry.trimmed))
        } else if (kind === "warn" || kind === "warning") {
            const warnMsg = String(parsed.message || parsed.warning || entry.trimmed)
            installWarnings = installWarnings.concat([warnMsg])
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
            markAllStepsDone(true)
            appendLog(String(parsed.message || "Installation complete."))
        } else if (parsed.message) {
            appendLog(String(parsed.message))
        }
    }
}
