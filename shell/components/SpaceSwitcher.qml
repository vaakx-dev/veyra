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
            errorText = "Enter a space name"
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
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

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
        anchors.right: parent.right
        anchors.rightMargin: 8
        anchors.top: Config.barPosition !== "bottom" ? parent.top : undefined
        anchors.topMargin: Config.barPosition !== "bottom" ? (Config.barHeight + 8) : 0
        anchors.bottom: Config.barPosition === "bottom" ? parent.bottom : undefined
        anchors.bottomMargin: Config.barPosition === "bottom" ? (Config.barHeight + 8) : 0
        width: 280
        implicitHeight: col.implicitHeight + Theme.panelPadding * 2
        radius: Theme.radius
        color: Theme.surface
        border.color: Theme.border
        border.width: Theme.borderWidth

        Keys.onEscapePressed: switcher.open = false

        MouseArea {
            anchors.fill: parent
        }

        ColumnLayout {
            id: col
            anchors.fill: parent
            anchors.margins: Theme.panelPadding
            spacing: Theme.itemGap

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.panelPadding

                Rectangle {
                    Layout.fillWidth: true
                    height: Theme.rowHeight
                    radius: Theme.radiusControl
                    color: Theme.surfaceAlt

                    TextInput {
                        id: createInput
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        verticalAlignment: Text.AlignVCenter
                        color: Theme.fg
                        selectionColor: Theme.accent
                        selectedTextColor: Theme.onAccent
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.sizeSm
                        text: switcher.newSpaceName
                        onTextChanged: switcher.newSpaceName = text
                        Keys.onReturnPressed: switcher.createNewSpace()
                        Keys.onEnterPressed: switcher.createNewSpace()
                        Keys.onEscapePressed: switcher.open = false

                        Text {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            text: "New space..."
                            color: Theme.fgMuted
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.sizeSm
                            visible: createInput.text.length === 0
                        }
                    }
                }

                Rectangle {
                    width: Theme.rowHeight
                    height: Theme.rowHeight
                    radius: Theme.radiusControl
                    color: createBtnArea.containsMouse ? Theme.fg : Theme.surfaceAlt

                    Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                    Text {
                        anchors.centerIn: parent
                        text: "+"
                        color: createBtnArea.containsMouse ? Theme.onAccent : Theme.fg
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.fontSize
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
                Layout.leftMargin: 6
                Layout.rightMargin: 6
                text: switcher.errorText
                color: Theme.danger
                font.family: Theme.fontMono
                font.pixelSize: Theme.sizeXs
                wrapMode: Text.WordWrap
            }

            Rectangle {
                visible: switcher.spaces.length === 0
                Layout.fillWidth: true
                height: Theme.rowHeight
                radius: Theme.radiusControl
                color: "transparent"

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.leftMargin: 8
                    text: "No spaces"
                    color: Theme.fgMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.sizeSm
                }
            }

            Repeater {
                model: switcher.spaces

                Rectangle {
                    required property var modelData
                    readonly property bool isRunning: modelData.status === "running"

                    Layout.fillWidth: true
                    height: Theme.rowHeight
                    radius: Theme.radiusControl
                    color: rowHover.containsMouse ? Theme.surfaceAlt : "transparent"

                    Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                    MouseArea {
                        id: rowHover
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: {
                            if (isRunning) {
                                switcher.attachToSpace(modelData.name)
                            }
                        }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 4
                        spacing: 6

                        Rectangle {
                            width: 5
                            height: 5
                            radius: 1
                            color: isRunning ? Theme.fg : Theme.fgMuted
                            opacity: isRunning ? 1.0 : 0.4
                        }

                        Text {
                            Layout.fillWidth: true
                            text: modelData.name || ""
                            color: isRunning ? Theme.fg : Theme.fgMuted
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.sizeSm
                            font.weight: isRunning ? Font.Medium : Font.Normal
                            elide: Text.ElideRight
                        }

                        Rectangle {
                            visible: isRunning
                            implicitWidth: attachLabel.implicitWidth + 10
                            height: 20
                            radius: Theme.radiusInner
                            color: attachArea.containsMouse ? Theme.fg : Theme.canvas

                            Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                            Text {
                                id: attachLabel
                                anchors.centerIn: parent
                                text: "Attach"
                                color: attachArea.containsMouse ? Theme.onAccent : Theme.fg
                                font.family: Theme.fontSans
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
                            implicitWidth: toggleLabel.implicitWidth + 10
                            height: 20
                            radius: Theme.radiusInner
                            color: toggleArea.containsMouse ? Theme.canvas : "transparent"

                            Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                            Text {
                                id: toggleLabel
                                anchors.centerIn: parent
                                text: isRunning ? "Stop" : "Start"
                                color: toggleArea.containsMouse ? Theme.fg : Theme.fgMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.sizeXs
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
                            width: 20
                            height: 20
                            radius: Theme.radiusInner
                            color: destroyArea.containsMouse ? Theme.canvas : "transparent"

                            Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                            Text {
                                anchors.centerIn: parent
                                text: "×"
                                color: destroyArea.containsMouse ? Theme.danger : Theme.fgMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.sizeSm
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
