import QtQuick
import Quickshell
import Quickshell.Io
import "../config"

Item {
    id: osd

    property var sysStatus: null
    property bool active: false
    property string label: ""
    property string detail: ""
    property real progress: -1
    property bool muted: false
    property bool _pendingVolume: false
    property bool _pendingBrightness: false


    function show(nextLabel, nextDetail, nextProgress, nextMuted) {
        label = nextLabel || ""
        detail = nextDetail || ""
        progress = (nextProgress !== undefined && nextProgress !== null) ? nextProgress : -1
        muted = !!nextMuted
        active = true
        hideTimer.restart()
    }

    Timer {
        id: feedback
        interval: 120
        onTriggered: Quickshell.execDetached([Config.cliPath,"preferences","sound"])
    }
    function _presentVolume(pct, isMuted) {
        if (!isMuted && Config.nested("sound","feedback",false)) feedback.restart()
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

    Timer {
        id: hideTimer
        interval: Config.osdTimeoutMs
        repeat: false
        onTriggered: osd.active = false
    }

}
