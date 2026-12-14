pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "../config"
import "../ui" as Ui
import "./spaces" as Spaces

PanelWindow {
    id: switcher

    signal spaceSelected(string name)

    property bool open: false
    property alias spaces: service.spaces
    property alias errorText: service.errorText
    property string pendingDelete: ""
    property alias pendingCreate: service.pendingCreate
    readonly property bool busy: service.busy
    readonly property string cli: service.cli

    function toggle() {
        open = !open
        if (open) {
            errorText = ""
            refreshSpaces()
            createInput.inputItem.forceActiveFocus()
        }
    }

    function refreshSpaces() {
        service.refresh()
    }

    function runSpaceAction(action, name) {
        if (busy) return
        pendingDelete = ""
        service.runAction(action, name)
        createInput.inputItem.forceActiveFocus()
    }

    function createNewSpace() {
        const name = createInput.text.trim()
        if (name) runSpaceAction("create", name)
    }

    function attachToSpace(name) {
        service.attach(name)
        spaceSelected(name)
        open = false
    }

    onOpenChanged: if (!open) pendingDelete = ""

    visible: open
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    Spaces.SpaceService {
        id: service
        active: switcher.open
        onListChanged: switcher.pendingDelete = ""
        onSpaceCreated: name => {
            if (name === createInput.text.trim()) createInput.text = ""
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

                Ui.Label {
                    Layout.fillWidth: true
                    text: "Agent spaces"
                    font.pixelSize: Theme.sizeLg
                    font.weight: Theme.weightSemibold
                    elide: Text.ElideRight
                }

                Ui.Label {
                    text: switcher.busy ? "Updating…" : "Esc"
                    muted: true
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

            Ui.Label {
                Layout.fillWidth: true
                visible: service.listError
                text: "Unable to load spaces. Retrying…"
                color: Theme.danger
                wrapMode: Text.WordWrap
            }

            Ui.Label {
                visible: !!switcher.errorText
                Layout.fillWidth: true
                text: switcher.errorText
                color: Theme.danger
                wrapMode: Text.Wrap
                maximumLineCount: 3
                elide: Text.ElideRight
            }

            Ui.Label {
                visible: !switcher.spaces.length && !service.listError
                Layout.fillWidth: true
                Layout.leftMargin: 3
                text: service.loading ? "Loading spaces…" : "No spaces yet"
                muted: true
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

                delegate: Spaces.SpaceRow {
                    required property var modelData
                    width: rows.width
                    height: panel.rowHeight
                    space: modelData
                    busy: switcher.busy
                    confirming: switcher.pendingDelete === modelData.name
                    onAttachRequested: name => switcher.attachToSpace(name)
                    onActionRequested: (action, name) => switcher.runSpaceAction(action, name)
                    onDeleteRequested: name => { switcher.pendingDelete = name }
                    onDeleteCancelled: switcher.pendingDelete = ""
                }
            }
        }
    }
}
