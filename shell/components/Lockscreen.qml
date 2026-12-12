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
    readonly property string datePattern: ({"Day first":"dd/MM/yyyy","Month first":"MM/dd/yyyy",ISO:"yyyy-MM-dd"})[Config.nested("region","date","Long")] || "dddd, d MMMM"
    readonly property string timePattern: Config.nested("bar","clock12",false) ? "h:mm AP" : "HH:mm"
    property string currentTime: Qt.formatTime(new Date(), timePattern)
    property string currentDate: Qt.formatDate(new Date(), datePattern)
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
            lockRoot.currentTime = Qt.formatTime(now, lockRoot.timePattern)
            lockRoot.currentDate = Qt.formatDate(now, lockRoot.datePattern)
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

            ColumnLayout {
                anchors.centerIn: parent
                width: Math.min(340, parent.width - 32)
                spacing: 20

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: lockRoot.currentTime
                        color: Theme.fg
                        font.family: Theme.fontSans
                        font.pixelSize: 52
                        font.weight: Font.Medium
                    }

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: lockRoot.currentDate
                        color: Theme.fgMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.fontSize
                    }
                    Text {
                        visible: !!lockRoot.preview
                        Layout.maximumWidth: 300
                        Layout.alignment: Qt.AlignHCenter
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        text: lockRoot.preview
                        color: Theme.fgMuted
                        font.family: Theme.fontSans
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

                            Text {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: lockRoot.username
                                color: Theme.fg
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.sizeLg
                                font.weight: Font.Medium
                            }

                            Item { Layout.fillWidth: true }

                            Text {
                                text: lockRoot.authenticating ? "Verifying..." : "Locked"
                                color: Theme.fgMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.sizeXs
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 36
                            radius: Theme.radiusControl
                            color: "transparent"
                            border.color: lockRoot.errorMessage.length ? Theme.danger : passInput.activeFocus ? Theme.fgMuted : Theme.hairline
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
                                Accessible.name: "Password"
                                clip: true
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
