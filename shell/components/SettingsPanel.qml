pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import "../config"
import "../ui" as Ui

FloatingWindow {
    id: panel
    required property var notices
    function report(text) { store.showStatus(text) }
    Preferences { id: prefs; panel: panel }
    function supported(i) {
        if (pages[i].key === "bluetooth") return !!quick.adapter
        if (pages[i].key === "network") return !!quick.wifi || prefs.caps.nmcli || !!prefs.schemas.proxy
        return true
    }
    required property var weather
    required property var controls
    required property var quick
    required property var sys
    property bool open: false
    property int page: 0
    signal appearance()
    signal shortcuts()
    signal lockNow()
    signal history()
    signal clipboard()
    title: "Veyra Settings"
    implicitWidth: 980
    implicitHeight: 800
    minimumSize: Qt.size(680, 470)
    visible: open
    color: Theme.bg
    onClosed: open = false
    onOpenChanged: {
        if (open) {
            prefs.refresh()
            display.refresh()
            if (pageKey === "app") associations.running = true
            quick.refreshBrightness()
            search.setText("")
            body.forceActiveFocus()
        } else if (display.busy) display.answer(false)
    }
    function toggle() { open = !open }
    function searchSettings() {
        search.inputItem.forceActiveFocus()
        search.inputItem.selectAll()
    }
    function show(section) {
        if (display.busy) return
        const index = pages.findIndex(p => p.title === section)
        if (index >= 0) navigate(index)
        open = true
        contentItem.Window.window?.requestActivate()
    }
    function navigate(i, row) {
        if (pageKey === "display" && pages[i].key !== "display") display.select(display.index)
        search.setText("")
        page = i
        scroll.contentY = 0
        body.forceActiveFocus()
        if (pageKey === "display") display.refresh()
        if (pageKey === "system") info.running = true
        if (pageKey === "app") associations.running = true
        showPage.restart()
        if (row !== undefined) Qt.callLater(() => {
            const item = lines.itemAt(row)
            if (!item) return
            scroll.contentY = Math.max(0, Math.min(item.y - 55, scroll.contentHeight - scroll.height))
            item.flash()
        })
    }

    SettingsStore { id: store }
    DisplaySettings { id: display }
    readonly property var mic: Pipewire.defaultAudioSource
    PwObjectTracker { objects: panel.open && panel.mic ? [panel.mic] : [] }
    property var defaults: []
    Process {
        id: associations
        command: ["python",Quickshell.shellPath("services/defaults.py")]
        stdout: StdioCollector {
            onStreamFinished: {
                try { panel.defaults = JSON.parse(text) }
                catch (_) { panel.defaults = [] }
            }
        }
        onExited: code => { if (code) store.showStatus("Couldn’t load default applications.") }
    }
    Process {
        id: changeDefault
        onExited: code => {
            if (code) store.showStatus("Couldn’t change the default application.")
            associations.running = true
        }
    }
    function changeApp(group, value) {
        if (changeDefault.running) return
        changeDefault.command = ["python",Quickshell.shellPath("services/defaults.py"),group.label,group.apps[value]]
        changeDefault.running = true
    }
    property string systemInfo: ""
    Process {
        id: info
        command: ["uname", "-rm"]
        stdout: StdioCollector { onStreamFinished: panel.systemInfo = text.trim() }
    }
    readonly property var pages: [
        {key: "display", title: "Displays", icon: "hardware/display", build: displayRows},
        {key: "sound", title: "Sound", icon: "hardware/volume", build: soundRows},
        {key: "network", title: "Wi-Fi & network", icon: "hardware/wifi", build: networkRows},
        {key: "bluetooth", title: "Bluetooth", icon: "hardware/bluetooth", build: bluetoothRows},
        {key: "power", title: "Power & battery", icon: "hardware/battery", build: powerRows},
        {key: "input", title: "Keyboard & mouse", icon: "hardware/keyboard", build: inputRows, divider: true},
        {key: "shortcut", title: "Shortcuts", icon: "system/key", build: shortcutRows},
        {key: "desktop", title: "Desktop", icon: "layout/layout-header", build: desktopRows, divider: true},
        {key: "notification", title: "Notifications", icon: "communication/bell", build: notificationRows},
        {key: "app", title: "Apps & defaults", icon: "layout/layout-grid-nine", build: appRows},
        {key: "privacy", title: "Privacy & security", icon: "system/shield", build: privacyRows, divider: true},
        {key: "accessibility", title: "Accessibility", icon: "system/eye", build: accessibilityRows},
        {key: "region", title: "Language & time", icon: "system/clock", build: regionRows},
        {key: "update", title: "Updates & recovery", icon: "actions/refresh", build: updateRows, divider: true},
        {key: "system", title: "System", icon: "system/info", build: systemRows}
    ]
    readonly property string pageKey: pages[page].key

    function set(key,value) { store.runVeyra([["config","set",key,String(value)]]) }
    function terminal(args) { Quickshell.execDetached(["ghostty","--wait-after-command","-e"].concat(args)) }
    function edit(path) { Quickshell.execDetached(["ghostty","-e","micro",path]) }
    function section(label) { return { label, kind:"section" } }
    function fact(label,value) { return { label, value, kind:"fact" } }
    function link(label,value,apply) { return { label, value, apply, kind:"link" } }
    function toggleRow(label,value,apply) { return { label, value, apply, kind:"toggle" } }
    function level(label,value,apply) { return { label, value, apply, kind:"level" } }
    function choice(label,options,value,apply,hint) {
        return {label, options, value:String(value), apply, hint, kind:options.length > 1 ? "choice" : "fact"}
    }
    function inputToggle(label,key) {
        return toggleRow(label,Config.nested("input",key,true),v => set("input."+key,v))
    }
    function clockRow() {
        return choice("Clock format",["12 hour","24 hour"],Config.nested("bar","clock12",false)?"12 hour":"24 hour",
                      v=>set("bar.clock12",v==="12 hour"))
    }
    function audioRows(sink) {
        const node = sink ? sys.pwSink : mic
        const rows = [section(sink ? "Output" : "Input")]
        if (!node?.audio) return rows.concat([fact("Device","Unavailable")])
        const devices = Pipewire.nodes.values.filter(n => n.audio && !n.isStream && n.isSink === sink)
        const name = n => n.description || n.name
        rows.push(choice(sink ? "Speakers" : "Microphone", devices.map(name),name(node), v => {
            const next = devices.find(n=>name(n)===v)
            if (sink) Pipewire.preferredDefaultAudioSink = next
            else Pipewire.preferredDefaultAudioSource = next
        }))
        rows.push(level(sink ? "Volume" : "Input level",Math.round(node.audio.volume*100),v=>{
            node.audio.volume=v/100
            if (sink && Config.nested("sound","feedback",false)) Quickshell.execDetached([Config.cliPath,"preferences","sound"])
        }))
        rows.push(toggleRow(sink ? "Mute output" : "Mute microphone",node.audio.muted,v=>node.audio.muted=v))
        return rows
    }
    function displayRows() {
        const rows = []
        if (display.current) {
            if (display.outputs.length>1) rows.push(choice("Display",display.outputs.map(o=>o.name),display.current.name,
                v=>display.select(display.outputs.findIndex(o=>o.name===v))))
            rows.push(section("Display settings"))
            const scales = ["100%","110%","125%","150%","175%","200%"]
            rows.push(choice("Scale",scales,display.percent+"%",v=>display.percent=v.slice(0,-1),"Default 100%"))
            const resolutions = [...new Set(display.current.modes.map(m=>m.split("@")[0]))]
            const size = display.mode.split("@")[0]
            const rates = display.current.modes.filter(m=>m.startsWith(size+"@")).map(m=>m.split("@")[1]+" Hz")
            rows.push(choice("Resolution",resolutions.map(s=>s.replace("x"," × ")),size.replace("x"," × "),
                v=>display.mode=display.current.modes.find(m=>m.startsWith(v.replace(" × ","x")+"@"))))
            rows.push(choice("Refresh rate",rates,display.mode.split("@")[1]+" Hz",v=>display.mode=size+"@"+v.split(" ")[0]))
            const turns = {Normal:"normal",Left:"90",Right:"270",Inverted:"180"}
            rows.push(choice("Orientation",Object.keys(turns),Object.keys(turns).find(k=>turns[k]===display.rotationName)||"Flipped",
                v=>display.rotationName=turns[v]))
            rows.push({kind:"apply",label:"Try changes",hidden:!display.changed})
        } else rows.push(link("Display information unavailable","Retry",()=>display.refresh()))
        rows.push(section("Brightness and colour"))
        if (quick.brightness>=0) rows.push(level("Brightness",quick.brightness,v=>quick.setBrightness(Math.max(1,v))))
        if (prefs.caps.wlsunset) {
            rows.push(toggleRow("Night light",controls.nightEnabled,()=>controls.toggleNight()),
                prefs.pick("Schedule","night.schedule",weather.place?["Manual","Sunset","Custom"]:["Manual","Custom"],"Manual"))
            if (Config.nested("night","schedule","Manual")==="Custom")
                for (const [key,label,initial] of [["start","Start","18:00"],["end","End","06:00"]])
                    rows.push(prefs.edit(label,Config.nested("night",key,initial),v=>{
                        if (/^([01]\d|2[0-3]):[0-5]\d$/.test(v)) set("night."+key,v)
                        else report("Use 24-hour time, such as 18:30")
                    },"HH:mm"))
        }
        return rows
    }
    function soundRows() {
        return [...(sys.pwSink?.audio?audioRows(true):[]),...(mic?.audio?audioRows(false):[]),
            ...prefs.schema("System sounds","systemSounds"),
            ...(prefs.caps["pw-play"] && sys.pwSink?.audio?[prefs.toggle("Volume feedback","sound.feedback")]:[])]
    }

    function networkRows() {
        return [
            ...(quick.wifi && Networking.wifiHardwareEnabled ? [section("Wireless"),
                toggleRow("Wi-Fi",Networking.wifiEnabled,v=>Networking.wifiEnabled=v),
                link("Available networks",quick.connected?.name || "Browse",()=>quick.openPopover(false,"Wi-Fi"))]:[]),
            ...prefs.connections(),
            ...(prefs.caps.nmcli ? [link("Network devices","View status",()=>terminal(["nmcli","device","status"]))]:[])]
    }

    function bluetoothRows() {
        const adapter=quick.adapter
        if (!adapter) return []
        const rows=[section("Radio"),toggleRow("Bluetooth",adapter.enabled,v=>adapter.enabled=v)]
        if (adapter.enabled) {
            rows.push(toggleRow("Discoverable",adapter.discoverable,v=>adapter.discoverable=v),
                link("Nearby devices","Search and pair",()=>quick.openPopover(false,"Bluetooth")))
            for (const d of adapter.devices.values.filter(d=>d.paired))
                rows.push(section(d.name),toggleRow("Connected",d.connected,v=>d.connected=v),
                    {kind:"forget",label:"Remove pairing",value:"Forget",apply:()=>d.forget()})
        }
        return rows
    }

    function powerRows() {
        const profiles = { "Power saver":PowerProfile.PowerSaver, Balanced:PowerProfile.Balanced }
        if (PowerProfiles.hasPerformanceProfile) profiles.Performance=PowerProfile.Performance
        const rows = [section("Power mode")]
        if (prefs.caps.profiles) rows.push(choice("Profile",Object.keys(profiles),quick.powerMode,v=>PowerProfiles.profile=profiles[v]))
        rows.push(...prefs.power(profiles))
        if (sys.hasBattery) rows.push(section("Battery"),fact(sys.batteryState,sys.batteryPercent+"%"),
            fact("Estimated time",sys.batteryEstimate || "—"))
        if (sys.liveBattery) rows.push(fact("Energy",sys.battery.energy.toFixed(1)+" / "+sys.battery.energyCapacity.toFixed(1)+" Wh"),
            fact("Power",Math.abs(sys.battery.changeRate).toFixed(1)+" W"))
        if (sys.batteryHealth) rows.push(fact("Battery health",sys.batteryHealth.split(" ")[0]))
        rows.push(...prefs.idle(),link("Lock session","Lock now",()=>panel.lockNow()))
        return rows
    }

    function inputRows() {
        const rows = [
            section("Keyboard"),
            choice(
                "Layout",
                ["US", "GB", "DE", "FR", "ES"],
                Config.nested("input", "layout", "us").toUpperCase(),
                value => set("input.layout", value.toLowerCase())
            ),
            choice(
                "Repeat delay",
                ["250 ms", "500 ms", "750 ms"],
                Config.nested("input", "repeatDelay", 250) + " ms",
                value => set("input.repeatDelay", parseInt(value))
            ),
            choice(
                "Repeat rate",
                ["20", "35", "50", "75"],
                Config.nested("input", "repeatRate", 35),
                value => set("input.repeatRate", value)
            )
        ]
        if (controls.light >= 0) {
            rows.push(link("Keyboard backlight", "Level " + controls.light, () => controls.cycleKeyboard()))
        }
        if (!prefs.caps.keyboard) {
            rows.length = 0
        }
        if (prefs.caps.mouse || prefs.caps.touchpad) {
            rows.push(
                section("Pointer"),
                level("Pointer speed", Config.nested("input", "pointerSpeed", 50), value => set("input.pointerSpeed", value))
            )
        }
        if (prefs.caps.mouse) {
            rows.push(
                inputToggle("Mouse acceleration", "acceleration"),
                prefs.toggle("Left-handed mouse", "input.leftHanded")
            )
        }
        if (prefs.caps.touchpad) {
            rows.push(
                section("Touchpad"),
                inputToggle("Tap to click", "tap"),
                inputToggle("Natural scrolling", "natural"),
                inputToggle("Disable while typing", "dwt")
            )
        }
        return rows
    }

    function shortcutRows() {
        return [
            link("Search all shortcuts", "Open guide", () => panel.shortcuts()),
            section("Mod is Super · Clear to restore the default"),
            ...prefs.keys.map(binding => prefs.edit(
                binding.label,
                binding.value,
                value => prefs.run("shortcut", binding.default, value),
                binding.default !== binding.value ? binding.default : ""
            ))
        ]
    }

    function desktopRows() {
        return [
            section("Bar"),
            choice(
                "Position",
                ["Top", "Bottom"],
                Config.barPosition === "top" ? "Top" : "Bottom",
                value => store.setBarPosition(value.toLowerCase())
            ),
            {
                kind: "step",
                label: "Bar height",
                value: Config.barHeight,
                min: 24,
                max: 44,
                apply: delta => store.stepBarHeight(delta * 2)
            },
            clockRow(),
            toggleRow(
                "Reveal extra controls on hover",
                Config.nested("bar", "reveal", true),
                value => set("bar.reveal", value)
            ),
            section("Weather"),
            { kind: "city", label: "Weather location" },
            section("Launcher"),
            toggleRow(
                "Show app descriptions",
                Config.launcherShowDescriptions,
                value => set("launcher.showDescriptions", value)
            ),
            section("Workspaces"),
            prefs.pick("Ready workspaces", "desktop.workspaces", ["1", "2", "3", "4", "5", "6", "7", "8", "9"], 4),
            prefs.toggle("Focus follows mouse", "desktop.focus", true),
            prefs.pick("Centre focused window", "desktop.center", ["never", "on-overflow", "always"], "never"),
            link("Layout and window rules", "Edit niri.kdl", () => edit(Config.userDir + "/niri.kdl"))
        ]
    }

    function notificationRows() {
        return [
            section("Delivery"),
            toggleRow("Do not disturb", controls.quiet, value => { controls.quiet = value }),
            choice(
                "Panel width",
                ["300 px", "340 px", "400 px"],
                Config.notificationWidth + " px",
                value => set("notifications.width", parseInt(value))
            ),
            link("Notification history", "Open", () => panel.history()),
            prefs.pick("Keep notifications", "notifications.retention", ["1 hour", "1 day", "1 week", "Session"], "Session"),
            prefs.toggle("Show urgent popups", "notifications.urgent", true),
            prefs.toggle("Show latest title on lock screen", "notifications.preview"),
            ...notices.sources.map(app => prefs.member(app, "notifications.blocked", app, true))
        ]
    }

    function appRows() {
        return [
            section("Applications"),
            link("Installed applications", "List packages", () => terminal(["pacman", "-Qe"])),
            link("Veyra app catalog", "View catalog", () => terminal([Config.cliPath, "apps", "list"])),
            section("Defaults"),
            ...defaults.map(group => {
                const names = Object.keys(group.apps)
                if (names.length === 1 && group.current === "Unset") {
                    return link(group.label, "Use " + names[0], () => changeApp(group, names[0]))
                }
                return choice(group.label, names, group.current, value => changeApp(group, value))
            }),
            ...prefs.startup()
        ]
    }

    function privacyRows() {
        return [
            section("Session"),
            link("Lock screen", "Lock now", () => panel.lockNow()),
            fact("Administrator requests", "Review in the bar"),
            section("Clipboard"),
            link("Search clipboard history", "Open", () => panel.clipboard()),
            ...prefs.privacy(),
            section("Location"),
            fact("Weather city", weather.place?.name || "Off"),
            link("Change or clear location", "Desktop", () => show("Desktop"))
        ]
    }

    function accessibilityRows() {
        return [
            section("Reading"),
            {
                kind: "step",
                label: "Text size",
                value: Theme.fontSize,
                min: 11,
                max: 16,
                apply: delta => store.stepFontSize(delta)
            },
            prefs.toggle("High contrast", "accessibility.contrast"),
            prefs.toggle("Large pointer", "accessibility.cursor"),
            ...prefs.schema("Sticky keys", "stickykeys-enable"),
            ...prefs.schema("Slow keys", "slowkeys-enable"),
            section("Motion"),
            choice(
                "Animation duration",
                ["Off", "120 ms", "320 ms"],
                Theme.motionMs ? Theme.motionMs + " ms" : "Off",
                value => store.setMotion(parseInt(value) || 0)
            ),
            link("Contrast and theme", "Appearance", () => panel.appearance())
        ]
    }

    function regionRows() {
        return [
            ...prefs.region(),
            section("Time"),
            clockRow(),
            link("Keyboard layout", "Keyboard & mouse", () => show("Keyboard & mouse"))
        ]
    }

    function updateRows() {
        return [
            section("Software"),
            link("Pending packages", "View local list", () => terminal(["pacman", "-Qu"])),
            link("Veyra installation", "Run diagnostics", () => terminal([Config.cliPath, "doctor"])),
            section("Recovery"),
            ...prefs.maintenance(),
            link("System snapshots", "View snapshots", () => terminal([Config.cliPath, "snapshot", "list"])),
            link("Home snapshots", "View snapshots", () => terminal([Config.cliPath, "snapshot", "list", "--config", "home"]))
        ]
    }

    function systemRows() {
        const rows = [
            section("Device"),
            fact("Operating system", "Veyra Linux · Arch"),
            fact("Kernel", systemInfo),
            fact("Desktop", "Niri · Quickshell"),
            link("Storage", "View usage", () => terminal(["df", "-h", "/", "/home"]))
        ]
        if (prefs.caps.hostname) {
            rows.push(prefs.edit("Device name", prefs.caps.hostname, value => prefs.system("hostname", value)))
        }
        if (prefs.caps["trash-empty"]) {
            const trashDays = prefs.get("maintenance.trash", 0)
            rows.push(
                choice(
                    "Delete old trash",
                    ["Never", "30 days", "90 days"],
                    trashDays ? trashDays + " days" : "Never",
                    value => set("maintenance.trash", parseInt(value) || 0),
                    "Permanently removes older items each day"
                )
            )
        }
        rows.push(
            prefs.toggle("Record local maintenance diagnostics", "maintenance.diagnostics"),
            section("Configuration"),
            link("Desktop preferences", "config.json", () => edit(Config.userPath)),
            link("Appearance overrides", "theme.json", () => edit(Theme.userPath)),
            link("Window manager", "niri.kdl", () => edit(Config.userDir + "/niri.kdl"))
        )
        return rows
    }

    function rows(i) {
        return open && supported(i) ? pages[i].build() : []
    }

    readonly property string query: search.text.trim().toLowerCase()
    readonly property var results: {
        if (!query || !open) return []
        const matches = []
        for (let i=0; i<pages.length; ++i) {
            if (!supported(i)) continue
            const name = pages[i].title
            if (name.toLowerCase().includes(query)) matches.push({name, i})
            rows(i).forEach((r,j) => {
                if (r.label.toLowerCase().includes(query)) matches.push({name:r.label, i, j})
            })
        }
        return matches
    }
    readonly property var entries: open && !query ? rows(page) : []
    component Label: Text {
        font.family: Theme.fontSans
        font.pixelSize: Theme.fontSize
        color: Theme.fg
        textFormat: Text.PlainText
        elide: Text.ElideRight
        verticalAlignment: Text.AlignVCenter
    }
    component Nav: Controls.Button {
        id: nav
        property string glyph
        property bool selected: false
        property bool inRail: false
        hoverEnabled: true
        padding: 8
        implicitHeight: 34
        background: Rectangle {
            color: nav.selected ? Theme.surfaceHover : !nav.inRail && nav.hovered ? Theme.highlight : "transparent"
            radius: Theme.radiusControl
            border.color: nav.visualFocus ? Theme.fgMuted : "transparent"
        }
        contentItem: RowLayout {
            spacing: 10
            UiIcon { name: nav.glyph; color: nav.selected ? Theme.fg : Theme.fgMuted }
            Label { Layout.fillWidth: true; text: nav.text; font.pixelSize: Theme.sizeSm }
        }
    }
    Shortcut { sequence: "Ctrl+F"; enabled: panel.open && !display.busy; onActivated: panel.searchSettings() }
    Shortcut {
        sequence: "Escape"
        enabled: panel.open
        onActivated: {
            if (display.busy) display.answer(false)
            else if (search.text) search.setText("")
            else panel.open = false
        }
    }
    RowLayout {
        id: body
        anchors.fill: parent
        spacing: 0
        focus: true
        enabled: !display.busy
        Rectangle {
            color: Theme.surface
            Layout.fillHeight: true
            Layout.preferredWidth: panel.width < 820 ? 191 : 220
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 10
                spacing: 9
                RowLayout {
                    Layout.leftMargin: 8
                    Layout.topMargin: 8
                    Layout.bottomMargin: 6
                    spacing: 10
                    UiIcon { name: "system/settings"; implicitWidth: 20; implicitHeight: 20 }
                    Label { text: "Settings"; font.pixelSize: Theme.sizeLg; font.weight: Font.DemiBold }
                }
                Ui.TextField {
                    id: search
                    Layout.leftMargin: 4
                    Layout.rightMargin: 4
                    placeholder: "Search settings"
                    fontSize: Theme.sizeSm
                    fillColor: Theme.bg
                    idleBorderColor: "transparent"
                    onAccepted: {
                        const result = panel.results[0]
                        if (result) panel.navigate(result.i,result.j)
                    }
                }
                Flickable {
                    id: rail
                    Layout.fillHeight: true
                    Layout.fillWidth: true
                    contentHeight: menu.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    property real hoverY: 0
                    property bool tracking: false
                    HoverHandler { onHoveredChanged: if (!hovered) rail.tracking = false }
                    Rectangle {
                        y: rail.hoverY
                        width: rail.width
                        height: 34
                        color: Theme.highlight
                        radius: Theme.radiusControl
                        opacity: rail.tracking ? 1 : 0
                        Behavior on y { enabled: rail.tracking; Ui.SlideMotion {} }
                        Behavior on opacity { NumberAnimation { duration: Theme.motionMs / 2 } }
                    }
                    Column {
                        id: menu
                        width: rail.width
                        spacing: 3
                        Repeater {
                            model: panel.pages
                            delegate: Column {
                                id: category
                                required property int index
                                required property var modelData
                                visible: panel.supported(index)
                                width: menu.width
                                Item {
                                    visible: !!category.modelData.divider
                                    width: parent.width
                                    height: 17
                                    Rectangle { anchors.centerIn: parent; width: parent.width - 18; height: 1; color: Theme.hairline }
                                }
                                Nav {
                                    id: button
                                    width: parent.width
                                    text: category.modelData.title
                                    glyph: category.modelData.icon
                                    selected: panel.page === category.index && !panel.query
                                    inRail: true
                                    onHoveredChanged: if (hovered) {
                                        rail.hoverY = category.y + y
                                        rail.tracking = true
                                    }
                                    onClicked: panel.navigate(category.index)
                                    onVisualFocusChanged: if (visualFocus) {
                                        const top = category.y + y
                                        rail.contentY = Math.max(0,Math.min(top,Math.max(rail.contentY,top+height-rail.height)))
                                    }
                                }
                            }
                        }
                    }
                }
                Nav { Layout.fillWidth: true; glyph: "system/contrast"; text: "Appearance"; onClicked: panel.appearance() }
            }
        }
        Item {
            Layout.fillHeight: true
            Layout.fillWidth: true
            Flickable {
                id: scroll
                anchors.fill: parent
                contentHeight: pageContent.implicitHeight + 54
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                Controls.ScrollBar.vertical: Controls.ScrollBar {}
                ColumnLayout {
                    id: pageContent
                    y: 24
                    width: Math.min(750,scroll.width - (scroll.width < 600 ? 36 : 72))
                    x: (scroll.width - width)/2
                    spacing: 0
                    NumberAnimation { id: showPage; target: pageContent; property: "y"; from: 28; to: 24; duration: Theme.motionMs; easing.type: Easing.OutCubic }
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.bottomMargin: panel.pageKey === "display" ? 18 : 4
                        Label {
                            Layout.fillWidth: true
                            text: panel.query ? "Search results" : panel.pages[panel.page].title
                            font.pixelSize: Theme.sizeXl
                            font.weight: Font.DemiBold
                        }
                        Ui.Button { text: "Done"; variant: "ghost"; onClicked: panel.open = false }
                    }
                    Label {
                        visible: panel.query.length > 0 && !panel.results.length
                        text: "No matching settings"
                        color: Theme.fgMuted
                    }
                    Repeater {
                        model: panel.results
                        Nav {
                            required property var modelData
                            Layout.fillWidth: true
                            glyph: panel.pages[modelData.i].icon
                            text: modelData.name + (modelData.j === undefined ? "" : "   /   " + panel.pages[modelData.i].title)
                            onClicked: panel.navigate(modelData.i,modelData.j)
                        }
                    }
                    Rectangle {
                        visible: panel.pageKey === "display" && !panel.query && !!display.current
                        Layout.fillWidth: true
                        implicitHeight: 144
                        radius: Theme.radius
                        color: Theme.surface
                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 17
                            spacing: 20
                            Image {
                                Layout.preferredWidth: Math.min(196,pageContent.width*0.4)
                                Layout.fillHeight: true
                                source: "../wallpapers/windows-black.jpg"
                                sourceSize.width: 640
                                fillMode: Image.PreserveAspectCrop
                                clip: true
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: 94
                                    height: 60
                                    scale: Number(display.percent)/100
                                    Behavior on scale { Ui.SlideMotion {} }
                                    color: Theme.bg
                                    radius: 3
                                    Column {
                                        x: 9; y: 7; spacing: 6
                                        Label { text: "Veyra"; font.pixelSize: 9 }
                                        Repeater {
                                            model: [70,74,36]
                                            Rectangle { required property int modelData; width: modelData; height: 3; color: Theme.borderFocus }
                                        }
                                    }
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 7
                                Label {
                                    text: display.current?.name.startsWith("eDP") ? "Built-in display" : display.current?.name || ""
                                    font.pixelSize: Theme.sizeLg
                                    font.weight: Font.DemiBold
                                }
                                Label { text: display.mode.replace("x"," × ").replace("@","   ·   ") + " Hz"; color: Theme.fgMuted; font.pixelSize: Theme.sizeXs }
                                Label { text: display.workspace; color: Theme.fgMuted; font.pixelSize: Theme.sizeXs }
                            }
                        }
                    }
                    Label {
                        visible: panel.pageKey === "display" && !!display.error
                        text: display.error
                        color: Theme.danger
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                    }
                    Repeater {
                        id: lines
                        model: panel.entries.length
                        delegate: SettingLine {
                            required property int index
                            entry: panel.entries[index] || ({})
                            weather: panel.weather
                            onApplyDisplay: display.preview()
                            onDiscardDisplay: display.select(display.index)
                        }
                    }
                }
            }
            Rectangle {
                visible: !!store.statusText
                anchors.bottom: parent.bottom
                width: parent.width
                height: 36
                color: Theme.surface
                Label { anchors.centerIn: parent; text: store.statusText; color: store.statusText==="Saved"?Theme.fg:Theme.danger }
            }
        }
    }
    Rectangle {
        anchors.fill: parent
        visible: display.busy
        color: Theme.scrim
        MouseArea { anchors.fill: parent }
        Rectangle {
            anchors.centerIn: parent
            width: 362
            height: 146
            radius: Theme.radius
            color: Theme.surface
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 18
                Label { text: "Keep these display settings?"; font.pixelSize: Theme.sizeLg; font.weight: Font.DemiBold }
                Label { text: display.seconds ? "Reverting in " + display.seconds + " seconds" : "Updating display…"; color: Theme.fgMuted }
                RowLayout {
                    enabled: display.seconds > 0
                    Item { Layout.fillWidth: true }
                    Ui.Button { text: "Revert"; onClicked: display.answer(false) }
                    Ui.Button { text: "Keep changes"; variant: "primary"; onClicked: display.answer(true) }
                }
            }
        }
    }
}
