import QtQuick
import Quickshell
import Quickshell.Io
import "./config"
import "./components"

ShellRoot {
    id: root

    Bar {
        id: bar
        visible: Config.barEnabled
        onToggleLauncher: launcher.toggle()
        onToggleSpaces: spaceSwitcher.toggle()
        onToggleSettings: settingsPanel.toggle()
        onTriggerLock: lockscreen.lock()
    }

    Launcher {
        id: launcher
    }

    Notifications {
        id: notifications
    }

    Osd {
        id: osd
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
        function showBrightness(): void { osd.showBrightness() }
        function show(label: string, detail: string): void { osd.show(label, detail) }
    }

    IpcHandler {
        target: "lock"
        function lock(): void { lockscreen.lock() }
    }
}
