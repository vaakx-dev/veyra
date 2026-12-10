import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../config"

PanelWindow {
    id: osd

    property bool active: false
    property string label: ""
    property string detail: ""
    property real progress: -1
    property bool muted: false

    readonly property bool anchorTop: Config.osdPosition === "top"

    function show(nextLabel, nextDetail, nextProgress, nextMuted) {
        label = nextLabel || ""
        detail = nextDetail || ""
        progress = (nextProgress !== undefined && nextProgress !== null) ? nextProgress : -1
        muted = !!nextMuted
        active = true
        hideTimer.restart()
    }

    function showVolume() {
        if (volumeProc.running) volumeProc.running = false
        volumeProc.running = true
    }

    function showBrightness() {
        if (brightnessProc.running) brightnessProc.running = false
        brightnessProc.running = true
    }

    Process {
        id: volumeProc
        command: ["wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@"]
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = (text || "").trim()
                const isMuted = raw.indexOf("MUTED") !== -1
                const match = raw.match(/([0-9]+(?:\.[0-9]+)?)/)
                if (match) {
                    const ratio = Math.max(0, Math.min(1, parseFloat(match[1])))
                    const pct = Math.round(ratio * 100)
                    osd.show("Volume", isMuted ? "MUTED" : (pct + "%"), isMuted ? 0 : ratio, isMuted)
                } else {
                    osd.show("Volume", isMuted ? "MUTED" : "Updated", -1, isMuted)
                }
            }
        }
    }

    Process {
        id: brightnessProc
        command: ["brightnessctl", "-m"]
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = (text || "").trim()
                const match = raw.match(/(\d+)%/)
                if (match) {
                    const pct = Math.max(0, Math.min(100, parseInt(match[1], 10)))
                    osd.show("Brightness", pct + "%", pct / 100.0, false)
                } else {
                    osd.show("Brightness", "Updated", -1, false)
                }
            }
        }
    }

    visible: active || container.opacity > 0.01
    anchors {
        top: anchorTop
        bottom: !anchorTop
    }
    margins {
        top: anchorTop ? ((Config.barPosition !== "bottom" ? Config.barHeight : 0) + Config.barMargin * 2 + 12) : 0
        bottom: !anchorTop ? ((Config.barPosition === "bottom" ? Config.barHeight : 0) + Config.barMargin * 2 + 32) : 0
    }
    implicitWidth: Math.max(240, osdCol.implicitWidth + Theme.paddingLg * 2)
    implicitHeight: osdCol.implicitHeight + Theme.paddingMd * 2
    color: "transparent"

    Timer {
        id: hideTimer
        interval: Config.osdTimeoutMs
        repeat: false
        onTriggered: osd.active = false
    }

    Rectangle {
        id: container
        anchors.fill: parent
        radius: Theme.radiusMd
        color: Theme.surface
        border.color: Theme.border
        border.width: Theme.borderWidth
        opacity: osd.active ? 1.0 : 0.0

        Behavior on opacity { NumberAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

        ColumnLayout {
            id: osdCol
            anchors.fill: parent
            anchors.leftMargin: Theme.paddingLg
            anchors.rightMargin: Theme.paddingLg
            anchors.topMargin: Theme.paddingMd
            anchors.bottomMargin: Theme.paddingMd
            spacing: 6

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.gap

                Text {
                    text: osd.label
                    color: Theme.fg
                    font.family: Theme.uiFamily
                    font.pixelSize: Theme.sizeSm
                    font.weight: Font.Medium
                }

                Item { Layout.fillWidth: true }

                Text {
                    text: osd.detail
                    color: osd.muted ? Theme.fgSubtle : Theme.fgMuted
                    font.family: Theme.monoFamily
                    font.pixelSize: Theme.sizeXs
                    font.weight: Font.Medium
                }
            }

            Rectangle {
                visible: osd.progress >= 0
                Layout.fillWidth: true
                height: 4
                radius: 2
                color: Theme.surfaceElevated

                Rectangle {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: Math.max(0, Math.min(parent.width, parent.width * Math.max(0, osd.progress)))
                    radius: 2
                    color: osd.muted ? Theme.fgSubtle : Theme.accent

                    Behavior on width { NumberAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }
                }
            }
        }
    }
}
