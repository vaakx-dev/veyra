import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "../config"
import "../services"

PanelWindow {
    id: bar

    signal toggleLauncher()
    signal toggleSpaces()
    signal toggleSettings()
    signal triggerLock()

    property string activeSpace: Config.defaultSpace

    anchors {
        top: Config.barPosition !== "bottom"
        bottom: Config.barPosition === "bottom"
        left: true
        right: true
    }

    implicitHeight: Config.barHeight
    margins {
        top: 0
        bottom: 0
        left: 0
        right: 0
    }
    color: "transparent"

    NiriState {
        id: niri
    }

    SystemStatus {
        id: sysStatus
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.bg

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: Config.barPosition === "bottom" ? parent.top : undefined
            anchors.bottom: Config.barPosition !== "bottom" ? parent.bottom : undefined
            height: 1
            color: Theme.hairline
        }

        RowLayout {
            anchors.left: parent.left
            anchors.leftMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.itemGap

            Repeater {
                model: niri.workspaces

                Rectangle {
                    required property var modelData
                    readonly property bool isCurrent: !!modelData.is_focused || !!modelData.is_active
                    readonly property string wsLabel: String(modelData.idx)

                    width: 20
                    height: 20
                    radius: Theme.radiusInner
                    color: isCurrent
                        ? Theme.surfaceAlt
                        : (wsArea.containsMouse ? Theme.surface : "transparent")

                    Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                    Text {
                        anchors.centerIn: parent
                        text: wsLabel
                        color: isCurrent ? Theme.fg : (wsArea.containsMouse ? Theme.fg : Theme.fgMuted)
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.sizeXs
                        font.weight: isCurrent ? Font.Medium : Font.Normal
                    }

                    MouseArea {
                        id: wsArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: niri.focusWorkspace(modelData.idx)
                    }
                }
            }
        }

        Text {
            anchors.centerIn: parent
            text: sysStatus.clockTime
            color: Theme.fg
            font.family: Theme.fontMono
            font.pixelSize: Theme.sizeSm
            font.weight: Font.Medium
        }

        RowLayout {
            anchors.right: parent.right
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

            Rectangle {
                visible: Config.spacesEnabled
                implicitWidth: spaceIndicatorRow.implicitWidth + (sysStatus.runningSpaceCount > 0 ? 10 : 8)
                height: 20
                radius: Theme.radiusInner
                color: spaceArea.containsMouse ? Theme.surfaceAlt : (sysStatus.runningSpaceCount > 0 ? Theme.surface : "transparent")

                Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                RowLayout {
                    id: spaceIndicatorRow
                    anchors.centerIn: parent
                    spacing: 4

                    Rectangle {
                        width: 5
                        height: 5
                        radius: 1
                        color: sysStatus.runningSpaceCount > 0 ? Theme.fg : Theme.fgMuted
                        opacity: sysStatus.runningSpaceCount > 0 ? 1.0 : 0.6
                    }

                    Text {
                        visible: sysStatus.runningSpaceCount > 0
                        text: String(sysStatus.runningSpaceCount)
                        color: Theme.fg
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.sizeXs
                        font.weight: Font.Medium
                    }
                }

                MouseArea {
                    id: spaceArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: bar.toggleSpaces()
                }
            }

            Rectangle {
                visible: sysStatus.volumeLevel >= 0
                width: 20
                height: 20
                radius: Theme.radiusInner
                color: volArea.containsMouse ? Theme.surfaceAlt : "transparent"

                Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                Row {
                    anchors.centerIn: parent
                    spacing: 2
                    opacity: sysStatus.volumeMuted ? 0.3 : 1.0

                    Rectangle {
                        width: 2
                        height: 4
                        radius: 1
                        anchors.bottom: parent.bottom
                        color: (!sysStatus.volumeMuted && sysStatus.volumeLevel > 0) ? Theme.fg : Theme.fgMuted
                        opacity: sysStatus.volumeLevel > 0 ? 0.9 : 0.35
                    }

                    Rectangle {
                        width: 2
                        height: 7
                        radius: 1
                        anchors.bottom: parent.bottom
                        color: (!sysStatus.volumeMuted && sysStatus.volumeLevel >= 35) ? Theme.fg : Theme.fgMuted
                        opacity: sysStatus.volumeLevel >= 35 ? 0.9 : 0.35
                    }

                    Rectangle {
                        width: 2
                        height: 10
                        radius: 1
                        anchors.bottom: parent.bottom
                        color: (!sysStatus.volumeMuted && sysStatus.volumeLevel >= 70) ? Theme.fg : Theme.fgMuted
                        opacity: sysStatus.volumeLevel >= 70 ? 0.9 : 0.35
                    }
                }

                MouseArea {
                    id: volArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: sysStatus.toggleMute()
                }
            }

            Item {
                visible: sysStatus.networkKnown
                width: 14
                height: 20

                Row {
                    anchors.centerIn: parent
                    spacing: 2
                    opacity: sysStatus.networkOnline ? 0.9 : 0.3

                    Rectangle {
                        width: 2
                        height: 4
                        radius: 1
                        anchors.bottom: parent.bottom
                        color: Theme.fgMuted
                    }

                    Rectangle {
                        width: 2
                        height: 7
                        radius: 1
                        anchors.bottom: parent.bottom
                        color: Theme.fgMuted
                    }

                    Rectangle {
                        width: 2
                        height: 10
                        radius: 1
                        anchors.bottom: parent.bottom
                        color: Theme.fgMuted
                    }
                }
            }

            Item {
                visible: sysStatus.hasBattery
                width: 20
                height: 20

                Row {
                    anchors.centerIn: parent
                    spacing: 1

                    Rectangle {
                        width: 16
                        height: 9
                        radius: 2
                        color: "transparent"
                        border.color: (!sysStatus.batteryCharging && sysStatus.batteryPercent <= 15) ? Theme.danger : Theme.fgMuted
                        border.width: 1

                        Rectangle {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            anchors.margins: 2
                            width: Math.max(1, Math.round((parent.width - 4) * (sysStatus.batteryPercent / 100.0)))
                            radius: 1
                            color: sysStatus.batteryCharging
                                ? Theme.fg
                                : (sysStatus.batteryPercent <= 15 ? Theme.danger : Theme.fgMuted)
                        }
                    }

                    Rectangle {
                        width: 2
                        height: 4
                        radius: 1
                        anchors.verticalCenter: parent.verticalCenter
                        color: Theme.fgMuted
                    }
                }
            }
        }
    }
}
