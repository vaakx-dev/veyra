.pragma library

var DEFAULT_TIMEZONES = [
    "UTC", "America/New_York", "America/Chicago", "America/Denver",
    "America/Los_Angeles", "America/Toronto", "America/Sao_Paulo",
    "Europe/London", "Europe/Berlin", "Europe/Paris", "Europe/Amsterdam",
    "Europe/Stockholm", "Europe/Warsaw", "Asia/Tokyo", "Asia/Seoul",
    "Asia/Singapore", "Asia/Kolkata", "Australia/Sydney",
    "Australia/Melbourne", "Pacific/Auckland"
]

var DEFAULT_KEYMAPS = [
    "us", "uk", "de", "fr", "es", "it", "pt", "br",
    "se", "no", "dk", "pl", "ru", "jp", "dvorak", "colemak"
]

function initialInstallSteps() {
    return [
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

function formatVendor(raw) {
    if (!raw) return "Unknown"
    var s = String(raw).toLowerCase()
    if (s === "intel") return "Intel"
    if (s === "amd") return "AMD"
    if (s === "nvidia") return "NVIDIA"
    return String(raw).charAt(0).toUpperCase() + String(raw).slice(1)
}

function flattenPartitions(diskList, topPartitions) {
    var out = []
    var seen = ({})
    var sources = []
    if (Array.isArray(topPartitions)) sources.push(topPartitions)
    if (Array.isArray(diskList)) {
        for (var i = 0; i < diskList.length; i++) {
            var kids = diskList[i] && (diskList[i].partitions || diskList[i].children)
            if (Array.isArray(kids)) sources.push(kids)
        }
    }
    for (var s = 0; s < sources.length; s++) {
        for (var j = 0; j < sources[s].length; j++) {
            var p = sources[s][j]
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
    var fstype = String(part.fstype || "").toLowerCase()
    var ptype = String(part.parttypename || part.label || "").toLowerCase()
    return ptype.indexOf("efi") !== -1 || fstype === "vfat" || fstype === "fat32"
}

function resolveFirmware(hw, data, fallback) {
    if (hw.is_uefi !== undefined) return hw.is_uefi ? "UEFI" : "BIOS"
    if (hw.uefi !== undefined) return hw.uefi ? "UEFI" : "BIOS"
    if (data.is_uefi !== undefined) return data.is_uefi ? "UEFI" : "BIOS"
    if (data.uefi !== undefined) return data.uefi ? "UEFI" : "BIOS"
    if (data.firmware) return String(data.firmware).toUpperCase()
    if (data.boot_mode) return String(data.boot_mode).toUpperCase()
    return fallback
}

function normalizeApps(rawApps) {
    var out = []
    for (var i = 0; i < rawApps.length; i++) {
        var a = rawApps[i]
        if (!a || !a.id) continue
        var src = String(a.source || a.method || "pacman")
        var avail = a.available !== undefined
            ? !!a.available
            : (a.status !== "unavailable" && src !== "placeholder")
        out.push({
            id: String(a.id),
            name: String(a.name || a.id),
            method: src,
            category: String(a.category || ""),
            description: String(a.description || ""),
            available: avail
        })
    }
    return out
}

function normalizeProbe(data, current) {
    var hw = data.hardware || {}
    var gpus = Array.isArray(hw.gpu_vendors) ? hw.gpu_vendors : []
    var gpuSummary = gpus.length > 0 ? gpus.map(formatVendor).join(" + ") : "Generic"
    var net = data.network || {}
    var online = net.online !== undefined
        ? !!net.online
        : (data.online !== undefined ? !!data.online : current.networkOnline)

    var disks = Array.isArray(data.disks) ? data.disks : []
    var selectedDisk = current.selectedDisk
    if (selectedDisk.length === 0 && disks.length > 0 && disks[0].path) {
        selectedDisk = String(disks[0].path)
    }

    var partitions = flattenPartitions(disks, data.partitions)
    var selectedEfi = current.selectedEfi
    if (selectedEfi.length === 0) {
        for (var i = 0; i < partitions.length; i++) {
            if (isEfiPartition(partitions[i])) {
                selectedEfi = String(partitions[i].path)
                break
            }
        }
    }
    var selectedRoot = current.selectedRoot
    if (selectedRoot.length === 0) {
        for (var j = 0; j < partitions.length; j++) {
            if (String(partitions[j].path) !== selectedEfi) {
                selectedRoot = String(partitions[j].path)
                break
            }
        }
    }

    var rawApps = Array.isArray(data.apps) ? data.apps : (Array.isArray(data.catalog) ? data.catalog : [])
    return {
        cpuSummary: formatVendor(hw.cpu_vendor || data.cpu_vendor || "unknown"),
        gpuSummary: gpuSummary,
        firmwareSummary: resolveFirmware(hw, data, current.firmwareSummary),
        formFactorSummary: (hw.is_laptop || data.is_laptop) ? "Laptop" : "Desktop",
        networkOnline: online,
        networkType: String(net.type || net.connection_type || net.mode || ""),
        networkSsid: String(net.active_name || net.ssid || net.connection || net.active || ""),
        disks: disks,
        selectedDisk: selectedDisk,
        partitions: partitions,
        selectedEfi: selectedEfi,
        selectedRoot: selectedRoot,
        timezones: (Array.isArray(data.timezones) && data.timezones.length > 0) ? data.timezones : current.timezones,
        timezoneValue: (data.default_timezone && String(data.default_timezone).length > 0) ? String(data.default_timezone) : current.timezoneValue,
        keymaps: (Array.isArray(data.keymaps) && data.keymaps.length > 0) ? data.keymaps : current.keymaps,
        appCatalog: normalizeApps(rawApps)
    }
}

function filterTimezones(timezones, query) {
    var q = String(query || "").trim().toLowerCase()
    if (q.length === 0) return timezones.slice(0, 60)
    var out = []
    for (var i = 0; i < timezones.length; i++) {
        var tz = String(timezones[i])
        if (tz.toLowerCase().indexOf(q) !== -1) {
            out.push(tz)
            if (out.length >= 60) break
        }
    }
    return out
}

function isValidUsername(name) {
    return /^[a-z_][a-z0-9_-]{0,31}$/.test(name)
}

function isValidHostname(host) {
    return /^[a-zA-Z0-9][a-zA-Z0-9-]{0,62}$/.test(host)
}

function canProceedFromStep(step, s) {
    if (step === 0 || step === 1 || step === 4) return true
    if (step === 2) {
        if (s.diskMode === "full-disk") return s.selectedDisk.length > 0
        return s.selectedEfi.length > 0 && s.selectedRoot.length > 0 && s.selectedEfi !== s.selectedRoot
    }
    if (step === 3) {
        return isValidHostname(s.hostnameValue.trim())
            && isValidUsername(s.usernameValue.trim())
            && s.passwordValue.length > 0
            && s.passwordValue === s.confirmPasswordValue
            && s.timezoneValue.trim().length > 0
            && s.keymapValue.trim().length > 0
    }
    return false
}

function updateStepList(steps, stepId, stepLabel, status) {
    var copy = steps.slice()
    var found = false
    for (var i = 0; i < copy.length; i++) {
        if (copy[i].id === stepId || (stepLabel && copy[i].label === stepLabel)) {
            copy[i] = { id: copy[i].id, label: stepLabel || copy[i].label, status: status }
            found = true
            break
        }
    }
    if (!found && (stepId || stepLabel)) {
        copy.push({ id: stepId || String(copy.length), label: stepLabel || stepId, status: status })
    }
    return copy
}

function markSteps(steps, skipError, onlyRunning, nextStatus) {
    var copy = steps.slice()
    var changed = false
    for (var i = 0; i < copy.length; i++) {
        var match = onlyRunning ? copy[i].status === "running" : (!skipError || copy[i].status !== "error")
        if (match) {
            copy[i] = { id: copy[i].id, label: copy[i].label, status: nextStatus }
            changed = true
        }
    }
    return { steps: copy, changed: changed }
}

function parsePercent(parsed) {
    if (parsed.percent !== undefined && !isNaN(Number(parsed.percent))) {
        return Math.max(0, Math.min(100, Math.round(Number(parsed.percent))))
    }
    if (parsed.progress !== undefined && !isNaN(Number(parsed.progress))) {
        var p = Number(parsed.progress)
        return Math.max(0, Math.min(100, Math.round(p <= 1 ? p * 100 : p)))
    }
    return -1
}

function parseJsonLine(rawLine) {
    var trimmed = (rawLine || "").trim()
    if (trimmed.length === 0) return null
    if (trimmed.charAt(0) === "{") {
        try {
            var parsed = JSON.parse(trimmed)
            if (parsed && typeof parsed === "object") return { trimmed: trimmed, json: parsed }
        } catch (e) {}
    }
    return { trimmed: trimmed, json: null }
}
