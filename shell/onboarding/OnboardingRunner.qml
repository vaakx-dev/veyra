import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: runner
    visible: false

    required property var setupData

    function runProbe() {
        probeProc.running = true
    }

    function scanWifi() {
        if (setupData.wifiScanning) return
        setupData.wifiScanning = true
        setupData.wifiStatusError = false
        setupData.wifiStatusMessage = ""
        wifiScanProc.running = true
    }

    function connectWifi(ssid, password) {
        if (setupData.wifiConnecting || !ssid) return
        setupData.wifiConnecting = true
        setupData.wifiStatusError = false
        setupData.wifiStatusMessage = "Connecting to " + ssid + "..."
        const args = ["veyra-install", "--wifi-connect", ssid]
        if (password && password.length > 0) args.push("--wifi-password", password)
        wifiConnectProc.command = args
        wifiConnectProc.running = true
    }

    function startInstall() {
        if (setupData.installState === "running") return
        setupData.beginInstallState()
        const jsonText = JSON.stringify(setupData.buildConfigPayload(), null, 2)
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
                setupData.probing = false
                try {
                    setupData.applyProbeData(JSON.parse(text))
                    setupData.probeError = ""
                } catch (e) {
                    setupData.probeError = "Hardware probe unavailable."
                }
            }
        }
        onExited: function(code) {
            if (code !== 0) setupData.probing = false
        }
    }

    Process {
        id: wifiScanProc
        command: ["veyra-install", "--wifi-scan"]
        stdout: StdioCollector {
            onStreamFinished: {
                setupData.wifiScanning = false
                try {
                    const parsed = JSON.parse(text)
                    setupData.wifiNetworks = Array.isArray(parsed)
                        ? parsed
                        : (Array.isArray(parsed.networks) ? parsed.networks : [])
                    if (parsed && parsed.online !== undefined) setupData.networkOnline = !!parsed.online
                } catch (e) {
                    setupData.wifiNetworks = []
                }
            }
        }
        onExited: function(code) {
            setupData.wifiScanning = false
            if (code !== 0 && setupData.wifiNetworks.length === 0) {
                setupData.wifiStatusError = true
                setupData.wifiStatusMessage = "No Wi-Fi adapter or scan failed."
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
                        setupData.wifiStatusError = true
                        setupData.wifiStatusMessage = String(parsed.error || parsed.message || "Connection failed.")
                    }
                } catch (e) {}
            }
        }
        onExited: function(code) {
            setupData.wifiConnecting = false
            if (code === 0 && !setupData.wifiStatusError) {
                setupData.networkOnline = true
                setupData.networkType = "wifi"
                setupData.networkSsid = setupData.selectedSsid
                setupData.wifiStatusError = false
                setupData.wifiStatusMessage = "Connected to " + setupData.selectedSsid
                setupData.wifiPassword = ""
                setupData.selectedSsid = ""
                probeProc.running = true
            } else {
                setupData.wifiStatusError = true
                if (setupData.wifiStatusMessage.length === 0) setupData.wifiStatusMessage = "Failed to connect. Check password."
            }
        }
    }

    Process {
        id: writeConfigProc
        onExited: function(code) {
            if (code === 0) {
                installProc.running = true
            } else {
                setupData.installState = "error"
                setupData.installError = "Failed to write install config."
                setupData.markRunningStepsError()
                setupData.showLogs = true
                setupData.appendLog("[error] Failed to write install config.")
            }
        }
    }

    Process {
        id: installProc
        command: ["veyra-install", "--apply-config", "/tmp/veyra-install-config.json", "--json-progress"]
        stdout: SplitParser {
            onRead: function(line) {
                setupData.handleInstallEvent(line)
            }
        }
        stderr: SplitParser {
            onRead: function(line) {
                const s = (line || "").trim()
                if (s.length > 0) setupData.appendLog(s)
            }
        }
        onExited: function(code) {
            if (code === 0) {
                if (setupData.installState !== "error") {
                    setupData.installState = "done"
                    setupData.installPercent = 100
                    setupData.markAllStepsDone(false)
                }
            } else {
                setupData.installState = "error"
                setupData.markRunningStepsError()
                setupData.showLogs = true
                if (setupData.installError.length === 0) setupData.installError = "Installer exited with code " + code + "."
            }
        }
    }

    Process {
        id: tuiFallbackProc
        command: ["sh", "-c", "touch /tmp/veyra-tui-fallback"]
        onExited: function() { Qt.quit() }
    }
}
