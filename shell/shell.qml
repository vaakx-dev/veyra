import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Polkit
import Quickshell.Wayland
import "./config"
import "./components"
import "./services"

ShellRoot {
    id: root

    property bool barVisible: Config.barEnabled
    property string lastReloadFailure: ""

    Connections {
        target: Quickshell
        function onReloadCompleted() {
            Quickshell.inhibitReloadPopup()
            root.lastReloadFailure = ""
        }
        function onReloadFailed(errorString) {
            Quickshell.inhibitReloadPopup()
            if (root.lastReloadFailure === errorString) return
            root.lastReloadFailure = errorString
            notifications.push("Shell update failed", "Keeping the previous layout.\n" + errorString, "normal")
            if (!bar.quiet) osd.show("Shell update failed · See notifications", "")
        }
    }

    // A new keyboard surface replaces the previous one, including after IPC calls.
    function activatePanel(panel) {
        if (panel !== clockPanel) clockPanel.open = false
        if (panel !== requests && requests.open) requests.later()
        if (panel !== launcher && launcher.open) launcher.close()
        if (panel !== commandPalette && commandPalette.opened) commandPalette.close()
        if (panel !== keybindingsOverlay && keybindingsOverlay.opened) keybindingsOverlay.close()
        if (panel !== spaceSwitcher) spaceSwitcher.open = false
        if (panel !== wifiPopover && wifiPopover.open) wifiPopover.close()
        if (panel !== appearancePanel) appearancePanel.open = false
        if (panel !== notifications) notifications.opened = false
    }

    function toggleBar() {
        barVisible = !barVisible
    }

    function showBar() {
        barVisible = true
    }

    function hideBar() {
        barVisible = false
    }

    Connections {
        target: Config
        function onBarEnabledChanged() {
            root.barVisible = Config.barEnabled
        }
    }

    SystemStatus {
        id: sysStatus
        onBatteryWarning: notifications.push("Low battery",batteryPercent+"% remaining","critical")
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            required property var modelData
            screen: modelData
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Background
            mask: Region {}
            color: "transparent"

            Image {
                anchors.fill: parent
                source: "wallpapers/windows-black.jpg"
                fillMode: Image.PreserveAspectCrop
            }
        }
    }

    Loader {
        id: auth
        active: !Quickshell.env("VEYRA_SPACE")
        sourceComponent: PolkitAgent {}
    }

    Requests {
        id: requests
        flow: auth.item ? auth.item.flow : null
        locked: lockscreen.locked
        onOpenChanged: if (open) root.activatePanel(requests)
    }

    IpcHandler {
        target: "requests"
        function status(): string {
            if (!auth.item || !auth.item.isRegistered) return "unavailable"
            return requests.pending ? "pending" : "ready"
        }
        function toggle(): void { requests.toggle() }
    }

    Weather { id: weatherService }
    ClockPopover {
        id: clockPanel
        weather: weatherService
        onOpenChanged: if (open) root.activatePanel(clockPanel)
    }

    Bar {
        weather: weatherService
        onShowClock: forecast => clockPanel.showWeather(forecast)
        id: bar
        pendingRequest: requests.pending
        onToggleRequest: requests.toggle()
        indicator: osd
        unread: notifications.unread
        onToggleNotifications: {
            wifiPopover.close()
            notifications.toggle()
        }
        sysStatus: sysStatus
        visible: root.barVisible || requests.pending
        onToggleLauncher: launcher.toggle()
        onToggleSpaces: spaceSwitcher.toggle()
        onToggleSettings: settingsPanel.toggle()
        onToggleWifi: {
            notifications.opened = false
            wifiPopover.toggle(true)
        }
        onTogglePower: {
            notifications.opened = false
            wifiPopover.togglePower()
        }
        onToggleQuick: {
            notifications.opened = false
            wifiPopover.toggle()
        }
        onControlError: function(message) { osd.show(message, "") }
        onTriggerLock: lockscreen.lock()
    }

    WifiPopover {
        id: wifiPopover
        onOpenChanged: if (wifiPopover.open) root.activatePanel(wifiPopover)
        controls: bar.controls
        onToggleSettings: section => {
            wifiPopover.close()
            settingsPanel.show(section)
        }
        sysStatus: sysStatus
    }

    Launcher {
        id: launcher
        onSettingsRequested: settingsPanel.show("")
        onOpenChanged: if (launcher.open) root.activatePanel(launcher)
    }

    CommandPalette {
        id: commandPalette
        onOpenedChanged: if (commandPalette.opened) root.activatePanel(commandPalette)
        onTriggerQuick: wifiPopover.openPopover()
        onTriggerWelcome: appearancePanel.show(true)
        onTriggerAppearance: appearancePanel.show(false)
        onTriggerLauncher: launcher.toggle()
        onTriggerKeys: keybindingsOverlay.open()
        onTriggerToggleBar: root.toggleBar()
        onTriggerSettings: settingsPanel.show("")
        onTriggerSpaces: spaceSwitcher.toggle()
        onClearNotifications: notifications.clear()
        onTriggerLock: lockscreen.lock()
    }

    KeybindingsOverlay {
        id: keybindingsOverlay
        onOpenedChanged: if (keybindingsOverlay.opened) root.activatePanel(keybindingsOverlay)
        onTriggerLauncher: launcher.toggle()
        onTriggerPalette: commandPalette.toggle()
        onTriggerSettings: settingsPanel.toggle()
        onTriggerSpaces: spaceSwitcher.toggle()
        onTriggerToggleBar: root.toggleBar()
        onClearNotifications: notifications.clear()
        onTriggerLock: lockscreen.lock()
    }

    Notifications {
        id: notifications
        onOpenedChanged: if (notifications.opened) root.activatePanel(notifications)
        quiet: bar.quiet
        onToggleQuiet: bar.quiet = !bar.quiet
    }

    Osd {
        id: osd
        sysStatus: sysStatus
    }

    AppearancePanel {
        id: appearancePanel
        weather: weatherService
        onOpenChanged: if (open) root.activatePanel(appearancePanel)
    }

    SettingsPanel {
        notices: notifications
        sys: sysStatus
        quick: wifiPopover
        bindings: keybindingsOverlay.shortcuts
        onLockNow: lockscreen.lock()
        onHistory: notifications.toggle()
        onClipboard: commandPalette.open(true)
        controls: bar.controls
        onAppearance: appearancePanel.show(false)
        onShortcuts: keybindingsOverlay.open()
        weather: weatherService
        id: settingsPanel
        onOpenChanged: if (settingsPanel.open) root.activatePanel(settingsPanel)
    }

    SpaceSwitcher {
        id: spaceSwitcher
        onOpenChanged: if (spaceSwitcher.open) root.activatePanel(spaceSwitcher)
        onSpaceSelected: function(name) {
            bar.activeSpace = name
        }
    }

    Lockscreen {
        preview: Config.nested("notifications","preview",false) ? notifications.entries.find(e=>e.unread)?.summary || "" : ""
        id: lockscreen
    }

    IpcHandler {
        target: "launcher"
        function toggle(): void { launcher.toggle() }
    }

    IpcHandler {
        target: "palette"
        function clipboard(): void { commandPalette.open(true) }
        function toggle(): void { commandPalette.toggle() }
        function open(): void { commandPalette.open() }
        function close(): void { commandPalette.close() }
    }

    IpcHandler {
        target: "keys"
        function toggle(): void { keybindingsOverlay.toggle() }
        function open(): void { keybindingsOverlay.open() }
        function close(): void { keybindingsOverlay.close() }
    }

    IpcHandler {
        target: "bar"
        function toggle(): void { root.toggleBar() }
        function show(): void { root.showBar() }
        function hide(): void { root.hideBar() }
    }

    IpcHandler {
        target: "spaces"
        function toggle(): void { spaceSwitcher.toggle() }
    }

    IpcHandler {
        target: "settings"
        function open(): void { settingsPanel.show("") }
        function section(name: string): void { settingsPanel.show(name) }
        function toggle(): void { settingsPanel.toggle() }
    }

    IpcHandler {
        target: "notifications"
        function toggle(): void { wifiPopover.close(); notifications.toggle() }
        function clear(): void { notifications.clear() }
        function push(title: string, body: string): void { notifications.push(title, body, "normal") }
    }

    IpcHandler {
        target: "osd"
        function showVolume(): void { osd.showVolume() }
        function showVolumeValue(raw: string): void { osd.showVolumeValue(raw) }
        function showBrightness(): void { osd.showBrightness() }
        function showBrightnessValue(raw: string): void { osd.showBrightnessValue(raw) }
        function show(label: string, detail: string): void { osd.show(label, detail) }
    }

    IpcHandler {
        target: "wifi"
        function toggle(): void { notifications.opened = false; wifiPopover.toggle(true) }
        function open(): void { notifications.opened = false; wifiPopover.openPopover(true) }
        function close(): void { wifiPopover.close() }
    }

    IpcHandler {
        target: "quick"
        function battery(): void { notifications.opened = false; wifiPopover.togglePower() }
        function toggle(): void { notifications.opened = false; wifiPopover.toggle() }
        function open(): void { notifications.opened = false; wifiPopover.openPopover() }
        function close(): void { wifiPopover.close() }
    }

    IpcHandler {
        target: "lock"
        function lock(): void { lockscreen.lock() }
    }
}
