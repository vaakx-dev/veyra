import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "../config"

// Veyra custom greetd login greeter (Quickshell)
// Launch from /etc/greetd/config.toml via: niri -c /etc/veyra/greeter-niri.kdl
ShellRoot {
    id: greeterRoot

    PanelWindow {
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
        property string statusMessage: ""

        Timer {
            interval: 1000
            running: true
            repeat: true
            onTriggered: {
                currentTime = Qt.formatTime(new Date(), "HH:mm")
                currentDate = Qt.formatDate(new Date(), "dddd, d MMMM")
            }
        }

        ColumnLayout {
            anchors.centerIn: parent
            width: 340
            spacing: Theme.paddingLg

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4
                visible: Config.greeterShowClock

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: currentTime
                    color: Theme.fg
                    font.family: Theme.monoFamily
                    font.pixelSize: 42
                    font.weight: Font.Medium
                }

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: currentDate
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

                    Text {
                        text: "Veyra"
                        color: Theme.fg
                        font.family: Theme.uiFamily
                        font.pixelSize: Theme.sizeLg
                        font.weight: Font.DemiBold
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 36
                        radius: Theme.radiusSm
                        color: Theme.surfaceElevated
                        border.color: userInput.activeFocus ? Theme.borderFocus : Theme.border
                        border.width: Theme.borderWidth

                        TextInput {
                            id: userInput
                            anchors.fill: parent
                            anchors.margins: Theme.paddingSm
                            verticalAlignment: TextInput.AlignVCenter
                            color: Theme.fg
                            font.family: Theme.uiFamily
                            font.pixelSize: Theme.sizeMd
                            text: Quickshell.env("USER") || ""
                            focus: true
                            KeyNavigation.tab: passInput
                            onAccepted: passInput.forceActiveFocus()
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 36
                        radius: Theme.radiusSm
                        color: Theme.surfaceElevated
                        border.color: passInput.activeFocus ? Theme.borderFocus : Theme.border
                        border.width: Theme.borderWidth

                        TextInput {
                            id: passInput
                            anchors.fill: parent
                            anchors.margins: Theme.paddingSm
                            verticalAlignment: TextInput.AlignVCenter
                            echoMode: TextInput.Password
                            color: Theme.fg
                            font.family: Theme.uiFamily
                            font.pixelSize: Theme.sizeMd
                            KeyNavigation.tab: userInput
                            onAccepted: submitLogin()
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true

                        Text {
                            text: "Session: " + Config.greeterSession
                            color: Theme.fgSubtle
                            font.family: Theme.monoFamily
                            font.pixelSize: Theme.sizeXs
                        }

                        Item { Layout.fillWidth: true }

                        Rectangle {
                            width: 84
                            height: 30
                            radius: Theme.radiusSm
                            color: Theme.accent

                            Text {
                                anchors.centerIn: parent
                                text: "Sign in"
                                color: Theme.accentFg
                                font.family: Theme.uiFamily
                                font.pixelSize: Theme.sizeSm
                                font.weight: Font.Medium
                            }

                            MouseArea {
                                anchors.fill: parent
                                onClicked: submitLogin()
                            }
                        }
                    }

                    Text {
                        visible: statusMessage.length > 0
                        text: statusMessage
                        color: Theme.danger
                        font.family: Theme.uiFamily
                        font.pixelSize: Theme.sizeXs
                    }
                }
            }

            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: Theme.paddingMd
                visible: Config.greeterShowPowerActions

                Text {
                    text: "Reboot"
                    color: Theme.fgMuted
                    font.family: Theme.uiFamily
                    font.pixelSize: Theme.sizeSm
                    MouseArea {
                        anchors.fill: parent
                        onClicked: Quickshell.execDetached(["systemctl", "reboot"])
                    }
                }

                Text {
                    text: "·"
                    color: Theme.fgSubtle
                }

                Text {
                    text: "Power off"
                    color: Theme.fgMuted
                    font.family: Theme.uiFamily
                    font.pixelSize: Theme.sizeSm
                    MouseArea {
                        anchors.fill: parent
                        onClicked: Quickshell.execDetached(["systemctl", "poweroff"])
                    }
                }
            }
        }

        function submitLogin() {
            if (userInput.text.trim().length === 0) {
                statusMessage = "Enter a username."
                return
            }
            // Hook into Quickshell.Services.Greetd in M3 once greetd IPC is wired on target host.
            statusMessage = "Authenticating " + userInput.text.trim() + "..."
        }
    }
}
