.pragma library

function scoreItem(item, q) {
    if (!q) return 1
    const label = (item.label || "").toLowerCase()
    const category = (item.category || "").toLowerCase()
    const keywords = (item.keywords || "").toLowerCase()
    const keys = (item.keys || "").toLowerCase()
    const shortcut = (item.shortcut || "").toLowerCase()

    if (label === q) return 100
    if (label.indexOf(q) === 0) return 85
    if (label.indexOf(q) !== -1) return 65
    if (keys && keys.indexOf(q) !== -1) return 60
    if (category.indexOf(q) === 0) return 55
    if (category.indexOf(q) !== -1) return 45
    if (keywords.indexOf(q) !== -1) return 35
    if (shortcut && shortcut.indexOf(q) !== -1) return 25
    return 0
}

function scoreApp(entry, q) {
    if (!q) return 1
    const name = (entry.name || "").toLowerCase()
    const generic = (entry.genericName || "").toLowerCase()
    const comment = (entry.comment || "").toLowerCase()
    const keywords = Array.isArray(entry.keywords) ? entry.keywords.join(" ").toLowerCase() : ""

    if (name === q) return 100
    if (name.indexOf(q) === 0) return 80
    if (name.indexOf(q) !== -1) return 60
    if (generic.indexOf(q) !== -1) return 40
    if (keywords.indexOf(q) !== -1) return 30
    if (comment.indexOf(q) !== -1) return 20
    return 0
}

function filterItems(entries, rawQuery, extraScored) {
    const q = (rawQuery || "").trim().toLowerCase()
    const scored = []

    for (let i = 0; i < entries.length; i++) {
        const item = entries[i]
        const score = scoreItem(item, q)
        if (score > 0) scored.push({ item: item, score: score, order: i })
    }

    if (extraScored && extraScored.length) {
        for (let i = 0; i < extraScored.length; i++) {
            const extra = extraScored[i]
            scored.push({ item: extra.item, score: extra.score, order: entries.length + scored.length })
        }
    }

    if (q.length > 0) {
        scored.sort(function(a, b) {
            if (a.score !== b.score) return b.score - a.score
            return a.order - b.order
        })
    }

    return scored.map(function(row) { return row.item })
}

function sortByScoreAndName(scored) {
    scored.sort(function(a, b) {
        if (a.score !== b.score) return b.score - a.score
        if (a.name < b.name) return -1
        if (a.name > b.name) return 1
        return 0
    })
    return scored
}

function resolveShortcutKeys(keys, remaps) {
    if (!remaps || !Object.keys(remaps).length) return keys
    const keyNames = {
        Enter: "Return", Esc: "Escape", "[": "BracketLeft", "]": "BracketRight",
        ",": "Comma", "-": "Minus", "=": "Equal", PageUp: "Page_Up", PageDown: "Page_Down"
    }
    const slashIdx = keys.indexOf(" / ")
    const base = keys.slice(0, slashIdx >= 0 ? slashIdx : keys.length)
    const prefix = base.slice(0, base.lastIndexOf("+") + 1)
    let parts = keys.split(" / ").map(function(key, i) {
        return i && !key.includes("+") ? prefix + key : key
    })
    if (base.endsWith("1..9")) parts = Array.from({ length: 9 }, function(_, i) { return prefix + (i + 1) })
    if (base === "XF86AudioRaise") parts = ["XF86AudioRaiseVolume", "XF86AudioLowerVolume"]
    if (base === "XF86MonBrightnessUp") parts = [base, "XF86MonBrightnessDown"]

    let changed = false
    const mapped = parts.map(function(part) {
        const code = part.split("+").map(function(k) { return keyNames[k] || k }).join("+").replace(/^Super[+]/, "Mod+")
        if (!remaps[code]) return part
        changed = true
        return remaps[code].replace(/^Mod[+]/, "Super+")
    })
    return changed ? mapped.join(" / ") : keys
}

function parseCliphistLines(text) {
    const rows = []
    for (const line of text.split("\n")) {
        const match = /^(\d+)\t(.*)$/.exec(line)
        if (match) rows.push({ clipId: match[1], label: match[2] || "Empty preview" })
    }
    return rows
}
