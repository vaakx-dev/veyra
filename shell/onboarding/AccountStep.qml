pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "../config"
import "../ui" as Ui

ColumnLayout {
    id: root

    required property OnboardingState setup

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
                value: root.setup.hostnameValue
                errorText: root.setup.hostnameInvalid()
                    ? (root.setup.hostnameValue.trim().length === 0 ? "Required" : "Letters, numbers, or -")
                    : ""
                tabFocus: root.visible
                tabTarget: usernameField.inputItem
                onEdited: function(v) { root.setup.hostnameValue = v }
                onAccepted: usernameField.inputItem.forceActiveFocus()
            }

            Ui.TextField {
                id: usernameField
                label: "Username"
                placeholder: "lowercase letters, numbers, - or _"
                value: root.setup.usernameValue
                errorText: root.setup.usernameInvalid() ? "Lowercase a-z, 0-9, _ or -" : ""
                tabFocus: root.visible
                tabTarget: passwordField.inputItem
                backtabTarget: hostnameField.inputItem
                onEdited: function(v) { root.setup.usernameValue = v }
                onAccepted: passwordField.inputItem.forceActiveFocus()
            }

            Ui.TextField {
                id: passwordField
                label: "Password"
                echoMode: TextInput.Password
                value: root.setup.passwordValue
                tabFocus: root.visible
                tabTarget: confirmField.inputItem
                backtabTarget: usernameField.inputItem
                onEdited: function(v) { root.setup.passwordValue = v }
                onAccepted: confirmField.inputItem.forceActiveFocus()
            }

            Ui.TextField {
                id: confirmField
                label: "Confirm password"
                echoMode: TextInput.Password
                value: root.setup.confirmPasswordValue
                errorText: root.setup.passwordMismatch() ? "Passwords do not match" : ""
                tabFocus: root.visible
                tabTarget: regionPicker.filterInput
                backtabTarget: passwordField.inputItem
                onEdited: function(v) { root.setup.confirmPasswordValue = v }
                onAccepted: {
                    if (root.setup.canProceedFromStep(3)) root.submitRequested()
                }
            }
        }

        RegionPicker {
            id: regionPicker
            Layout.fillWidth: true
            Layout.preferredWidth: 0
            Layout.fillHeight: true
            setup: root.setup
            stepVisible: root.visible
            backtabTarget: confirmField.inputItem
        }
    }
}
