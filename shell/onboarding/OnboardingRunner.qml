import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: runner
    visible: false

    required property var state

    function runProbe() {
        probeProc.running = true
    }

    function scanWifi() {
        if (state.wifiScanning) return
        state.wifiScanning = true
        state.wifiStatusError = false
        state.wifiStatusMessage = ""
        wifiScanProc.running = true
    }

    function connectWifi(ssid, password) {
        if (state.wifiConnecting || !ssid) return
        state.wifiConnecting = true
        state.wifiStatusError = false
        state.wifiStatusMessage = "Connecting to " + ssid + "..."
        const args = ["veyra-install", "--wifi-connect", ssid]
        if (password && password.length > 0) args.push("--wifi-password", password)
        wifiConnectProc.command = args
        wifiConnectProc.running = true
    }

    function startInstall() {
        if (state.installState === "running") return
        state.beginInstallState()
        const jsonText = JSON.stringify(state.buildConfigPayload(), null, 2)
        writeConfigProc.command = [
            "python3",
            "-c",
            "import pathlib, sys; pathlib.Path('/tmp/veyra-install-config.json').write_text(sys.argv[1], encoding='utf-8')",
            jsonText
        ]
        writeConfigProc.running = true
    }

    function launchTuiFallback() {
        tuiFallbackProc.running = true
    }

    Process {
        id: probeProc
        command: ["veyra-install", "--probe-json"]
        stdout: StdioCollector {
            onStreamFinished: {
                state.probing = false
                try {
                    state.applyProbeData(JSON.parse(text))
                    state.probeError = ""
                } catch (e) {
                    state.probeError = "Hardware probe unavailable."
                }
            }
        }
        onExited: function(code) {
            if (code !== 0) state.probing = false
        }
    }

    Process {
        id: wifiScanProc
        command: ["veyra-install", "--wifi-scan"]
        stdout: StdioCollector {
            onStreamFinished: {
                state.wifiScanning = false
                try {
                    const parsed = JSON.parse(text)
                    state.wifiNetworks = Array.isArray(parsed)
                        ? parsed
                        : (Array.isArray(parsed.networks) ? parsed.networks : [])
                    if (parsed && parsed.online !== undefined) state.networkOnline = !!parsed.online
                } catch (e) {
                    state.wifiNetworks = []
                }
            }
        }
        onExited: function(code) {
            state.wifiScanning = false
            if (code !== 0 && state.wifiNetworks.length === 0) {
                state.wifiStatusError = true
                state.wifiStatusMessage = "No Wi-Fi adapter or scan failed."
            }
        }
    }

    Process {
        id: wifiConnectProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text)
                    if (parsed && parsed.ok === false) {
                        state.wifiStatusError = true
                        state.wifiStatusMessage = String(parsed.error || parsed.message || "Connection failed.")
                    }
                } catch (e) {}
            }
        }
        onExited: function(code) {
            state.wifiConnecting = false
            if (code === 0 && !state.wifiStatusError) {
                state.networkOnline = true
                state.networkType = "wifi"
                state.networkSsid = state.selectedSsid
                state.wifiStatusError = false
                state.wifiStatusMessage = "Connected to " + state.selectedSsid
                state.wifiPassword = ""
                state.selectedSsid = ""
                probeProc.running = true
            } else {
                state.wifiStatusError = true
                if (state.wifiStatusMessage.length === 0) state.wifiStatusMessage = "Failed to connect. Check password."
            }
        }
    }

    Process {
        id: writeConfigProc
        onExited: function(code) {
            if (code === 0) {
                installProc.running = true
            } else {
                state.installState = "error"
                state.installError = "Failed to write install config."
                state.markRunningStepsError()
                state.showLogs = true
                state.appendLog("[error] Failed to write install config.")
            }
        }
    }

    Process {
        id: installProc
        command: ["veyra-install", "--apply-config", "/tmp/veyra-install-config.json", "--json-progress"]
        stdout: SplitParser {
            onRead: function(line) {
                state.handleInstallEvent(line)
            }
        }
        stderr: SplitParser {
            onRead: function(line) {
                const s = (line || "").trim()
                if (s.length > 0) state.appendLog(s)
            }
        }
        onExited: function(code) {
            if (code === 0) {
                if (state.installState !== "error") {
                    state.installState = "done"
                    state.installPercent = 100
                    state.markAllStepsDone(false)
                }
            } else {
                state.installState = "error"
                state.markRunningStepsError()
                state.showLogs = true
                if (state.installError.length === 0) state.installError = "Installer exited with code " + code + "."
            }
        }
    }

    Process {
        id: tuiFallbackProc
        command: ["sh", "-c", "touch /tmp/veyra-tui-fallback"]
        onExited: function() { Qt.quit() }
    }
}
