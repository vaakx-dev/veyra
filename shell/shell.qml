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

    IpcHandler {
        target: "launcher"
        function toggle() { launcher.toggle() }
    }

    IpcHandler {
        target: "spaces"
        function toggle() { spaceSwitcher.toggle() }
    }

    IpcHandler {
        target: "settings"
        function toggle() { settingsPanel.toggle() }
    }

    IpcHandler {
        target: "notifications"
        function clear() { notifications.clear() }
    }

    IpcHandler {
        target: "osd"
        function showVolume() { osd.show("Volume", "Audio updated") }
        function showBrightness() { osd.show("Brightness", "Display updated") }
    }
}
