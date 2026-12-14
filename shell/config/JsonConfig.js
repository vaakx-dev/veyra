.pragma library

function expandHome(path, homeDir) {
    if (!path) return ""
    if (path === "~") return homeDir
    if (path.indexOf("~/") === 0) return homeDir + path.slice(1)
    return path
}

function mergeSection(a, b) {
    const out = Object.assign({}, a || {})
    if (!b || typeof b !== "object") return out
    const keys = Object.keys(b)
    for (let i = 0; i < keys.length; i++) {
        const k = keys[i]
        const v = b[k]
        if (v !== null && v !== undefined && typeof v === "object" && !Array.isArray(v)) {
            out[k] = mergeSection(out[k], v)
        } else if (v !== undefined) {
            out[k] = v
        }
    }
    return out
}

function parseJsonObject(raw, label) {
    try {
        const parsed = raw && raw.trim().length > 0 ? JSON.parse(raw) : {}
        return parsed && typeof parsed === "object" ? parsed : {}
    } catch (e) {
        console.warn(label + ":", e)
        return null
    }
}

function nestedKeys(data, section, keys, fallback) {
    if (data && data[section]) {
        for (let i = 0; i < keys.length; i++) {
            const v = data[section][keys[i]]
            if (v !== undefined && v !== null) return v
        }
    }
    return fallback
}

function toQmlColor(val) {
    if (typeof val !== "string") return val
    if (val.length === 9 && val.charAt(0) === "#") {
        return "#" + val.slice(7, 9) + val.slice(1, 7)
    }
    return val
}
