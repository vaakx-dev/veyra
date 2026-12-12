pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../config"
import "../ui" as Ui

PanelWindow {
    id: switcher

    signal spaceSelected(string name)

    property bool open: false
    property var spaces: []
    property string errorText: ""
    property string pendingDelete: ""
    property string pendingCreate: ""
    readonly property bool busy: actionProc.running
    readonly property string cli: Config.cliPath || "veyra"

    function toggle() {
        open = !open
        if (open) {
            errorText = ""
            refreshSpaces()
            createInput.inputItem.forceActiveFocus()
        }
    }

    function refreshSpaces() {
        if (!listProc.running && !busy) listProc.running = true
    }

    function runSpaceAction(action, name) {
        if (busy) return
        errorText = ""
        pendingDelete = ""
        pendingCreate = action === "create" ? name : ""
        const args = [cli, "space", action, name]
        if (action === "destroy") args.push("--force")
        actionProc.command = args
        actionProc.running = true
        createInput.inputItem.forceActiveFocus()
    }

    function createNewSpace() {
        const name = createInput.text.trim()
        if (name) runSpaceAction("create", name)
    }

    function attachToSpace(name) {
        Quickshell.execDetached([cli, "space", "attach", name])
        spaceSelected(name)
        open = false
    }

    onOpenChanged: if (!open) pendingDelete = ""

    visible: open
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    Timer {
        interval: 3000
        running: switcher.open
        repeat: true
        onTriggered: switcher.refreshSpaces()
    }

    Process {
        id: listProc
        command: [switcher.cli, "space", "list", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text)
                    if (!Array.isArray(parsed)) throw new Error("Invalid spaces list")
                    // Avoid rebuilding keyboard-focused rows on every poll.
                    if (JSON.stringify(parsed) !== JSON.stringify(switcher.spaces)) {
                        switcher.pendingDelete = ""
                        switcher.spaces = parsed
                    }
                    listError.visible = false
                } catch (e) {
                    listError.visible = true
                }
            }
        }
    }

    Process {
        id: actionProc
        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim()) switcher.errorText = text.trim()
            }
        }
        onExited: function(code, status) {
            if (code === 0 && switcher.pendingCreate && switcher.pendingCreate === createInput.text.trim())
                createInput.text = ""
            if (code !== 0 && !switcher.errorText) switcher.errorText = "The space could not be updated."
            switcher.pendingCreate = ""
            Qt.callLater(switcher.refreshSpaces)
        }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: switcher.open = false
    }

    Rectangle {
        id: panel
        readonly property int offset: Config.barHeight + 8
        readonly property int rowHeight: Math.max(48, Theme.fontSize + Theme.sizeSm + 18)
        anchors.right: parent.right
        anchors.rightMargin: 8
        anchors.top: Config.barPosition !== "bottom" ? parent.top : undefined
        anchors.topMargin: offset
        anchors.bottom: Config.barPosition === "bottom" ? parent.bottom : undefined
        anchors.bottomMargin: offset
        width: Math.min(412, parent.width - 16)
        height: Math.min(parent.height - offset - 8, content.implicitHeight + 24)
        radius: Theme.radius
        color: Theme.surface
        border.color: Theme.border
        border.width: Theme.borderWidth
        clip: true

        Keys.onEscapePressed: {
            if (switcher.pendingDelete) {
                switcher.pendingDelete = ""
                createInput.inputItem.forceActiveFocus()
            } else switcher.open = false
        }

        MouseArea { anchors.fill: parent }

        ColumnLayout {
            id: content
            anchors.fill: parent
            anchors.margins: 12
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 3
                Text {
                    Layout.fillWidth: true
                    text: "Agent spaces"
                    color: Theme.fg
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.sizeLg
                    font.weight: Theme.weightSemibold
                    elide: Text.ElideRight
                }
                Text {
                    text: switcher.busy ? "Updating…" : "Esc"
                    color: Theme.fgMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.sizeSm
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Ui.TextField {
                    id: createInput
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    placeholder: "New space name"
                    fillColor: "transparent"
                    onAccepted: switcher.createNewSpace()
                    onEdited: {
                        switcher.errorText = ""
                        switcher.pendingDelete = ""
                    }
                }
                Ui.Button {
                    variant: "primary"
                    text: "Create"
                    enabled: !switcher.busy && !!createInput.text.trim()
                    onClicked: switcher.createNewSpace()
                }
            }

            Text {
                id: listError
                Layout.fillWidth: true
                visible: false
                text: "Unable to load spaces. Retrying…"
                color: Theme.danger
                font.family: Theme.fontSans
                font.pixelSize: Theme.sizeSm
                wrapMode: Text.WordWrap
            }

            Text {
                visible: !!switcher.errorText
                Layout.fillWidth: true
                text: switcher.errorText
                textFormat: Text.PlainText
                color: Theme.danger
                font.family: Theme.fontSans
                font.pixelSize: Theme.sizeSm
                wrapMode: Text.Wrap
                maximumLineCount: 3
                elide: Text.ElideRight
            }

            Text {
                visible: !switcher.spaces.length && !listError.visible
                Layout.fillWidth: true
                Layout.leftMargin: 3
                text: listProc.running ? "Loading spaces…" : "No spaces yet"
                color: Theme.fgMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.sizeSm
            }

            ListView {
                id: rows
                visible: count > 0
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredHeight: Math.max(0, Math.min(count, 8) * (panel.rowHeight + spacing) - spacing)
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                spacing: Math.max(3, Theme.itemGap)
                model: switcher.spaces
                delegate: Rectangle {
                    id: row
                    required property var modelData
                    readonly property string name: modelData.name
                    readonly property bool running: modelData.status === "running"
                    readonly property bool confirming: switcher.pendingDelete === name
                    width: rows.width
                    height: panel.rowHeight
                    radius: Theme.radiusControl
                    color: confirming ? Theme.selection : hover.hovered ? Theme.highlight : "transparent"
                    Behavior on color { ColorAnimation { duration: Theme.motionMs } }
                    HoverHandler { id: hover }
                    MouseArea {
                        anchors.fill: parent
                        enabled: row.running && !row.confirming && !switcher.busy
                        cursorShape: Qt.PointingHandCursor
                        onClicked: switcher.attachToSpace(row.name)
                    }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 6
                        anchors.rightMargin: 3
                        spacing: 4

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 2
                            Text {
                                Layout.fillWidth: true
                                text: row.name
                                textFormat: Text.PlainText
                                color: Theme.fg
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.fontSize
                                font.weight: Theme.weightMedium
                                elide: Text.ElideMiddle
                            }
                            Text {
                                Layout.fillWidth: true
                                text: row.confirming ? "Delete this space?" : (row.running ? "Running" : "Stopped")
                                    + (row.modelData.width && row.modelData.height && row.width > 320
                                       ? "  ·  " + row.modelData.width + " × " + row.modelData.height : "")
                                color: row.confirming ? Theme.danger : Theme.fgMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.sizeSm
                                elide: Text.ElideRight
                            }
                        }

                        Ui.Button {
                            visible: row.running && !row.confirming
                            enabled: !switcher.busy
                            text: "Attach"
                            compact: true
                            onClicked: switcher.attachToSpace(row.name)
                        }
                        Ui.Button {
                            enabled: !switcher.busy
                            text: row.confirming ? "Cancel" : row.running ? "Stop" : "Start"
                            compact: true
                            variant: row.running || row.confirming ? "ghost" : "secondary"
                            onClicked: {
                                if (row.confirming) switcher.pendingDelete = ""
                                else switcher.runSpaceAction(row.running ? "stop" : "start", row.name)
                            }
                        }
                        Rectangle {
                            id: removeButton
                            enabled: !switcher.busy
                            activeFocusOnTab: enabled
                            implicitWidth: row.confirming ? removeText.implicitWidth + 18 : 28
                            implicitHeight: 28
                            color: removeArea.containsMouse ? Theme.highlight : "transparent"
                            radius: Theme.radiusControl
                            border.color: activeFocus ? Theme.borderFocus : "transparent"
                            border.width: 1
                            Accessible.role: Accessible.Button
                            Accessible.name: (row.confirming ? "Confirm deletion of " : "Delete ") + row.name
                            Accessible.onPressAction: requestDelete()
                            function requestDelete() {
                                if (row.confirming) switcher.runSpaceAction("destroy", row.name)
                                else switcher.pendingDelete = row.name
                            }
                            Keys.onReturnPressed: event => { if (!event.isAutoRepeat) requestDelete() }
                            Keys.onEnterPressed: event => { if (!event.isAutoRepeat) requestDelete() }
                            Keys.onSpacePressed: event => { if (!event.isAutoRepeat) requestDelete() }
                            Text {
                                id: removeText
                                visible: row.confirming
                                anchors.centerIn: parent
                                text: "Delete"
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.sizeSm
                                color: Theme.danger
                            }
                            UiIcon {
                                visible: !row.confirming
                                anchors.centerIn: parent
                                name: "actions/trash"
                                color: removeArea.containsMouse ? Theme.danger : Theme.fgMuted
                            }
                            MouseArea {
                                id: removeArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: removeButton.requestDelete()
                            }
                        }
                    }
                }
            }
        }
    }
}
