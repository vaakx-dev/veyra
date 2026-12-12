import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "../config"
import "../ui" as Ui

PanelWindow {
    id: panel

    property bool open: false

    SettingsStore {
        id: store
    }

    function toggle() {
        open = !open
        if (open) {
            store.statusText = ""
            focusScope.forceActiveFocus()
        }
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
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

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

                Ui.LabeledSegmentedControl {
                    title: "Theme"
                    items: store.presets
                    activeId: store.activeThemeId
                    onSelected: function(id) { store.applyPreset(id) }
                }

                Ui.LabeledSegmentedControl {
                    title: "Density"
                    items: store.layoutPresets
                    activeId: store.activeLayoutId
                    onSelected: function(id) { store.applyLayoutPreset(id) }
                }

                Ui.LabeledSegmentedControl {
                    title: "Bar Position"
                    items: store.barPositions
                    activeId: Config.barPosition
                    onSelected: function(id) { store.setBarPosition(id) }
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: Theme.hairline
                }

                Ui.SettingsStepperRow {
                    labelText: "Bar height"
                    valueText: Config.barHeight + "px"
                    onDecrement: store.stepBarHeight(-2)
                    onIncrement: store.stepBarHeight(2)
                }

                Ui.SettingsStepperRow {
                    labelText: "Radius"
                    valueText: Theme.radius + "px"
                    onDecrement: store.stepCornerRadius(-2)
                    onIncrement: store.stepCornerRadius(2)
                }

                Ui.SettingsStepperRow {
                    labelText: "Gaps"
                    valueText: Theme.gap + "px"
                    onDecrement: store.stepGaps(-2)
                    onIncrement: store.stepGaps(2)
                }

                Ui.SettingsStepperRow {
                    labelText: "Font size"
                    valueText: Theme.fontSize + "px"
                    onDecrement: store.stepFontSize(-1)
                    onIncrement: store.stepFontSize(1)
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
                        onClicked: store.resetDefaults()
                    }
                }

                Text {
                    visible: store.statusText.length > 0
                    Layout.leftMargin: 6
                    Layout.bottomMargin: 2
                    text: store.statusText
                    color: Theme.fgMuted
                    font.family: Theme.fontMono
                    font.pixelSize: Theme.sizeXs
                }
            }
        }
    }
}
