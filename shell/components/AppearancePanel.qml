pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../config"
import "../ui" as Ui
import "./appearance" as Appearance

PanelWindow {
    id: panel
    required property var weather

    property bool open: false
    property bool welcome: false
    property bool advanced: false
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
            if (code !== 0) settingsStore.showStatus("Could not save terminal appearance.")
            if (panel.dismissPending) {
                panel.dismissPending = false
                Qt.callLater(panel.appearance, "dismiss")
            }
        }
    }

    Component.onCompleted: appearance("status")

    function show(firstRun) {
        welcome = firstRun
        advanced = false
        open = true
        settingsStore.statusText = ""
        scroll.contentY = 0
        closeButton.forceActiveFocus(Qt.OtherFocusReason)
        if (Theme.motionMs > 0) reveal.restart()
    }

    function finish(setup) {
        if (advancedControls.durationFocused) closeButton.forceActiveFocus(Qt.OtherFocusReason)
        if (welcome) appearance("dismiss")
        if (setup) show(false)
        else open = false
    }

    SettingsStore {
        id: settingsStore
        onSaved: panel.saved()
    }

    visible: open
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    FocusScope {
        id: focusScope
        anchors.fill: parent
        Keys.onEscapePressed: {
            if (panel.advanced) panel.advanced = false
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
            MouseArea { anchors.fill: parent }
            width: Math.min(parent.width, 432)
            height: Math.min(parent.height, layout.implicitHeight)
            x: (parent.width - width) / 2
            y: (parent.height - height) / 2
            radius: Theme.radius
            color: Theme.surface
            NumberAnimation { id: reveal; target: sheet; property: "opacity"; from: 0; to: 1; duration: Theme.motionMs }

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

                    Ui.Label {
                        Layout.fillWidth: true
                        text: panel.welcome ? "Welcome to Veyra" : "Appearance"
                        font.pixelSize: Theme.fontSize + 4
                        font.weight: Font.DemiBold
                        wrapMode: Text.WordWrap
                    }

                    Ui.CloseButton {
                        id: closeButton
                        buttonSize: 32
                        onClicked: panel.finish(false)
                    }
                }

                Ui.Rule { visible: !panel.welcome }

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

                        Ui.Label {
                            visible: panel.welcome
                            Layout.fillWidth: true
                            muted: true
                            font.pixelSize: Theme.fontSize
                            wrapMode: Text.WordWrap
                            text: "Choose a theme and terminal background. You can change both later in Appearance."
                        }

                        Appearance.TerminalPreview {
                            visible: !panel.welcome
                            surfaceMode: panel.surfaceMode
                        }

                        Appearance.ThemeSwatches {
                            presets: settingsStore.presets.slice(0, 3)
                            activeThemeId: settingsStore.activeThemeId
                            onSelected: id => settingsStore.applyPreset(id)
                        }

                        Ui.LabeledSegmentedControl {
                            title: "Terminal background"
                            enabled: !writer.running
                            items: [{id: "opaque", label: "Opaque"}, {id: "transparent", label: "Transparent"}, {id: "glassy", label: "Glassy"}]
                            activeId: panel.surfaceMode
                            onSelected: id => panel.appearance(id)
                        }

                        Appearance.WelcomeExtras {
                            visible: panel.welcome
                            weather: panel.weather
                        }

                        Ui.Button {
                            visible: !panel.welcome
                            Layout.fillWidth: true
                            variant: "ghost"
                            text: panel.advanced ? "Hide adjustments" : "More themes, spacing and motion…"
                            onClicked: panel.advanced = !panel.advanced
                        }

                        Appearance.AdvancedAdjustments {
                            id: advancedControls
                            visible: !panel.welcome && panel.advanced
                            store: settingsStore
                            onFocusClose: closeButton.forceActiveFocus(Qt.OtherFocusReason)
                        }
                    }
                }

                Ui.Label {
                    visible: settingsStore.statusText !== ""
                    Layout.fillWidth: true
                    Layout.leftMargin: 20
                    Layout.rightMargin: 20
                    Layout.bottomMargin: 12
                    color: Theme.danger
                    wrapMode: Text.WordWrap
                    text: settingsStore.statusText
                }

                RowLayout {
                    visible: panel.welcome
                    Layout.fillWidth: true
                    Layout.leftMargin: 16
                    Layout.rightMargin: 16
                    Layout.topMargin: 14
                    Layout.bottomMargin: 14
                    Ui.Button { text: "Appearance"; variant: "ghost"; onClicked: panel.finish(true) }
                    Item { Layout.fillWidth: true }
                    Ui.Button { text: "Get started"; variant: "primary"; onClicked: panel.finish(false) }
                }
            }
        }
    }
}
