import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "../config"

PanelWindow {
    id: panel

    property bool open: false

    function toggle() {
        open = !open
    }

    visible: open
    anchors {
        top: true
        right: true
    }
    margins {
        top: Config.barHeight + Config.barMargin * 2
        right: Config.barMargin
    }
    implicitWidth: 320
    implicitHeight: body.implicitHeight + Theme.paddingLg * 2
    color: "transparent"
    WlrLayerShell.keyboardFocus: open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    Rectangle {
        anchors.fill: parent
        radius: Theme.radiusLg
        color: Theme.surface
        border.color: Theme.border
        border.width: Theme.borderWidth

        ColumnLayout {
            id: body
            anchors.fill: parent
            anchors.margins: Theme.paddingLg
            spacing: Theme.paddingMd

            RowLayout {
                Layout.fillWidth: true

                Text {
                    text: "Veyra Settings"
                    color: Theme.fg
                    font.family: Theme.uiFamily
                    font.pixelSize: Theme.sizeLg
                    font.weight: Font.DemiBold
                }

                Item { Layout.fillWidth: true }

                Text {
                    text: "Close"
                    color: Theme.fgMuted
                    font.family: Theme.uiFamily
                    font.pixelSize: Theme.sizeXs
                    MouseArea {
                        anchors.fill: parent
                        onClicked: panel.open = false
                    }
                }
            }

            Text {
                text: "Theme: " + (Theme.data.name || "veyra-monochrome-dark")
                color: Theme.fgMuted
                font.family: Theme.monoFamily
                font.pixelSize: Theme.sizeXs
            }

            Text {
                text: "Bar position: " + Config.barPosition + " (" + Config.barHeight + "px)"
                color: Theme.fgMuted
                font.family: Theme.monoFamily
                font.pixelSize: Theme.sizeXs
            }

            Text {
                text: "Live reload watches ~/.config/veyra/theme.json and config.json."
                color: Theme.fgSubtle
                font.family: Theme.uiFamily
                font.pixelSize: Theme.sizeXs
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }

            Rectangle {
                Layout.fillWidth: true
                height: 32
                radius: Theme.radiusSm
                color: Theme.surfaceElevated
                border.color: Theme.border
                border.width: Theme.borderWidth

                Text {
                    anchors.centerIn: parent
                    text: "Edit theme.json in Micro"
                    color: Theme.fg
                    font.family: Theme.uiFamily
                    font.pixelSize: Theme.sizeSm
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        Quickshell.execDetached([Config.terminal, "-e", "micro", Theme.userPath])
                        panel.open = false
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                height: 32
                radius: Theme.radiusSm
                color: Theme.surfaceElevated
                border.color: Theme.border
                border.width: Theme.borderWidth

                Text {
                    anchors.centerIn: parent
                    text: "Edit config.json in Micro"
                    color: Theme.fg
                    font.family: Theme.uiFamily
                    font.pixelSize: Theme.sizeSm
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        Quickshell.execDetached([Config.terminal, "-e", "micro", Config.userPath])
                        panel.open = false
                    }
                }
            }
        }
    }
}
