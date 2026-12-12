import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import "../config"

PanelWindow {
    id: overlay

    signal triggerLauncher()
    signal triggerPalette()
    signal triggerSettings()
    signal triggerSpaces()
    signal triggerToggleBar()
    signal clearNotifications()
    signal triggerLock()

    property bool opened: false
    readonly property alias query: panel.query
    property var filtered: []

    property var remaps: ({})
    FileView {
        path: Config.userDir+"/shortcuts.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try { overlay.remaps=JSON.parse(text()) }
            catch (_) { overlay.remaps=({}) }
            if (overlay.opened) overlay.refreshFiltered()
        }
        onLoadFailed: overlay.remaps=({})
    }
    function resolved(keys) {
        if (!Object.keys(remaps).length) return keys
        const names={Enter:"Return",Esc:"Escape","[":"BracketLeft","]":"BracketRight",",":"Comma",
            "-":"Minus","=":"Equal",PageUp:"Page_Up",PageDown:"Page_Down"}
        const base=keys.slice(0,keys.indexOf(" / ")>=0?keys.indexOf(" / "):keys.length)
        const prefix=base.slice(0,base.lastIndexOf("+")+1)
        let parts=keys.split(" / ").map((key,i)=>i && !key.includes("+") ? prefix+key : key)
        if (base.endsWith("1..9")) parts=Array.from({length:9},(_,i)=>prefix+(i+1))
        if (base==="XF86AudioRaise") parts=["XF86AudioRaiseVolume","XF86AudioLowerVolume"]
        if (base==="XF86MonBrightnessUp") parts=[base,"XF86MonBrightnessDown"]
        let changed=false
        const mapped=parts.map(part=>{
            const code=part.split("+").map(k=>names[k]||k).join("+").replace(/^Super[+]/,"Mod+")
            if (!remaps[code]) return part
            changed=true
            return remaps[code].replace(/^Mod[+]/,"Super+")
        })
        return changed ? mapped.join(" / ") : keys
    }
    readonly property var shortcuts: defaults.map(item=>Object.assign({},item,{keys:resolved(item.keys)}))
    readonly property var defaults: [
        {
            category: "Core",
            label: "Open App Launcher",
            keys: "Super+Space",
            keywords: "apps launch menu search programs",
            action: "launcher"
        },
        {
            category: "Core",
            label: "Command Palette",
            keys: "Super+Alt+Space / Super+Shift+P",
            keywords: "commands actions palette theme layout",
            action: "palette"
        },
        {
            category: "Core",
            label: "Hotkeys & Learn Overlay",
            keys: "Super+K",
            keywords: "keybindings shortcuts help cheat sheet learn"
        },
        {
            category: "Core",
            label: "Toggle Top Bar",
            keys: "Super+Shift+Space",
            keywords: "bar waybar panel hide show",
            action: "toggleBar"
        },
        {
            category: "Core",
            label: "Open Terminal",
            keys: "Super+Enter",
            keywords: "ghostty shell console tty",
            cmd: ["ghostty"]
        },
        {
            category: "Core",
            label: "Copy / Cut / Paste",
            keys: "Super+C / X / V",
            keywords: "clipboard terminal selection"
        },
        {
            category: "Core",
            label: "Clipboard History",
            keys: "Super+Ctrl+V",
            keywords: "clipboard search paste",
            cmd: ["qs", "-c", "veyra", "ipc", "call", "palette", "clipboard"]
        },
        {
            category: "Core",
            label: "Close Window",
            keys: "Super+W",
            keywords: "kill quit close app",
            cmd: ["niri", "msg", "action", "close-window"]
        },
        {
            category: "Windows",
            label: "Toggle Floating",
            keys: "Super+T",
            keywords: "float tile window",
            cmd: ["niri", "msg", "action", "toggle-window-floating"]
        },
        {
            category: "Windows",
            label: "Fullscreen Window",
            keys: "Super+F",
            keywords: "fullscreen expand window",
            cmd: ["niri", "msg", "action", "fullscreen-window"]
        },
        {
            category: "Windows",
            label: "Maximize Column",
            keys: "Super+Alt+F",
            keywords: "maximize width column expand",
            cmd: ["niri", "msg", "action", "maximize-column"]
        },
        {
            category: "Windows",
            label: "Cycle Column Width",
            keys: "Super+R",
            keywords: "preset resize width proportion",
            cmd: ["niri", "msg", "action", "switch-preset-column-width"]
        },
        {
            category: "Windows",
            label: "Center Column",
            keys: "Super+Shift+C",
            keywords: "align middle focus",
            cmd: ["niri", "msg", "action", "center-column"]
        },
        {
            category: "Windows",
            label: "Toggle Overview",
            keys: "Super+O",
            keywords: "expose zoom workspaces",
            cmd: ["niri", "msg", "action", "toggle-overview"]
        },
        {
            category: "Windows",
            label: "Focus Column Left / Right",
            keys: "Super+Left / Right",
            keywords: "navigate focus arrows column"
        },
        {
            category: "Windows",
            label: "Move Column Left / Right",
            keys: "Super+Shift+Left / Right",
            keywords: "swap reorder move column"
        },
        {
            category: "Windows",
            label: "Consume / Expel Window",
            keys: "Super+[ / ]",
            keywords: "stack group bracket merge split"
        },
        {
            category: "Windows",
            label: "Resize Column -10% / +10%",
            keys: "Super+- / =",
            keywords: "shrink grow width minus equal"
        },
        {
            category: "Workspaces",
            label: "Focus Workspace Up / Down",
            keys: "Super+Up / Down",
            keywords: "switch workspace arrows vertical"
        },
        {
            category: "Workspaces",
            label: "Focus Workspace Page Up / Down",
            keys: "Super+PageUp / PageDown",
            keywords: "switch workspace scroll page"
        },
        {
            category: "Workspaces",
            label: "Move Column to Workspace Up / Down",
            keys: "Super+Shift+Up / Down",
            keywords: "send column workspace vertical"
        },
        {
            category: "Workspaces",
            label: "Focus Workspace 1-9",
            keys: "Super+1..9",
            keywords: "jump number desktop workspace"
        },
        {
            category: "Workspaces",
            label: "Move Column to Workspace 1-9",
            keys: "Super+Shift+1..9",
            keywords: "send move number desktop workspace"
        },
        {
            category: "Panels & Tools",
            label: "Settings",
            keys: "Super+,",
            keywords: "preferences config desktop comma",
            action: "settings"
        },
        {
            category: "Panels & Tools",
            label: "Agent Spaces",
            keys: "Super+Tab",
            keywords: "spaces tmux container agents",
            action: "spaces"
        },
        {
            category: "Panels & Tools",
            label: "Clear Notifications",
            keys: "Super+Shift+N",
            keywords: "dismiss alerts toast notifications",
            action: "clearNotifications"
        },
        {
            category: "Capture & Media",
            label: "Screenshot Region",
            keys: "Print / Super+Shift+S",
            keywords: "capture area snip screenshot",
            cmd: ["niri", "msg", "action", "screenshot"]
        },
        {
            category: "Capture & Media",
            label: "Screenshot Screen",
            keys: "Shift+Print",
            keywords: "capture monitor display full screenshot",
            cmd: ["niri", "msg", "action", "screenshot-screen"]
        },
        {
            category: "Capture & Media",
            label: "Screenshot Window",
            keys: "Alt+Print",
            keywords: "capture active window screenshot",
            cmd: ["niri", "msg", "action", "screenshot-window"]
        },
        {
            category: "Capture & Media",
            label: "Volume Up / Down",
            keys: "XF86AudioRaise / Lower",
            keywords: "sound audio speaker osd"
        },
        {
            category: "Capture & Media",
            label: "Mute Audio",
            keys: "XF86AudioMute",
            keywords: "sound silence toggle mute"
        },
        {
            category: "Capture & Media",
            label: "Brightness Up / Down",
            keys: "XF86MonBrightnessUp / Down",
            keywords: "backlight display screen brightness osd"
        },
        {
            category: "System",
            label: "Lock Screen",
            keys: "Super+Esc / Super+Ctrl+L",
            keywords: "lockscreen security session",
            action: "lock"
        },
        {
            category: "System",
            label: "Quit Niri Session",
            confirm: "End this session?",
            keys: "Super+Shift+E",
            keywords: "logout exit compositor session",
            cmd: ["niri", "msg", "action", "quit"]
        }
    ]

    function open() {
        opened = true
        refreshFiltered()
        panel.start()
    }

    function close() {
        opened = false
    }

    function toggle() {
        if (opened) {
            close()
        } else {
            open()
        }
    }

    function scoreItem(item, q) {
        if (!q) return 1
        const label = (item.label || "").toLowerCase()
        const category = (item.category || "").toLowerCase()
        const keys = (item.keys || "").toLowerCase()
        const keywords = (item.keywords || "").toLowerCase()

        if (label === q) return 100
        if (label.indexOf(q) === 0) return 85
        if (label.indexOf(q) !== -1) return 65
        if (keys.indexOf(q) !== -1) return 60
        if (category.indexOf(q) === 0) return 55
        if (category.indexOf(q) !== -1) return 45
        if (keywords.indexOf(q) !== -1) return 35
        return 0
    }

    function refreshFiltered() {
        const q = query.trim().toLowerCase()
        const scored = []

        for (let i = 0; i < shortcuts.length; i++) {
            const item = shortcuts[i]
            const s = scoreItem(item, q)
            if (s > 0) {
                scored.push({ item: item, score: s, order: i })
            }
        }

        if (q.length > 0) {
            scored.sort(function(a, b) {
                if (a.score !== b.score) return b.score - a.score
                return a.order - b.order
            })
        }

        const out = []
        for (let i = 0; i < scored.length; i++) {
            out.push(scored[i].item)
        }
        filtered = out
    }

    function executeItem(item) {
        if (!item) {
            close()
            return
        }
        close()

        if (item.action === "launcher") {
            overlay.triggerLauncher()
            return
        }
        if (item.action === "palette") {
            overlay.triggerPalette()
            return
        }
        if (item.action === "settings") {
            overlay.triggerSettings()
            return
        }
        if (item.action === "spaces") {
            overlay.triggerSpaces()
            return
        }
        if (item.action === "toggleBar") {
            overlay.triggerToggleBar()
            return
        }
        if (item.action === "clearNotifications") {
            overlay.clearNotifications()
            return
        }
        if (item.action === "lock") {
            overlay.triggerLock()
            return
        }
        if (item.cmd) {
            Quickshell.execDetached(item.cmd)
        }
    }

    onQueryChanged: if (opened) refreshFiltered()

    Component.onCompleted: refreshFiltered()

    visible: opened
    anchors { top: true; bottom: true; left: true; right: true }
    color: Qt.alpha(Theme.scrim, 0.20)
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: opened ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    MouseArea {
        anchors.fill: parent
        onClicked: overlay.close()
    }

    SearchPanel {
        id: panel
        entries: overlay.filtered
        preferredWidth: 720
        maxRows: 12
        showCount: true
        placeholder: "Search shortcuts, actions or keys"
        emptyText: "No matching shortcuts"
        onActivate: entry => {
            if (entry.action || entry.cmd) overlay.executeItem(entry)
        }
        onDismiss: overlay.close()
    }
}
