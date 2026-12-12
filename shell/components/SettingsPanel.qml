pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import QtQuick.Templates as T
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../config"
import "../ui" as Ui

PanelWindow {
    id: panel

    property bool open: false
    property bool welcome: false
    property bool confirmingReset: false
    property string surfaceMode: "opaque"
    property bool dismissPending: false
    signal saved()

    function appearance(action) {
        if (writer.running) {
            if (action === "dismiss") dismissPending = true
            return
        }
        writer.command = ["python", Quickshell.shellPath("services/appearance.py"), Theme.userDir, action]
        writer.running = true
    }

    Process {
        id: writer
        stdout: StdioCollector {
            onStreamFinished: {
                const state = text.trim().split(" ")
                if (state.length !== 2) return
                panel.surfaceMode = state[0]
                if (writer.command[3] !== "status") panel.saved()
                if (state[1] === "1") panel.show(true)
            }
        }
        onExited: function(code) {
            if (code !== 0) store.showStatus("Could not save terminal appearance.")
            if (panel.dismissPending) {
                panel.dismissPending = false
                Qt.callLater(panel.appearance, "dismiss")
            }
        }
    }

    Component.onCompleted: appearance("status")

    function show(firstRun) {
        welcome = firstRun
        confirmingReset = false
        open = true
        store.statusText = ""
        scroll.contentY = 0
        closeButton.forceActiveFocus(Qt.OtherFocusReason)
        if (Theme.motionMs > 0) reveal.restart()
    }

    function finish(setup) {
        if (durationInput.activeFocus) closeButton.forceActiveFocus(Qt.OtherFocusReason)
        if (welcome) appearance("dismiss")
        if (setup) show(false)
        else open = false
    }

    function toggle() {
        if (open) finish(false)
        else show(false)
    }

    SettingsStore {
        id: store
        onSaved: panel.saved()
    }

    visible: open
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    component Rule: Rectangle {
        Layout.fillWidth: true
        implicitHeight: 1
        color: Theme.hairline
    }

    component Label: Text {
        color: Theme.fg
        font.family: Theme.fontSans
        font.pixelSize: Theme.sizeSm
        wrapMode: Text.WordWrap
    }

    FocusScope {
        id: focusScope
        anchors.fill: parent
        Keys.onEscapePressed: {
            if (panel.confirmingReset) panel.confirmingReset = false
            else panel.finish(false)
        }

        Rectangle {
            anchors.fill: parent
            color: Theme.scrim
            opacity: panel.welcome ? 0.8 : 0.45
            MouseArea {
                anchors.fill: parent
                onClicked: if (!panel.welcome) panel.finish(false)
            }
        }

        Rectangle {
            id: sheet
            width: Math.min(parent.width, panel.welcome ? 408 : 364)
            height: panel.welcome ? Math.min(parent.height, layout.implicitHeight) : parent.height
            x: panel.welcome ? (parent.width - width) / 2 : parent.width - width
            y: panel.welcome ? (parent.height - height) / 2 : 0
            radius: panel.welcome ? Theme.radius : 0
            color: Theme.surface
            transform: Translate { id: shift }

            ParallelAnimation {
                id: reveal
                NumberAnimation {
                    target: shift
                    property: "x"
                    from: panel.welcome ? 0 : sheet.width
                    to: 0
                    duration: Theme.motionMs
                    easing.type: Easing.OutCubic
                }
                NumberAnimation {
                    target: sheet
                    property: "opacity"
                    from: panel.welcome ? 0 : 1
                    to: 1
                    duration: Theme.motionMs
                    easing.type: Easing.OutCubic
                }
            }

            MouseArea {
                anchors.fill: parent
                onPressed: closeButton.forceActiveFocus(Qt.OtherFocusReason)
            }
            Rectangle {
                visible: !panel.welcome
                width: 1
                height: parent.height
                color: Theme.hairline
            }

            ColumnLayout {
                id: layout
                anchors.fill: parent
                spacing: 0

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 20
                    Layout.rightMargin: 14
                    Layout.topMargin: 14
                    Layout.bottomMargin: 14

                    Label {
                        Layout.fillWidth: true
                        text: panel.welcome ? "Welcome to Veyra" : "Appearance"
                        font.pixelSize: Theme.fontSize + 4
                        font.weight: Font.DemiBold
                    }

                    T.Button {
                        id: closeButton
                        Layout.preferredWidth: 32
                        Layout.preferredHeight: 32
                        hoverEnabled: true
                        focusPolicy: Qt.StrongFocus
                        Accessible.name: "Close"
                        Keys.onReturnPressed: click()
                        Keys.onEnterPressed: click()
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        background: Rectangle {
                            color: closeButton.hovered ? Theme.highlight : "transparent"
                            radius: Theme.radiusControl
                            border.width: closeButton.visualFocus ? 1 : 0
                            border.color: Theme.fgMuted
                        }
                        UiIcon {
                            name: "actions/close"
                            anchors.centerIn: parent
                            color: closeButton.hovered ? Theme.fg : Theme.fgMuted
                        }
                        onClicked: panel.finish(false)
                    }
                }

                Rule { visible: !panel.welcome }

                Flickable {
                    id: scroll
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: body.implicitHeight + (panel.welcome ? 0 : 34)
                    clip: true
                    contentHeight: body.implicitHeight + (panel.welcome ? 0 : 34)
                    contentWidth: width
                    boundsBehavior: Flickable.StopAtBounds
                    Controls.ScrollBar.vertical: Controls.ScrollBar {
                        policy: scroll.contentHeight > scroll.height ? Controls.ScrollBar.AsNeeded : Controls.ScrollBar.AlwaysOff
                    }

                    // Reveal keyboard navigation targets even on a short display.
                    Connections {
                        target: scroll.Window.window
                        function onActiveFocusItemChanged() {
                            const item = scroll.Window.window?.activeFocusItem
                            let ancestor = item
                            while (ancestor && ancestor !== body) ancestor = ancestor.parent
                            if (!ancestor) return
                            const top = item.mapToItem(scroll.contentItem, 0, 0).y
                            if (top < scroll.contentY) scroll.contentY = Math.max(0, top - 8)
                            else if (top + item.height > scroll.contentY + scroll.height)
                                scroll.contentY = Math.min(scroll.contentHeight - scroll.height,
                                    top + item.height + 8 - scroll.height)
                        }
                    }

                    ColumnLayout {
                        id: body
                        x: 20
                        y: panel.welcome ? 0 : 16
                        width: scroll.width - 40
                        spacing: 16

                        Label {
                            visible: panel.welcome
                            Layout.fillWidth: true
                            color: Theme.fgMuted
                            font.pixelSize: Theme.fontSize
                            text: "Choose a theme and terminal background. You can change both later in Appearance."
                        }

                        Ui.LabeledSegmentedControl {
                            title: "Theme"
                            items: store.presets
                            activeId: store.activeThemeId
                            onSelected: id => store.applyPreset(id)
                        }

                        Ui.LabeledSegmentedControl {
                            title: "Terminal background"
                            enabled: !writer.running
                            items: [{id: "opaque", label: "Opaque"}, {id: "transparent", label: "Transparent"}, {id: "glassy", label: "Glassy"}]
                            activeId: panel.surfaceMode
                            onSelected: id => panel.appearance(id)
                        }

                        Rule {}

                        ColumnLayout {
                            Layout.fillWidth: true
                            visible: panel.welcome
                            spacing: 10
                            Repeater {
                                model: [["Open terminal", "Super+Enter"], ["Open apps", "Super+Space"],
                                        ["Command palette", "Super+Alt+Space"], ["Search clipboard", "Super+Ctrl+V"],
                                        ["All shortcuts", "Super+K"]]
                                RowLayout {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Label { text: parent.modelData[0]; Layout.fillWidth: true }
                                    Label { text: parent.modelData[1]; color: Theme.fgMuted; font.family: Theme.fontMono }
                                }
                            }
                        }

                        ColumnLayout {
                            visible: !panel.welcome
                            Layout.fillWidth: true
                            spacing: 14

                            Ui.LabeledSegmentedControl {
                                title: "Density"
                                items: store.layoutPresets
                                activeId: store.activeLayoutId
                                onSelected: id => store.applyLayoutPreset(id)
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Ui.SettingsStepperRow {
                                    labelText: "Text size"
                                    value: Theme.fontSize
                                    minimum: 11
                                    maximum: 16
                                    onDecrement: store.stepFontSize(-1)
                                    onIncrement: store.stepFontSize(1)
                                }
                                Ui.SettingsStepperRow {
                                    labelText: "Control corners"
                                    value: Theme.radiusControl
                                    minimum: 0
                                    maximum: 12
                                    onDecrement: store.stepCornerRadius(-1)
                                    onIncrement: store.stepCornerRadius(1)
                                }
                                Ui.SettingsStepperRow {
                                    labelText: "Window gaps"
                                    value: Theme.gap
                                    minimum: 0
                                    maximum: 16
                                    onDecrement: store.stepGaps(-1)
                                    onIncrement: store.stepGaps(1)
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                Ui.LabeledSegmentedControl {
                                    title: "Motion"
                                    items: [{id: "0", label: "Off"}, {id: "120", label: "120"}, {id: "320", label: "320"}]
                                    activeId: durationInput.activeFocus ? durationInput.text : String(Theme.motionMs)
                                    onSelected: id => store.setMotion(Number(id))
                                }
                                Rectangle {
                                    Layout.alignment: Qt.AlignBottom
                                    implicitHeight: Math.max(34, Theme.fontSize + 20)
                                    implicitWidth: 92
                                    color: "transparent"
                                    radius: Theme.radiusControl
                                    border.color: durationInput.activeFocus ? Theme.fgMuted : Theme.border
                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        spacing: 4
                                        TextInput {
                                            id: durationInput
                                            Layout.fillWidth: true
                                            Accessible.name: "Custom motion duration in milliseconds"
                                            inputMethodHints: Qt.ImhDigitsOnly
                                            font.family: Theme.fontSans
                                            font.pixelSize: Theme.sizeSm
                                            text: String(Theme.motionMs)
                                            color: Theme.fg
                                            selectionColor: Theme.selection
                                            selectedTextColor: Theme.fg
                                            horizontalAlignment: TextInput.AlignRight
                                            activeFocusOnTab: true
                                            selectByMouse: true
                                            clip: true
                                            validator: RegularExpressionValidator { regularExpression: /[0-9]{1,6}/ }
                                            onEditingFinished: {
                                                if (acceptableInput) store.setMotion(Number(text))
                                            }
                                            Keys.onEscapePressed: {
                                                text = Qt.binding(() => String(Theme.motionMs))
                                                closeButton.forceActiveFocus(Qt.OtherFocusReason)
                                            }
                                            onActiveFocusChanged: {
                                                if (activeFocus) selectAll()
                                                else if (!acceptableInput) text = Qt.binding(() => String(Theme.motionMs))
                                            }
                                        }
                                        Label { text: "ms"; color: Theme.fgMuted }
                                    }
                                }
                            }

                            Rule {}

                            Ui.LabeledSegmentedControl {
                                title: "Bar position"
                                items: store.barPositions
                                activeId: Config.barPosition
                                onSelected: id => store.setBarPosition(id)
                            }

                            Ui.SettingsStepperRow {
                                labelText: "Bar height"
                                value: Config.barHeight
                                minimum: 24
                                maximum: 44
                                onDecrement: store.stepBarHeight(-2)
                                onIncrement: store.stepBarHeight(2)
                            }

                            Rule {}

                            RowLayout {
                                Layout.fillWidth: true
                                Label { text: "Edit files"; Layout.fillWidth: true; color: Theme.fgMuted }
                                Repeater {
                                    model: [Theme.userPath, Config.userPath]
                                    Ui.Button {
                                        required property string modelData
                                        text: modelData.split("/").pop()
                                        variant: "ghost"
                                        mono: true
                                        compact: true
                                        onClicked: {
                                            Quickshell.execDetached(["ghostty", "-e", "micro", modelData])
                                            panel.finish(false)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                Label {
                    visible: store.statusText !== ""
                    Layout.fillWidth: true
                    Layout.leftMargin: 20
                    Layout.rightMargin: 20
                    Layout.bottomMargin: 12
                    color: Theme.danger
                    text: store.statusText
                }

                Rule { visible: !panel.welcome }
                Label {
                    visible: panel.confirmingReset
                    Layout.fillWidth: true
                    Layout.leftMargin: 20
                    Layout.rightMargin: 20
                    Layout.topMargin: 14
                    text: "Remove all overrides in theme.json and config.json?"
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 16
                    Layout.rightMargin: 16
                    Layout.topMargin: 14
                    Layout.bottomMargin: 14
                    Ui.Button {
                        text: panel.welcome ? "Appearance" : panel.confirmingReset ? "Cancel" : "Reset defaults"
                        variant: "ghost"
                        onClicked: {
                            if (panel.welcome) panel.finish(true)
                            else panel.confirmingReset = !panel.confirmingReset
                        }
                    }
                    Item { Layout.fillWidth: true }
                    Ui.Button {
                        text: panel.welcome ? "Get started" : panel.confirmingReset ? "Reset" : "Done"
                        variant: "primary"
                        onClicked: {
                            if (panel.confirmingReset) {
                                panel.confirmingReset = false
                                store.resetDefaults()
                            } else panel.finish(false)
                        }
                    }
                }
            }
        }
    }
}
