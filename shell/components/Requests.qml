pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "../config"
import "../ui" as Ui

PanelWindow {
    id: panel

    required property var flow
    required property bool locked

    readonly property bool pending: !!flow && !flow.isCompleted && !flow.isCancelled
    readonly property bool execution: pending && flow.actionId === "org.freedesktop.policykit.exec"
    readonly property string prompt: pending ? flow.message.replace(/[\u0000-\u001f\u007f\u202a-\u202e\u2066-\u2069]/g,
        c => "\\u" + c.charCodeAt(0).toString(16).padStart(4, "0")) : ""
    readonly property bool shortened: execution && (prompt.includes(" ... ") || prompt.includes("…"))
    readonly property bool ready: pending && flow.isResponseRequired

    property bool open: false
    property bool authenticating: false
    property bool details: false
    property bool failed: false

    function later() {
        response.setText("")
        authenticating = false
        details = false
        open = false
    }

    function toggle() {
        if (open || locked || !pending) later()
        else {
            scroll.contentY = 0
            open = true
            card.forceActiveFocus()
        }
    }

    function back() {
        if (!authenticating) return later()
        response.setText("")
        authenticating = false
        card.forceActiveFocus()
    }

    function submit() {
        if (!visible || locked || !ready || !authenticating || !response.text.length) return
        failed = false
        flow.submit(response.text)
        response.setText("")
    }

    onFlowChanged: {
        failed = false
        later()
    }
    onLockedChanged: if (locked) later()
    onReadyChanged: if (ready && authenticating && open) response.inputItem.forceActiveFocus()

    Connections {
        target: panel.flow
        function onAuthenticationFailed() {
            response.setText("")
            panel.failed = true
        }
        function onAuthenticationSucceeded() { panel.later() }
        function onAuthenticationRequestCancelled() { panel.later() }
    }

    visible: open && pending && !locked
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    MouseArea { anchors.fill: parent; onClicked: panel.later() }

    Rectangle {
        id: card
        width: Math.min(366, parent.width - 16)
        height: Math.min(parent.height - Config.barHeight - 16, content.implicitHeight + 28)
        x: parent.width - width - 8
        y: Config.barPosition === "bottom" ? parent.height - height - Config.barHeight - 8 : Config.barHeight + 8
        color: Theme.surface
        radius: Theme.radius
        Keys.onEscapePressed: panel.back()

        MouseArea { anchors.fill: parent }

        Flickable {
            id: scroll
            anchors.fill: parent
            anchors.margins: 14
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            contentWidth: width
            contentHeight: content.implicitHeight
            onContentHeightChanged: returnToBounds()

            ColumnLayout {
                id: content
                width: scroll.width
                spacing: 9

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    UiIcon {
                        name: panel.authenticating ? "system/lock" : "system/shield"
                        color: panel.authenticating ? Theme.fgMuted : Theme.warning
                    }

                    Ui.Label {
                        Layout.fillWidth: true
                        text: panel.authenticating ? "System authentication" : "Administrator request"
                        muted: true
                        wrapMode: Text.Wrap
                    }

                    Ui.CloseButton {
                        Accessible.name: "Later"
                        onClicked: panel.later()
                    }
                }

                Ui.Label {
                    Layout.fillWidth: true
                    text: panel.execution ? "Run a command" : "Authorize system action"
                    font.pixelSize: Theme.sizeLg
                    font.weight: Font.DemiBold
                    wrapMode: Text.Wrap
                }

                Ui.Label {
                    Layout.fillWidth: true
                    text: panel.prompt
                    visible: text.length > 0
                    wrapMode: Text.Wrap
                }

                Ui.Label {
                    Layout.fillWidth: true
                    visible: panel.shortened
                    text: "Polkit shortened this command. Check the full command in the requesting terminal before approving."
                    color: Theme.warning
                    wrapMode: Text.Wrap
                }

                RowLayout {
                    Layout.fillWidth: true

                    Ui.Label {
                        Layout.fillWidth: true
                        text: "Authenticate as"
                        muted: true
                        wrapMode: Text.Wrap
                    }

                    Ui.Label {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignRight
                        text: panel.pending && panel.flow.selectedIdentity ? panel.flow.selectedIdentity.displayName : ""
                        wrapMode: Text.Wrap
                    }

                    Ui.Button {
                        visible: panel.pending && panel.flow.identities.length > 1 && !panel.authenticating
                        variant: "ghost"
                        compact: true
                        text: "Change"
                        onClicked: {
                            const users = Array.from(panel.flow.identities)
                            panel.flow.selectedIdentity = users[(users.indexOf(panel.flow.selectedIdentity) + 1) % users.length]
                        }
                    }
                }

                Ui.Rule {}

                Ui.Button {
                    visible: !panel.authenticating
                    variant: "ghost"
                    compact: true
                    text: panel.details ? "Hide action ID" : "Show action ID"
                    onClicked: panel.details = !panel.details
                }

                Ui.Label {
                    Layout.fillWidth: true
                    visible: panel.details
                    text: panel.pending ? panel.flow.actionId : ""
                    mono: true
                    muted: true
                    font.pixelSize: Theme.sizeXs
                    wrapMode: Text.Wrap
                }

                Ui.Label {
                    Layout.fillWidth: true
                    visible: panel.authenticating && text.length > 0
                    text: !panel.pending ? "" : panel.failed ? "Authentication failed. Try again." : panel.flow.supplementaryMessage
                    color: panel.failed || (panel.pending && panel.flow.supplementaryIsError) ? Theme.danger : Theme.fgMuted
                    wrapMode: Text.Wrap
                }

                Ui.TextField {
                    id: response
                    visible: panel.authenticating && panel.ready
                    fieldHeight: 36
                    fontSize: Theme.sizeSm
                    idleBorderColor: Theme.border
                    placeholder: panel.ready ? panel.flow.inputPrompt : ""
                    echoMode: TextInput.Password
                    passwordMaskDelay: 0
                    inputMethodHints: Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                    onAccepted: panel.submit()
                }

                Connections {
                    target: response.inputItem
                    function onActiveFocusChanged() {
                        if (response.inputItem.activeFocus) scroll.contentY = Math.max(0, scroll.contentHeight - scroll.height)
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    Ui.Button {
                        variant: "ghost"
                        text: "Deny"
                        onClicked: if (panel.pending) panel.flow.cancelAuthenticationRequest()
                    }

                    Item { Layout.fillWidth: true }

                    Ui.Button {
                        variant: "ghost"
                        text: panel.authenticating ? "Back" : "Later"
                        onClicked: panel.back()
                    }

                    Ui.Button {
                        variant: "primary"
                        text: !panel.authenticating ? "Continue" : panel.execution ? "Approve once" : "Authenticate"
                        enabled: panel.pending && (!panel.authenticating || (panel.ready && response.text.length > 0))
                        onClicked: {
                            if (panel.authenticating) return panel.submit()
                            panel.authenticating = true
                            if (panel.ready) response.inputItem.forceActiveFocus()
                        }
                    }
                }
            }
        }
    }
}
