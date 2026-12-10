import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.Greetd
import Quickshell.Wayland
import "../config"

ShellRoot {
    id: greeterRoot

    PanelWindow {
        id: greeterWindow

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }
        color: Theme.bg
        WlrLayerShell.keyboardFocus: WlrKeyboardFocus.Exclusive

        property string currentTime: Qt.formatTime(new Date(), "HH:mm")
        property string currentDate: Qt.formatDate(new Date(), "dddd, d MMMM")
        property string hostname: Quickshell.env("HOSTNAME") || "veyra"
        property string statusMessage: ""
        property bool statusError: false
        property bool authenticating: false
        property bool awaitingResponse: false
        property bool echoResponse: false
        property string pendingPassword: ""
        property int selectedSessionIndex: Config.greeterSession === "foot" ? 1 : 0

        readonly property var sessions: [
            { id: "niri", label: "niri", command: [Config.greeterSession || "niri-session"] },
            { id: "foot", label: "foot", command: ["foot"] }
        ]

        function currentSession() {
            const idx = Math.max(0, Math.min(sessions.length - 1, selectedSessionIndex))
            return sessions[idx]
        }

        function cycleSession(step) {
            if (authenticating) return
            const count = sessions.length
            selectedSessionIndex = (selectedSessionIndex + step + count) % count
        }

        function resetAuthState(clearPassword) {
            authenticating = false
            awaitingResponse = false
            echoResponse = false
            pendingPassword = ""
            if (clearPassword) {
                passInput.text = ""
            }
        }

        function cancelAuth() {
            if (authenticating || awaitingResponse) {
                Greetd.cancelSession()
            }
            resetAuthState(true)
            statusError = false
            statusMessage = ""
            if (userInput.text.trim().length > 0) {
                passInput.forceActiveFocus()
            } else {
                userInput.forceActiveFocus()
            }
        }

        function submitLogin() {
            const username = userInput.text.trim()
            if (username.length === 0) {
                statusError = true
                statusMessage = "Enter a username."
                userInput.forceActiveFocus()
                return
            }

            if (awaitingResponse) {
                const answer = passInput.text
                passInput.text = ""
                awaitingResponse = false
                statusError = false
                statusMessage = "Verifying..."
                Greetd.respond(answer)
                return
            }

            if (authenticating) return

            authenticating = true
            awaitingResponse = false
            echoResponse = false
            pendingPassword = passInput.text
            passInput.text = ""
            statusError = false
            statusMessage = "Authenticating " + username + "..."
            Greetd.createSession(username)
        }

        FileView {
            id: hostnameFile
            path: "/etc/hostname"
            onLoaded: {
                const raw = text().trim()
                if (raw.length > 0) {
                    greeterWindow.hostname = raw
                }
            }
        }

        Connections {
            target: Greetd

            function onAuthMessage(message, error, responseRequired, echoResponse) {
                if (error) {
                    greeterWindow.statusError = true
                    greeterWindow.statusMessage = message && message.length > 0 ? message : "Authentication failed."
                    greeterWindow.resetAuthState(true)
                    passInput.forceActiveFocus()
                    return
                }

                if (responseRequired) {
                    if (greeterWindow.pendingPassword.length > 0) {
                        const secret = greeterWindow.pendingPassword
                        greeterWindow.pendingPassword = ""
                        Greetd.respond(secret)
                        return
                    }
                    greeterWindow.awaitingResponse = true
                    greeterWindow.echoResponse = echoResponse
                    greeterWindow.statusError = false
                    greeterWindow.statusMessage = message && message.length > 0 ? message : "Enter password."
                    passInput.forceActiveFocus()
                    return
                }

                if (message && message.length > 0) {
                    greeterWindow.statusError = false
                    greeterWindow.statusMessage = message
                }
            }

            function onReadyToLaunch() {
                const session = greeterWindow.currentSession()
                greeterWindow.statusError = false
                greeterWindow.statusMessage = "Launching " + session.label + "..."
                greeterWindow.pendingPassword = ""
                Greetd.launch(session.command)
            }

            function onError(error) {
                greeterWindow.resetAuthState(true)
                greeterWindow.statusError = true
                greeterWindow.statusMessage = error ? String(error) : "Authentication failed. Try again."
                passInput.forceActiveFocus()
            }
        }

        Timer {
            interval: 1000
            running: true
            repeat: true
            onTriggered: {
                greeterWindow.currentTime = Qt.formatTime(new Date(), "HH:mm")
                greeterWindow.currentDate = Qt.formatDate(new Date(), "dddd, d MMMM")
            }
        }

        FocusScope {
            id: rootScope
            anchors.fill: parent
            focus: true

            Keys.onPressed: function(event) {
                if (event.key === Qt.Key_F2) {
                    greeterWindow.cycleSession(1)
                    event.accepted = true
                } else if (event.key === Qt.Key_Escape) {
                    greeterWindow.cancelAuth()
                    event.accepted = true
                }
            }

            ColumnLayout {
                anchors.centerIn: parent
                width: 360
                spacing: Theme.paddingLg

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    visible: Config.greeterShowClock

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: greeterWindow.currentTime
                        color: Theme.fg
                        font.family: Theme.monoFamily
                        font.pixelSize: 42
                        font.weight: Font.Medium
                    }

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: greeterWindow.currentDate
                        color: Theme.fgMuted
                        font.family: Theme.uiFamily
                        font.pixelSize: Theme.sizeMd
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: formCol.implicitHeight + Theme.paddingLg * 2
                    radius: Theme.radiusLg
                    color: Theme.surface
                    border.color: Theme.border
                    border.width: Theme.borderWidth

                    ColumnLayout {
                        id: formCol
                        anchors.fill: parent
                        anchors.margins: Theme.paddingLg
                        spacing: Theme.paddingMd

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.gap

                            Text {
                                text: "Veyra"
                                color: Theme.fg
                                font.family: Theme.uiFamily
                                font.pixelSize: Theme.sizeLg
                                font.weight: Font.DemiBold
                            }

                            Item { Layout.fillWidth: true }

                            Text {
                                visible: Config.greeterShowHostname && greeterWindow.hostname.length > 0
                                text: greeterWindow.hostname
                                color: Theme.fgSubtle
                                font.family: Theme.monoFamily
                                font.pixelSize: Theme.sizeXs
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            height: 36
                            radius: Theme.radiusSm
                            color: Theme.surfaceElevated
                            border.color: userInput.activeFocus ? Theme.borderFocus : Theme.border
                            border.width: Theme.borderWidth

                            Behavior on border.color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.leftMargin: Theme.paddingMd
                                text: "Username"
                                color: Theme.fgSubtle
                                font.family: Theme.uiFamily
                                font.pixelSize: Theme.sizeMd
                                visible: userInput.text.length === 0
                            }

                            TextInput {
                                id: userInput
                                anchors.fill: parent
                                anchors.leftMargin: Theme.paddingMd
                                anchors.rightMargin: Theme.paddingMd
                                verticalAlignment: TextInput.AlignVCenter
                                color: Theme.fg
                                selectionColor: Theme.accent
                                selectedTextColor: Theme.accentFg
                                font.family: Theme.uiFamily
                                font.pixelSize: Theme.sizeMd
                                enabled: !greeterWindow.authenticating
                                text: Quickshell.env("USER") || ""
                                focus: true
                                KeyNavigation.tab: passInput
                                onTextChanged: {
                                    if (greeterWindow.statusError) {
                                        greeterWindow.statusError = false
                                        greeterWindow.statusMessage = ""
                                    }
                                }
                                onAccepted: passInput.forceActiveFocus()
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            height: 36
                            radius: Theme.radiusSm
                            color: Theme.surfaceElevated
                            border.color: greeterWindow.statusError
                                ? Theme.danger
                                : (passInput.activeFocus ? Theme.borderFocus : Theme.border)
                            border.width: Theme.borderWidth

                            Behavior on border.color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.leftMargin: Theme.paddingMd
                                text: "Password"
                                color: Theme.fgSubtle
                                font.family: Theme.uiFamily
                                font.pixelSize: Theme.sizeMd
                                visible: passInput.text.length === 0
                            }

                            TextInput {
                                id: passInput
                                anchors.fill: parent
                                anchors.leftMargin: Theme.paddingMd
                                anchors.rightMargin: Theme.paddingMd
                                verticalAlignment: TextInput.AlignVCenter
                                echoMode: greeterWindow.echoResponse ? TextInput.Normal : TextInput.Password
                                color: Theme.fg
                                selectionColor: Theme.accent
                                selectedTextColor: Theme.accentFg
                                font.family: Theme.uiFamily
                                font.pixelSize: Theme.sizeMd
                                enabled: !greeterWindow.authenticating || greeterWindow.awaitingResponse
                                KeyNavigation.tab: sessionSelector
                                KeyNavigation.backtab: userInput
                                onTextChanged: {
                                    if (greeterWindow.statusError && text.length > 0) {
                                        greeterWindow.statusError = false
                                        greeterWindow.statusMessage = ""
                                    }
                                }
                                onAccepted: greeterWindow.submitLogin()
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.gap

                            Rectangle {
                                id: sessionSelector
                                height: 30
                                implicitWidth: sessionRow.implicitWidth + 6
                                radius: Theme.radiusMd
                                color: Theme.surfaceElevated
                                border.color: sessionSelector.activeFocus ? Theme.borderFocus : Theme.border
                                border.width: Theme.borderWidth
                                activeFocusOnTab: true
                                KeyNavigation.tab: signInButton
                                KeyNavigation.backtab: passInput

                                Behavior on border.color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                                Keys.onLeftPressed: greeterWindow.cycleSession(-1)
                                Keys.onRightPressed: greeterWindow.cycleSession(1)
                                Keys.onSpacePressed: greeterWindow.cycleSession(1)
                                Keys.onReturnPressed: greeterWindow.cycleSession(1)

                                RowLayout {
                                    id: sessionRow
                                    anchors.centerIn: parent
                                    spacing: 2

                                    Repeater {
                                        model: greeterWindow.sessions

                                        Rectangle {
                                            required property var modelData
                                            required property int index
                                            readonly property bool isSelected: index === greeterWindow.selectedSessionIndex

                                            implicitWidth: sessText.implicitWidth + 16
                                            height: 24
                                            radius: Theme.radiusSm
                                            color: isSelected
                                                ? Theme.accent
                                                : (sessArea.containsMouse ? Theme.surfaceHover : "transparent")

                                            Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                                            Text {
                                                id: sessText
                                                anchors.centerIn: parent
                                                text: modelData.label
                                                color: isSelected ? Theme.accentFg : Theme.fgMuted
                                                font.family: Theme.monoFamily
                                                font.pixelSize: Theme.sizeXs
                                                font.weight: isSelected ? Font.DemiBold : Font.Normal
                                            }

                                            MouseArea {
                                                id: sessArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    if (!greeterWindow.authenticating) {
                                                        greeterWindow.selectedSessionIndex = index
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            Item { Layout.fillWidth: true }

                            Rectangle {
                                id: signInButton
                                width: 88
                                height: 30
                                radius: Theme.radiusSm
                                color: greeterWindow.authenticating && !greeterWindow.awaitingResponse
                                    ? Theme.surfaceHover
                                    : (signInArea.containsMouse ? Theme.fg : Theme.accent)
                                border.color: signInButton.activeFocus ? Theme.borderFocus : "transparent"
                                border.width: Theme.borderWidth
                                activeFocusOnTab: true
                                KeyNavigation.tab: Config.greeterShowPowerActions ? rebootButton : userInput
                                KeyNavigation.backtab: sessionSelector

                                Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                                Keys.onReturnPressed: greeterWindow.submitLogin()
                                Keys.onSpacePressed: greeterWindow.submitLogin()

                                Text {
                                    anchors.centerIn: parent
                                    text: greeterWindow.authenticating && !greeterWindow.awaitingResponse ? "..." : "Sign in"
                                    color: greeterWindow.authenticating && !greeterWindow.awaitingResponse ? Theme.fgMuted : Theme.accentFg
                                    font.family: Theme.uiFamily
                                    font.pixelSize: Theme.sizeSm
                                    font.weight: Font.Medium
                                }

                                MouseArea {
                                    id: signInArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: greeterWindow.submitLogin()
                                }
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            visible: greeterWindow.statusMessage.length > 0
                            text: greeterWindow.statusMessage
                            color: greeterWindow.statusError ? Theme.danger : Theme.fgMuted
                            font.family: Theme.uiFamily
                            font.pixelSize: Theme.sizeXs
                            wrapMode: Text.WordWrap
                        }
                    }
                }

                RowLayout {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: Theme.paddingSm
                    visible: Config.greeterShowPowerActions

                    Rectangle {
                        id: rebootButton
                        implicitWidth: rebootLabel.implicitWidth + 16
                        height: 26
                        radius: Theme.radiusSm
                        color: rebootArea.containsMouse ? Theme.surfaceHover : "transparent"
                        border.color: rebootButton.activeFocus ? Theme.borderFocus : "transparent"
                        border.width: Theme.borderWidth
                        activeFocusOnTab: true
                        KeyNavigation.tab: poweroffButton
                        KeyNavigation.backtab: signInButton

                        Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                        Keys.onReturnPressed: Quickshell.execDetached(["systemctl", "reboot"])
                        Keys.onSpacePressed: Quickshell.execDetached(["systemctl", "reboot"])

                        Text {
                            id: rebootLabel
                            anchors.centerIn: parent
                            text: "Reboot"
                            color: rebootArea.containsMouse ? Theme.fg : Theme.fgMuted
                            font.family: Theme.uiFamily
                            font.pixelSize: Theme.sizeSm
                        }

                        MouseArea {
                            id: rebootArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Quickshell.execDetached(["systemctl", "reboot"])
                        }
                    }

                    Text {
                        text: "·"
                        color: Theme.fgSubtle
                    }

                    Rectangle {
                        id: poweroffButton
                        implicitWidth: poweroffLabel.implicitWidth + 16
                        height: 26
                        radius: Theme.radiusSm
                        color: poweroffArea.containsMouse ? Theme.surfaceHover : "transparent"
                        border.color: poweroffButton.activeFocus ? Theme.borderFocus : "transparent"
                        border.width: Theme.borderWidth
                        activeFocusOnTab: true
                        KeyNavigation.tab: userInput
                        KeyNavigation.backtab: rebootButton

                        Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                        Keys.onReturnPressed: Quickshell.execDetached(["systemctl", "poweroff"])
                        Keys.onSpacePressed: Quickshell.execDetached(["systemctl", "poweroff"])

                        Text {
                            id: poweroffLabel
                            anchors.centerIn: parent
                            text: "Power off"
                            color: poweroffArea.containsMouse ? Theme.fg : Theme.fgMuted
                            font.family: Theme.uiFamily
                            font.pixelSize: Theme.sizeSm
                        }

                        MouseArea {
                            id: poweroffArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Quickshell.execDetached(["systemctl", "poweroff"])
                        }
                    }
                }
            }
        }
    }
}
