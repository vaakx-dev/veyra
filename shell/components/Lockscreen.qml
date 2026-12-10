import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Pam
import "../config"

Scope {
    id: lockRoot

    property bool locked: false
    property bool authenticating: false
    property string passwordBuffer: ""
    property string errorMessage: ""
    property string currentTime: Qt.formatTime(new Date(), "HH:mm")
    property string currentDate: Qt.formatDate(new Date(), "dddd, d MMMM")
    readonly property string username: Quickshell.env("USER") || "user"

    function lock() {
        passwordBuffer = ""
        errorMessage = ""
        authenticating = false
        locked = true
    }

    function submitPassword() {
        if (!locked || authenticating) return
        if (passwordBuffer.length === 0) {
            errorMessage = "Enter password"
            return
        }
        errorMessage = ""
        authenticating = true
        pam.start()
    }

    Timer {
        interval: 1000
        running: lockRoot.locked
        repeat: true
        onTriggered: {
            const now = new Date()
            lockRoot.currentTime = Qt.formatTime(now, "HH:mm")
            lockRoot.currentDate = Qt.formatDate(now, "dddd, d MMMM")
        }
    }

    PamContext {
        id: pam
        config: "login"
        user: lockRoot.username

        onPamMessage: {
            if (this.responseRequired) {
                this.respond(lockRoot.passwordBuffer)
            } else if (this.messageIsError && this.message) {
                lockRoot.errorMessage = this.message
            }
        }

        onCompleted: function(result) {
            lockRoot.authenticating = false
            lockRoot.passwordBuffer = ""
            if (result === PamResult.Success) {
                lockRoot.errorMessage = ""
                lockRoot.locked = false
            } else if (result === PamResult.MaxTries) {
                lockRoot.errorMessage = "Too many failed attempts"
            } else {
                lockRoot.errorMessage = "Authentication failed"
            }
        }
    }

    WlSessionLock {
        id: sessionLock
        locked: lockRoot.locked

        WlSessionLockSurface {
            id: surface
            color: Theme.bg

            Component.onCompleted: {
                passInput.forceActiveFocus()
            }

            Connections {
                target: lockRoot
                function onLockedChanged() {
                    if (lockRoot.locked) {
                        passInput.text = ""
                        passInput.forceActiveFocus()
                    }
                }
                function onAuthenticatingChanged() {
                    if (!lockRoot.authenticating && lockRoot.locked) {
                        passInput.text = ""
                        passInput.forceActiveFocus()
                    }
                }
            }

            Rectangle {
                anchors.fill: parent
                color: Theme.scrim
            }

            ColumnLayout {
                anchors.centerIn: parent
                width: 360
                spacing: 20

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: lockRoot.currentTime
                        color: Theme.fg
                        font.family: Theme.fontMono
                        font.pixelSize: 48
                        font.weight: Font.Medium
                    }

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: lockRoot.currentDate
                        color: Theme.fgMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.fontSize
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: cardCol.implicitHeight + 48
                    radius: Theme.radius
                    color: Theme.surface
                    border.color: lockRoot.errorMessage.length > 0 ? Theme.danger : Theme.border
                    border.width: Theme.borderWidth

                    Behavior on border.color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                    ColumnLayout {
                        id: cardCol
                        anchors.fill: parent
                        anchors.margins: 24
                        spacing: 12

                        RowLayout {
                            Layout.fillWidth: true

                            Text {
                                text: lockRoot.username
                                color: Theme.fg
                                font.family: Theme.fontMono
                                font.pixelSize: Theme.sizeSm
                                font.weight: Font.Medium
                            }

                            Item { Layout.fillWidth: true }

                            Text {
                                text: lockRoot.authenticating ? "Verifying..." : "Locked"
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
                            border.color: passInput.activeFocus ? Theme.borderFocus : "transparent"
                            border.width: Theme.borderWidth

                            Behavior on border.color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                            Text {
                                anchors.left: parent.left
                                anchors.leftMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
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
                                echoMode: TextInput.Password
                                enabled: !lockRoot.authenticating
                                focus: true
                                color: Theme.fg
                                selectionColor: Theme.accent
                                selectedTextColor: Theme.onAccent
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.fontSize
                                onTextChanged: {
                                    lockRoot.passwordBuffer = text
                                    if (text.length > 0 && lockRoot.errorMessage.length > 0) {
                                        lockRoot.errorMessage = ""
                                    }
                                }
                                onAccepted: lockRoot.submitPassword()
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.gap

                            Text {
                                Layout.fillWidth: true
                                text: lockRoot.errorMessage
                                color: Theme.danger
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.sizeXs
                                elide: Text.ElideRight
                                visible: lockRoot.errorMessage.length > 0
                            }

                            Item {
                                Layout.fillWidth: true
                                visible: lockRoot.errorMessage.length === 0
                            }

                            Rectangle {
                                implicitWidth: 84
                                height: 32
                                radius: Theme.radiusControl
                                color: Theme.fg
                                opacity: lockRoot.authenticating ? 0.5 : (unlockArea.containsMouse ? 0.88 : 1.0)

                                Behavior on opacity { NumberAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                                Text {
                                    anchors.centerIn: parent
                                    text: "Unlock"
                                    color: Theme.onAccent
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.sizeSm
                                    font.weight: Font.Medium
                                }

                                MouseArea {
                                    id: unlockArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    enabled: !lockRoot.authenticating
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: lockRoot.submitPassword()
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
