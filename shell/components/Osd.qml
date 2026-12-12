import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../config"

PanelWindow {
    id: osd

    property var sysStatus: null
    property bool active: false
    property string label: ""
    property string detail: ""
    property real progress: -1
    property bool muted: false
    property bool _pendingVolume: false
    property bool _pendingBrightness: false

    readonly property bool anchorTop: Config.osdPosition === "top"

    function show(nextLabel, nextDetail, nextProgress, nextMuted) {
        label = nextLabel || ""
        detail = nextDetail || ""
        progress = (nextProgress !== undefined && nextProgress !== null) ? nextProgress : -1
        muted = !!nextMuted
        active = true
        hideTimer.restart()
    }

    function _presentVolume(pct, isMuted) {
        const clamped = Math.max(0, Math.min(100, Math.round(pct)))
        if (sysStatus) {
            sysStatus.applyVolume(clamped, isMuted)
        }
        osd.show("Volume", isMuted ? "Muted" : (clamped + "%"), isMuted ? 0 : (clamped / 100.0), isMuted)
    }

    function showVolumeValue(rawText) {
        const raw = (rawText || "").trim()
        const isMuted = raw.indexOf("MUTED") !== -1
        const match = raw.match(/([0-9]+(?:\.[0-9]+)?)/)
        if (match) {
            const ratio = Math.max(0, Math.min(1, parseFloat(match[1])))
            _presentVolume(Math.round(ratio * 100), isMuted)
        } else if (sysStatus && sysStatus.pwReady) {
            _presentVolume(sysStatus.volumeLevel, sysStatus.volumeMuted)
        } else {
            showVolume()
        }
    }

    function showVolume() {
        if (sysStatus && sysStatus.pwReady) {
            _presentVolume(sysStatus.volumeLevel, sysStatus.volumeMuted)
            return
        }
        if (volumeProc.running) {
            _pendingVolume = true
            return
        }
        volumeProc.running = true
    }

    function showBrightnessValue(rawText) {
        const raw = (rawText || "").trim()
        const match = raw.match(/(\d+)%/)
        if (match) {
            const pct = Math.max(0, Math.min(100, parseInt(match[1], 10)))
            osd.show("Brightness", pct + "%", pct / 100.0, false)
        } else {
            showBrightness()
        }
    }

    function showBrightness() {
        if (brightnessProc.running) {
            _pendingBrightness = true
            return
        }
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
                    osd._presentVolume(Math.round(ratio * 100), isMuted)
                } else {
                    osd.show("Volume", isMuted ? "Muted" : "Updated", -1, isMuted)
                }
            }
        }
        onExited: function(code, status) {
            if (osd._pendingVolume) {
                osd._pendingVolume = false
                volumeProc.running = true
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
        onExited: function(code, status) {
            if (osd._pendingBrightness) {
                osd._pendingBrightness = false
                brightnessProc.running = true
            }
        }
    }

    visible: active || container.opacity > 0.01
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    anchors {
        top: anchorTop
        bottom: !anchorTop
    }
    margins {
        top: anchorTop ? ((Config.barPosition !== "bottom" ? Config.barHeight : 0) + 16) : 0
        bottom: !anchorTop ? ((Config.barPosition === "bottom" ? Config.barHeight : 0) + 36) : 0
    }
    implicitWidth: 240
    implicitHeight: 52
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
        radius: Theme.radius
        color: Theme.surface
        border.color: Theme.border
        border.width: Theme.borderWidth
        opacity: osd.active ? 1.0 : 0.0

        Behavior on opacity { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }

        ColumnLayout {
            id: osdCol
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            anchors.topMargin: 8
            anchors.bottomMargin: 8
            spacing: 6

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.gap

                Text {
                    text: osd.label
                    color: Theme.fg
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.sizeSm
                    font.weight: Font.Medium
                }

                Item { Layout.fillWidth: true }

                Text {
                    text: osd.detail
                    color: Theme.fgMuted
                    font.family: Theme.fontMono
                    font.pixelSize: Theme.sizeXs
                }
            }

            Rectangle {
                visible: osd.progress >= 0
                Layout.fillWidth: true
                height: 3
                radius: 2
                color: Theme.surfaceAlt

                Rectangle {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: Math.max(0, Math.min(parent.width, parent.width * Math.max(0, osd.progress)))
                    radius: 2
                    color: osd.muted ? Theme.fgMuted : Theme.fg

                    Behavior on width { NumberAnimation { duration: 80; easing.type: Easing.OutCubic } }
                }
            }
        }
    }
}
