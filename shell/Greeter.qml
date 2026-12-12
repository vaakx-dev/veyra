import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "./config"
import "./components" as Components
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

        function activeUsername() {
            return auth.users.length > 0 ? auth.selectedUser : userField.text
        }

        function firstFocusItem() {
            return auth.users.length > 0 ? passField.inputItem : userField.inputItem
        }

        Components.GreeterAuth {
            id: auth
            onClearPasswordRequested: passField.setText("")
            onFocusPasswordRequested: Qt.callLater(function() { passField.inputItem.forceActiveFocus() })
            onFocusUsernameRequested: Qt.callLater(function() { userField.inputItem.forceActiveFocus() })
        }

        Component.onCompleted: {
            Qt.callLater(function() { greeterWindow.firstFocusItem().forceActiveFocus() })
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
                    auth.toggleRescueMode()
                    event.accepted = true
                } else if (event.key === Qt.Key_Escape) {
                    auth.cancelAuth(greeterWindow.activeUsername().trim().length > 0)
                    event.accepted = true
                }
            }

            ColumnLayout {
                anchors.centerIn: parent
                width: 340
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
                    implicitHeight: formCol.implicitHeight + 40
                    radius: Theme.radius
                    color: Theme.surface
                    border.color: Theme.border
                    border.width: Theme.borderWidth

                    ColumnLayout {
                        id: formCol
                        anchors.fill: parent
                        anchors.margins: 20
                        spacing: 12

                        Text {
                            Layout.fillWidth: true
                            visible: auth.users.length === 1
                            text: auth.selectedUser
                            color: Theme.fg
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.sizeLg
                            font.weight: Font.Medium
                            elide: Text.ElideRight
                        }

                        Flow {
                            Layout.fillWidth: true
                            visible: auth.users.length > 1
                            spacing: 6

                            Repeater {
                                model: auth.users

                                Rectangle {
                                    id: userPill
                                    required property var modelData
                                    readonly property bool selected: auth.selectedUser === modelData.username
                                    implicitWidth: pillLabel.implicitWidth + 20
                                    height: 28
                                    radius: Theme.radiusControl
                                    color: selected
                                        ? Theme.surfaceAlt
                                        : (pillArea.containsMouse ? Theme.surfaceHover : "transparent")
                                    border.color: selected ? Theme.borderFocus : Theme.border
                                    border.width: Theme.borderWidth

                                    Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                                    Text {
                                        id: pillLabel
                                        anchors.centerIn: parent
                                        text: userPill.modelData.username
                                        color: userPill.selected ? Theme.fg : Theme.fgMuted
                                        font.family: Theme.fontSans
                                        font.pixelSize: Theme.sizeSm
                                        font.weight: userPill.selected ? Font.Medium : Font.Normal
                                    }

                                    MouseArea {
                                        id: pillArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: auth.selectUser(userPill.modelData.username)
                                    }
                                }
                            }
                        }

                        Ui.TextField {
                            id: userField
                            visible: auth.users.length === 0
                            showHeader: false
                            placeholder: "Username"
                            value: ""
                            fieldHeight: 36
                            fillColor: Theme.surfaceAlt
                            idleBorderColor: "transparent"
                            inputEnabled: !auth.authenticating
                            tabTarget: passField.inputItem
                            onEdited: auth.clearError()
                            onAccepted: passField.inputItem.forceActiveFocus()
                        }

                        Ui.TextField {
                            id: passField
                            showHeader: false
                            placeholder: "Password"
                            echoMode: auth.echoResponse ? TextInput.Normal : TextInput.Password
                            fieldHeight: 36
                            fillColor: Theme.surfaceAlt
                            idleBorderColor: "transparent"
                            hasError: auth.statusError
                            inputEnabled: !auth.authenticating || auth.awaitingResponse
                            tabTarget: signInButton
                            backtabTarget: auth.users.length === 0 ? userField.inputItem : (Config.greeterShowPowerActions ? poweroffButton : rescueToggle)
                            onEdited: function(nextText) {
                                if (nextText.length > 0) auth.clearError()
                            }
                            onAccepted: auth.submitLogin(greeterWindow.activeUsername(), passField.text)
                        }

                        Ui.Button {
                            id: signInButton
                            Layout.fillWidth: true
                            Layout.preferredHeight: 34
                            variant: "primary"
                            text: auth.authenticating && !auth.awaitingResponse ? "..." : "Sign in"
                            enabled: !(auth.authenticating && !auth.awaitingResponse)
                            KeyNavigation.tab: rescueToggle
                            KeyNavigation.backtab: passField.inputItem
                            onClicked: auth.submitLogin(greeterWindow.activeUsername(), passField.text)
                        }

                        Text {
                            Layout.fillWidth: true
                            visible: auth.statusMessage.length > 0
                            text: auth.statusMessage
                            color: auth.statusError ? Theme.danger : Theme.fgMuted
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
                color: auth.rescueMode
                    ? Theme.surfaceAlt
                    : (rescueArea.containsMouse ? Theme.surface : "transparent")
                border.color: rescueToggle.activeFocus
                    ? Theme.borderFocus
                    : (auth.rescueMode ? Theme.border : "transparent")
                border.width: Theme.borderWidth
                activeFocusOnTab: true
                KeyNavigation.tab: Config.greeterShowPowerActions ? rebootButton : greeterWindow.firstFocusItem()
                KeyNavigation.backtab: signInButton

                Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                Keys.onReturnPressed: auth.toggleRescueMode()
                Keys.onSpacePressed: auth.toggleRescueMode()

                RowLayout {
                    id: rescueRow
                    anchors.centerIn: parent
                    spacing: 6

                    Rectangle {
                        width: 5
                        height: 5
                        radius: 1
                        color: auth.rescueMode ? Theme.fg : Theme.fgMuted
                        opacity: auth.rescueMode ? 1.0 : 0.5
                    }

                    Text {
                        text: auth.rescueMode ? "ghostty" : "niri"
                        color: auth.rescueMode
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
                    onClicked: auth.toggleRescueMode()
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
                    KeyNavigation.tab: greeterWindow.firstFocusItem()
                    KeyNavigation.backtab: rebootButton
                    onClicked: Quickshell.execDetached(["systemctl", "poweroff"])
                }
            }
        }
    }
}
