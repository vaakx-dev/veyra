import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "../config"
import "../services"

PanelWindow {
    id: bar

    required property var sysStatus

    signal toggleLauncher()
    signal toggleSpaces()
    signal toggleSettings()
    signal toggleWifi()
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
            text: bar.sysStatus ? bar.sysStatus.clockTime : ""
            color: Theme.fg
            font.family: Theme.fontMono
            font.pixelSize: Theme.sizeSm
            font.weight: Font.Medium
        }

        RowLayout {
            anchors.right: parent.right
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6

            Rectangle {
                visible: Config.spacesEnabled
                implicitWidth: spaceIndicatorRow.implicitWidth + (bar.sysStatus && bar.sysStatus.runningSpaceCount > 0 ? 10 : 8)
                height: 20
                radius: Theme.radiusInner
                color: spaceArea.containsMouse ? Theme.surfaceAlt : (bar.sysStatus && bar.sysStatus.runningSpaceCount > 0 ? Theme.surface : "transparent")

                Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                RowLayout {
                    id: spaceIndicatorRow
                    anchors.centerIn: parent
                    spacing: 4

                    Rectangle {
                        width: 5
                        height: 5
                        radius: 1
                        color: (bar.sysStatus && bar.sysStatus.runningSpaceCount > 0) ? Theme.fg : Theme.fgMuted
                        opacity: (bar.sysStatus && bar.sysStatus.runningSpaceCount > 0) ? 1.0 : 0.6
                    }

                    Text {
                        visible: bar.sysStatus && bar.sysStatus.runningSpaceCount > 0
                        text: bar.sysStatus ? String(bar.sysStatus.runningSpaceCount) : ""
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
                visible: bar.sysStatus && bar.sysStatus.volumeLevel >= 0
                width: 22
                height: 20
                radius: Theme.radiusInner
                color: volArea.containsMouse ? Theme.surfaceAlt : "transparent"

                Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                Canvas {
                    id: volumeCanvas
                    anchors.centerIn: parent
                    width: 14
                    height: 14
                    antialiasing: true

                    property int level: bar.sysStatus ? bar.sysStatus.volumeLevel : -1
                    property bool muted: bar.sysStatus ? bar.sysStatus.volumeMuted : false
                    property color fgColor: Theme.fg
                    property color mutedColor: Theme.fgMuted

                    onLevelChanged: requestPaint()
                    onMutedChanged: requestPaint()
                    onFgColorChanged: requestPaint()
                    onMutedColorChanged: requestPaint()

                    onPaint: {
                        const ctx = getContext("2d")
                        ctx.reset()
                        ctx.clearRect(0, 0, width, height)

                        const strokeColor = muted ? mutedColor : fgColor
                        ctx.fillStyle = strokeColor
                        ctx.strokeStyle = strokeColor
                        ctx.globalAlpha = muted ? 0.55 : 0.92
                        ctx.lineCap = "round"
                        ctx.lineJoin = "round"

                        ctx.beginPath()
                        ctx.moveTo(1.5, 5.2)
                        ctx.lineTo(4.0, 5.2)
                        ctx.lineTo(7.2, 2.6)
                        ctx.lineTo(7.2, 11.4)
                        ctx.lineTo(4.0, 8.8)
                        ctx.lineTo(1.5, 8.8)
                        ctx.closePath()
                        ctx.fill()

                        if (muted) {
                            ctx.lineWidth = 1.35
                            ctx.beginPath()
                            ctx.moveTo(2.0, 12.0)
                            ctx.lineTo(12.2, 1.8)
                            ctx.stroke()
                        } else {
                            ctx.lineWidth = 1.3
                            if (level > 0) {
                                ctx.beginPath()
                                ctx.arc(7.4, 7.0, 2.4, -0.72, 0.72, false)
                                ctx.stroke()
                            }
                            if (level >= 55) {
                                ctx.beginPath()
                                ctx.arc(7.4, 7.0, 4.6, -0.82, 0.82, false)
                                ctx.stroke()
                            }
                        }
                    }
                }

                MouseArea {
                    id: volArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: if (bar.sysStatus) bar.sysStatus.toggleMute()
                }
            }

            Rectangle {
                width: 22
                height: 20
                radius: Theme.radiusInner
                color: wifiArea.containsMouse ? Theme.surfaceAlt : "transparent"

                Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                Canvas {
                    id: wifiCanvas
                    anchors.centerIn: parent
                    width: 14
                    height: 14
                    antialiasing: true

                    property bool online: bar.sysStatus ? bar.sysStatus.networkOnline : false
                    property color fgColor: Theme.fg
                    property color mutedColor: Theme.fgMuted

                    onOnlineChanged: requestPaint()
                    onFgColorChanged: requestPaint()
                    onMutedColorChanged: requestPaint()

                    onPaint: {
                        const ctx = getContext("2d")
                        ctx.reset()
                        ctx.clearRect(0, 0, width, height)

                        const activeColor = online ? fgColor : mutedColor
                        ctx.fillStyle = activeColor
                        ctx.strokeStyle = activeColor
                        ctx.globalAlpha = online ? 0.92 : 0.45
                        ctx.lineCap = "round"
                        ctx.lineWidth = 1.35

                        ctx.beginPath()
                        ctx.arc(7.0, 11.2, 1.2, 0, Math.PI * 2, false)
                        ctx.fill()

                        ctx.beginPath()
                        ctx.arc(7.0, 11.2, 4.0, -Math.PI * 0.77, -Math.PI * 0.23, false)
                        ctx.stroke()

                        ctx.beginPath()
                        ctx.arc(7.0, 11.2, 6.9, -Math.PI * 0.77, -Math.PI * 0.23, false)
                        ctx.stroke()

                        if (!online) {
                            ctx.globalAlpha = 0.65
                            ctx.beginPath()
                            ctx.moveTo(2.0, 12.0)
                            ctx.lineTo(12.0, 2.0)
                            ctx.stroke()
                        }
                    }
                }

                MouseArea {
                    id: wifiArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: bar.toggleWifi()
                }
            }

            Item {
                visible: bar.sysStatus && bar.sysStatus.hasBattery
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
                        border.color: (bar.sysStatus && !bar.sysStatus.batteryCharging && bar.sysStatus.batteryPercent <= 15) ? Theme.danger : Theme.fgMuted
                        border.width: 1

                        Rectangle {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            anchors.margins: 2
                            width: Math.max(1, Math.round((parent.width - 4) * ((bar.sysStatus ? bar.sysStatus.batteryPercent : 0) / 100.0)))
                            radius: 1
                            color: (bar.sysStatus && bar.sysStatus.batteryCharging)
                                ? Theme.fg
                                : ((bar.sysStatus && bar.sysStatus.batteryPercent <= 15) ? Theme.danger : Theme.fgMuted)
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
