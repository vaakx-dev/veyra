pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io

Item {
    id: runner
    visible: false

    required property OnboardingState setupData

    function runProbe() { probeProc.running = true }

    function scanWifi() {
        if (runner.setupData.wifiScanning) return
        runner.setupData.wifiScanning = true
        runner.setupData.wifiStatusError = false
        runner.setupData.wifiStatusMessage = ""
        wifiScanProc.running = true
    }

    function connectWifi(ssid, password) {
        if (runner.setupData.wifiConnecting || !ssid) return
        runner.setupData.wifiConnecting = true
        runner.setupData.wifiStatusError = false
        runner.setupData.wifiStatusMessage = "Connecting to " + ssid + "..."
        const args = ["veyra-install", "--wifi-connect", ssid]
        if (password && password.length > 0) args.push("--wifi-password", password)
        wifiConnectProc.command = args
        wifiConnectProc.running = true
    }

    function startInstall() {
        if (runner.setupData.installState === "running") return
        runner.setupData.beginInstallState()
        const jsonText = JSON.stringify(runner.setupData.buildConfigPayload(), null, 2)
        writeConfigProc.command = [
            "python3",
            "-c",
            "import pathlib, sys; pathlib.Path('/tmp/veyra-install-config.json').write_text(sys.argv[1], encoding='utf-8')",
            jsonText
        ]
        writeConfigProc.running = true
    }

    function launchTuiFallback() { tuiFallbackProc.running = true }

    Process {
        id: probeProc
        command: ["veyra-install", "--probe-json"]
        stdout: StdioCollector {
            onStreamFinished: {
                runner.setupData.probing = false
                try {
                    runner.setupData.applyProbeData(JSON.parse(text))
                    runner.setupData.probeError = ""
                } catch (e) {
                    runner.setupData.probeError = "Hardware probe unavailable."
                }
            }
        }
        onExited: function(code) {
            if (code !== 0) runner.setupData.probing = false
        }
    }

    Process {
        id: wifiScanProc
        command: ["veyra-install", "--wifi-scan"]
        stdout: StdioCollector {
            onStreamFinished: {
                runner.setupData.wifiScanning = false
                try {
                    const parsed = JSON.parse(text)
                    runner.setupData.wifiNetworks = Array.isArray(parsed)
                        ? parsed
                        : (Array.isArray(parsed.networks) ? parsed.networks : [])
                    if (parsed && parsed.online !== undefined) runner.setupData.networkOnline = !!parsed.online
                } catch (e) {
                    runner.setupData.wifiNetworks = []
                }
            }
        }
        onExited: function(code) {
            runner.setupData.wifiScanning = false
            if (code !== 0 && runner.setupData.wifiNetworks.length === 0) {
                runner.setupData.wifiStatusError = true
                runner.setupData.wifiStatusMessage = "No Wi-Fi adapter or scan failed."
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
                        runner.setupData.wifiStatusError = true
                        runner.setupData.wifiStatusMessage = String(parsed.error || parsed.message || "Connection failed.")
                    }
                } catch (e) {}
            }
        }
        onExited: function(code) {
            runner.setupData.wifiConnecting = false
            if (code === 0 && !runner.setupData.wifiStatusError) {
                runner.setupData.networkOnline = true
                runner.setupData.networkType = "wifi"
                runner.setupData.networkSsid = runner.setupData.selectedSsid
                runner.setupData.wifiStatusError = false
                runner.setupData.wifiStatusMessage = "Connected to " + runner.setupData.selectedSsid
                runner.setupData.wifiPassword = ""
                runner.setupData.selectedSsid = ""
                probeProc.running = true
            } else {
                runner.setupData.wifiStatusError = true
                if (runner.setupData.wifiStatusMessage.length === 0) {
                    runner.setupData.wifiStatusMessage = "Failed to connect. Check password."
                }
            }
        }
    }

    Process {
        id: writeConfigProc
        onExited: function(code) {
            if (code === 0) {
                installProc.running = true
            } else {
                runner.setupData.installState = "error"
                runner.setupData.installError = "Failed to write install config."
                runner.setupData.markRunningStepsError()
                runner.setupData.showLogs = true
                runner.setupData.appendLog("[error] Failed to write install config.")
            }
        }
    }

    Process {
        id: installProc
        command: ["veyra-install", "--apply-config", "/tmp/veyra-install-config.json", "--json-progress"]
        stdout: SplitParser {
            onRead: function(line) { runner.setupData.handleInstallEvent(line) }
        }
        stderr: SplitParser {
            onRead: function(line) {
                const s = (line || "").trim()
                if (s.length > 0) runner.setupData.appendLog(s)
            }
        }
        onExited: function(code) {
            if (code === 0) {
                if (runner.setupData.installState !== "error") {
                    runner.setupData.installState = "done"
                    runner.setupData.installPercent = 100
                    runner.setupData.markAllStepsDone(false)
                }
            } else {
                runner.setupData.installState = "error"
                runner.setupData.markRunningStepsError()
                runner.setupData.showLogs = true
                if (runner.setupData.installError.length === 0) {
                    runner.setupData.installError = "Installer exited with code " + code + "."
                }
            }
        }
    }

    Process {
        id: tuiFallbackProc
        command: ["sh", "-c", "touch /tmp/veyra-tui-fallback"]
        onExited: function() { Qt.quit() }
    }
}
