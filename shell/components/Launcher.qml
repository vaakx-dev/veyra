import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "../config"

PanelWindow {
    id: launcher

    property bool open: false
    property string query: ""
    property var entries: [
        { name: "Foot", exec: ["foot"], desc: "Terminal" },
        { name: "Micro", exec: ["foot", "-e", "micro"], desc: "Built-in text editor" },
        { name: "Veyra Apps", exec: ["foot", "-e", "veyra", "apps", "list"], desc: "Opt-in app catalog" },
        { name: "Veyra Doctor", exec: ["foot", "-e", "veyra", "doctor"], desc: "System health check" }
    ]

    function toggle() {
        open = !open
        if (open) {
            query = ""
            searchInput.forceActiveFocus()
        }
    }

    function filteredEntries() {
        const q = query.trim().toLowerCase()
        const out = []
        for (let i = 0; i < entries.length && out.length < Config.launcherMaxResults; i++) {
            const item = entries[i]
            if (!q || item.name.toLowerCase().indexOf(q) !== -1 || item.desc.toLowerCase().indexOf(q) !== -1) {
                out.push(item)
            }
        }
        return out
    }

    function launchFirst() {
        const matches = filteredEntries()
        if (matches.length > 0) {
            Quickshell.execDetached(matches[0].exec)
            open = false
        } else if (query.trim().length > 0) {
            Quickshell.execDetached(["sh", "-c", query.trim()])
            open = false
        }
    }

    visible: open
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    WlrLayerShell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    MouseArea {
        anchors.fill: parent
        onClicked: launcher.open = false
    }

    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: 96
        width: Config.launcherWidth
        implicitHeight: contentCol.implicitHeight + Theme.paddingMd * 2
        radius: Theme.radiusLg
        color: Theme.surface
        border.color: Theme.borderFocus
        border.width: Theme.borderWidth

        ColumnLayout {
            id: contentCol
            anchors.fill: parent
            anchors.margins: Theme.paddingMd
            spacing: Theme.gap

            Rectangle {
                Layout.fillWidth: true
                height: 36
                radius: Theme.radiusSm
                color: Theme.surfaceElevated
                border.color: Theme.border
                border.width: Theme.borderWidth

                TextInput {
                    id: searchInput
                    anchors.fill: parent
                    anchors.margins: Theme.paddingSm
                    verticalAlignment: TextInput.AlignVCenter
                    color: Theme.fg
                    font.family: Theme.uiFamily
                    font.pixelSize: Theme.sizeMd
                    text: launcher.query
                    onTextChanged: launcher.query = text
                    onAccepted: launcher.launchFirst()
                    Keys.onEscapePressed: launcher.open = false
                }
            }

            Repeater {
                model: launcher.filteredEntries()

                Rectangle {
                    Layout.fillWidth: true
                    height: 34
                    radius: Theme.radiusSm
                    color: rowArea.containsMouse ? Theme.surfaceHover : "transparent"

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.paddingSm
                        anchors.rightMargin: Theme.paddingSm

                        Text {
                            text: modelData.name
                            color: Theme.fg
                            font.family: Theme.uiFamily
                            font.pixelSize: Theme.sizeMd
                        }

                        Item { Layout.fillWidth: true }

                        Text {
                            text: modelData.desc
                            color: Theme.fgMuted
                            font.family: Theme.uiFamily
                            font.pixelSize: Theme.sizeXs
                        }
                    }

                    MouseArea {
                        id: rowArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: {
                            Quickshell.execDetached(modelData.exec)
                            launcher.open = false
                        }
                    }
                }
            }
        }
    }
}
