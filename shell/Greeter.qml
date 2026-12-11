import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.Greetd
import Quickshell.Wayland
import "./config"
import "./ui" as Ui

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
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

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
                passField.setText("")
            }
        }

        function cancelAuth() {
            if (authenticating || awaitingResponse) {
                Greetd.cancelSession()
            }
            resetAuthState(true)
            statusError = false
            statusMessage = ""
            if (userField.text.trim().length > 0) {
                passField.inputItem.forceActiveFocus()
            } else {
                userField.inputItem.forceActiveFocus()
            }
        }

        function submitLogin() {
            const username = userField.text.trim()
            if (username.length === 0) {
                statusError = true
                statusMessage = "Enter a username."
                userField.inputItem.forceActiveFocus()
                return
            }

            if (awaitingResponse) {
                const answer = passField.text
                passField.setText("")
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
            pendingPassword = passField.text
            passField.setText("")
            statusError = false
            statusMessage = "Authenticating " + username + "..."
            Greetd.createSession(username)
        }

        Component.onCompleted: {
            Qt.callLater(function() { userField.inputItem.forceActiveFocus() })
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
                    passField.inputItem.forceActiveFocus()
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
                    passField.inputItem.forceActiveFocus()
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
                passField.inputItem.forceActiveFocus()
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

                        Ui.TextField {
                            id: userField
                            showHeader: false
                            placeholder: "Username"
                            value: Quickshell.env("USER") || ""
                            fieldHeight: 36
                            fillColor: Theme.surfaceAlt
                            idleBorderColor: "transparent"
                            inputEnabled: !greeterWindow.authenticating
                            tabTarget: passField.inputItem
                            onEdited: {
                                if (greeterWindow.statusError) {
                                    greeterWindow.statusError = false
                                    greeterWindow.statusMessage = ""
                                }
                            }
                            onAccepted: passField.inputItem.forceActiveFocus()
                        }

                        Ui.TextField {
                            id: passField
                            showHeader: false
                            placeholder: "Password"
                            echoMode: greeterWindow.echoResponse ? TextInput.Normal : TextInput.Password
                            fieldHeight: 36
                            fillColor: Theme.surfaceAlt
                            idleBorderColor: "transparent"
                            hasError: greeterWindow.statusError
                            inputEnabled: !greeterWindow.authenticating || greeterWindow.awaitingResponse
                            tabTarget: signInButton
                            backtabTarget: userField.inputItem
                            onEdited: function(nextText) {
                                if (greeterWindow.statusError && nextText.length > 0) {
                                    greeterWindow.statusError = false
                                    greeterWindow.statusMessage = ""
                                }
                            }
                            onAccepted: greeterWindow.submitLogin()
                        }

                        Ui.Button {
                            id: signInButton
                            Layout.fillWidth: true
                            Layout.preferredHeight: 34
                            variant: "primary"
                            text: greeterWindow.authenticating && !greeterWindow.awaitingResponse ? "..." : "Sign in"
                            enabled: !(greeterWindow.authenticating && !greeterWindow.awaitingResponse)
                            KeyNavigation.tab: rescueToggle
                            KeyNavigation.backtab: passField.inputItem
                            onClicked: greeterWindow.submitLogin()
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
                KeyNavigation.tab: Config.greeterShowPowerActions ? rebootButton : userField.inputItem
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

                Ui.Button {
                    id: rebootButton
                    variant: "ghost"
                    compact: true
                    text: "Reboot"
                    KeyNavigation.tab: poweroffButton
                    KeyNavigation.backtab: rescueToggle
                    onClicked: Quickshell.execDetached(["systemctl", "reboot"])
                }

                Ui.Button {
                    id: poweroffButton
                    variant: "ghost"
                    compact: true
                    text: "Power off"
                    KeyNavigation.tab: userField.inputItem
                    KeyNavigation.backtab: rebootButton
                    onClicked: Quickshell.execDetached(["systemctl", "poweroff"])
                }
            }
        }
    }
}
