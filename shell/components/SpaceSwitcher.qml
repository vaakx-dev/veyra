import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "../config"

PanelWindow {
    id: switcher

    signal spaceSelected(string name)

    property bool open: false
    property var spaces: [
        { name: "main", desc: "Default desktop workspace" },
        { name: "code", desc: "Development & coding agents" },
        { name: "ops", desc: "System administration & logs" }
    ]

    function toggle() {
        open = !open
    }

    visible: open
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    WlrLayerShell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    MouseArea {
        anchors.fill: parent
        onClicked: switcher.open = false
    }

    Rectangle {
        anchors.centerIn: parent
        width: 380
        implicitHeight: col.implicitHeight + Theme.paddingLg * 2
        radius: Theme.radiusLg
        color: Theme.surface
        border.color: Theme.borderFocus
        border.width: Theme.borderWidth

        Keys.onEscapePressed: switcher.open = false

        ColumnLayout {
            id: col
            anchors.fill: parent
            anchors.margins: Theme.paddingLg
            spacing: Theme.gap

            Text {
                text: "Agent Spaces"
                color: Theme.fg
                font.family: Theme.uiFamily
                font.pixelSize: Theme.sizeLg
                font.weight: Font.DemiBold
            }

            Repeater {
                model: switcher.spaces

                Rectangle {
                    Layout.fillWidth: true
                    height: 38
                    radius: Theme.radiusSm
                    color: spaceArea.containsMouse ? Theme.surfaceHover : Theme.surfaceElevated
                    border.color: Theme.border
                    border.width: Theme.borderWidth

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.paddingMd
                        anchors.rightMargin: Theme.paddingMd

                        Text {
                            text: modelData.name
                            color: Theme.fg
                            font.family: Theme.monoFamily
                            font.pixelSize: Theme.sizeSm
                            font.weight: Font.Medium
                        }

                        Item { Layout.fillWidth: true }

                        Text {
                            text: modelData.desc
                            color: Theme.fgMuted
                            font.family: Theme.uiFamily
                            font.pixelSize: Theme.sizeXs
                        }
                    }

                    MouseArea {
                        id: spaceArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: {
                            switcher.spaceSelected(modelData.name)
                            switcher.open = false
                        }
                    }
                }
            }
        }
    }
}
