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
        { id: "compact", label: "Compact", barHeight: 28, gap: 4, radiusMd: 4, sizeMd: 12 },
        { id: "balanced", label: "Balanced", barHeight: 34, gap: 8, radiusMd: 6, sizeMd: 13 },
        { id: "spacious", label: "Spacious", barHeight: 40, gap: 12, radiusMd: 8, sizeMd: 14 }
    ]

    readonly property var layoutPresetPayloads: ({
        "compact": {
            "config": { "bar": { "height": 28, "margin": 4 } },
            "theme": {
                "metrics": { "gap": 4, "radiusSm": 2, "radiusMd": 4, "radiusLg": 6, "paddingSm": 4, "paddingMd": 8, "paddingLg": 12 },
                "typography": { "sizeXs": 10, "sizeSm": 11, "sizeMd": 12, "sizeLg": 15, "sizeXl": 20 }
            }
        },
        "balanced": {
            "config": { "bar": { "height": 34, "margin": 8 } },
            "theme": {
                "metrics": { "gap": 8, "radiusSm": 4, "radiusMd": 6, "radiusLg": 8, "paddingSm": 6, "paddingMd": 10, "paddingLg": 16 },
                "typography": { "sizeXs": 11, "sizeSm": 12, "sizeMd": 13, "sizeLg": 16, "sizeXl": 22 }
            }
        },
        "spacious": {
            "config": { "bar": { "height": 40, "margin": 12 } },
            "theme": {
                "metrics": { "gap": 12, "radiusSm": 6, "radiusMd": 8, "radiusLg": 10, "paddingSm": 8, "paddingMd": 12, "paddingLg": 20 },
                "typography": { "sizeXs": 12, "sizeSm": 13, "sizeMd": 14, "sizeLg": 17, "sizeXl": 24 }
            }
        }
    })

    readonly property var presetPayloads: ({
        "monochrome-dark": {
            "name": "veyra-monochrome-dark",
            "mode": "dark",
            "colors": {
                "bg": "#0e0f11", "surface": "#15171a", "surfaceElevated": "#1c1f24",
                "surfaceHover": "#24282e", "border": "#2a2f36", "borderFocus": "#5a6270",
                "fg": "#eceef2", "fgMuted": "#9aa2ae", "fgSubtle": "#666e7a",
                "accent": "#e4e7ec", "accentFg": "#0e0f11",
                "danger": "#d96b6b", "warning": "#d6a45b", "success": "#6ec28b"
            }
        },
        "monochrome-light": {
            "name": "veyra-monochrome-light",
            "mode": "light",
            "colors": {
                "bg": "#f4f5f7", "surface": "#ffffff", "surfaceElevated": "#eceef2",
                "surfaceHover": "#e2e5eb", "border": "#d2d6de", "borderFocus": "#7a8290",
                "fg": "#14161a", "fgMuted": "#525866", "fgSubtle": "#7f8694",
                "accent": "#1c1f24", "accentFg": "#f4f5f7",
                "danger": "#c44545", "warning": "#b5822a", "success": "#3d9460"
            }
        },
        "slate": {
            "name": "veyra-slate",
            "mode": "dark",
            "colors": {
                "bg": "#0d1117", "surface": "#141a22", "surfaceElevated": "#1b232e",
                "surfaceHover": "#232d3b", "border": "#2a3545", "borderFocus": "#5c708a",
                "fg": "#e6edf5", "fgMuted": "#8fa0b5", "fgSubtle": "#5f7085",
                "accent": "#d8e4f2", "accentFg": "#0d1117",
                "danger": "#e06c75", "warning": "#deb166", "success": "#6bc490"
            }
        },
        "warm-mono": {
            "name": "veyra-warm-mono",
            "mode": "dark",
            "colors": {
                "bg": "#11100e", "surface": "#191714", "surfaceElevated": "#221f1b",
                "surfaceHover": "#2b2722", "border": "#36312a", "borderFocus": "#6e6559",
                "fg": "#f0ede6", "fgMuted": "#a8a093", "fgSubtle": "#736c61",
                "accent": "#e8e3d8", "accentFg": "#11100e",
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
        runWriter(script, "Preset: " + presetId)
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
        runWriter(script, "Layout: " + presetId)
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
        const next = Math.max(26, Math.min(48, Config.barHeight + delta))
        if (next === Config.barHeight) return
        setConfigValue("bar.height", next, { bar: { height: next } }, "Bar height: " + next + "px")
    }

    function stepCornerRadius(delta) {
        const nextMd = Math.max(0, Math.min(12, Theme.radiusMd + delta))
        if (nextMd === Theme.radiusMd) return
        const nextSm = Math.max(0, nextMd - 2)
        const nextLg = nextMd === 0 ? 0 : nextMd + 2
        const patch = { metrics: { radiusSm: nextSm, radiusMd: nextMd, radiusLg: nextLg } }
        const cli = "veyra theme set metrics.radiusSm " + nextSm + " >/dev/null 2>&1 && " +
            "veyra theme set metrics.radiusMd " + nextMd + " >/dev/null 2>&1 && " +
            "veyra theme set metrics.radiusLg " + nextLg + " >/dev/null 2>&1"
        setThemePatch(patch, cli, "Radius: " + nextMd + "px")
    }

    function stepGaps(delta) {
        const next = Math.max(0, Math.min(16, Theme.gap + delta))
        if (next === Theme.gap) return
        setThemeValue("metrics.gap", next, { metrics: { gap: next } }, "Gap: " + next + "px")
    }

    function stepFontSize(delta) {
        const nextMd = Math.max(11, Math.min(16, Theme.sizeMd + delta))
        if (nextMd === Theme.sizeMd) return
        const patch = {
            typography: {
                sizeXs: Math.max(9, nextMd - 2),
                sizeSm: Math.max(10, nextMd - 1),
                sizeMd: nextMd,
                sizeLg: nextMd + 3,
                sizeXl: nextMd + 9
            }
        }
        const cli = "veyra theme set typography.sizeXs " + patch.typography.sizeXs + " >/dev/null 2>&1 && " +
            "veyra theme set typography.sizeSm " + patch.typography.sizeSm + " >/dev/null 2>&1 && " +
            "veyra theme set typography.sizeMd " + patch.typography.sizeMd + " >/dev/null 2>&1 && " +
            "veyra theme set typography.sizeLg " + patch.typography.sizeLg + " >/dev/null 2>&1 && " +
            "veyra theme set typography.sizeXl " + patch.typography.sizeXl + " >/dev/null 2>&1"
        setThemePatch(patch, cli, "Font size: " + nextMd + "px")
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
            panel.showStatus(code === 0 ? okMessage : "Failed to save settings")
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
        top: Config.barPosition !== "bottom" ? (Config.barHeight + Config.barMargin * 2) : 0
        bottom: Config.barPosition === "bottom" ? (Config.barHeight + Config.barMargin * 2) : 0
        right: Config.barMargin
    }
    implicitWidth: 340
    implicitHeight: body.implicitHeight + Theme.paddingLg * 2
    color: "transparent"
    WlrLayerShell.keyboardFocus: open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    FocusScope {
        id: focusScope
        anchors.fill: parent
        Keys.onEscapePressed: panel.open = false

        Rectangle {
            anchors.fill: parent
            radius: Theme.radiusLg
            color: Theme.surface
            border.color: Theme.borderFocus
            border.width: Theme.borderWidth

            ColumnLayout {
                id: body
                anchors.fill: parent
                anchors.margins: Theme.paddingLg
                spacing: Theme.paddingMd

                RowLayout {
                    Layout.fillWidth: true

                    Text {
                        text: "Appearance & Shell"
                        color: Theme.fg
                        font.family: Theme.uiFamily
                        font.pixelSize: Theme.sizeLg
                        font.weight: Font.DemiBold
                    }

                    Item { Layout.fillWidth: true }

                    Rectangle {
                        width: 24
                        height: 24
                        radius: Theme.radiusSm
                        color: closeArea.containsMouse ? Theme.surfaceHover : "transparent"

                        Text {
                            anchors.centerIn: parent
                            text: "×"
                            color: Theme.fgMuted
                            font.family: Theme.uiFamily
                            font.pixelSize: Theme.sizeMd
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
                    spacing: 6

                    Text {
                        text: "Theme Preset"
                        color: Theme.fgMuted
                        font.family: Theme.uiFamily
                        font.pixelSize: Theme.sizeXs
                        font.weight: Font.Medium
                    }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
                        columnSpacing: 6
                        rowSpacing: 6

                        Repeater {
                            model: panel.presets

                            Rectangle {
                                required property var modelData
                                readonly property bool isActive: Theme.name === ("veyra-" + modelData.id) || Theme.name === modelData.id

                                Layout.fillWidth: true
                                height: 30
                                radius: Theme.radiusSm
                                color: isActive
                                    ? Theme.accent
                                    : (presetArea.containsMouse ? Theme.surfaceHover : Theme.surfaceElevated)
                                border.color: isActive ? Theme.accent : Theme.border
                                border.width: Theme.borderWidth

                                Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.label
                                    color: isActive ? Theme.accentFg : Theme.fg
                                    font.family: Theme.uiFamily
                                    font.pixelSize: Theme.sizeSm
                                    font.weight: isActive ? Font.DemiBold : Font.Normal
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

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Text {
                        text: "Layout Density"
                        color: Theme.fgMuted
                        font.family: Theme.uiFamily
                        font.pixelSize: Theme.sizeXs
                        font.weight: Font.Medium
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: panel.layoutPresets

                            Rectangle {
                                required property var modelData
                                readonly property bool isActive: Config.barHeight === modelData.barHeight
                                    && Theme.gap === modelData.gap
                                    && Theme.radiusMd === modelData.radiusMd
                                    && Theme.sizeMd === modelData.sizeMd

                                Layout.fillWidth: true
                                height: 30
                                radius: Theme.radiusSm
                                color: isActive
                                    ? Theme.accent
                                    : (densityArea.containsMouse ? Theme.surfaceHover : Theme.surfaceElevated)
                                border.color: isActive ? Theme.accent : Theme.border
                                border.width: Theme.borderWidth

                                Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.label
                                    color: isActive ? Theme.accentFg : Theme.fg
                                    font.family: Theme.uiFamily
                                    font.pixelSize: Theme.sizeSm
                                    font.weight: isActive ? Font.DemiBold : Font.Normal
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

                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: Theme.border
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.gap

                    Text {
                        text: "Bar position"
                        color: Theme.fg
                        font.family: Theme.uiFamily
                        font.pixelSize: Theme.sizeSm
                    }

                    Item { Layout.fillWidth: true }

                    Repeater {
                        model: ["top", "bottom"]

                        Rectangle {
                            required property string modelData
                            readonly property bool isActive: Config.barPosition === modelData

                            implicitWidth: 62
                            height: 26
                            radius: Theme.radiusSm
                            color: isActive
                                ? Theme.accent
                                : (posArea.containsMouse ? Theme.surfaceHover : Theme.surfaceElevated)
                            border.color: isActive ? Theme.accent : Theme.border
                            border.width: Theme.borderWidth

                            Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                            Text {
                                anchors.centerIn: parent
                                text: modelData === "top" ? "Top" : "Bottom"
                                color: isActive ? Theme.accentFg : Theme.fg
                                font.family: Theme.uiFamily
                                font.pixelSize: Theme.sizeXs
                                font.weight: isActive ? Font.DemiBold : Font.Normal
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

                component StepperRow: RowLayout {
                    property string labelText: ""
                    property string valueText: ""
                    signal decrement()
                    signal increment()

                    Layout.fillWidth: true
                    spacing: 6

                    Text {
                        text: labelText
                        color: Theme.fg
                        font.family: Theme.uiFamily
                        font.pixelSize: Theme.sizeSm
                    }

                    Item { Layout.fillWidth: true }

                    Rectangle {
                        width: 26
                        height: 26
                        radius: Theme.radiusSm
                        color: minusArea.containsMouse ? Theme.surfaceHover : Theme.surfaceElevated
                        border.color: Theme.border
                        border.width: Theme.borderWidth

                        Text {
                            anchors.centerIn: parent
                            text: "-"
                            color: Theme.fg
                            font.family: Theme.monoFamily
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
                        Layout.preferredWidth: 44
                        horizontalAlignment: Text.AlignHCenter
                        text: valueText
                        color: Theme.fgMuted
                        font.family: Theme.monoFamily
                        font.pixelSize: Theme.sizeXs
                    }

                    Rectangle {
                        width: 26
                        height: 26
                        radius: Theme.radiusSm
                        color: plusArea.containsMouse ? Theme.surfaceHover : Theme.surfaceElevated
                        border.color: Theme.border
                        border.width: Theme.borderWidth

                        Text {
                            anchors.centerIn: parent
                            text: "+"
                            color: Theme.fg
                            font.family: Theme.monoFamily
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
                    labelText: "Corner radius"
                    valueText: Theme.radiusMd + "px"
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
                    valueText: Theme.sizeMd + "px"
                    onDecrement: panel.stepFontSize(-1)
                    onIncrement: panel.stepFontSize(1)
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: Theme.border
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Rectangle {
                        Layout.fillWidth: true
                        height: 30
                        radius: Theme.radiusSm
                        color: editThemeArea.containsMouse ? Theme.surfaceHover : Theme.surfaceElevated
                        border.color: Theme.border
                        border.width: Theme.borderWidth

                        Text {
                            anchors.centerIn: parent
                            text: "theme.json"
                            color: Theme.fgMuted
                            font.family: Theme.monoFamily
                            font.pixelSize: Theme.sizeXs
                        }

                        MouseArea {
                            id: editThemeArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                Quickshell.execDetached([Config.terminal, "-e", "micro", Theme.userPath])
                                panel.open = false
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 30
                        radius: Theme.radiusSm
                        color: editCfgArea.containsMouse ? Theme.surfaceHover : Theme.surfaceElevated
                        border.color: Theme.border
                        border.width: Theme.borderWidth

                        Text {
                            anchors.centerIn: parent
                            text: "config.json"
                            color: Theme.fgMuted
                            font.family: Theme.monoFamily
                            font.pixelSize: Theme.sizeXs
                        }

                        MouseArea {
                            id: editCfgArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                Quickshell.execDetached([Config.terminal, "-e", "micro", Config.userPath])
                                panel.open = false
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 32
                    radius: Theme.radiusSm
                    color: resetArea.containsMouse ? Theme.surfaceHover : Theme.surfaceElevated
                    border.color: resetArea.containsMouse ? Theme.danger : Theme.border
                    border.width: Theme.borderWidth

                    Behavior on border.color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                    Text {
                        anchors.centerIn: parent
                        text: "Reset to defaults"
                        color: resetArea.containsMouse ? Theme.danger : Theme.fgMuted
                        font.family: Theme.uiFamily
                        font.pixelSize: Theme.sizeSm
                        font.weight: Font.Medium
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
                    text: panel.statusText
                    color: Theme.fgMuted
                    font.family: Theme.monoFamily
                    font.pixelSize: Theme.sizeXs
                }
            }
        }
    }
}
