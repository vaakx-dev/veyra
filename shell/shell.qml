import QtQuick
import Quickshell
import Quickshell.Io
import "./config"
import "./components"
import "./services"

ShellRoot {
    id: root

    property bool barVisible: Config.barEnabled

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
    }

    Bar {
        id: bar
        sysStatus: sysStatus
        visible: root.barVisible
        onToggleLauncher: launcher.toggle()
        onToggleSpaces: spaceSwitcher.toggle()
        onToggleSettings: settingsPanel.toggle()
        onToggleWifi: wifiPopover.toggle()
        onTriggerLock: lockscreen.lock()
    }

    WifiPopover {
        id: wifiPopover
        sysStatus: sysStatus
    }

    Launcher {
        id: launcher
    }

    CommandPalette {
        id: commandPalette
        onTriggerLauncher: launcher.toggle()
        onTriggerKeys: keybindingsOverlay.open()
        onTriggerToggleBar: root.toggleBar()
        onTriggerSettings: settingsPanel.toggle()
        onTriggerSpaces: spaceSwitcher.toggle()
        onClearNotifications: notifications.clear()
        onTriggerLock: lockscreen.lock()
    }

    KeybindingsOverlay {
        id: keybindingsOverlay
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
    }

    Osd {
        id: osd
        sysStatus: sysStatus
    }

    SettingsPanel {
        id: settingsPanel
    }

    SpaceSwitcher {
        id: spaceSwitcher
        onSpaceSelected: function(name) {
            bar.activeSpace = name
        }
    }

    Lockscreen {
        id: lockscreen
    }

    IpcHandler {
        target: "launcher"
        function toggle(): void { launcher.toggle() }
    }

    IpcHandler {
        target: "palette"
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
        function toggle(): void { settingsPanel.toggle() }
    }

    IpcHandler {
        target: "notifications"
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
        function toggle(): void { wifiPopover.toggle() }
        function open(): void { wifiPopover.openPopover() }
        function close(): void { wifiPopover.close() }
    }

    IpcHandler {
        target: "lock"
        function lock(): void { lockscreen.lock() }
    }
}
