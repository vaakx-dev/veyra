import QtQuick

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
    property var timezones: [
        "UTC", "America/New_York", "America/Chicago", "America/Denver",
        "America/Los_Angeles", "America/Toronto", "America/Sao_Paulo",
        "Europe/London", "Europe/Berlin", "Europe/Paris", "Europe/Amsterdam",
        "Europe/Stockholm", "Europe/Warsaw", "Asia/Tokyo", "Asia/Seoul",
        "Asia/Singapore", "Asia/Kolkata", "Australia/Sydney",
        "Australia/Melbourne", "Pacific/Auckland"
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
        const sources = []
        if (Array.isArray(topPartitions)) sources.push(topPartitions)
        if (Array.isArray(diskList)) {
            for (let i = 0; i < diskList.length; i++) {
                const kids = diskList[i] && (diskList[i].partitions || diskList[i].children)
                if (Array.isArray(kids)) sources.push(kids)
            }
        }
        for (let i = 0; i < sources.length; i++) {
            for (let j = 0; j < sources[i].length; j++) {
                const p = sources[i][j]
                if (p && p.path && !seen[p.path]) {
                    seen[p.path] = true
                    out.push(p)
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

        if (hw.is_uefi !== undefined) firmwareSummary = hw.is_uefi ? "UEFI" : "BIOS"
        else if (hw.uefi !== undefined) firmwareSummary = hw.uefi ? "UEFI" : "BIOS"
        else if (data.is_uefi !== undefined) firmwareSummary = data.is_uefi ? "UEFI" : "BIOS"
        else if (data.uefi !== undefined) firmwareSummary = data.uefi ? "UEFI" : "BIOS"
        else if (data.firmware) firmwareSummary = String(data.firmware).toUpperCase()
        else if (data.boot_mode) firmwareSummary = String(data.boot_mode).toUpperCase()

        formFactorSummary = (hw.is_laptop || data.is_laptop) ? "Laptop" : "Desktop"

        const net = data.network || {}
        if (net.online !== undefined) networkOnline = !!net.online
        else if (data.online !== undefined) networkOnline = !!data.online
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

        if (Array.isArray(data.timezones) && data.timezones.length > 0) timezones = data.timezones
        if (data.default_timezone && String(data.default_timezone).length > 0) timezoneValue = String(data.default_timezone)
        if (Array.isArray(data.keymaps) && data.keymaps.length > 0) keymaps = data.keymaps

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

    function isAppSelected(appId) { return selectedApps.indexOf(appId) !== -1 }

    function toggleApp(appId) {
        const copy = selectedApps.slice()
        const idx = copy.indexOf(appId)
        if (idx === -1) copy.push(appId)
        else copy.splice(idx, 1)
        selectedApps = copy
    }

    function isValidUsername(name) { return /^[a-z_][a-z0-9_-]{0,31}$/.test(name) }
    function isValidHostname(host) { return /^[a-zA-Z0-9][a-zA-Z0-9-]{0,62}$/.test(host) }
    function hostnameInvalid() { return !isValidHostname(hostnameValue.trim()) }
    function usernameInvalid() {
        const u = usernameValue.trim()
        return u.length > 0 && !isValidUsername(u)
    }
    function passwordMismatch() { return confirmPasswordValue.length > 0 && passwordValue !== confirmPasswordValue }

    function selectTopTimezone() {
        const list = filteredTimezones()
        if (list.length > 0) timezoneValue = list[0]
    }

    function canProceedFromStep(step) {
        if (step === 0 || step === 1 || step === 4) return true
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
        return false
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

    function beginInstallState() {
        installState = "running"
        installPercent = 2
        installError = ""
        installWarnings = []
        installLogs = []
        installSteps = [
            { id: "1", label: "Partitioning & formatting disk", status: "pending" },
            { id: "2", label: "Installing base system", status: "pending" },
            { id: "3", label: "Generating filesystem table (fstab)", status: "pending" },
            { id: "4", label: "Writing system configuration", status: "pending" },
            { id: "5", label: "Installing Limine bootloader", status: "pending" },
            { id: "6", label: "Configuring system & user", status: "pending" },
            { id: "7", label: "Installing opt-in applications", status: "pending" },
            { id: "8", label: "Finalizing installation", status: "pending" }
        ]
    }

    function appendLog(line) {
        if (!line) return
        const next = installLogs.slice()
        next.push(line)
        if (next.length > 300) next.splice(0, next.length - 300)
        installLogs = next
    }

    function updateStepStatus(stepId, stepLabel, status) {
        const copy = installSteps.slice()
        let found = false
        for (let i = 0; i < copy.length; i++) {
            if (copy[i].id === stepId || (stepLabel && copy[i].label === stepLabel)) {
                copy[i] = { id: copy[i].id, label: stepLabel || copy[i].label, status: status }
                found = true
                break
            }
        }
        if (!found && (stepId || stepLabel)) {
            copy.push({ id: stepId || String(copy.length), label: stepLabel || stepId, status: status })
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
        if (changed) installSteps = copy
    }

    function markAllStepsDone(skipError) {
        const copy = installSteps.slice()
        for (let i = 0; i < copy.length; i++) {
            if (!skipError || copy[i].status !== "error") {
                copy[i] = { id: copy[i].id, label: copy[i].label, status: "done" }
            }
        }
        installSteps = copy
    }

    function handleInstallEvent(rawLine) {
        const trimmed = (rawLine || "").trim()
        if (trimmed.length === 0) return
        let parsed = null
        if (trimmed.charAt(0) === "{") {
            try { parsed = JSON.parse(trimmed) } catch (e) { parsed = null }
        }
        if (!parsed || typeof parsed !== "object") {
            appendLog(trimmed)
            return
        }

        const kind = String(parsed.event || parsed.type || "").toLowerCase()
        if (parsed.percent !== undefined && !isNaN(Number(parsed.percent))) {
            const pct = Math.max(0, Math.min(100, Math.round(Number(parsed.percent))))
            if (pct > installPercent) installPercent = pct
        } else if (parsed.progress !== undefined && !isNaN(Number(parsed.progress))) {
            const p = Number(parsed.progress)
            const pct = Math.max(0, Math.min(100, Math.round(p <= 1 ? p * 100 : p)))
            if (pct > installPercent) installPercent = pct
        }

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
            markAllStepsDone(true)
            appendLog(String(parsed.message || "Installation complete."))
        } else if (parsed.message) {
            appendLog(String(parsed.message))
        }
    }
}
