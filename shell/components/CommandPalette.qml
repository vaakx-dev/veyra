import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../config"
import "../ui" as Ui

PanelWindow {
    id: palette

    signal triggerLauncher()
    signal triggerKeys()
    signal triggerToggleBar()
    signal triggerSettings()
    signal triggerSpaces()
    signal clearNotifications()
    signal triggerLock()

    property bool opened: false
    property string query: ""
    property int selectedIndex: 0
    property var filtered: []

    readonly property int maxVisibleRows: 10
    readonly property int itemHeight: Math.max(30, Theme.rowHeight + 2)

    readonly property var commands: [
        {
            id: "launcher",
            category: "Panel",
            label: "Open App Launcher",
            shortcut: "Super+Space",
            keywords: "apps launch search menu programs",
            action: "launcher"
        },
        {
            id: "learn-hotkeys",
            category: "Panel",
            label: "Learn Hotkeys",
            shortcut: "Super+K",
            keywords: "keybindings shortcuts help cheat sheet learn",
            action: "keys"
        },
        {
            id: "toggle-bar",
            category: "Panel",
            label: "Toggle Top Bar",
            shortcut: "Super+Shift+Space",
            keywords: "bar waybar panel hide show",
            action: "toggleBar"
        },
        {
            id: "settings",
            category: "Panel",
            label: "Settings & Theme Panel",
            shortcut: "Super+,",
            keywords: "preferences config appearance density",
            action: "settings"
        },
        {
            id: "spaces",
            category: "Panel",
            label: "Agent Spaces",
            shortcut: "Super+Tab",
            keywords: "workspace tmux container agents",
            action: "spaces"
        },
        {
            id: "clear-notifications",
            category: "Panel",
            label: "Clear Notifications",
            shortcut: "Super+Shift+N",
            keywords: "dismiss alerts toast",
            action: "clearNotifications"
        },
        {
            id: "terminal",
            category: "Window",
            label: "Open Terminal",
            shortcut: "Super+Enter",
            keywords: "ghostty shell console tty",
            cmd: ["ghostty"]
        },
        {
            id: "screenshot",
            category: "Window",
            label: "Screenshot Region",
            shortcut: "Super+Shift+S",
            keywords: "capture area screen print",
            cmd: ["niri", "msg", "action", "screenshot"]
        },
        {
            id: "overview",
            category: "Window",
            label: "Toggle Overview",
            shortcut: "Super+O",
            keywords: "expose workspaces zoom",
            cmd: ["niri", "msg", "action", "toggle-overview"]
        },
        {
            id: "floating",
            category: "Window",
            label: "Toggle Floating",
            shortcut: "Super+T",
            keywords: "float tile window",
            cmd: ["niri", "msg", "action", "toggle-window-floating"]
        },
        {
            id: "fullscreen",
            category: "Window",
            label: "Fullscreen Window",
            shortcut: "Super+F",
            keywords: "fullscreen expand window",
            cmd: ["niri", "msg", "action", "fullscreen-window"]
        },
        {
            id: "maximize",
            category: "Window",
            label: "Maximize Column",
            shortcut: "Super+Alt+F",
            keywords: "expand width full column",
            cmd: ["niri", "msg", "action", "maximize-column"]
        },
        {
            id: "center",
            category: "Window",
            label: "Center Column",
            shortcut: "Super+C",
            keywords: "align middle focus",
            cmd: ["niri", "msg", "action", "center-column"]
        },
        {
            id: "reload-niri",
            category: "Window",
            label: "Reload Niri Config",
            shortcut: "",
            keywords: "refresh keybinds compositor kdl",
            cmd: ["niri", "msg", "action", "load-config-file"]
        },
        {
            id: "theme-monochrome-dark",
            category: "Theme",
            label: "Theme: Monochrome Dark",
            shortcut: "",
            keywords: "dark black obsidian preset",
            veyra: ["theme", "preset", "monochrome-dark"]
        },
        {
            id: "theme-monochrome-light",
            category: "Theme",
            label: "Theme: Monochrome Light",
            shortcut: "",
            keywords: "light white paper preset",
            veyra: ["theme", "preset", "monochrome-light"]
        },
        {
            id: "theme-slate",
            category: "Theme",
            label: "Theme: Slate",
            shortcut: "",
            keywords: "dark blue cool preset",
            veyra: ["theme", "preset", "slate"]
        },
        {
            id: "theme-warm-mono",
            category: "Theme",
            label: "Theme: Warm Mono",
            shortcut: "",
            keywords: "dark warm sepia preset",
            veyra: ["theme", "preset", "warm-mono"]
        },
        {
            id: "layout-compact",
            category: "Layout",
            label: "Layout: Compact",
            shortcut: "",
            keywords: "density small tight preset",
            veyra: ["config", "preset", "compact"]
        },
        {
            id: "layout-balanced",
            category: "Layout",
            label: "Layout: Balanced",
            shortcut: "",
            keywords: "density default medium preset",
            veyra: ["config", "preset", "balanced"]
        },
        {
            id: "layout-spacious",
            category: "Layout",
            label: "Layout: Spacious",
            shortcut: "",
            keywords: "density large hidpi preset",
            veyra: ["config", "preset", "spacious"]
        },
        {
            id: "snapshot-create",
            category: "Snapshot",
            label: "Create Snapshot",
            shortcut: "",
            keywords: "btrfs snapper backup manual rollback",
            veyra: ["snapshot", "create", "manual"]
        },
        {
            id: "lock",
            category: "System",
            label: "Lock Screen",
            shortcut: "Super+Esc",
            keywords: "lockscreen security session",
            action: "lock"
        },
        {
            id: "suspend",
            category: "System",
            label: "Suspend",
            shortcut: "",
            keywords: "sleep power hibernate",
            cmd: ["systemctl", "suspend"]
        },
        {
            id: "reboot",
            category: "System",
            label: "Reboot",
            shortcut: "",
            keywords: "restart system power",
            cmd: ["systemctl", "reboot"]
        },
        {
            id: "poweroff",
            category: "System",
            label: "Power Off",
            shortcut: "",
            keywords: "shutdown halt power",
            cmd: ["systemctl", "poweroff"]
        }
    ]

    function open() {
        opened = true
        query = ""
        selectedIndex = 0
        refreshFiltered()
        searchInput.forceActiveFocus()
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
        const keywords = (item.keywords || "").toLowerCase()
        const shortcut = (item.shortcut || "").toLowerCase()

        if (label === q) return 100
        if (label.indexOf(q) === 0) return 85
        if (label.indexOf(q) !== -1) return 65
        if (category.indexOf(q) === 0) return 55
        if (category.indexOf(q) !== -1) return 45
        if (keywords.indexOf(q) !== -1) return 35
        if (shortcut.indexOf(q) !== -1) return 25
        return 0
    }

    function refreshFiltered() {
        const q = query.trim().toLowerCase()
        const scored = []

        for (let i = 0; i < commands.length; i++) {
            const item = commands[i]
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

        if (filtered.length === 0 || selectedIndex >= filtered.length || selectedIndex < 0) {
            selectedIndex = 0
        }
    }

    function moveSelection(delta) {
        if (filtered.length === 0) return
        let next = (selectedIndex + delta) % filtered.length
        if (next < 0) next += filtered.length
        selectedIndex = next
        resultsView.positionViewAtIndex(selectedIndex, ListView.Contain)
    }

    function shellQuote(arg) {
        return "'" + String(arg).replace(/'/g, "'\\''") + "'"
    }

    function runVeyra(args) {
        if (veyraProc.running) veyraProc.running = false
        const joined = args.map(shellQuote).join(" ")
        veyraProc.command = [
            "sh",
            "-c",
            "VEYRA=$(command -v veyra || echo /opt/veyra/cli/veyra); \"$VEYRA\" " + joined + " >/dev/null 2>&1"
        ]
        veyraProc.running = true
    }

    function executeItem(item) {
        if (!item) return
        close()

        if (item.action === "launcher") {
            palette.triggerLauncher()
            return
        }
        if (item.action === "keys") {
            palette.triggerKeys()
            return
        }
        if (item.action === "toggleBar") {
            palette.triggerToggleBar()
            return
        }
        if (item.action === "settings") {
            palette.triggerSettings()
            return
        }
        if (item.action === "spaces") {
            palette.triggerSpaces()
            return
        }
        if (item.action === "clearNotifications") {
            palette.clearNotifications()
            return
        }
        if (item.action === "lock") {
            palette.triggerLock()
            return
        }
        if (item.veyra) {
            runVeyra(item.veyra)
            return
        }
        if (item.cmd) {
            Quickshell.execDetached(item.cmd)
        }
    }

    function executeSelected() {
        if (filtered.length > 0 && selectedIndex >= 0 && selectedIndex < filtered.length) {
            executeItem(filtered[selectedIndex])
        }
    }

    onQueryChanged: {
        selectedIndex = 0
        refreshFiltered()
    }

    Component.onCompleted: refreshFiltered()

    visible: opened
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: opened ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    Process {
        id: veyraProc
        onExited: function(code, status) {
            Theme.reload()
            Config.reload()
        }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: palette.close()
    }

    Rectangle {
        id: modal
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: 72
        width: 560
        implicitHeight: contentCol.implicitHeight + Theme.panelPadding * 2
        radius: Theme.radius
        color: Theme.surface
        border.color: Theme.border
        border.width: Theme.borderWidth
        opacity: palette.opened ? 1 : 0
        scale: palette.opened ? 1.0 : 0.98

        Behavior on opacity { NumberAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

        MouseArea {
            anchors.fill: parent
        }

        ColumnLayout {
            id: contentCol
            anchors.fill: parent
            anchors.margins: Theme.panelPadding
            spacing: Theme.panelPadding

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 34
                radius: Theme.radiusControl
                color: Theme.surfaceAlt
                border.color: searchInput.activeFocus ? Theme.borderFocus : Theme.border
                border.width: Theme.borderWidth

                Behavior on border.color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 6
                    spacing: 8

                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        Text {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Type a command..."
                            color: Theme.fgMuted
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.fontSize
                            visible: searchInput.text.length === 0
                        }

                        TextInput {
                            id: searchInput
                            anchors.fill: parent
                            verticalAlignment: TextInput.AlignVCenter
                            color: Theme.fg
                            selectionColor: Theme.accent
                            selectedTextColor: Theme.onAccent
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.fontSize
                            clip: true
                            text: palette.query
                            onTextChanged: palette.query = text
                            onAccepted: palette.executeSelected()

                            Keys.onEscapePressed: palette.close()
                            Keys.onDownPressed: palette.moveSelection(1)
                            Keys.onUpPressed: palette.moveSelection(-1)
                            Keys.onTabPressed: function(event) {
                                palette.moveSelection(1)
                                event.accepted = true
                            }
                            Keys.onBacktabPressed: function(event) {
                                palette.moveSelection(-1)
                                event.accepted = true
                            }
                            Keys.onPressed: function(event) {
                                if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_N) {
                                    palette.moveSelection(1)
                                    event.accepted = true
                                } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_P) {
                                    palette.moveSelection(-1)
                                    event.accepted = true
                                }
                            }
                        }
                    }

                    Ui.Badge {
                        text: "Esc"
                        badgeHeight: 20
                        horizontalPad: 10
                        fillColor: Theme.surface
                        textColor: Theme.fgSubtle
                    }
                }
            }

            ListView {
                id: resultsView
                Layout.fillWidth: true
                readonly property int visibleRows: Math.min(palette.filtered.length, palette.maxVisibleRows)
                Layout.preferredHeight: visibleRows > 0
                    ? (visibleRows * palette.itemHeight + Math.max(0, visibleRows - 1) * spacing)
                    : 0
                visible: palette.filtered.length > 0
                clip: true
                spacing: Theme.itemGap
                model: palette.filtered
                currentIndex: palette.selectedIndex
                boundsBehavior: Flickable.StopAtBounds

                delegate: Rectangle {
                    required property var modelData
                    required property int index

                    readonly property bool isSelected: index === palette.selectedIndex

                    width: resultsView.width
                    height: palette.itemHeight
                    radius: Theme.radiusControl
                    color: isSelected
                        ? Theme.surfaceAlt
                        : (rowArea.containsMouse ? Theme.canvas : "transparent")

                    Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 8
                        spacing: Theme.gap

                        Text {
                            text: modelData.category || ""
                            color: Theme.fgSubtle
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.sizeXs
                            Layout.preferredWidth: 64
                            elide: Text.ElideRight
                        }

                        Text {
                            text: modelData.label || ""
                            color: Theme.fg
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.fontSize
                            font.weight: isSelected ? Font.Medium : Font.Normal
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                        Ui.Badge {
                            visible: (modelData.shortcut || "").length > 0
                            text: modelData.shortcut || ""
                            badgeHeight: 20
                            horizontalPad: 10
                            fillColor: isSelected ? Theme.surface : Theme.surfaceAlt
                            textColor: isSelected ? Theme.fg : Theme.fgMuted
                        }
                    }

                    MouseArea {
                        id: rowArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: palette.selectedIndex = index
                        onClicked: palette.executeItem(modelData)
                    }
                }
            }

            Rectangle {
                visible: palette.filtered.length === 0
                Layout.fillWidth: true
                Layout.preferredHeight: palette.itemHeight
                radius: Theme.radiusControl
                color: "transparent"

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.leftMargin: 10
                    anchors.right: parent.right
                    anchors.rightMargin: 10
                    elide: Text.ElideRight
                    text: "No matching commands"
                    color: Theme.fgMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.sizeSm
                }
            }
        }
    }
}
