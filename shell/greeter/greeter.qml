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
        property bool rescueMode: Config.greeterSession === "ghostty"

        readonly property var sessions: [
            { id: "niri", label: "niri", command: [Config.greeterSession && Config.greeterSession !== "ghostty" ? Config.greeterSession : "niri-session"] },
            { id: "ghostty", label: "ghostty", command: ["ghostty"] }
        ]

        function currentSession() {
            return rescueMode ? sessions[1] : sessions[0]
        }

        function toggleRescueMode() {
            if (authenticating) return
            rescueMode = !rescueMode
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
                    greeterWindow.toggleRescueMode()
                    event.accepted = true
                } else if (event.key === Qt.Key_Escape) {
                    greeterWindow.cancelAuth()
                    event.accepted = true
                }
            }

            ColumnLayout {
                anchors.centerIn: parent
                width: 360
                spacing: 20

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    visible: Config.greeterShowClock

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: greeterWindow.currentTime
                        color: Theme.fg
                        font.family: Theme.fontMono
                        font.pixelSize: 44
                        font.weight: Font.Medium
                    }

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: greeterWindow.currentDate
                        color: Theme.fgMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.fontSize
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: formCol.implicitHeight + 48
                    radius: Theme.radius
                    color: Theme.surface
                    border.color: Theme.border
                    border.width: Theme.borderWidth

                    ColumnLayout {
                        id: formCol
                        anchors.fill: parent
                        anchors.margins: 24
                        spacing: 12

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.gap

                            Text {
                                text: "Veyra"
                                color: Theme.fg
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.sizeLg
                                font.weight: Font.DemiBold
                            }

                            Item { Layout.fillWidth: true }

                            Text {
                                visible: Config.greeterShowHostname && greeterWindow.hostname.length > 0
                                text: greeterWindow.hostname
                                color: Theme.fgMuted
                                font.family: Theme.fontMono
                                font.pixelSize: Theme.sizeXs
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            height: 36
                            radius: Theme.radiusControl
                            color: Theme.surfaceAlt
                            border.color: userInput.activeFocus ? Theme.borderFocus : "transparent"
                            border.width: Theme.borderWidth

                            Behavior on border.color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.leftMargin: 10
                                text: "Username"
                                color: Theme.fgMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.fontSize
                                visible: userInput.text.length === 0
                            }

                            TextInput {
                                id: userInput
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                verticalAlignment: TextInput.AlignVCenter
                                color: Theme.fg
                                selectionColor: Theme.accent
                                selectedTextColor: Theme.onAccent
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.fontSize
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
                            radius: Theme.radiusControl
                            color: Theme.surfaceAlt
                            border.color: greeterWindow.statusError
                                ? Theme.danger
                                : (passInput.activeFocus ? Theme.borderFocus : "transparent")
                            border.width: Theme.borderWidth

                            Behavior on border.color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.leftMargin: 10
                                text: "Password"
                                color: Theme.fgMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.fontSize
                                visible: passInput.text.length === 0
                            }

                            TextInput {
                                id: passInput
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                verticalAlignment: TextInput.AlignVCenter
                                echoMode: greeterWindow.echoResponse ? TextInput.Normal : TextInput.Password
                                color: Theme.fg
                                selectionColor: Theme.accent
                                selectedTextColor: Theme.onAccent
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.fontSize
                                enabled: !greeterWindow.authenticating || greeterWindow.awaitingResponse
                                KeyNavigation.tab: signInButton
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

                        Rectangle {
                            id: signInButton
                            Layout.fillWidth: true
                            height: 34
                            radius: Theme.radiusControl
                            color: Theme.fg
                            opacity: greeterWindow.authenticating && !greeterWindow.awaitingResponse
                                ? 0.5
                                : (signInArea.containsMouse ? 0.88 : 1.0)
                            border.color: signInButton.activeFocus ? Theme.borderFocus : "transparent"
                            border.width: Theme.borderWidth
                            activeFocusOnTab: true
                            KeyNavigation.tab: rescueToggle
                            KeyNavigation.backtab: passInput

                            Behavior on opacity { NumberAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                            Keys.onReturnPressed: greeterWindow.submitLogin()
                            Keys.onSpacePressed: greeterWindow.submitLogin()

                            Text {
                                anchors.centerIn: parent
                                text: greeterWindow.authenticating && !greeterWindow.awaitingResponse ? "..." : "Sign in"
                                color: Theme.onAccent
                                font.family: Theme.fontSans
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

                        Text {
                            Layout.fillWidth: true
                            visible: greeterWindow.statusMessage.length > 0
                            text: greeterWindow.statusMessage
                            color: greeterWindow.statusError ? Theme.danger : Theme.fgMuted
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.sizeXs
                            wrapMode: Text.WordWrap
                        }
                    }
                }
            }

            Rectangle {
                id: rescueToggle
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                anchors.margins: 16
                implicitWidth: rescueRow.implicitWidth + 14
                height: 26
                radius: Theme.radiusControl
                color: greeterWindow.rescueMode
                    ? Theme.surfaceAlt
                    : (rescueArea.containsMouse ? Theme.surface : "transparent")
                border.color: rescueToggle.activeFocus
                    ? Theme.borderFocus
                    : (greeterWindow.rescueMode ? Theme.border : "transparent")
                border.width: Theme.borderWidth
                activeFocusOnTab: true
                KeyNavigation.tab: Config.greeterShowPowerActions ? rebootButton : userInput
                KeyNavigation.backtab: signInButton

                Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                Keys.onReturnPressed: greeterWindow.toggleRescueMode()
                Keys.onSpacePressed: greeterWindow.toggleRescueMode()

                RowLayout {
                    id: rescueRow
                    anchors.centerIn: parent
                    spacing: 6

                    Rectangle {
                        width: 5
                        height: 5
                        radius: 1
                        color: greeterWindow.rescueMode ? Theme.fg : Theme.fgMuted
                        opacity: greeterWindow.rescueMode ? 1.0 : 0.5
                    }

                    Text {
                        text: greeterWindow.rescueMode ? "ghostty" : "niri"
                        color: greeterWindow.rescueMode
                            ? Theme.fg
                            : (rescueArea.containsMouse ? Theme.fg : Theme.fgMuted)
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.sizeXs
                    }
                }

                MouseArea {
                    id: rescueArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: greeterWindow.toggleRescueMode()
                }
            }

            RowLayout {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 16
                spacing: 4
                visible: Config.greeterShowPowerActions

                Rectangle {
                    id: rebootButton
                    implicitWidth: rebootLabel.implicitWidth + 14
                    height: 26
                    radius: Theme.radiusControl
                    color: rebootArea.containsMouse ? Theme.surface : "transparent"
                    border.color: rebootButton.activeFocus ? Theme.borderFocus : "transparent"
                    border.width: Theme.borderWidth
                    activeFocusOnTab: true
                    KeyNavigation.tab: poweroffButton
                    KeyNavigation.backtab: rescueToggle

                    Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                    Keys.onReturnPressed: Quickshell.execDetached(["systemctl", "reboot"])
                    Keys.onSpacePressed: Quickshell.execDetached(["systemctl", "reboot"])

                    Text {
                        id: rebootLabel
                        anchors.centerIn: parent
                        text: "Reboot"
                        color: rebootArea.containsMouse ? Theme.fg : Theme.fgMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.sizeXs
                    }

                    MouseArea {
                        id: rebootArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Quickshell.execDetached(["systemctl", "reboot"])
                    }
                }

                Rectangle {
                    id: poweroffButton
                    implicitWidth: poweroffLabel.implicitWidth + 14
                    height: 26
                    radius: Theme.radiusControl
                    color: poweroffArea.containsMouse ? Theme.surface : "transparent"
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
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.sizeXs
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
