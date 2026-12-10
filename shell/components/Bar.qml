import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "../config"

PanelWindow {
    id: bar

    signal toggleLauncher()
    signal toggleSpaces()
    signal toggleSettings()

    property string activeSpace: Config.defaultSpace
    property string clockText: Qt.formatTime(new Date(), "HH:mm")

    anchors {
        top: Config.barPosition === "top"
        bottom: Config.barPosition === "bottom"
        left: true
        right: true
    }

    implicitHeight: Config.barHeight
    margins {
        top: Config.barPosition === "top" ? Config.barMargin : 0
        bottom: Config.barPosition === "bottom" ? Config.barMargin : 0
        left: Config.barMargin
        right: Config.barMargin
    }
    color: "transparent"

    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: bar.clockText = Qt.formatTime(new Date(), "HH:mm")
    }

    Rectangle {
        anchors.fill: parent
        radius: Theme.radiusMd
        color: Theme.surface
        border.color: Theme.border
        border.width: Theme.borderWidth

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Theme.paddingMd
            anchors.rightMargin: Theme.paddingMd
            spacing: Theme.gap

            // Left: Space pill + launcher trigger
            Rectangle {
                implicitWidth: spaceLabel.implicitWidth + Theme.paddingMd * 2
                height: 22
                radius: Theme.radiusSm
                color: Theme.surfaceElevated
                border.color: Theme.border
                border.width: Theme.borderWidth

                Text {
                    id: spaceLabel
                    anchors.centerIn: parent
                    text: bar.activeSpace
                    color: Theme.fg
                    font.family: Theme.monoFamily
                    font.pixelSize: Theme.sizeXs
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: bar.toggleSpaces()
                }
            }

            Text {
                text: "Apps"
                color: Theme.fgMuted
                font.family: Theme.uiFamily
                font.pixelSize: Theme.sizeSm
                MouseArea {
                    anchors.fill: parent
                    onClicked: bar.toggleLauncher()
                }
            }

            Item { Layout.fillWidth: true }

            // Center: Clock
            Text {
                text: bar.clockText
                color: Theme.fg
                font.family: Theme.monoFamily
                font.pixelSize: Theme.sizeSm
                font.weight: Font.Medium
            }

            Item { Layout.fillWidth: true }

            // Right: Settings trigger
            Text {
                text: "Settings"
                color: Theme.fgMuted
                font.family: Theme.uiFamily
                font.pixelSize: Theme.sizeSm
                MouseArea {
                    anchors.fill: parent
                    onClicked: bar.toggleSettings()
                }
            }
        }
    }
}
