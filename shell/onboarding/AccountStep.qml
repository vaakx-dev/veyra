import QtQuick
import QtQuick.Layouts
import "../config"
import "../ui" as Ui

ColumnLayout {
    id: root

    property string hostnameValue: "veyra"
    property string usernameValue: ""
    property string passwordValue: ""
    property string confirmPasswordValue: ""
    property string timezoneValue: "UTC"
    property string timezoneFilter: ""
    property var filteredTimezones: []
    property string keymapValue: "us"
    property var keymaps: []
    property bool hostnameInvalid: false
    property bool usernameInvalid: false
    property bool passwordMismatch: false
    property bool canProceed: false

    signal hostnameEdited(string value)
    signal usernameEdited(string value)
    signal passwordEdited(string value)
    signal confirmPasswordEdited(string value)
    signal timezoneFilterEdited(string value)
    signal timezoneSelected(string value)
    signal topTimezoneRequested()
    signal keymapSelected(string value)
    signal submitRequested()

    function focusPrimary() {
        usernameField.inputItem.forceActiveFocus()
    }

    anchors.fill: parent
    anchors.margins: 24
    spacing: 14

    Text {
        text: "Account and region"
        color: Theme.fg
        font.family: Theme.fontSans
        font.pixelSize: Theme.sizeLg
        font.weight: Font.Medium
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 20

        ColumnLayout {
            Layout.fillWidth: true
            Layout.preferredWidth: 0
            Layout.alignment: Qt.AlignTop
            spacing: 10

            Ui.TextField {
                id: hostnameField
                label: "Hostname"
                value: root.hostnameValue
                errorText: root.hostnameInvalid
                    ? (root.hostnameValue.trim().length === 0 ? "Required" : "Letters, numbers, or -")
                    : ""
                tabFocus: root.visible
                tabTarget: usernameField.inputItem
                onEdited: function(v) { root.hostnameEdited(v) }
                onAccepted: usernameField.inputItem.forceActiveFocus()
            }

            Ui.TextField {
                id: usernameField
                label: "Username"
                placeholder: "lowercase letters, numbers, - or _"
                value: root.usernameValue
                errorText: root.usernameInvalid ? "Lowercase a-z, 0-9, _ or -" : ""
                tabFocus: root.visible
                tabTarget: passwordField.inputItem
                backtabTarget: hostnameField.inputItem
                onEdited: function(v) { root.usernameEdited(v) }
                onAccepted: passwordField.inputItem.forceActiveFocus()
            }

            Ui.TextField {
                id: passwordField
                label: "Password"
                echoMode: TextInput.Password
                value: root.passwordValue
                tabFocus: root.visible
                tabTarget: confirmField.inputItem
                backtabTarget: usernameField.inputItem
                onEdited: function(v) { root.passwordEdited(v) }
                onAccepted: confirmField.inputItem.forceActiveFocus()
            }

            Ui.TextField {
                id: confirmField
                label: "Confirm password"
                echoMode: TextInput.Password
                value: root.confirmPasswordValue
                errorText: root.passwordMismatch ? "Passwords do not match" : ""
                tabFocus: root.visible
                tabTarget: tzFilterField.inputItem
                backtabTarget: passwordField.inputItem
                onEdited: function(v) { root.confirmPasswordEdited(v) }
                onAccepted: {
                    if (root.canProceed) {
                        root.submitRequested()
                    }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.preferredWidth: 0
            Layout.fillHeight: true
            spacing: 10

            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 4

                Ui.TextField {
                    id: tzFilterField
                    label: "Timezone"
                    secondaryLabel: root.timezoneValue
                    placeholder: "Filter timezones..."
                    value: root.timezoneFilter
                    fieldHeight: 30
                    fontSize: Theme.sizeSm
                    tabFocus: root.visible
                    backtabTarget: confirmField.inputItem
                    onEdited: function(v) { root.timezoneFilterEdited(v) }
                    onAccepted: root.topTimezoneRequested()
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: Theme.radiusControl
                    color: "transparent"
                    border.color: Theme.hairline
                    border.width: Theme.borderWidth
                    clip: true

                    ListView {
                        id: tzList
                        anchors.fill: parent
                        anchors.margins: 4
                        spacing: 2
                        model: root.filteredTimezones
                        clip: true

                        delegate: Rectangle {
                            required property string modelData
                            readonly property bool selected: root.timezoneValue === modelData

                            width: tzList.width
                            height: 26
                            radius: Theme.radiusInner
                            color: selected ? Theme.selection : (tzArea.containsMouse ? Theme.highlight : "transparent")

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.leftMargin: 8
                                anchors.right: parent.right
                                anchors.rightMargin: 8
                                elide: Text.ElideRight
                                text: modelData
                                color: selected ? Theme.fg : Theme.fgMuted
                                font.family: Theme.fontMono
                                font.pixelSize: Theme.sizeXs
                            }

                            MouseArea {
                                id: tzArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.timezoneSelected(modelData)
                            }
                        }
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4

                Text {
                    text: "Keymap"
                    color: Theme.fgMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.sizeXs
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 4

                    Repeater {
                        model: root.keymaps.slice(0, 12)

                        delegate: Rectangle {
                            required property string modelData
                            readonly property bool selected: root.keymapValue === modelData

                            implicitWidth: kmLabel.implicitWidth + 14
                            height: 24
                            radius: Theme.radiusInner
                            color: selected ? Theme.fg : Theme.bg
                            border.color: selected ? Theme.fg : Theme.border
                            border.width: Theme.borderWidth

                            Text {
                                id: kmLabel
                                anchors.centerIn: parent
                                text: modelData
                                color: selected ? Theme.onAccent : Theme.fgMuted
                                font.family: Theme.fontMono
                                font.pixelSize: Theme.sizeXs
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.keymapSelected(modelData)
                            }
                        }
                    }
                }
            }
        }
    }
}
