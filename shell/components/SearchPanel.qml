pragma ComponentBehavior: Bound

import QtQuick
import "../config"
import "../ui" as Ui
import "./overlays" as Overlays

Rectangle {
    id: panel

    required property var entries
    required property string placeholder
    required property string emptyText
    property int maxRows: 10
    property int preferredWidth: 600
    property bool showCount: false
    readonly property bool stackedKeys: showCount && width < Theme.sizeSm * 44
    property bool emptyAction: false
    property string icon: "actions/search"
    property alias query: search.text
    property int selection: 0
    property int confirming: -1
    signal activate(var entry)
    signal dismiss()

    readonly property int inset: Math.max(8, Theme.panelPadding)
    readonly property int rowGap: Math.max(3, Theme.itemGap)
    readonly property int fieldHeight: Math.max(38, Theme.fontSize + 22)
    readonly property int rowHeight: Math.max(34, Theme.rowHeight, Theme.fontSize + 16) + (stackedKeys ? Theme.sizeSm + 5 : 0)
    readonly property int visibleSpace: Math.max(0, parent.height - y - 12)
    readonly property int availableRows: Math.floor((visibleSpace - 2 * inset - fieldHeight - 6 + rowGap) / (rowHeight + rowGap))
    readonly property int shown: Math.max(1, Math.min(entries.length, maxRows, availableRows))

    anchors.horizontalCenter: parent.horizontalCenter
    y: Math.min(80, Math.round(parent.height * 0.10))
    width: Math.max(0, Math.min(preferredWidth, parent.width - 24))
    height: Math.min(visibleSpace, 2 * inset + fieldHeight + 6 + shown * rowHeight + (shown - 1) * rowGap)
    radius: Theme.radius
    color: Theme.surface
    border.color: Theme.border
    border.width: Theme.borderWidth
    clip: true

    function start() {
        search.clearAndFocus()
        resetSelection()
        if (Theme.motionMs > 0) reveal.restart()
    }

    function resetSelection() {
        confirming = -1
        selection = 0
        list.positionViewAtBeginning()
    }

    function move(delta) {
        if (!entries.length) return
        confirming = -1
        selection = ((selection + delta) % entries.length + entries.length) % entries.length
        list.positionViewAtIndex(selection, ListView.Contain)
    }

    function choose(index) {
        const entry = entries[index]
        if (!entry && !emptyAction) return
        selection = index
        if (entry && entry.confirm && confirming !== index) {
            confirming = index
            return
        }
        confirming = -1
        activate(entry)
    }

    onEntriesChanged: resetSelection()

    NumberAnimation {
        id: reveal
        target: panel
        property: "opacity"
        from: 0.45
        to: 1
        duration: Theme.motionMs
        easing.type: Easing.OutCubic
    }

    MouseArea { anchors.fill: parent }

    Overlays.SearchBar {
        id: search
        x: panel.inset
        y: panel.inset
        width: Math.max(0, panel.width - 2 * panel.inset)
        height: panel.fieldHeight
        icon: panel.icon
        placeholder: panel.placeholder
        showCount: panel.showCount && panel.width > 380
        count: panel.entries.length
        onAccepted: panel.choose(panel.selection)
        onEscapePressed: panel.confirming >= 0 ? panel.confirming = -1 : panel.dismiss()
        onMoveRequested: delta => panel.move(delta)
        onKeyPressed: event => {
            if (event.isAutoRepeat && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) {
                event.accepted = true
            } else if ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_N || event.key === Qt.Key_P)) {
                panel.move(event.key === Qt.Key_N ? 1 : -1)
                event.accepted = true
            }
        }

        Ui.Badge {
            visible: panel.width > 320
            text: "Esc"
            horizontalPad: 10
            fillColor: closeMouse.containsMouse ? Theme.highlight : "transparent"
            textColor: Theme.fgMuted
            Accessible.role: Accessible.Button
            Accessible.name: "Close"
            Accessible.onPressAction: panel.dismiss()
            MouseArea {
                id: closeMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: panel.dismiss()
            }
        }
    }

    ListView {
        id: list
        x: panel.inset
        y: search.y + search.height + 6
        width: search.width
        height: Math.max(0, panel.height - y - panel.inset)
        model: panel.entries
        currentIndex: panel.selection
        spacing: panel.rowGap
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        snapMode: ListView.SnapToItem
        highlightMoveDuration: 0

        delegate: Overlays.SearchRow {
            required property var modelData
            required property int index
            width: list.width
            height: panel.rowHeight
            entry: modelData
            appId: modelData.appId || ""
            selected: index === panel.selection
            confirming: index === panel.confirming
            stackedKeys: panel.stackedKeys
            showCategory: !!modelData.appId || index === 0 || selected
                || panel.entries[index - 1]?.category !== modelData.category
            onActivated: panel.choose(index)
            onFocused: { panel.selection = index; panel.confirming = -1 }
        }
    }

    Text {
        visible: !panel.entries.length
        x: list.x + 10
        y: list.y
        width: Math.max(0, list.width - 20)
        height: list.height
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        text: panel.emptyText
        textFormat: Text.PlainText
        color: panel.emptyAction ? Theme.fg : Theme.fgMuted
        font.family: Theme.fontSans
        font.pixelSize: Theme.sizeSm
        MouseArea {
            anchors.fill: parent
            enabled: panel.emptyAction
            cursorShape: Qt.PointingHandCursor
            onClicked: panel.choose(0)
        }
    }
}
