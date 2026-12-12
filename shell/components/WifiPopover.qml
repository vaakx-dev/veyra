pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import Quickshell.Networking
import Quickshell.Services.UPower
import Quickshell.Wayland
import "../config"

// Both triggers sit on the right. A direct Wi-Fi shortcut skips the parent page.
PanelWindow {
    id: popover

    required property var sysStatus
    required property var controls
    signal toggleSettings(string section)
    function refreshBrightness() { readBrightness.running = true }
    function setBrightness(percent) {
        brightness = percent
        brightnessWriter.update(percent)
    }

    property bool open: false
    property bool wifiShortcut: false
    property string page: "Quick settings"
    property string errorText: ""
    property int brightness: -1
    property var selected: null
    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool bluetoothOpen: open && page === "Bluetooth" && !!adapter && adapter.enabled
    property bool showUnnamed: false
    function unnamed(device) {
        return !device.connected && !device.paired && !device.pairing
            && (!device.name || /^([0-9a-f]{2}[:-]){5}[0-9a-f]{2}$/i.test(device.name))
    }
    readonly property var discovered: bluetoothOpen ? adapter.devices.values.filter(d => !d.blocked)
        .sort((a,b) => Number(b.connected) - Number(a.connected) || Number(b.paired) - Number(a.paired)
            || Number(unnamed(a)) - Number(unnamed(b)) || a.name.localeCompare(b.name)) : []
    readonly property var namedDevices: discovered.filter(d => !unnamed(d))
    readonly property var devices: showUnnamed ? discovered : namedDevices
    property var discoveryOwner: null
    function updateDiscovery() {
        if (discoveryOwner && (!bluetoothOpen || discoveryOwner !== adapter)) {
            if (!discoveryOwner.discovering && discoveryOwner.enabled) return
            const previous = discoveryOwner
            discoveryOwner = null
            if (previous.discovering) previous.discovering = false
        }
        if (bluetoothOpen && !discoveryOwner && !adapter.discovering) {
            discoveryOwner = adapter
            adapter.discovering = true
        }
    }
    onBluetoothOpenChanged: {
        showUnnamed = false
        Qt.callLater(updateDiscovery)
    }
    Timer {
        running: !!popover.discoveryOwner && !popover.discoveryOwner.discovering
        interval: 5000
        onTriggered: popover.discoveryOwner = null
    }
    onAdapterChanged: Qt.callLater(updateDiscovery)
    Connections {
        target: popover.discoveryOwner
        function onDiscoveringChanged() {
            if (!popover.discoveryOwner?.discovering) popover.discoveryOwner = null
            else Qt.callLater(popover.updateDiscovery)
        }
    }
    Component.onDestruction: if (discoveryOwner?.discovering) discoveryOwner.discovering = false
    readonly property var wifi: Networking.devices.values.find(d => d.type === DeviceType.Wifi) || null
    readonly property var networks: wifi && Networking.wifiEnabled ? wifi.networks.values
        .filter(n => n.name.length > 0)
        .sort((a,b) => Number(b.connected) - Number(a.connected) || Number(b.known) - Number(a.known)
            || b.signalStrength - a.signalStrength || a.name.localeCompare(b.name)) : []
    readonly property var connected: networks.find(n => n.connected) || null

    function toggle(directWifi) {
        if (open) close()
        else openPopover(directWifi)
    }
    readonly property string powerPage: sysStatus.hasBattery ? "Battery" : "Power mode"
    readonly property string powerMode: PowerProfiles.profile === PowerProfile.PowerSaver ? "Power saver"
        : PowerProfiles.profile === PowerProfile.Performance ? "Performance" : "Balanced"

    function togglePower() {
        if (open && page === powerPage) close()
        else openPopover(false, powerPage)
    }
    function openPopover(directWifi, initialPage) {
        wifiShortcut = !!directWifi
        open = true
        showPage(initialPage || (directWifi ? "Wi-Fi" : "Quick settings"))
        readBrightness.running = true
        appear.restart()
    }
    function showPage(next) {
        page = next
        selected = null
        password.clear()
        errorText = ""
        scroll.contentY = 0
        card.forceActiveFocus()
    }
    function close() {
        open = false
        selected = null
        password.clear()
    }
    function back() {
        if (selected) {
            selected = null
            password.clear()
            card.forceActiveFocus()
        } else if (page === "Quick settings" || wifiShortcut) close()
        else showPage("Quick settings")
    }
    function choose(net) {
        errorText = ""
        password.clear()
        selected = null
        if (net.connected) net.disconnect()
        else if (net.known || net.security === WifiSecurityType.Open || net.security === WifiSecurityType.Owe) net.connect()
        else {
            selected = net
            scroll.contentY = 0
            password.forceActiveFocus()
        }
    }
    function connectSelected() {
        if (!selected || !password.length || selected.stateChanging) return
        errorText = ""
        selected.connectWithPsk(password.text)
        password.clear()
    }

    onConnectedChanged: {
        if (connected && connected === selected) {
            selected = null
            password.clear()
        }
        sysStatus.refreshNetwork()
    }

    visible: open
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"

    readonly property bool wifiOpen: open && page === "Wi-Fi" && !!wifi && Networking.wifiEnabled && Networking.wifiHardwareEnabled
    // NetworkManager can see access points that Quickshell hides until its scanner is enabled.
    Binding {
        target: popover.wifi
        property: "scannerEnabled"
        when: popover.wifiOpen
        value: true
    }
    Timer {
        id: initialScan
        interval: 5000
        running: popover.wifiOpen || popover.bluetoothOpen
    }
    Process {
        id: scan
        command: ["nmcli", "device", "wifi", "rescan"]
        onExited: code => {
            if (code !== 0 && popover.open && popover.page === "Wi-Fi" && Networking.wifiEnabled && !popover.networks.length)
                popover.errorText = "Couldn’t refresh networks. Try again shortly."
        }
    }

    Process {
        id: readBrightness
        command: ["brightnessctl", "-c", "backlight", "-m"]
        stdout: StdioCollector {
            onStreamFinished: {
                const value = text.match(/(\d+)%/)
                popover.brightness = value ? Number(value[1]) : -1
            }
        }
    }

    // Keep the last requested value during a drag, even if the backend is slow.
    component Writer: Process {
        id: writer
        required property var prefix
        property int pending: -1
        function update(value) {
            pending = value
            if (!running) flush()
        }
        function flush() {
            command = prefix.concat([pending + "%"])
            pending = -1
            running = true
        }
        onExited: code => {
            if (pending >= 0) Qt.callLater(() => { if (!running && pending >= 0) flush() })
            else if (code !== 0) {
                popover.errorText = "Couldn’t apply this level."
                readBrightness.running = true
                popover.sysStatus.refreshVolume()
            }
        }
    }
    Writer { id: brightnessWriter; prefix: ["brightnessctl", "-c", "backlight", "set"] }
    Writer { id: volumeWriter; prefix: ["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@"] }

    component Label: Text {
        font.family: Theme.fontSans
        font.pixelSize: Theme.sizeSm
        color: Theme.fg
        textFormat: Text.PlainText
        elide: Text.ElideRight
        verticalAlignment: Text.AlignVCenter
    }

    component Action: Controls.Button {
        id: action
        property string glyph: ""
        property string detail: ""
        property bool primary: false
        property bool chosen: false
        property bool more: false
        hoverEnabled: true
        padding: 7
        // Basic.Button adds 2 px per side, squeezing a 16 px icon into 12 px.
        horizontalPadding: iconOnly ? padding : padding + 2
        readonly property bool iconOnly: !text && !detail && !!glyph
        implicitHeight: iconOnly ? 30 : 34
        implicitWidth: iconOnly ? 30 : implicitContentWidth + 14
        opacity: enabled ? 1 : 0.55
        Accessible.name: text + (detail ? " " + detail : "")
        onVisualFocusChanged: {
            if (!visualFocus) return
            const top = mapToItem(content, 0, 0).y
            if (top < scroll.contentY) scroll.contentY = top
            else if (top + height > scroll.contentY + scroll.height)
                scroll.contentY = Math.max(0, top + height - scroll.height)
        }
        contentItem: RowLayout {
            spacing: 9
            UiIcon {
                visible: name.length > 0
                name: action.glyph
                color: Theme.fg
            }
            Label {
                visible: text.length > 0
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: action.text
                color: action.primary ? Theme.onAccent : Theme.fg
                font.weight: action.primary || action.chosen ? Font.Medium : Font.Normal
            }
            Label {
                visible: text.length > 0
                Layout.maximumWidth: action.width * 0.47
                text: action.detail
                color: Theme.fgMuted
            }
            UiIcon {
                visible: action.more
                name: "navigation/chevron-right"
                color: Theme.fgMuted
            }
        }
        background: Rectangle {
            radius: Theme.radiusControl
            color: action.primary ? Theme.accent : action.down ? Theme.surfaceHover
                : action.chosen ? Theme.selection : action.hovered ? Theme.highlight : "transparent"
            border.width: action.visualFocus ? 1 : 0
            border.color: Theme.fgMuted
            Behavior on color { ColorAnimation { duration: Theme.motionMs } }
        }
    }

    component Toggle: Controls.Switch {
        id: toggle
        required property bool active
        checked: active
        padding: 0
        implicitWidth: 42
        implicitHeight: 32
        opacity: enabled ? 1 : 0.5
        indicator: Rectangle {
            anchors.centerIn: parent
            width: 34
            height: 20
            radius: 10
            color: toggle.active ? Theme.accent : Theme.surfaceHover
            border.color: Theme.fg
            border.width: toggle.visualFocus ? 1 : 0
            Rectangle {
                x: toggle.active ? 17 : 3
                y: 3
                width: 14
                height: 14
                radius: 7
                color: toggle.active ? Theme.onAccent : Theme.fgMuted
                Behavior on x { NumberAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }
            }
        }
    }

    component Level: RowLayout {
        id: line
        required property string label
        required property string glyph
        required property int level
        property bool muted: false
        property bool muteable: false
        signal changed(int percent)
        Layout.fillWidth: true
        spacing: 8
        Action {
            glyph: line.glyph
            enabled: line.muteable
            opacity: 1
            Accessible.name: line.muteable ? (line.muted ? "Unmute" : "Mute") : line.label
            onClicked: popover.sysStatus.toggleMute()
        }
        Controls.Slider {
            id: slider
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            implicitHeight: 32
            from: line.muteable ? 0 : 1
            to: 100
            stepSize: 1
            value: line.level
            Accessible.name: line.label
            onMoved: line.changed(Math.round(value))
            padding: 0
            background: Rectangle {
                x: 7
                y: Math.round((slider.height - height) / 2)
                width: slider.availableWidth - 14
                height: 3
                radius: 2
                color: Theme.surfaceHover
                Rectangle {
                    radius: 2
                    width: slider.visualPosition * parent.width
                    height: parent.height
                    color: line.muted ? Theme.fgSubtle : Theme.accent
                }
            }
            handle: Rectangle {
                x: slider.visualPosition * (slider.availableWidth - width)
                y: (slider.height - height) / 2
                implicitWidth: 15
                implicitHeight: 15
                radius: 8
                color: line.muted ? Theme.fgMuted : Theme.accent
                scale: slider.pressed || slider.visualFocus ? 1.2 : 1
                Behavior on scale { NumberAnimation { duration: Theme.motionMs } }
            }
        }
        Label {
            Layout.preferredWidth: 50
            horizontalAlignment: Text.AlignRight
            text: line.muted ? "Muted" : Math.round(slider.value) + "%"
            color: Theme.fgMuted
        }
    }

    MouseArea { anchors.fill: parent; onClicked: popover.close() }
    Rectangle {
        id: card
        x: parent.width - width - 8
        y: Config.barPosition === "bottom" ? parent.height - height - Config.barHeight - 8 : Config.barHeight + 8
        width: Math.min(352, parent.width - 16)
        height: Math.min(parent.height - Config.barHeight - 16, content.implicitHeight + 24)
        radius: Theme.radius
        color: Theme.surface
        focus: true
        Keys.onEscapePressed: popover.back()
        NumberAnimation {
            id: appear
            target: card
            property: "opacity"
            from: 0.25
            to: 1
            duration: Theme.motionMs
        }
        MouseArea { anchors.fill: parent }
        Flickable {
            id: scroll
            anchors.fill: parent
            anchors.margins: 12
            contentWidth: width
            contentHeight: content.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: content
                width: scroll.width
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Action {
                        visible: popover.page !== "Quick settings" && !popover.wifiShortcut
                        glyph: "navigation/chevron-left"
                        Accessible.name: "Back"
                        onClicked: popover.showPage("Quick settings")
                    }
                    Label {
                        Layout.fillWidth: true
                        Layout.leftMargin: 6
                        text: popover.page
                        font.pixelSize: Theme.sizeLg
                        font.weight: Font.DemiBold
                    }
                    Toggle {
                        visible: popover.page === "Wi-Fi"
                        Accessible.name: "Wi-Fi"
                        enabled: !!popover.wifi && Networking.wifiHardwareEnabled
                        active: Networking.wifiEnabled && !!popover.wifi
                        onClicked: {
                            popover.selected = null
                            password.clear()
                            popover.errorText = ""
                            Networking.wifiEnabled = !active
                        }
                    }
                    Toggle {
                        visible: popover.page === "Bluetooth" && !!popover.adapter
                        Accessible.name: "Bluetooth"
                        active: !!popover.adapter && popover.adapter.enabled
                        onClicked: if (popover.adapter) popover.adapter.enabled = !active
                    }
                    Action {
                        glyph: "system/settings"
                        Accessible.name: "Settings"
                        onClicked: popover.toggleSettings(popover.page === "Wi-Fi" ? "Wi-Fi & network"
                            : popover.page === popover.powerPage ? "Power & battery"
                            : popover.page === "Bluetooth" ? "Bluetooth" : "")
                    }
                    Action {
                        visible: popover.page === "Wi-Fi" && popover.wifi && Networking.wifiEnabled
                        enabled: !scan.running
                        glyph: "actions/refresh"
                        Accessible.name: "Refresh networks"
                        onClicked: { popover.errorText = ""; scan.running = true }
                    }
                    Action {
                        glyph: "actions/close"
                        Accessible.name: "Close"
                        onClicked: popover.close()
                    }
                }

                Label {
                    visible: text.length > 0
                    Layout.fillWidth: true
                    Layout.margins: 6
                    text: popover.errorText
                    wrapMode: Text.Wrap
                    color: Theme.danger
                }

                ColumnLayout {
                    visible: popover.page === "Quick settings" && (popover.sysStatus.volumeLevel >= 0 || popover.brightness >= 0)
                    Layout.fillWidth: true
                    spacing: 3
                    Level {
                        visible: level >= 0
                        label: "Volume"
                        muteable: true
                        muted: popover.sysStatus.volumeMuted
                        glyph: muted ? "hardware/mute" : "hardware/volume"
                        level: popover.sysStatus.volumeLevel
                        onChanged: percent => {
                            const sys = popover.sysStatus
                            if (sys.pwReady) sys.pwSink.audio.volume = percent / 100
                            else {
                                sys.applyVolume(percent, sys.volumeMuted)
                                volumeWriter.update(percent)
                            }
                        }
                    }
                    Level {
                        visible: level >= 0
                        label: "Brightness"
                        glyph: "system/sun"
                        level: popover.brightness
                        onChanged: percent => popover.setBrightness(percent)
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.margins: 6
                        color: Theme.hairline
                        visible: !!popover.wifi || !!popover.adapter
                        implicitHeight: 1
                    }
                }

                RowLayout {
                    visible: popover.page === "Quick settings" && !!popover.wifi
                    Layout.fillWidth: true
                    Action {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: "Wi-Fi"
                        glyph: "hardware/wifi"
                        more: true
                        detail: !popover.wifi ? "Unavailable" : !Networking.wifiEnabled ? "Off"
                            : popover.connected ? popover.connected.name : "On"
                        onClicked: popover.showPage("Wi-Fi")
                    }
                    Toggle {
                        Accessible.name: "Wi-Fi"
                        enabled: !!popover.wifi && Networking.wifiHardwareEnabled
                        active: Networking.wifiEnabled && !!popover.wifi
                        onClicked: {
                            popover.selected = null
                            password.clear()
                            Networking.wifiEnabled = !active
                        }
                    }
                }

                RowLayout {
                    visible: !!popover.adapter && popover.page === "Quick settings"
                    Layout.fillWidth: true
                    Action {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: "Bluetooth"
                        glyph: "hardware/bluetooth"
                        more: true
                        detail: popover.adapter && popover.adapter.enabled ? "On" : "Off"
                        onClicked: popover.showPage("Bluetooth")
                    }
                    Toggle {
                        Accessible.name: "Bluetooth"
                        active: !!popover.adapter && popover.adapter.enabled
                        onClicked: if (popover.adapter) popover.adapter.enabled = !active
                    }
                }

                Action {
                    visible: popover.page === "Quick settings"
                    Layout.fillWidth: true
                    glyph: "hardware/battery"
                    text: "Power mode"
                    detail: popover.powerMode
                    more: true
                    onClicked: popover.showPage(popover.powerPage)
                }

                ColumnLayout {
                    visible: popover.page === popover.powerPage
                    Layout.fillWidth: true
                    spacing: 3
                    ColumnLayout {
                        visible: popover.sysStatus.hasBattery
                        Layout.fillWidth: true
                        Layout.margins: 7
                        spacing: 7
                        RowLayout {
                            Layout.fillWidth: true
                            Label {
                                text: popover.sysStatus.batteryPercent + "%"
                                font.pixelSize: Theme.sizeXl
                                font.weight: Font.DemiBold
                            }
                            Label { text: popover.sysStatus.batteryState; Layout.fillWidth: true }
                            Label {
                                color: Theme.fgMuted
                                text: popover.sysStatus.liveBattery && Math.abs(popover.sysStatus.battery.changeRate) > 0
                                    ? Math.abs(popover.sysStatus.battery.changeRate).toFixed(1) + " W" : ""
                            }
                        }
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 4
                            radius: 2
                            color: Theme.surfaceHover
                            Rectangle {
                                width: parent.width * popover.sysStatus.batteryPercent / 100
                                height: parent.height
                                radius: 2
                                color: popover.sysStatus.batteryPercent <= 15 ? Theme.warning : Theme.accent
                            }
                        }
                        Label {
                            visible: !!text
                            text: popover.sysStatus.batteryEstimate
                            Layout.fillWidth: true
                        }
                        RowLayout {
                            visible: popover.sysStatus.liveBattery
                            Layout.fillWidth: true
                            Label {
                                Layout.fillWidth: true
                                color: Theme.fgMuted
                                text: popover.sysStatus.battery?.energyCapacity > 0
                                    ? popover.sysStatus.battery.energy.toFixed(1) + " of " + popover.sysStatus.battery.energyCapacity.toFixed(1) + " Wh" : ""
                            }
                            Label { text: popover.sysStatus.batteryHealth; color: Theme.fgMuted }
                        }
                        Label { text: "Power mode"; Layout.topMargin: 7; font.weight: Font.Medium }
                    }
                    Repeater {
                        model: [
                            { name: "Power saver", value: PowerProfile.PowerSaver },
                            { name: "Balanced", value: PowerProfile.Balanced },
                            { name: "Performance", value: PowerProfile.Performance }
                        ]
                        delegate: Action {
                            required property var modelData
                            visible: modelData.value !== PowerProfile.Performance || PowerProfiles.hasPerformanceProfile
                            Layout.fillWidth: true
                            text: modelData.name
                            chosen: PowerProfiles.profile === modelData.value
                            detail: chosen ? "Active" : ""
                            onClicked: {
                                if (chosen) return
                                popover.errorText = ""
                                verifyMode.requested = modelData.value
                                PowerProfiles.profile = modelData.value
                                verifyMode.restart()
                            }
                        }
                    }
                    Timer {
                        id: verifyMode
                        property int requested
                        interval: 1800
                        onTriggered: {
                            if (popover.open && popover.page === popover.powerPage && PowerProfiles.profile !== requested)
                                popover.errorText = "Couldn’t switch power mode."
                        }
                    }
                }

                ColumnLayout {
                    visible: popover.page === "Quick settings"
                    Layout.fillWidth: true
                    spacing: 3
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.margins: 6
                        color: Theme.hairline
                        implicitHeight: 1
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        Action {
                            Layout.fillWidth: true
                            text: "DND"
                            glyph: "system/do-not-disturb"
                            chosen: popover.controls.quiet
                            Accessible.name: "Do not disturb " + (chosen ? "on" : "off")
                            onClicked: popover.controls.quiet = !popover.controls.quiet
                        }
                        Action {
                            Layout.fillWidth: true
                            text: "Night light"
                            glyph: "system/moon"
                            chosen: popover.controls.nightEnabled
                            Accessible.name: text + (chosen ? " on" : " off")
                            onClicked: popover.controls.toggleNight()
                        }
                        Action {
                            Layout.fillWidth: true
                            visible: popover.controls.light >= 0
                            text: "Keys"
                            glyph: "hardware/keyboard"
                            chosen: popover.controls.light > 0
                            detail: chosen ? String(popover.controls.light) : ""
                            Accessible.name: "Keyboard light " + (chosen ? detail : "off")
                            onClicked: popover.controls.cycleKeyboard()
                        }
                    }
                }

                Label {
                    visible: popover.page === "Wi-Fi" && (!popover.wifi || !Networking.wifiEnabled || !Networking.wifiHardwareEnabled)
                    Layout.margins: 6
                    text: !popover.wifi ? "Wi-Fi unavailable" : !Networking.wifiHardwareEnabled
                        ? "Wi-Fi is blocked by the hardware switch" : "Wi-Fi is off"
                    color: Theme.fgMuted
                }

                ColumnLayout {
                    visible: popover.page === "Wi-Fi" && !!popover.wifi && Networking.wifiEnabled && Networking.wifiHardwareEnabled
                    Layout.fillWidth: true
                    spacing: 4
                    Label {
                        visible: !!popover.selected
                        text: popover.selected ? "Password for " + popover.selected.name : ""
                        Layout.fillWidth: true
                        Layout.leftMargin: 6
                        color: Theme.fgMuted
                    }
                    RowLayout {
                        visible: !!popover.selected
                        Layout.fillWidth: true
                        Controls.TextField {
                            id: password
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            implicitHeight: 34
                            echoMode: TextInput.Password
                            Accessible.name: "Wi-Fi password"
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.sizeMd
                            color: Theme.fg
                            onAccepted: popover.connectSelected()
                            background: Rectangle {
                                color: "transparent"
                                radius: Theme.radiusControl
                                border.color: password.activeFocus ? Theme.fgMuted : Theme.border
                            }
                        }
                        Action {
                            primary: true
                            text: "Connect"
                            enabled: password.length > 0 && popover.selected && !popover.selected.stateChanging
                            onClicked: popover.connectSelected()
                        }
                    }
                    Label {
                        visible: !popover.networks.length && !popover.errorText
                        Layout.margins: 6
                        text: scan.running || initialScan.running ? "Looking for networks…" : "No networks found"
                        color: Theme.fgMuted
                    }
                    Repeater {
                        model: ScriptModel { values: popover.page === "Wi-Fi" && popover.open ? popover.networks : [] }
                        delegate: Action {
                            id: wifiItem
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            glyph: modelData.connected ? "actions/check" : modelData.security === WifiSecurityType.Open ? "hardware/wifi" : "system/lock"
                            text: modelData.name
                            enabled: !modelData.stateChanging
                            chosen: modelData === popover.selected || modelData.connected
                            detail: modelData.stateChanging ? "Updating…" : modelData.connected ? (hovered || visualFocus ? "Disconnect" : "Connected")
                                : (modelData.known ? "Saved · " : "") + Math.round(modelData.signalStrength * 100) + "%"
                            onClicked: popover.choose(modelData)
                            Connections {
                                target: wifiItem.modelData
                                function onConnectionFailed(reason) {
                                    popover.errorText = "Couldn’t connect to " + wifiItem.modelData.name
                                }
                            }
                        }
                    }
                }

                ColumnLayout {
                    visible: popover.page === "Bluetooth"
                    Layout.fillWidth: true
                    spacing: 4
                    Label {
                        Layout.margins: 6
                        visible: !popover.adapter || !popover.adapter.enabled || !popover.devices.length
                        text: !popover.adapter ? "Bluetooth unavailable" : !popover.adapter.enabled
                            ? "Bluetooth is off" : initialScan.running ? "Looking for nearby devices…"
                            : popover.adapter.discovering ? "Put your device in pairing mode." : "Discovery stopped. Reopen to retry."
                        color: Theme.fgMuted
                    }
                    Action {
                        visible: popover.discovered.length > popover.namedDevices.length
                        Layout.fillWidth: true
                        glyph: popover.showUnnamed ? "navigation/chevron-up" : "navigation/chevron-down"
                        text: (popover.showUnnamed ? "Hide" : "Show") + " unnamed devices"
                        detail: String(popover.discovered.length - popover.namedDevices.length)
                        onClicked: popover.showUnnamed = !popover.showUnnamed
                    }
                    Repeater {
                        model: ScriptModel { values: popover.devices }
                        delegate: Action {
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            glyph: modelData.connected ? "actions/check" : "hardware/bluetooth"
                            text: modelData.name || modelData.address
                            id: deviceRow
                            property bool requested: false
                            detail: modelData.pairing ? (hovered || visualFocus ? "Cancel" : "Pairing…")
                                : !enabled ? "Updating…" : modelData.connected ? (hovered || visualFocus ? "Disconnect" : "Connected")
                                : modelData.paired ? "Connect" : "Pair"
                            enabled: modelData.pairing || modelData.state === BluetoothDeviceState.Connected
                                || modelData.state === BluetoothDeviceState.Disconnected
                            chosen: modelData.connected
                            onClicked: {
                                popover.errorText = ""
                                if (modelData.pairing) {
                                    requested = false
                                    modelData.cancelPair()
                                } else if (modelData.paired || modelData.connected) {
                                    modelData.connected = !modelData.connected
                                } else {
                                    requested = true
                                    modelData.pair()
                                }
                            }
                            Connections {
                                target: deviceRow.modelData
                                function onPairingChanged() {
                                    if (!deviceRow.requested || deviceRow.modelData.pairing) return
                                    deviceRow.requested = false
                                    if (!deviceRow.modelData.paired)
                                        popover.errorText = "Couldn’t pair with " + deviceRow.text
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
