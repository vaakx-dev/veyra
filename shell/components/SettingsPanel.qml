import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../config"

PanelWindow {
    id: panel

    property bool open: false
    property string statusText: ""

    readonly property var presets: [
        { id: "monochrome-dark", label: "Dark" },
        { id: "monochrome-light", label: "Light" },
        { id: "slate", label: "Slate" },
        { id: "warm-mono", label: "Warm" }
    ]

    readonly property var layoutPresets: [
        { id: "compact", label: "Compact", barHeight: 28, gap: 4, radiusControl: 4, fontSize: 12 },
        { id: "balanced", label: "Balanced", barHeight: 30, gap: 8, radiusControl: 6, fontSize: 13 },
        { id: "spacious", label: "Spacious", barHeight: 40, gap: 12, radiusControl: 8, fontSize: 14 }
    ]

    readonly property var barPositions: [
        { id: "top", label: "Top" },
        { id: "bottom", label: "Bottom" }
    ]

    readonly property string activeThemeId: {
        for (let i = 0; i < presets.length; i++) {
            const id = presets[i].id
            if (Theme.name === ("veyra-" + id) || Theme.name === id) return id
        }
        return ""
    }

    readonly property string activeLayoutId: {
        for (let i = 0; i < layoutPresets.length; i++) {
            const p = layoutPresets[i]
            if (Config.barHeight === p.barHeight
                && Theme.gap === p.gap
                && Theme.radiusControl === p.radiusControl
                && Theme.fontSize === p.fontSize) {
                return p.id
            }
        }
        return ""
    }

    function toggle() {
        open = !open
        if (open) {
            statusText = ""
            focusScope.forceActiveFocus()
        }
    }

    function showStatus(msg) {
        statusText = msg
        statusClearTimer.restart()
    }

    function shellQuote(arg) {
        return "'" + String(arg).replace(/'/g, "'\\''") + "'"
    }

    function runVeyra(commands, okMessage) {
        if (writerProc.running) writerProc.running = false
        writerProc.okMessage = okMessage
        const chain = commands.map(function(args) {
            return "\"$VEYRA\" " + args.map(shellQuote).join(" ") + " >/dev/null 2>&1"
        }).join(" && ")
        writerProc.command = ["sh", "-c", "VEYRA=$(command -v veyra || echo /opt/veyra/cli/veyra); " + chain]
        writerProc.running = true
    }

    function applyPreset(presetId) {
        runVeyra([["theme", "preset", presetId]], "Theme: " + presetId)
    }

    function applyLayoutPreset(presetId) {
        runVeyra([["config", "preset", presetId]], "Density: " + presetId)
    }

    function setBarPosition(pos) {
        runVeyra([["config", "set", "bar.position", pos]], "Bar: " + pos)
    }

    function stepBarHeight(delta) {
        const next = Math.max(24, Math.min(44, Config.barHeight + delta))
        if (next === Config.barHeight) return
        runVeyra([["config", "set", "bar.height", next]], "Bar: " + next + "px")
    }

    function stepCornerRadius(delta) {
        const nextCtrl = Math.max(0, Math.min(12, Theme.radiusControl + delta))
        if (nextCtrl === Theme.radiusControl) return
        const nextInner = Math.max(0, nextCtrl - 2)
        const nextOuter = nextCtrl === 0 ? 0 : nextCtrl + 2
        runVeyra([
            ["theme", "set", "metrics.radiusInner", nextInner],
            ["theme", "set", "metrics.radiusControl", nextCtrl],
            ["theme", "set", "metrics.radius", nextOuter],
            ["theme", "sync"]
        ], "Radius: " + nextOuter + "px")
    }

    function stepGaps(delta) {
        const next = Math.max(0, Math.min(16, Theme.gap + delta))
        if (next === Theme.gap) return
        runVeyra([
            ["theme", "set", "metrics.gap", next],
            ["theme", "sync"]
        ], "Gap: " + next + "px")
    }

    function stepFontSize(delta) {
        const nextMd = Math.max(11, Math.min(16, Theme.fontSize + delta))
        if (nextMd === Theme.fontSize) return
        runVeyra([
            ["theme", "set", "typography.fontSize", nextMd],
            ["theme", "set", "typography.sizeXs", Math.max(9, nextMd - 2)],
            ["theme", "set", "typography.sizeSm", Math.max(10, nextMd - 1)],
            ["theme", "set", "typography.sizeMd", nextMd],
            ["theme", "set", "typography.sizeLg", nextMd + 2],
            ["theme", "set", "typography.sizeXl", nextMd + 9],
            ["theme", "sync"]
        ], "Font: " + nextMd + "px")
    }

    function resetDefaults() {
        runVeyra([
            ["theme", "reset"],
            ["config", "reset"]
        ], "Reset to defaults")
    }

    Process {
        id: writerProc
        property string okMessage: ""
        onExited: function(code, status) {
            Theme.reload()
            Config.reload()
            panel.showStatus(code === 0 ? okMessage : "Failed to save")
        }
    }

    Timer {
        id: statusClearTimer
        interval: 2500
        repeat: false
        onTriggered: panel.statusText = ""
    }

    visible: open
    anchors {
        top: Config.barPosition !== "bottom"
        bottom: Config.barPosition === "bottom"
        right: true
    }
    margins {
        top: Config.barPosition !== "bottom" ? (Config.barHeight + 8) : 0
        bottom: Config.barPosition === "bottom" ? (Config.barHeight + 8) : 0
        right: 8
    }
    implicitWidth: 288
    implicitHeight: body.implicitHeight + Theme.panelPadding * 2
    color: "transparent"
    WlrLayerShell.keyboardFocus: open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    FocusScope {
        id: focusScope
        anchors.fill: parent
        Keys.onEscapePressed: panel.open = false

        Rectangle {
            anchors.fill: parent
            radius: Theme.radius
            color: Theme.surface
            border.color: Theme.border
            border.width: Theme.borderWidth

            ColumnLayout {
                id: body
                anchors.fill: parent
                anchors.margins: Theme.panelPadding
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 6
                    Layout.rightMargin: 2
                    Layout.topMargin: 2

                    Text {
                        text: "Settings"
                        color: Theme.fg
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.fontSize
                        font.weight: Font.Medium
                    }

                    Item { Layout.fillWidth: true }

                    Rectangle {
                        width: 22
                        height: 22
                        radius: Theme.radiusInner
                        color: closeArea.containsMouse ? Theme.surfaceAlt : "transparent"

                        Text {
                            anchors.centerIn: parent
                            text: "×"
                            color: closeArea.containsMouse ? Theme.fg : Theme.fgMuted
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.fontSize
                        }

                        MouseArea {
                            id: closeArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: panel.open = false
                        }
                    }
                }

                component SegmentedControl: ColumnLayout {
                    property string title: ""
                    property var items: []
                    property string activeId: ""
                    signal selected(string id)

                    Layout.fillWidth: true
                    spacing: 4

                    Text {
                        Layout.leftMargin: 6
                        text: title
                        color: Theme.fgMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.sizeXs
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 28
                        radius: Theme.radiusControl
                        color: Theme.canvas

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 2
                            spacing: 2

                            Repeater {
                                model: items

                                Rectangle {
                                    required property var modelData
                                    readonly property bool isActive: activeId === modelData.id

                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    radius: Theme.radiusInner
                                    color: isActive
                                        ? Theme.surfaceAlt
                                        : (segArea.containsMouse ? Theme.surface : "transparent")

                                    Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                                    Text {
                                        anchors.centerIn: parent
                                        text: modelData.label
                                        color: isActive ? Theme.fg : Theme.fgMuted
                                        font.family: Theme.fontSans
                                        font.pixelSize: Theme.sizeXs
                                        font.weight: isActive ? Font.Medium : Font.Normal
                                    }

                                    MouseArea {
                                        id: segArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: selected(modelData.id)
                                    }
                                }
                            }
                        }
                    }
                }

                SegmentedControl {
                    title: "Theme"
                    items: panel.presets
                    activeId: panel.activeThemeId
                    onSelected: function(id) { panel.applyPreset(id) }
                }

                SegmentedControl {
                    title: "Density"
                    items: panel.layoutPresets
                    activeId: panel.activeLayoutId
                    onSelected: function(id) { panel.applyLayoutPreset(id) }
                }

                SegmentedControl {
                    title: "Bar Position"
                    items: panel.barPositions
                    activeId: Config.barPosition
                    onSelected: function(id) { panel.setBarPosition(id) }
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: Theme.hairline
                }

                component StepperRow: RowLayout {
                    property string labelText: ""
                    property string valueText: ""
                    signal decrement()
                    signal increment()

                    Layout.fillWidth: true
                    Layout.leftMargin: 6
                    Layout.rightMargin: 2
                    height: Theme.rowHeight
                    spacing: 4

                    Text {
                        text: labelText
                        color: Theme.fg
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.sizeSm
                    }

                    Item { Layout.fillWidth: true }

                    Rectangle {
                        width: 22
                        height: 22
                        radius: Theme.radiusInner
                        color: minusArea.containsMouse ? Theme.surfaceAlt : Theme.canvas

                        Text {
                            anchors.centerIn: parent
                            text: "-"
                            color: Theme.fg
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.sizeSm
                        }

                        MouseArea {
                            id: minusArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: decrement()
                        }
                    }

                    Text {
                        Layout.preferredWidth: 38
                        horizontalAlignment: Text.AlignHCenter
                        text: valueText
                        color: Theme.fgMuted
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.sizeXs
                    }

                    Rectangle {
                        width: 22
                        height: 22
                        radius: Theme.radiusInner
                        color: plusArea.containsMouse ? Theme.surfaceAlt : Theme.canvas

                        Text {
                            anchors.centerIn: parent
                            text: "+"
                            color: Theme.fg
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.sizeSm
                        }

                        MouseArea {
                            id: plusArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: increment()
                        }
                    }
                }

                StepperRow {
                    labelText: "Bar height"
                    valueText: Config.barHeight + "px"
                    onDecrement: panel.stepBarHeight(-2)
                    onIncrement: panel.stepBarHeight(2)
                }

                StepperRow {
                    labelText: "Radius"
                    valueText: Theme.radius + "px"
                    onDecrement: panel.stepCornerRadius(-2)
                    onIncrement: panel.stepCornerRadius(2)
                }

                StepperRow {
                    labelText: "Gaps"
                    valueText: Theme.gap + "px"
                    onDecrement: panel.stepGaps(-2)
                    onIncrement: panel.stepGaps(2)
                }

                StepperRow {
                    labelText: "Font size"
                    valueText: Theme.fontSize + "px"
                    onDecrement: panel.stepFontSize(-1)
                    onIncrement: panel.stepFontSize(1)
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: Theme.hairline
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.panelPadding

                    Rectangle {
                        Layout.fillWidth: true
                        height: Theme.rowHeight
                        radius: Theme.radiusControl
                        color: editThemeArea.containsMouse ? Theme.surfaceAlt : Theme.canvas

                        Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                        Text {
                            anchors.centerIn: parent
                            text: "theme.json"
                            color: editThemeArea.containsMouse ? Theme.fg : Theme.fgMuted
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.sizeXs
                        }

                        MouseArea {
                            id: editThemeArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                Quickshell.execDetached(["ghostty", "-e", "micro", Theme.userPath])
                                panel.open = false
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: Theme.rowHeight
                        radius: Theme.radiusControl
                        color: editCfgArea.containsMouse ? Theme.surfaceAlt : Theme.canvas

                        Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                        Text {
                            anchors.centerIn: parent
                            text: "config.json"
                            color: editCfgArea.containsMouse ? Theme.fg : Theme.fgMuted
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.sizeXs
                        }

                        MouseArea {
                            id: editCfgArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                Quickshell.execDetached(["ghostty", "-e", "micro", Config.userPath])
                                panel.open = false
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: Theme.rowHeight
                    radius: Theme.radiusControl
                    color: resetArea.containsMouse ? Theme.surfaceAlt : "transparent"

                    Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                    Text {
                        anchors.centerIn: parent
                        text: "Reset defaults"
                        color: resetArea.containsMouse ? Theme.fg : Theme.fgMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.sizeSm
                    }

                    MouseArea {
                        id: resetArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: panel.resetDefaults()
                    }
                }

                Text {
                    visible: panel.statusText.length > 0
                    Layout.leftMargin: 6
                    Layout.bottomMargin: 2
                    text: panel.statusText
                    color: Theme.fgMuted
                    font.family: Theme.fontMono
                    font.pixelSize: Theme.sizeXs
                }
            }
        }
    }
}
