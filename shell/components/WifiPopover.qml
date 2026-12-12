import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../config"

PanelWindow {
    id: popover

    property var sysStatus: null
    property bool open: false
    property bool scanning: false
    property bool busy: false
    property string connectedSsid: ""
    property var networks: []
    property var savedConnections: ({})
    property string selectedSsid: ""
    property string passwordText: ""
    property string statusText: ""
    property string errorText: ""

    function toggle() {
        if (open) {
            close()
        } else {
            openPopover()
        }
    }

    function openPopover() {
        open = true
        selectedSsid = ""
        passwordText = ""
        errorText = ""
        statusText = ""
        refreshAll()
        popoverCard.forceActiveFocus()
    }

    function close() {
        open = false
        selectedSsid = ""
        passwordText = ""
        errorText = ""
        statusText = ""
    }

    function refreshAll() {
        if (!savedProc.running) {
            savedProc.running = true
        }
        if (!scanProc.running) {
            scanning = true
            scanProc.running = true
        }
    }

    function splitNmcliLine(line) {
        const parts = []
        let current = ""
        for (let i = 0; i < line.length; i++) {
            const ch = line.charAt(i)
            if (ch === "\\" && i + 1 < line.length) {
                current += line.charAt(i + 1)
                i += 1
            } else if (ch === ":") {
                parts.push(current)
                current = ""
            } else {
                current += ch
            }
        }
        parts.push(current)
        return parts
    }

    function parseNetworks(rawText) {
        const lines = (rawText || "").split("\n")
        const bySsid = {}
        let activeSsid = ""

        for (let i = 0; i < lines.length; i++) {
            const line = lines[i].trim()
            if (line.length === 0) continue
            const parts = splitNmcliLine(line)
            if (parts.length < 4) continue

            const inUse = parts[0].trim() === "*"
            const security = parts[parts.length - 1].trim()
            const signalVal = parseInt(parts[parts.length - 2].trim(), 10)
            const signal = isNaN(signalVal) ? 0 : Math.max(0, Math.min(100, signalVal))
            const ssid = parts.slice(1, parts.length - 2).join(":").trim()
            if (ssid.length === 0) continue

            if (inUse) {
                activeSsid = ssid
            }

            const secured = security.length > 0 && security !== "--"
            const entry = {
                ssid: ssid,
                signal: signal,
                security: secured ? security : "",
                secured: secured,
                inUse: inUse
            }

            const existing = bySsid[ssid]
            if (!existing || (inUse && !existing.inUse) || (inUse === existing.inUse && signal > existing.signal)) {
                bySsid[ssid] = entry
            }
        }

        const list = []
        const keys = Object.keys(bySsid)
        for (let j = 0; j < keys.length; j++) {
            if (!bySsid[keys[j]].inUse) {
                list.push(bySsid[keys[j]])
            }
        }
        list.sort(function(a, b) {
            if (b.signal !== a.signal) return b.signal - a.signal
            return a.ssid.toLowerCase().localeCompare(b.ssid.toLowerCase())
        })

        connectedSsid = activeSsid
        networks = list
    }

    function handleNetworkClick(net) {
        if (busy || !net || !net.ssid) return
        errorText = ""
        statusText = ""
        if (!net.secured) {
            selectedSsid = ""
            passwordText = ""
            connectTo(net.ssid, "", false)
            return
        }
        if (savedConnections[net.ssid]) {
            selectedSsid = ""
            passwordText = ""
            connectTo(net.ssid, "", true)
            return
        }
        if (selectedSsid === net.ssid) {
            selectedSsid = ""
            passwordText = ""
        } else {
            selectedSsid = net.ssid
            passwordText = ""
            passwordFocusTimer.restart()
        }
    }

    function connectTo(ssid, password, useSaved) {
        if (actionProc.running || !ssid) return
        busy = true
        errorText = ""
        statusText = "Connecting to " + ssid + "..."
        if (useSaved) {
            actionProc.command = ["nmcli", "con", "up", "id", ssid]
        } else if (password && password.length > 0) {
            actionProc.command = ["nmcli", "dev", "wifi", "connect", ssid, "password", password]
        } else {
            actionProc.command = ["nmcli", "dev", "wifi", "connect", ssid]
        }
        actionProc.running = true
    }

    function disconnectActive() {
        if (actionProc.running || connectedSsid.length === 0) return
        busy = true
        errorText = ""
        statusText = "Disconnecting..."
        actionProc.command = ["nmcli", "con", "down", "id", connectedSsid]
        actionProc.running = true
    }

    visible: open
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"

    Timer {
        id: passwordFocusTimer
        interval: 20
        repeat: false
        onTriggered: {
            if (passwordInput.visible) {
                passwordInput.forceActiveFocus()
            }
        }
    }

    Process {
        id: savedProc
        command: ["nmcli", "-t", "-f", "NAME", "con", "show"]
        stdout: StdioCollector {
            onStreamFinished: {
                const map = {}
                const lines = (text || "").split("\n")
                for (let i = 0; i < lines.length; i++) {
                    const name = lines[i].trim()
                    if (name.length > 0) {
                        map[name] = true
                    }
                }
                popover.savedConnections = map
            }
        }
    }

    Process {
        id: scanProc
        command: ["nmcli", "-t", "-f", "IN-USE,SSID,SIGNAL,SECURITY", "dev", "wifi", "list", "--rescan", "yes"]
        stdout: StdioCollector {
            onStreamFinished: {
                popover.parseNetworks(text)
            }
        }
        onExited: function(code, status) {
            popover.scanning = false
        }
    }

    Process {
        id: actionProc
        stderr: StdioCollector {
            onStreamFinished: {
                const err = (text || "").trim()
                if (err.length > 0) {
                    popover.errorText = err
                }
            }
        }
        onExited: function(code, status) {
            popover.busy = false
            popover.statusText = ""
            if (code === 0) {
                popover.selectedSsid = ""
                popover.passwordText = ""
                popover.errorText = ""
            } else if (popover.errorText.length === 0) {
                popover.errorText = "Connection failed"
            }
            if (popover.sysStatus) {
                popover.sysStatus.refreshNetwork()
            }
            popover.refreshAll()
        }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: popover.close()
    }

    Rectangle {
        id: popoverCard
        focus: true
        anchors.right: parent.right
        anchors.rightMargin: 8
        anchors.top: Config.barPosition !== "bottom" ? parent.top : undefined
        anchors.topMargin: Config.barPosition !== "bottom" ? (Config.barHeight + 8) : 0
        anchors.bottom: Config.barPosition === "bottom" ? parent.bottom : undefined
        anchors.bottomMargin: Config.barPosition === "bottom" ? (Config.barHeight + 8) : 0
        width: 288
        height: contentCol.implicitHeight + Theme.panelPadding * 2
        radius: Theme.radius
        color: Theme.surface
        border.color: Theme.border
        border.width: Theme.borderWidth

        Keys.onEscapePressed: popover.close()

        MouseArea {
            anchors.fill: parent
        }

        ColumnLayout {
            id: contentCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Theme.panelPadding
            spacing: Theme.itemGap

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 6
                Layout.rightMargin: 4
                Layout.topMargin: 2
                Layout.bottomMargin: 2
                spacing: Theme.gap

                Text {
                    text: "Wi-Fi"
                    color: Theme.fg
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.sizeSm
                    font.weight: Font.Medium
                }

                Item { Layout.fillWidth: true }

                Rectangle {
                    width: rescanLabel.implicitWidth + 14
                    height: 22
                    radius: Theme.radiusInner
                    color: rescanArea.containsMouse ? Theme.surfaceAlt : "transparent"

                    Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                    Text {
                        id: rescanLabel
                        anchors.centerIn: parent
                        text: popover.scanning ? "Scanning" : "Rescan"
                        color: popover.scanning ? Theme.fgSubtle : Theme.fgMuted
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.sizeXs
                    }

                    MouseArea {
                        id: rescanArea
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: !popover.scanning && !popover.busy
                        cursorShape: Qt.PointingHandCursor
                        onClicked: popover.refreshAll()
                    }
                }
            }

            Rectangle {
                visible: popover.connectedSsid.length > 0
                Layout.fillWidth: true
                height: 34
                radius: Theme.radiusControl
                color: Theme.surfaceAlt

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 6
                    spacing: 6

                    Rectangle {
                        width: 6
                        height: 6
                        radius: 3
                        color: Theme.fg
                    }

                    Text {
                        Layout.fillWidth: true
                        text: popover.connectedSsid
                        elide: Text.ElideRight
                        color: Theme.fg
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.sizeSm
                        font.weight: Font.Medium
                    }

                    Rectangle {
                        width: discLabel.implicitWidth + 12
                        height: 22
                        radius: Theme.radiusInner
                        color: discArea.containsMouse ? Theme.fg : Theme.surface

                        Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                        Text {
                            id: discLabel
                            anchors.centerIn: parent
                            text: "Disconnect"
                            color: discArea.containsMouse ? Theme.onAccent : Theme.fgMuted
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.sizeXs
                        }

                        MouseArea {
                            id: discArea
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: !popover.busy
                            cursorShape: Qt.PointingHandCursor
                            onClicked: popover.disconnectActive()
                        }
                    }
                }
            }

            Text {
                visible: popover.statusText.length > 0
                Layout.fillWidth: true
                Layout.leftMargin: 6
                Layout.rightMargin: 6
                text: popover.statusText
                color: Theme.fgMuted
                font.family: Theme.fontMono
                font.pixelSize: Theme.sizeXs
                elide: Text.ElideRight
            }

            Text {
                visible: popover.errorText.length > 0
                Layout.fillWidth: true
                Layout.leftMargin: 6
                Layout.rightMargin: 6
                text: popover.errorText
                color: Theme.danger
                font.family: Theme.fontMono
                font.pixelSize: Theme.sizeXs
                wrapMode: Text.WordWrap
            }

            Rectangle {
                visible: popover.selectedSsid.length > 0
                Layout.fillWidth: true
                height: 60
                radius: Theme.radiusControl
                color: Theme.surfaceAlt

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 6
                    spacing: 4

                    Text {
                        Layout.fillWidth: true
                        text: "Password for " + popover.selectedSsid
                        color: Theme.fgMuted
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.sizeXs
                        elide: Text.ElideRight
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        Rectangle {
                            Layout.fillWidth: true
                            height: 26
                            radius: Theme.radiusInner
                            color: Theme.surface
                            border.color: passwordInput.activeFocus ? Theme.borderFocus : Theme.border
                            border.width: Theme.borderWidth

                            TextInput {
                                id: passwordInput
                                anchors.fill: parent
                                anchors.leftMargin: 6
                                anchors.rightMargin: 6
                                verticalAlignment: Text.AlignVCenter
                                echoMode: TextInput.Password
                                color: Theme.fg
                                selectionColor: Theme.accent
                                selectedTextColor: Theme.onAccent
                                font.family: Theme.fontMono
                                font.pixelSize: Theme.sizeXs
                                text: popover.passwordText
                                onTextChanged: popover.passwordText = text
                                Keys.onReturnPressed: popover.connectTo(popover.selectedSsid, popover.passwordText, false)
                                Keys.onEnterPressed: popover.connectTo(popover.selectedSsid, popover.passwordText, false)
                                Keys.onEscapePressed: popover.close()

                                Text {
                                    anchors.fill: parent
                                    verticalAlignment: Text.AlignVCenter
                                    text: "Enter password..."
                                    color: Theme.fgSubtle
                                    font.family: Theme.fontMono
                                    font.pixelSize: Theme.sizeXs
                                    visible: passwordInput.text.length === 0
                                }
                            }
                        }

                        Rectangle {
                            width: connectLabel.implicitWidth + 14
                            height: 26
                            radius: Theme.radiusInner
                            color: connectArea.containsMouse ? Theme.fg : Theme.surface

                            Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                            Text {
                                id: connectLabel
                                anchors.centerIn: parent
                                text: "Connect"
                                color: connectArea.containsMouse ? Theme.onAccent : Theme.fg
                                font.family: Theme.fontMono
                                font.pixelSize: Theme.sizeXs
                                font.weight: Font.Medium
                            }

                            MouseArea {
                                id: connectArea
                                anchors.fill: parent
                                hoverEnabled: true
                                enabled: !popover.busy && popover.passwordText.length > 0
                                cursorShape: Qt.PointingHandCursor
                                onClicked: popover.connectTo(popover.selectedSsid, popover.passwordText, false)
                            }
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                height: 1
                color: Theme.hairline
            }

            Rectangle {
                visible: popover.networks.length === 0 && !popover.scanning
                Layout.fillWidth: true
                height: Theme.rowHeight
                color: "transparent"

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.leftMargin: 6
                    text: "No networks found"
                    color: Theme.fgMuted
                    font.family: Theme.fontMono
                    font.pixelSize: Theme.sizeXs
                }
            }

            Flickable {
                visible: popover.networks.length > 0
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(224, networkListCol.implicitHeight)
                contentWidth: width
                contentHeight: networkListCol.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: networkListCol
                    width: parent.width
                    spacing: Theme.itemGap

                    Repeater {
                        model: popover.networks

                        Rectangle {
                            required property var modelData
                            readonly property bool isSelected: popover.selectedSsid === modelData.ssid

                            width: networkListCol.width
                            height: Theme.rowHeight
                            radius: Theme.radiusControl
                            color: isSelected
                                ? Theme.surfaceAlt
                                : (rowArea.containsMouse ? Theme.surfaceHover : "transparent")

                            Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                spacing: 6

                                Text {
                                    Layout.fillWidth: true
                                    text: modelData.ssid
                                    elide: Text.ElideRight
                                    color: Theme.fg
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.sizeSm
                                }

                                Text {
                                    visible: !!modelData.secured
                                    text: popover.savedConnections[modelData.ssid] ? "saved" : "lock"
                                    color: Theme.fgSubtle
                                    font.family: Theme.fontMono
                                    font.pixelSize: Theme.sizeXs
                                }

                                Text {
                                    text: modelData.signal + "%"
                                    color: Theme.fgMuted
                                    font.family: Theme.fontMono
                                    font.pixelSize: Theme.sizeXs
                                }
                            }

                            MouseArea {
                                id: rowArea
                                anchors.fill: parent
                                hoverEnabled: true
                                enabled: !popover.busy
                                cursorShape: Qt.PointingHandCursor
                                onClicked: popover.handleNetworkClick(modelData)
                            }
                        }
                    }
                }
            }
        }
    }
}
