pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import "../../config"
import "../../ui" as Ui
import ".."

Rectangle {
    id: row

    required property var space
    required property bool busy
    required property bool confirming

    signal attachRequested(string name)
    signal actionRequested(string action, string name)
    signal deleteRequested(string name)
    signal deleteCancelled()

    readonly property string name: space.name
    readonly property bool running: space.status === "running"
    readonly property string dimensions: space.width && space.height && width > 320
        ? "  ·  " + space.width + " × " + space.height : ""

    radius: Theme.radiusControl
    color: confirming ? Theme.selection : hover.hovered ? Theme.highlight : "transparent"
    Behavior on color { ColorAnimation { duration: Theme.motionMs } }

    HoverHandler { id: hover }

    MouseArea {
        anchors.fill: parent
        enabled: row.running && !row.confirming && !row.busy
        cursorShape: Qt.PointingHandCursor
        onClicked: row.attachRequested(row.name)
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

            Ui.Label {
                Layout.fillWidth: true
                text: row.name
                font.pixelSize: Theme.fontSize
                font.weight: Theme.weightMedium
                elide: Text.ElideMiddle
            }

            Ui.Label {
                Layout.fillWidth: true
                text: (row.confirming ? "Delete this space?" : (row.running ? "Running" : "Stopped")) + row.dimensions
                color: row.confirming ? Theme.danger : Theme.fgMuted
                elide: Text.ElideRight
            }
        }

        Ui.Button {
            visible: row.running && !row.confirming
            enabled: !row.busy
            text: "Attach"
            compact: true
            onClicked: row.attachRequested(row.name)
        }

        Ui.Button {
            enabled: !row.busy
            text: row.confirming ? "Cancel" : row.running ? "Stop" : "Start"
            compact: true
            variant: row.running || row.confirming ? "ghost" : "secondary"
            onClicked: {
                if (row.confirming) row.deleteCancelled()
                else row.actionRequested(row.running ? "stop" : "start", row.name)
            }
        }

        Rectangle {
            id: removeButton
            enabled: !row.busy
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
                if (row.confirming) row.actionRequested("destroy", row.name)
                else row.deleteRequested(row.name)
            }

            Keys.onReturnPressed: event => { if (!event.isAutoRepeat) requestDelete() }
            Keys.onEnterPressed: event => { if (!event.isAutoRepeat) requestDelete() }
            Keys.onSpacePressed: event => { if (!event.isAutoRepeat) requestDelete() }

            Ui.Label {
                id: removeText
                visible: row.confirming
                anchors.centerIn: parent
                text: "Delete"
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
