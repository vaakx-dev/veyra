import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "../config"
import "../ui" as Ui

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
    property string query: ""
    property int selectedIndex: 0
    property var filtered: []

    readonly property int maxVisibleRows: 12
    readonly property int itemHeight: Math.max(30, Theme.rowHeight + 2)

    readonly property var shortcuts: [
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
            keys: "Super+C",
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
            label: "Settings & Theme Panel",
            keys: "Super+,",
            keywords: "preferences config appearance density comma",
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
            keys: "Super+Shift+E",
            keywords: "logout exit compositor session",
            cmd: ["niri", "msg", "action", "quit"]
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

    function executeSelected() {
        if (filtered.length > 0 && selectedIndex >= 0 && selectedIndex < filtered.length) {
            executeItem(filtered[selectedIndex])
        } else {
            close()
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

    MouseArea {
        anchors.fill: parent
        onClicked: overlay.close()
    }

    Rectangle {
        id: modal
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: 64
        width: 640
        implicitHeight: contentCol.implicitHeight + Theme.panelPadding * 2
        radius: Theme.radius
        color: Theme.surface
        border.color: Theme.border
        border.width: Theme.borderWidth
        opacity: overlay.opened ? 1 : 0
        scale: overlay.opened ? 1.0 : 0.98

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
                            text: "Search hotkeys, categories, or keys..."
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
                            text: overlay.query
                            onTextChanged: overlay.query = text
                            onAccepted: overlay.executeSelected()

                            Keys.onEscapePressed: overlay.close()
                            Keys.onDownPressed: overlay.moveSelection(1)
                            Keys.onUpPressed: overlay.moveSelection(-1)
                            Keys.onTabPressed: function(event) {
                                overlay.moveSelection(1)
                                event.accepted = true
                            }
                            Keys.onBacktabPressed: function(event) {
                                overlay.moveSelection(-1)
                                event.accepted = true
                            }
                            Keys.onPressed: function(event) {
                                if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_N) {
                                    overlay.moveSelection(1)
                                    event.accepted = true
                                } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_P) {
                                    overlay.moveSelection(-1)
                                    event.accepted = true
                                }
                            }
                        }
                    }

                    Ui.Badge {
                        text: String(overlay.filtered.length)
                        badgeHeight: 20
                        horizontalPad: 10
                        fillColor: Theme.surface
                        textColor: Theme.fgMuted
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
                readonly property int visibleRows: Math.min(overlay.filtered.length, overlay.maxVisibleRows)
                Layout.preferredHeight: visibleRows > 0
                    ? (visibleRows * overlay.itemHeight + Math.max(0, visibleRows - 1) * spacing)
                    : 0
                visible: overlay.filtered.length > 0
                clip: true
                spacing: Theme.itemGap
                model: overlay.filtered
                currentIndex: overlay.selectedIndex
                boundsBehavior: Flickable.StopAtBounds

                delegate: Rectangle {
                    required property var modelData
                    required property int index

                    readonly property bool isSelected: index === overlay.selectedIndex

                    width: resultsView.width
                    height: overlay.itemHeight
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
                            Layout.preferredWidth: 108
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
                            text: modelData.keys || ""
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
                        onEntered: overlay.selectedIndex = index
                        onClicked: overlay.executeItem(modelData)
                    }
                }
            }

            Rectangle {
                visible: overlay.filtered.length === 0
                Layout.fillWidth: true
                Layout.preferredHeight: overlay.itemHeight
                radius: Theme.radiusControl
                color: "transparent"

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.leftMargin: 10
                    anchors.right: parent.right
                    anchors.rightMargin: 10
                    elide: Text.ElideRight
                    text: "No matching hotkeys"
                    color: Theme.fgMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.sizeSm
                }
            }
        }
    }
}
