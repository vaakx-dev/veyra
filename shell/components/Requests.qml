pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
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
        if (response) response.clear()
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
        if (response) response.clear()
        authenticating = false
        card.forceActiveFocus()
    }
    function submit() {
        if (!visible || locked || !ready || !authenticating || !response.text.length) return
        failed = false
        flow.submit(response.text)
        response.clear()
    }
    // Never carry a response or an approval gesture over to the next queued request.
    onFlowChanged: {
        failed = false
        later()
    }
    onLockedChanged: if (locked) later()
    onReadyChanged: if (ready && authenticating && open) response.forceActiveFocus()
    Connections {
        target: panel.flow
        function onAuthenticationFailed() {
            response.clear()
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

    component Label: Text {
        textFormat: Text.PlainText
        color: Theme.fg
        font.family: Theme.fontSans
        font.pixelSize: Theme.sizeSm
        wrapMode: Text.Wrap
        Layout.fillWidth: true
    }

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
                    spacing: 8
                    UiIcon {
                        name: panel.authenticating ? "system/lock" : "system/shield"
                        color: panel.authenticating ? Theme.fgMuted : Theme.warning
                    }
                    Label {
                        text: panel.authenticating ? "System authentication" : "Administrator request"
                        color: Theme.fgMuted
                    }
                    Controls.Button {
                        implicitWidth: 28
                        implicitHeight: 28
                        padding: 6
                        Accessible.name: "Later"
                        hoverEnabled: true
                        onClicked: panel.later()
                        contentItem: UiIcon { name: "actions/close"; color: Theme.fgMuted }
                        background: Rectangle {
                            radius: Theme.radiusControl
                            color: parent.hovered ? Theme.highlight : "transparent"
                            border.color: parent.visualFocus ? Theme.fgMuted : "transparent"
                        }
                    }
                }
                Label {
                    text: panel.execution ? "Run a command" : "Authorize system action"
                    font.pixelSize: Theme.sizeLg
                    font.weight: Font.DemiBold
                }
                Label {
                    text: panel.prompt
                    visible: text.length > 0
                    color: Theme.fg
                    font.pixelSize: Theme.sizeSm
                }
                Label {
                    visible: panel.shortened
                    text: "Polkit shortened this command. Check the full command in the requesting terminal before approving."
                    color: Theme.warning
                }
                RowLayout {
                    Label { text: "Authenticate as"; color: Theme.fgMuted }
                    Label {
                        horizontalAlignment: Text.AlignRight
                        text: panel.pending && panel.flow.selectedIdentity ? panel.flow.selectedIdentity.displayName : ""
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
                Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.hairline }
                Ui.Button {
                    visible: !panel.authenticating
                    variant: "ghost"
                    compact: true
                    text: panel.details ? "Hide action ID" : "Show action ID"
                    onClicked: panel.details = !panel.details
                }
                Label {
                    visible: panel.details
                    text: panel.pending ? panel.flow.actionId : ""
                    font.family: Theme.fontMono
                    font.pixelSize: Theme.sizeXs
                    color: Theme.fgMuted
                }
                Label {
                    visible: panel.authenticating && text.length > 0
                    text: !panel.pending ? "" : panel.failed ? "Authentication failed. Try again." : panel.flow.supplementaryMessage
                    color: panel.failed || (panel.pending && panel.flow.supplementaryIsError) ? Theme.danger : Theme.fgMuted
                }
                Controls.TextField {
                    id: response
                    visible: panel.authenticating && panel.ready
                    Layout.fillWidth: true
                    implicitHeight: 36
                    padding: 9
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.sizeSm
                    color: Theme.fg
                    placeholderTextColor: Theme.fgMuted
                    placeholderText: panel.ready ? panel.flow.inputPrompt : ""
                    Accessible.name: placeholderText
                    echoMode: TextInput.Password
                    passwordMaskDelay: 0
                    inputMethodHints: Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                    onAccepted: panel.submit()
                    onActiveFocusChanged: if (activeFocus) scroll.contentY = Math.max(0, scroll.contentHeight - scroll.height)
                    background: Rectangle {
                        color: "transparent"
                        radius: Theme.radiusControl
                        border.color: response.activeFocus ? Theme.fgMuted : Theme.border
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
                        enabled: panel.pending && (!panel.authenticating || (panel.ready && response.length > 0))
                        onClicked: {
                            if (panel.authenticating) return panel.submit()
                            panel.authenticating = true
                            if (panel.ready) response.forceActiveFocus()
                        }
                    }
                }
            }
        }
    }
}
