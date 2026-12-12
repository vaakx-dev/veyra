pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import "../config"
import "../ui" as Ui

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
    property alias query: input.text
    property int selection: 0
    property int confirming: -1
    signal activate(var entry)
    signal dismiss()

    readonly property int inset: Math.max(8, Theme.panelPadding)
    readonly property int rowGap: Math.max(3, Theme.itemGap)
    readonly property int fieldHeight: Math.max(38, Theme.fontSize + 22)
    readonly property int rowHeight: Math.max(34, Theme.rowHeight, Theme.fontSize + 16) + (stackedKeys ? Theme.sizeSm + 5 : 0)
    readonly property int availableRows: Math.floor((visibleSpace - 2 * inset - fieldHeight - 6 + rowGap) / (rowHeight + rowGap))
    readonly property int shown: Math.max(1, Math.min(entries.length, maxRows, availableRows))
    readonly property int visibleSpace: Math.max(0, parent.height - y - 12)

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
        input.clear()
        input.forceActiveFocus()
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

    Rectangle {
        id: search
        x: panel.inset
        y: panel.inset
        width: Math.max(0, panel.width - 2 * panel.inset)
        height: panel.fieldHeight
        radius: Theme.radiusControl
        color: "transparent"
        border.color: input.activeFocus ? Theme.borderFocus : Theme.border
        border.width: 1
        Behavior on border.color { ColorAnimation { duration: Theme.motionMs } }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 11
            anchors.rightMargin: 8
            spacing: 9

            UiIcon { name: panel.icon; color: Theme.fgMuted }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                Text {
                    anchors.fill: parent
                    text: panel.placeholder
                    color: Theme.fgMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.fontSize
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                    visible: !input.text && !input.preeditText
                }

                TextInput {
                    id: input
                    anchors.fill: parent
                    clip: true
                    focus: true
                    Accessible.name: panel.placeholder
                    verticalAlignment: TextInput.AlignVCenter
                    color: Theme.fg
                    selectionColor: Theme.accent
                    selectedTextColor: Theme.onAccent
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.fontSize
                    onAccepted: panel.choose(panel.selection)
                    Keys.onEscapePressed: {
                        if (panel.confirming >= 0) panel.confirming = -1
                        else panel.dismiss()
                    }
                    Keys.onDownPressed: panel.move(1)
                    Keys.onUpPressed: panel.move(-1)
                    Keys.onTabPressed: panel.move(1)
                    Keys.onBacktabPressed: panel.move(-1)
                    Keys.onPressed: event => {
                        if (event.isAutoRepeat && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) {
                            event.accepted = true
                        } else if (event.modifiers & Qt.ControlModifier) {
                            if (event.key === Qt.Key_N || event.key === Qt.Key_P) {
                                panel.move(event.key === Qt.Key_N ? 1 : -1)
                                event.accepted = true
                            }
                        }
                    }
                }
            }

            Text {
                visible: panel.showCount && panel.width > 380
                text: String(panel.entries.length)
                font.family: Theme.fontMono
                font.pixelSize: Theme.sizeSm
                color: Theme.fgMuted
            }

            Rectangle {
                visible: input.text.length > 0
                implicitWidth: 24
                implicitHeight: 24
                radius: Theme.radiusInner
                color: clearMouse.containsMouse ? Theme.highlight : "transparent"
                UiIcon { anchors.centerIn: parent; name: "actions/close"; color: Theme.fgMuted }
                Accessible.role: Accessible.Button
                Accessible.name: "Clear search"
                Accessible.onPressAction: input.clear()
                MouseArea {
                    id: clearMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { input.clear(); input.forceActiveFocus() }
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

        delegate: Rectangle {
            id: row
            required property var modelData
            required property int index
            readonly property bool selected: index === panel.selection
            readonly property bool confirming: index === panel.confirming
            readonly property string hint: modelData.shortcut || modelData.keys || ""
            readonly property bool actionable: !!(modelData.cmd || modelData.action || modelData.veyra || modelData.application || modelData.clipId)
            width: list.width
            height: panel.rowHeight
            radius: Theme.radiusControl
            color: rowMouse.pressed ? Theme.surfaceHover : selected ? Theme.selection : rowMouse.containsMouse ? Theme.highlight : "transparent"
            Accessible.role: Accessible.ListItem
            Accessible.name: title.text + " " + hint
            Accessible.selected: selected
            Accessible.onPressAction: panel.choose(index)
            Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                anchors.bottomMargin: panel.stackedKeys ? Theme.sizeSm + 5 : 0
                spacing: 12

                UiIcon {
                    visible: name.length > 0
                    name: row.modelData.glyph || ""
                    color: row.confirming ? Theme.danger : row.selected ? Theme.fg : Theme.fgMuted
                    Layout.preferredWidth: 18
                    Layout.preferredHeight: 18
                }

                Item {
                    visible: !!row.modelData.application
                    Layout.preferredWidth: 18
                    Layout.preferredHeight: 18
                    Image {
                        id: appImage
                        anchors.fill: parent
                        readonly property string original: row.modelData.application?.icon || ""
                        readonly property string iconName: original && !original.startsWith("/") && !Quickshell.hasThemeIcon(original)
                            ? original.replace(/\.(png|svg|xpm)$/i, "") : original
                        sourceSize: Qt.size(24, 24)
                        source: iconName.startsWith("/") ? "file://" + iconName
                            : iconName && Quickshell.hasThemeIcon(iconName) ? Quickshell.iconPath(iconName) : ""
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                    }
                    Text {
                        visible: appImage.status !== Image.Ready
                        anchors.centerIn: parent
                        text: visible ? row.modelData.label.charAt(0).toUpperCase() : ""
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.sizeSm
                        font.weight: Theme.weightSemibold
                        color: Theme.fgMuted
                    }
                }

                Text {
                    id: title
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: row.confirming ? row.modelData.confirm : row.modelData.label
                    textFormat: Text.PlainText
                    maximumLineCount: 1
                    elide: Text.ElideRight
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.fontSize
                    font.weight: row.selected ? Theme.weightSemibold : Theme.weightRegular
                    color: row.confirming ? Theme.danger : Theme.fg
                }

                Text {
                    visible: !!text && !row.confirming && row.width >= (row.modelData.keys ? Theme.sizeSm * 51 : 440)
                    Layout.maximumWidth: row.width * (row.modelData.application ? 0.45 : 0.21)
                    text: row.modelData.application || row.index === 0 || row.selected
                        || panel.entries[row.index - 1]?.category !== row.modelData.category
                        ? row.modelData.category || "" : ""
                    textFormat: Text.PlainText
                    maximumLineCount: 1
                    elide: Text.ElideRight
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.sizeSm
                    color: Theme.fgSubtle
                }

                Text {
                    visible: !panel.stackedKeys && !row.modelData.application && !row.modelData.clipId
                    text: row.confirming ? "Confirm" : row.hint
                    Layout.preferredWidth: row.width >= 440 ? (row.modelData.keys ? Math.ceil(Theme.sizeSm * 19.7) : 150) : Math.min(implicitWidth, row.width * 0.45)
                    Layout.maximumWidth: row.width * 0.46
                    font.family: Theme.fontMono
                    font.pixelSize: Theme.sizeSm
                    elide: Text.ElideRight
                    horizontalAlignment: Text.AlignRight
                    color: row.selected ? Theme.fg : Theme.fgMuted
                }
            }

            Text {
                visible: panel.stackedKeys
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 10
                anchors.bottomMargin: 6
                text: row.confirming ? "Confirm" : row.hint
                font.family: Theme.fontMono
                font.pixelSize: Theme.sizeSm
                elide: Text.ElideRight
                color: Theme.fgMuted
            }

            MouseArea {
                id: rowMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: row.actionable ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: {
                    if (row.actionable) panel.choose(row.index)
                    else { panel.selection = row.index; panel.confirming = -1 }
                }
            }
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
