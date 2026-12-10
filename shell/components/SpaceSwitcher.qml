import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../config"

PanelWindow {
    id: switcher

    signal spaceSelected(string name)

    property bool open: false
    property var spaces: []
    property string newSpaceName: ""
    property string errorText: ""
    property bool busy: false

    function toggle() {
        open = !open
        if (open) {
            errorText = ""
            refreshSpaces()
            createInput.forceActiveFocus()
        }
    }

    function refreshSpaces() {
        if (!listProc.running) {
            listProc.running = true
        }
    }

    function runSpaceAction(cmd) {
        if (actionProc.running) return
        errorText = ""
        busy = true
        actionProc.command = cmd
        actionProc.running = true
    }

    function createNewSpace() {
        const trimmed = newSpaceName.trim()
        if (trimmed.length === 0) {
            errorText = "Enter a space name."
            return
        }
        newSpaceName = ""
        runSpaceAction(["veyra", "space", "create", trimmed])
    }

    function attachToSpace(name) {
        Quickshell.execDetached(["veyra", "space", "attach", name])
        switcher.spaceSelected(name)
        switcher.open = false
    }

    visible: open
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    WlrLayerShell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    Timer {
        interval: 3000
        running: switcher.open
        repeat: true
        onTriggered: switcher.refreshSpaces()
    }

    Process {
        id: listProc
        command: ["veyra", "space", "list", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text)
                    if (Array.isArray(parsed)) {
                        switcher.spaces = parsed
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: actionProc
        stderr: StdioCollector {
            onStreamFinished: {
                const msg = (text || "").trim()
                if (msg.length > 0) {
                    switcher.errorText = msg
                }
            }
        }
        onExited: function(code, status) {
            switcher.busy = false
            switcher.refreshSpaces()
        }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: switcher.open = false
    }

    Rectangle {
        anchors.centerIn: parent
        width: 560
        implicitHeight: col.implicitHeight + Theme.paddingLg * 2
        radius: Theme.radiusLg
        color: Theme.surface
        border.color: Theme.borderFocus
        border.width: Theme.borderWidth

        Keys.onEscapePressed: switcher.open = false

        ColumnLayout {
            id: col
            anchors.fill: parent
            anchors.margins: Theme.paddingLg
            spacing: Theme.gap

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.gap

                Text {
                    text: "Agent Spaces"
                    color: Theme.fg
                    font.family: Theme.uiFamily
                    font.pixelSize: Theme.sizeLg
                    font.weight: Font.DemiBold
                }

                Item { Layout.fillWidth: true }

                Text {
                    text: switcher.spaces.length + " total"
                    color: Theme.fgMuted
                    font.family: Theme.monoFamily
                    font.pixelSize: Theme.sizeXs
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.gap

                Rectangle {
                    Layout.fillWidth: true
                    height: 34
                    radius: Theme.radiusSm
                    color: Theme.surfaceElevated
                    border.color: createInput.activeFocus ? Theme.borderFocus : Theme.border
                    border.width: Theme.borderWidth

                    TextInput {
                        id: createInput
                        anchors.fill: parent
                        anchors.leftMargin: Theme.paddingMd
                        anchors.rightMargin: Theme.paddingMd
                        verticalAlignment: Text.AlignVCenter
                        color: Theme.fg
                        selectionColor: Theme.accent
                        selectedTextColor: Theme.accentFg
                        font.family: Theme.monoFamily
                        font.pixelSize: Theme.sizeSm
                        text: switcher.newSpaceName
                        onTextChanged: switcher.newSpaceName = text
                        Keys.onReturnPressed: switcher.createNewSpace()
                        Keys.onEnterPressed: switcher.createNewSpace()
                        Keys.onEscapePressed: switcher.open = false

                        Text {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            text: "new-space-name"
                            color: Theme.fgSubtle
                            font.family: Theme.monoFamily
                            font.pixelSize: Theme.sizeSm
                            visible: createInput.text.length === 0
                        }
                    }
                }

                Rectangle {
                    implicitWidth: createLabel.implicitWidth + Theme.paddingLg * 2
                    height: 34
                    radius: Theme.radiusSm
                    color: createBtnArea.containsMouse ? Theme.accent : Theme.surfaceElevated
                    border.color: Theme.borderFocus
                    border.width: Theme.borderWidth

                    Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                    Text {
                        id: createLabel
                        anchors.centerIn: parent
                        text: "Create"
                        color: createBtnArea.containsMouse ? Theme.accentFg : Theme.fg
                        font.family: Theme.uiFamily
                        font.pixelSize: Theme.sizeSm
                        font.weight: Font.Medium
                    }

                    MouseArea {
                        id: createBtnArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        enabled: !switcher.busy
                        onClicked: switcher.createNewSpace()
                    }
                }
            }

            Text {
                visible: switcher.errorText.length > 0
                Layout.fillWidth: true
                text: switcher.errorText
                color: Theme.danger
                font.family: Theme.monoFamily
                font.pixelSize: Theme.sizeXs
                wrapMode: Text.WordWrap
            }

            Rectangle {
                visible: switcher.spaces.length === 0
                Layout.fillWidth: true
                height: 44
                radius: Theme.radiusSm
                color: Theme.surfaceElevated
                border.color: Theme.border
                border.width: Theme.borderWidth

                Text {
                    anchors.centerIn: parent
                    text: "No spaces yet. Create one above."
                    color: Theme.fgMuted
                    font.family: Theme.uiFamily
                    font.pixelSize: Theme.sizeSm
                }
            }

            Repeater {
                model: switcher.spaces

                Rectangle {
                    readonly property bool isRunning: modelData.status === "running"
                    readonly property string resolutionText: (modelData.width || 1920) + "x" + (modelData.height || 1080)

                    Layout.fillWidth: true
                    height: 54
                    radius: Theme.radiusSm
                    color: Theme.surfaceElevated
                    border.color: Theme.border
                    border.width: Theme.borderWidth

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.paddingMd
                        anchors.rightMargin: Theme.paddingMd
                        spacing: Theme.gap

                        Rectangle {
                            width: 8
                            height: 8
                            radius: 4
                            color: isRunning ? Theme.success : Theme.fgSubtle
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            RowLayout {
                                spacing: Theme.gap

                                Text {
                                    text: modelData.name || ""
                                    color: Theme.fg
                                    font.family: Theme.monoFamily
                                    font.pixelSize: Theme.sizeSm
                                    font.weight: Font.DemiBold
                                }

                                Text {
                                    text: isRunning ? "running" : "stopped"
                                    color: isRunning ? Theme.success : Theme.fgMuted
                                    font.family: Theme.monoFamily
                                    font.pixelSize: Theme.sizeXs
                                }
                            }

                            RowLayout {
                                spacing: Theme.gap

                                Text {
                                    text: modelData.wayland_display || ""
                                    color: Theme.fgMuted
                                    font.family: Theme.monoFamily
                                    font.pixelSize: Theme.sizeXs
                                }

                                Text {
                                    text: resolutionText
                                    color: Theme.fgSubtle
                                    font.family: Theme.monoFamily
                                    font.pixelSize: Theme.sizeXs
                                }
                            }
                        }

                        Rectangle {
                            implicitWidth: toggleLabel.implicitWidth + Theme.paddingMd * 2
                            height: 26
                            radius: Theme.radiusSm
                            color: toggleArea.containsMouse ? Theme.surfaceHover : Theme.surface
                            border.color: Theme.border
                            border.width: Theme.borderWidth

                            Text {
                                id: toggleLabel
                                anchors.centerIn: parent
                                text: isRunning ? "Stop" : "Start"
                                color: Theme.fg
                                font.family: Theme.uiFamily
                                font.pixelSize: Theme.sizeXs
                                font.weight: Font.Medium
                            }

                            MouseArea {
                                id: toggleArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                enabled: !switcher.busy
                                onClicked: switcher.runSpaceAction([
                                    "veyra",
                                    "space",
                                    isRunning ? "stop" : "start",
                                    modelData.name
                                ])
                            }
                        }

                        Rectangle {
                            visible: isRunning
                            implicitWidth: attachLabel.implicitWidth + Theme.paddingMd * 2
                            height: 26
                            radius: Theme.radiusSm
                            color: attachArea.containsMouse ? Theme.accent : Theme.surface
                            border.color: Theme.borderFocus
                            border.width: Theme.borderWidth

                            Text {
                                id: attachLabel
                                anchors.centerIn: parent
                                text: "Attach"
                                color: attachArea.containsMouse ? Theme.accentFg : Theme.fg
                                font.family: Theme.uiFamily
                                font.pixelSize: Theme.sizeXs
                                font.weight: Font.Medium
                            }

                            MouseArea {
                                id: attachArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: switcher.attachToSpace(modelData.name)
                            }
                        }

                        Rectangle {
                            implicitWidth: destroyLabel.implicitWidth + Theme.paddingMd * 2
                            height: 26
                            radius: Theme.radiusSm
                            color: destroyArea.containsMouse ? Theme.danger : Theme.surface
                            border.color: Theme.border
                            border.width: Theme.borderWidth

                            Text {
                                id: destroyLabel
                                anchors.centerIn: parent
                                text: "Destroy"
                                color: destroyArea.containsMouse ? Theme.accentFg : Theme.danger
                                font.family: Theme.uiFamily
                                font.pixelSize: Theme.sizeXs
                                font.weight: Font.Medium
                            }

                            MouseArea {
                                id: destroyArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                enabled: !switcher.busy
                                onClicked: switcher.runSpaceAction([
                                    "veyra",
                                    "space",
                                    "destroy",
                                    modelData.name,
                                    "--force"
                                ])
                            }
                        }
                    }
                }
            }
        }
    }
}
