pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Pam
import "../config"
import "../ui" as Ui

Scope {
    id: lockRoot

    property string preview: ""
    property bool locked: false
    readonly property bool secure: locked && sessionLock.secure
    property bool authenticating: false
    property string passwordBuffer: ""
    property string errorMessage: ""
    readonly property string datePattern: ({"Day first": "dd/MM/yyyy", "Month first": "MM/dd/yyyy", ISO: "yyyy-MM-dd"})[Config.nested("region", "date", "Long")] || "dddd, d MMMM"
    readonly property string timePattern: Config.nested("bar", "clock12", false) ? "h:mm AP" : "HH:mm"
    property string currentTime: Qt.formatTime(new Date(), timePattern)
    property string currentDate: Qt.formatDate(new Date(), datePattern)
    readonly property string username: Quickshell.env("USER") || "user"

    function updateClock() {
        const now = new Date()
        currentTime = Qt.formatTime(now, timePattern)
        currentDate = Qt.formatDate(now, datePattern)
    }

    function lock() {
        passwordBuffer = ""
        errorMessage = ""
        authenticating = false
        updateClock()
        locked = true
    }

    function submitPassword() {
        if (!locked || authenticating) return
        if (!passwordBuffer.length) {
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
        onTriggered: lockRoot.updateClock()
    }

    PamContext {
        id: pam
        config: "login"
        user: lockRoot.username

        onPamMessage: {
            if (this.responseRequired) this.respond(lockRoot.passwordBuffer)
            else if (this.messageIsError && this.message) lockRoot.errorMessage = this.message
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

            function resetInput() {
                passField.setText("")
                passField.inputItem.forceActiveFocus()
            }

            Component.onCompleted: passField.inputItem.forceActiveFocus()

            Connections {
                target: lockRoot
                function onLockedChanged() {
                    if (lockRoot.locked) surface.resetInput()
                }
                function onAuthenticatingChanged() {
                    if (!lockRoot.authenticating && lockRoot.locked) surface.resetInput()
                }
            }

            ColumnLayout {
                anchors.centerIn: parent
                width: Math.min(340, parent.width - 32)
                spacing: 20

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    Ui.Label {
                        Layout.alignment: Qt.AlignHCenter
                        text: lockRoot.currentTime
                        font.pixelSize: 52
                        font.weight: Font.Medium
                    }

                    Ui.Label {
                        Layout.alignment: Qt.AlignHCenter
                        text: lockRoot.currentDate
                        muted: true
                        font.pixelSize: Theme.fontSize
                    }

                    Ui.Label {
                        visible: !!lockRoot.preview
                        Layout.maximumWidth: 300
                        Layout.alignment: Qt.AlignHCenter
                        elide: Text.ElideRight
                        text: lockRoot.preview
                        muted: true
                        font.pixelSize: Theme.fontSize
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: cardCol.implicitHeight + 40
                    radius: Theme.radius
                    color: Theme.surface
                    border.color: Theme.hairline
                    border.width: Theme.borderWidth
                    Behavior on border.color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                    ColumnLayout {
                        id: cardCol
                        anchors.fill: parent
                        anchors.margins: 20
                        spacing: 12

                        RowLayout {
                            Layout.fillWidth: true

                            Ui.Label {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: lockRoot.username
                                font.pixelSize: Theme.sizeLg
                                font.weight: Font.Medium
                            }

                            Ui.Label {
                                text: lockRoot.authenticating ? "Verifying..." : "Locked"
                                muted: true
                                font.pixelSize: Theme.sizeXs
                            }
                        }

                        Ui.TextField {
                            id: passField
                            placeholder: "Password"
                            echoMode: TextInput.Password
                            fieldHeight: 36
                            hasError: lockRoot.errorMessage.length > 0
                            inputEnabled: !lockRoot.authenticating
                            onEdited: text => {
                                lockRoot.passwordBuffer = text
                                if (text.length > 0 && lockRoot.errorMessage.length > 0) lockRoot.errorMessage = ""
                            }
                            onAccepted: lockRoot.submitPassword()
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.gap

                            Ui.Label {
                                Layout.fillWidth: true
                                text: lockRoot.errorMessage
                                color: Theme.danger
                                font.pixelSize: Theme.sizeXs
                                elide: Text.ElideRight
                                visible: lockRoot.errorMessage.length > 0
                            }

                            Item {
                                Layout.fillWidth: true
                                visible: lockRoot.errorMessage.length === 0
                            }

                            Ui.Button {
                                variant: "primary"
                                text: "Unlock"
                                enabled: !lockRoot.authenticating
                                onClicked: lockRoot.submitPassword()
                            }
                        }
                    }
                }
            }
        }
    }
}
