import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "../config"

PanelWindow {
    id: launcher

    property bool open: false
    property string query: ""
    property int selectedIndex: 0
    property var results: []

    function toggle() {
        open = !open
        if (open) {
            query = ""
            selectedIndex = 0
            refreshResults()
            searchInput.forceActiveFocus()
        }
    }

    function close() {
        open = false
    }

    function scoreEntry(entry, q) {
        const name = (entry.name || "").toLowerCase()
        const generic = (entry.genericName || "").toLowerCase()
        const comment = (entry.comment || "").toLowerCase()
        const keywords = Array.isArray(entry.keywords)
            ? entry.keywords.join(" ").toLowerCase()
            : ""

        if (!q) return 1
        if (name === q) return 100
        if (name.indexOf(q) === 0) return 80
        if (name.indexOf(q) !== -1) return 60
        if (generic.indexOf(q) !== -1) return 40
        if (keywords.indexOf(q) !== -1) return 30
        if (comment.indexOf(q) !== -1) return 20
        return 0
    }

    function refreshResults() {
        const raw = DesktopEntries.applications ? DesktopEntries.applications.values : []
        const q = query.trim().toLowerCase()
        const scored = []

        for (let i = 0; i < raw.length; i++) {
            const entry = raw[i]
            if (!entry || entry.noDisplay) continue
            const s = scoreEntry(entry, q)
            if (s > 0) {
                scored.push({ entry: entry, score: s, name: (entry.name || "").toLowerCase() })
            }
        }

        scored.sort(function(a, b) {
            if (a.score !== b.score) return b.score - a.score
            if (a.name < b.name) return -1
            if (a.name > b.name) return 1
            return 0
        })

        const out = []
        for (let i = 0; i < scored.length; i++) {
            out.push(scored[i].entry)
        }
        results = out

        if (results.length === 0) {
            selectedIndex = 0
        } else if (selectedIndex >= results.length) {
            selectedIndex = 0
        } else if (selectedIndex < 0) {
            selectedIndex = 0
        }
    }

    function moveSelection(delta) {
        if (results.length === 0) return
        let next = (selectedIndex + delta) % results.length
        if (next < 0) next += results.length
        selectedIndex = next
        resultsView.positionViewAtIndex(selectedIndex, ListView.Contain)
    }

    function launchEntry(entry) {
        if (!entry) return
        entry.execute()
        close()
    }

    function launchSelected() {
        if (results.length > 0 && selectedIndex >= 0 && selectedIndex < results.length) {
            launchEntry(results[selectedIndex])
            return
        }
        const cmd = query.trim()
        if (cmd.length > 0) {
            Quickshell.execDetached(["sh", "-c", cmd])
            close()
        }
    }

    onQueryChanged: {
        selectedIndex = 0
        refreshResults()
    }

    Connections {
        target: DesktopEntries.applications
        function onValuesChanged() {
            if (launcher.open) launcher.refreshResults()
        }
    }

    visible: open
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    WlrLayerShell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    MouseArea {
        anchors.fill: parent
        onClicked: launcher.close()
    }

    Rectangle {
        id: modal
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: 88
        width: Config.launcherWidth
        implicitHeight: contentCol.implicitHeight + Theme.paddingMd * 2
        radius: Theme.radiusLg
        color: Theme.surface
        border.color: Theme.borderFocus
        border.width: Theme.borderWidth
        opacity: launcher.open ? 1 : 0
        scale: launcher.open ? 1.0 : 0.98

        Behavior on opacity { NumberAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

        MouseArea {
            anchors.fill: parent
        }

        ColumnLayout {
            id: contentCol
            anchors.fill: parent
            anchors.margins: Theme.paddingMd
            spacing: Theme.gap

            Rectangle {
                Layout.fillWidth: true
                height: 38
                radius: Theme.radiusSm
                color: Theme.surfaceElevated
                border.color: searchInput.activeFocus ? Theme.borderFocus : Theme.border
                border.width: Theme.borderWidth

                Behavior on border.color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: Theme.paddingMd
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Search applications or run a command..."
                    color: Theme.fgSubtle
                    font.family: Theme.uiFamily
                    font.pixelSize: Theme.sizeMd
                    visible: searchInput.text.length === 0
                }

                TextInput {
                    id: searchInput
                    anchors.fill: parent
                    anchors.leftMargin: Theme.paddingMd
                    anchors.rightMargin: Theme.paddingMd
                    verticalAlignment: TextInput.AlignVCenter
                    color: Theme.fg
                    selectionColor: Theme.accent
                    selectedTextColor: Theme.accentFg
                    font.family: Theme.uiFamily
                    font.pixelSize: Theme.sizeMd
                    text: launcher.query
                    onTextChanged: launcher.query = text
                    onAccepted: launcher.launchSelected()

                    Keys.onEscapePressed: launcher.close()
                    Keys.onDownPressed: launcher.moveSelection(1)
                    Keys.onUpPressed: launcher.moveSelection(-1)
                    Keys.onTabPressed: function(event) {
                        launcher.moveSelection(1)
                        event.accepted = true
                    }
                    Keys.onBacktabPressed: function(event) {
                        launcher.moveSelection(-1)
                        event.accepted = true
                    }
                }
            }

            ListView {
                id: resultsView
                Layout.fillWidth: true
                readonly property int rowHeight: 40
                readonly property int visibleRows: Math.min(launcher.results.length, Config.launcherMaxResults)
                Layout.preferredHeight: visibleRows > 0 ? (visibleRows * rowHeight + Math.max(0, visibleRows - 1) * spacing) : 0
                visible: launcher.results.length > 0
                clip: true
                spacing: 4
                model: launcher.results
                currentIndex: launcher.selectedIndex
                boundsBehavior: Flickable.StopAtBounds

                delegate: Rectangle {
                    required property var modelData
                    required property int index

                    readonly property bool isSelected: index === launcher.selectedIndex
                    readonly property string subtitle: modelData.comment || modelData.genericName || ""

                    width: resultsView.width
                    height: resultsView.rowHeight
                    radius: Theme.radiusSm
                    color: isSelected
                        ? Theme.surfaceHover
                        : (rowArea.containsMouse ? Theme.surfaceElevated : "transparent")
                    border.color: isSelected ? Theme.borderFocus : "transparent"
                    border.width: Theme.borderWidth

                    Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.paddingMd
                        anchors.rightMargin: Theme.paddingMd
                        spacing: Theme.gap

                        Text {
                            text: modelData.name || "Unnamed"
                            color: Theme.fg
                            font.family: Theme.uiFamily
                            font.pixelSize: Theme.sizeMd
                            font.weight: isSelected ? Font.Medium : Font.Normal
                            elide: Text.ElideRight
                        }

                        Item { Layout.fillWidth: true }

                        Text {
                            visible: Config.launcherShowDescriptions && subtitle.length > 0
                            text: subtitle
                            color: Theme.fgMuted
                            font.family: Theme.uiFamily
                            font.pixelSize: Theme.sizeXs
                            elide: Text.ElideRight
                            Layout.maximumWidth: 260
                        }
                    }

                    MouseArea {
                        id: rowArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: launcher.selectedIndex = index
                        onClicked: launcher.launchEntry(modelData)
                    }
                }
            }

            Rectangle {
                visible: launcher.results.length === 0
                Layout.fillWidth: true
                height: 36
                radius: Theme.radiusSm
                color: Theme.surfaceElevated
                border.color: Theme.border
                border.width: Theme.borderWidth

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.leftMargin: Theme.paddingMd
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.paddingMd
                    elide: Text.ElideRight
                    text: launcher.query.trim().length > 0
                        ? ("Press Enter to run: " + launcher.query.trim())
                        : "No applications found"
                    color: Theme.fgMuted
                    font.family: Theme.monoFamily
                    font.pixelSize: Theme.sizeXs
                }
            }

            RowLayout {
                Layout.fillWidth: true

                Text {
                    text: launcher.results.length + " apps"
                    color: Theme.fgSubtle
                    font.family: Theme.monoFamily
                    font.pixelSize: Theme.sizeXs
                }

                Item { Layout.fillWidth: true }

                Text {
                    text: "↑↓ navigate · Enter launch · Esc close"
                    color: Theme.fgSubtle
                    font.family: Theme.monoFamily
                    font.pixelSize: Theme.sizeXs
                }
            }
        }
    }
}
