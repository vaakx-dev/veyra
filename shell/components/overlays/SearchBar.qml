pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import "../../config"
import ".."

Rectangle {
    id: bar

    required property string icon
    required property string placeholder
    property bool showCount: false
    property int count: 0
    property alias text: input.text
    default property alias trailing: row.data

    signal accepted()
    signal escapePressed()
    signal moveRequested(int delta)
    signal keyPressed(var event)

    function clearAndFocus() {
        input.clear()
        input.forceActiveFocus()
    }

    radius: Theme.radiusControl
    color: "transparent"
    border.color: input.activeFocus ? Theme.borderFocus : Theme.border
    border.width: 1
    Behavior on border.color { ColorAnimation { duration: Theme.motionMs } }

    RowLayout {
        id: row
        anchors.fill: parent
        anchors.leftMargin: 11
        anchors.rightMargin: 8
        spacing: 9

        UiIcon { name: bar.icon; color: Theme.fgMuted }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            Text {
                anchors.fill: parent
                text: bar.placeholder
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
                Accessible.name: bar.placeholder
                verticalAlignment: TextInput.AlignVCenter
                color: Theme.fg
                selectionColor: Theme.accent
                selectedTextColor: Theme.onAccent
                font.family: Theme.fontSans
                font.pixelSize: Theme.fontSize
                onAccepted: bar.accepted()
                Keys.onEscapePressed: bar.escapePressed()
                Keys.onDownPressed: bar.moveRequested(1)
                Keys.onUpPressed: bar.moveRequested(-1)
                Keys.onTabPressed: bar.moveRequested(1)
                Keys.onBacktabPressed: bar.moveRequested(-1)
                Keys.onPressed: event => bar.keyPressed(event)
            }
        }

        Text {
            visible: bar.showCount
            text: String(bar.count)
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
                onClicked: bar.clearAndFocus()
            }
        }
    }
}
