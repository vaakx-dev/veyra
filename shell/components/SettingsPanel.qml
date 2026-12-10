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
        { id: "compact", label: "Compact", barHeight: 26, gap: 4, radiusControl: 4, fontSize: 12 },
        { id: "balanced", label: "Balanced", barHeight: 30, gap: 8, radiusControl: 6, fontSize: 13 },
        { id: "spacious", label: "Spacious", barHeight: 36, gap: 12, radiusControl: 8, fontSize: 14 }
    ]

    readonly property var layoutPresetPayloads: ({
        "compact": {
            "config": { "bar": { "height": 26, "margin": 0 } },
            "theme": {
                "metrics": {
                    "gap": 4, "radius": 6, "radiusControl": 4, "radiusInner": 2,
                    "radiusLg": 6, "radiusMd": 4, "radiusSm": 2,
                    "panelPadding": 4, "itemGap": 2, "rowHeight": 26
                },
                "typography": { "fontSize": 12, "sizeXs": 10, "sizeSm": 11, "sizeMd": 12, "sizeLg": 14, "sizeXl": 20 }
            }
        },
        "balanced": {
            "config": { "bar": { "height": 30, "margin": 0 } },
            "theme": {
                "metrics": {
                    "gap": 8, "radius": 8, "radiusControl": 6, "radiusInner": 4,
                    "radiusLg": 8, "radiusMd": 6, "radiusSm": 4,
                    "panelPadding": 4, "itemGap": 2, "rowHeight": 28
                },
                "typography": { "fontSize": 13, "sizeXs": 11, "sizeSm": 12, "sizeMd": 13, "sizeLg": 15, "sizeXl": 22 }
            }
        },
        "spacious": {
            "config": { "bar": { "height": 36, "margin": 0 } },
            "theme": {
                "metrics": {
                    "gap": 12, "radius": 10, "radiusControl": 8, "radiusInner": 6,
                    "radiusLg": 10, "radiusMd": 8, "radiusSm": 6,
                    "panelPadding": 6, "itemGap": 4, "rowHeight": 32
                },
                "typography": { "fontSize": 14, "sizeXs": 12, "sizeSm": 13, "sizeMd": 14, "sizeLg": 16, "sizeXl": 24 }
            }
        }
    })

    readonly property var presetPayloads: ({
        "monochrome-dark": {
            "name": "veyra-monochrome-dark",
            "mode": "dark",
            "colors": {
                "bg": "#141414", "frame": "#141414", "canvas": "#1a1a1a",
                "surface": "#1f1f1f", "surfaceAlt": "#2a2a2a", "raised": "#2a2a2a",
                "surfaceElevated": "#2a2a2a", "surfaceHover": "#2a2a2a",
                "border": "#f2f2f21a", "hairline": "#f2f2f214", "borderFocus": "#f2f2f238",
                "fg": "#f2f2f2", "onAccent": "#141414", "accentFg": "#141414",
                "fgMuted": "#969696", "fgSubtle": "#6b6b6b", "accent": "#f2f2f2",
                "danger": "#d96b6b", "warning": "#d6a45b", "success": "#6ec28b"
            }
        },
        "monochrome-light": {
            "name": "veyra-monochrome-light",
            "mode": "light",
            "colors": {
                "bg": "#eeeeee", "frame": "#eeeeee", "canvas": "#f5f5f5",
                "surface": "#ffffff", "surfaceAlt": "#e4e4e4", "raised": "#e4e4e4",
                "surfaceElevated": "#e4e4e4", "surfaceHover": "#e4e4e4",
                "border": "#1414141a", "hairline": "#14141414", "borderFocus": "#14141438",
                "fg": "#141414", "onAccent": "#ffffff", "accentFg": "#ffffff",
                "fgMuted": "#666666", "fgSubtle": "#8a8a8a", "accent": "#141414",
                "danger": "#c44545", "warning": "#b5822a", "success": "#3d9460"
            }
        },
        "slate": {
            "name": "veyra-slate",
            "mode": "dark",
            "colors": {
                "bg": "#111418", "frame": "#111418", "canvas": "#171b21",
                "surface": "#1c2128", "surfaceAlt": "#262d36", "raised": "#262d36",
                "surfaceElevated": "#262d36", "surfaceHover": "#262d36",
                "border": "#e6edf51a", "hairline": "#e6edf514", "borderFocus": "#e6edf538",
                "fg": "#e6edf5", "onAccent": "#111418", "accentFg": "#111418",
                "fgMuted": "#8f9dad", "fgSubtle": "#637080", "accent": "#e6edf5",
                "danger": "#e06c75", "warning": "#deb166", "success": "#6bc490"
            }
        },
        "warm-mono": {
            "name": "veyra-warm-mono",
            "mode": "dark",
            "colors": {
                "bg": "#151412", "frame": "#151412", "canvas": "#1c1a17",
                "surface": "#211f1c", "surfaceAlt": "#2c2924", "raised": "#2c2924",
                "surfaceElevated": "#2c2924", "surfaceHover": "#2c2924",
                "border": "#f0ede61a", "hairline": "#f0ede614", "borderFocus": "#f0ede638",
                "fg": "#f0ede6", "onAccent": "#151412", "accentFg": "#151412",
                "fgMuted": "#9e978b", "fgSubtle": "#706a60", "accent": "#f0ede6",
                "danger": "#d96b6b", "warning": "#d9a959", "success": "#79bd82"
            }
        }
    })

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

    function runWriter(script, okMessage) {
        if (writerProc.running) writerProc.running = false
        writerProc.okMessage = okMessage
        writerProc.command = ["sh", "-c", script]
        writerProc.running = true
    }

    function pythonMergeCmd(targetPath, patchObj) {
        const patchJson = JSON.stringify(patchObj).replace(/'/g, "'\\''")
        const safePath = targetPath.replace(/'/g, "'\\''")
        return "python3 -c 'import json, os, tempfile; " +
            "p = os.path.expanduser(\"" + safePath + "\"); " +
            "os.makedirs(os.path.dirname(p), exist_ok=True); " +
            "cur = {}; " +
            "exec(\"try:\\n with open(p, \\\"r\\\", encoding=\\\"utf-8\\\") as f: cur = json.load(f)\\nexcept Exception: cur = {}\"); " +
            "patch = json.loads(\"\"\"" + patchJson.replace(/\\/g, "\\\\").replace(/"/g, "\\\"") + "\"\"\"); " +
            "def merge(a, b):\\n" +
            " out = dict(a)\\n" +
            " for k, v in b.items():\\n" +
            "  out[k] = merge(out[k], v) if isinstance(v, dict) and isinstance(out.get(k), dict) else v\\n" +
            " return out\\n" +
            "merged = merge(cur, patch); " +
            "fd, tmp = tempfile.mkstemp(dir=os.path.dirname(p), prefix=\".veyra-\", suffix=\".tmp\"); " +
            "f = os.fdopen(fd, \"w\", encoding=\"utf-8\"); json.dump(merged, f, indent=2); f.write(\"\\n\"); f.close(); " +
            "os.replace(tmp, p)'"
    }

    function applyPreset(presetId) {
        const payload = presetPayloads[presetId]
        if (!payload) return
        const fallback = pythonMergeCmd(Theme.userPath, payload)
        const script =
            "if command -v veyra >/dev/null 2>&1 && veyra theme preset " + presetId + " >/dev/null 2>&1; then " +
            "  veyra theme sync >/dev/null 2>&1 || true; " +
            "else " +
            "  " + fallback + "; " +
            "  if command -v veyra >/dev/null 2>&1; then veyra theme sync >/dev/null 2>&1 || true; fi; " +
            "fi"
        runWriter(script, "Theme: " + presetId)
    }

    function applyLayoutPreset(presetId) {
        const payload = layoutPresetPayloads[presetId]
        if (!payload) return
        const cfgFallback = pythonMergeCmd(Config.userPath, payload.config)
        const themeFallback = pythonMergeCmd(Theme.userPath, payload.theme)
        const script =
            "if command -v veyra >/dev/null 2>&1 && veyra config preset " + presetId + " >/dev/null 2>&1; then " +
            "  true; " +
            "else " +
            "  " + cfgFallback + " && " + themeFallback + "; " +
            "  if command -v veyra >/dev/null 2>&1; then veyra theme sync >/dev/null 2>&1 || true; fi; " +
            "fi"
        runWriter(script, "Density: " + presetId)
    }

    function setThemeValue(dottedKey, value, patchObj, label) {
        const fallback = pythonMergeCmd(Theme.userPath, patchObj)
        const script =
            "if command -v veyra >/dev/null 2>&1 && veyra theme set " + dottedKey + " " + String(value) + " >/dev/null 2>&1; then " +
            "  veyra theme sync >/dev/null 2>&1 || true; " +
            "else " +
            "  " + fallback + "; " +
            "  if command -v veyra >/dev/null 2>&1; then veyra theme sync >/dev/null 2>&1 || true; fi; " +
            "fi"
        runWriter(script, label)
    }

    function setThemePatch(patchObj, cliCalls, label) {
        const fallback = pythonMergeCmd(Theme.userPath, patchObj)
        const script =
            "if command -v veyra >/dev/null 2>&1 && " + cliCalls + "; then " +
            "  veyra theme sync >/dev/null 2>&1 || true; " +
            "else " +
            "  " + fallback + "; " +
            "  if command -v veyra >/dev/null 2>&1; then veyra theme sync >/dev/null 2>&1 || true; fi; " +
            "fi"
        runWriter(script, label)
    }

    function setConfigValue(dottedKey, value, patchObj, label) {
        const fallback = pythonMergeCmd(Config.userPath, patchObj)
        const script =
            "if command -v veyra >/dev/null 2>&1 && veyra config set " + dottedKey + " " + String(value) + " >/dev/null 2>&1; then " +
            "  true; " +
            "else " +
            "  " + fallback + "; " +
            "fi"
        runWriter(script, label)
    }

    function setBarPosition(pos) {
        setConfigValue("bar.position", pos, { bar: { position: pos } }, "Bar: " + pos)
    }

    function stepBarHeight(delta) {
        const next = Math.max(24, Math.min(44, Config.barHeight + delta))
        if (next === Config.barHeight) return
        setConfigValue("bar.height", next, { bar: { height: next } }, "Bar: " + next + "px")
    }

    function stepCornerRadius(delta) {
        const nextCtrl = Math.max(0, Math.min(12, Theme.radiusControl + delta))
        if (nextCtrl === Theme.radiusControl) return
        const nextInner = Math.max(0, nextCtrl - 2)
        const nextOuter = nextCtrl === 0 ? 0 : nextCtrl + 2
        const patch = {
            metrics: {
                radius: nextOuter, radiusControl: nextCtrl, radiusInner: nextInner,
                radiusLg: nextOuter, radiusMd: nextCtrl, radiusSm: nextInner
            }
        }
        const cli = "veyra theme set metrics.radiusInner " + nextInner + " >/dev/null 2>&1 && " +
            "veyra theme set metrics.radiusControl " + nextCtrl + " >/dev/null 2>&1 && " +
            "veyra theme set metrics.radius " + nextOuter + " >/dev/null 2>&1"
        setThemePatch(patch, cli, "Radius: " + nextOuter + "px")
    }

    function stepGaps(delta) {
        const next = Math.max(0, Math.min(16, Theme.gap + delta))
        if (next === Theme.gap) return
        setThemeValue("metrics.gap", next, { metrics: { gap: next } }, "Gap: " + next + "px")
    }

    function stepFontSize(delta) {
        const nextMd = Math.max(11, Math.min(16, Theme.fontSize + delta))
        if (nextMd === Theme.fontSize) return
        const patch = {
            typography: {
                fontSize: nextMd,
                sizeXs: Math.max(9, nextMd - 2),
                sizeSm: Math.max(10, nextMd - 1),
                sizeMd: nextMd,
                sizeLg: nextMd + 2,
                sizeXl: nextMd + 9
            }
        }
        const cli = "veyra theme set typography.fontSize " + nextMd + " >/dev/null 2>&1 && " +
            "veyra theme set typography.sizeMd " + nextMd + " >/dev/null 2>&1"
        setThemePatch(patch, cli, "Font: " + nextMd + "px")
    }

    function resetDefaults() {
        const safeTheme = Theme.userPath.replace(/'/g, "'\\''")
        const safeCfg = Config.userPath.replace(/'/g, "'\\''")
        const script =
            "rm -f '" + safeTheme + "' '" + safeCfg + "'; " +
            "if command -v veyra >/dev/null 2>&1; then veyra theme sync >/dev/null 2>&1 || true; fi"
        runWriter(script, "Reset to defaults")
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

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    Text {
                        Layout.leftMargin: 6
                        text: "Theme"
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
                                model: panel.presets

                                Rectangle {
                                    required property var modelData
                                    readonly property bool isActive: Theme.name === ("veyra-" + modelData.id) || Theme.name === modelData.id

                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    radius: Theme.radiusInner
                                    color: isActive
                                        ? Theme.surfaceAlt
                                        : (presetArea.containsMouse ? Theme.surface : "transparent")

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
                                        id: presetArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: panel.applyPreset(modelData.id)
                                    }
                                }
                            }
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    Text {
                        Layout.leftMargin: 6
                        text: "Density"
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
                                model: panel.layoutPresets

                                Rectangle {
                                    required property var modelData
                                    readonly property bool isActive: Config.barHeight === modelData.barHeight
                                        && Theme.gap === modelData.gap
                                        && Theme.radiusControl === modelData.radiusControl
                                        && Theme.fontSize === modelData.fontSize

                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    radius: Theme.radiusInner
                                    color: isActive
                                        ? Theme.surfaceAlt
                                        : (densityArea.containsMouse ? Theme.surface : "transparent")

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
                                        id: densityArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: panel.applyLayoutPreset(modelData.id)
                                    }
                                }
                            }
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    Text {
                        Layout.leftMargin: 6
                        text: "Bar Position"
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
                                model: ["top", "bottom"]

                                Rectangle {
                                    required property string modelData
                                    readonly property bool isActive: Config.barPosition === modelData

                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    radius: Theme.radiusInner
                                    color: isActive
                                        ? Theme.surfaceAlt
                                        : (posArea.containsMouse ? Theme.surface : "transparent")

                                    Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                                    Text {
                                        anchors.centerIn: parent
                                        text: modelData === "top" ? "Top" : "Bottom"
                                        color: isActive ? Theme.fg : Theme.fgMuted
                                        font.family: Theme.fontSans
                                        font.pixelSize: Theme.sizeXs
                                        font.weight: isActive ? Font.Medium : Font.Normal
                                    }

                                    MouseArea {
                                        id: posArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: panel.setBarPosition(modelData)
                                    }
                                }
                            }
                        }
                    }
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
