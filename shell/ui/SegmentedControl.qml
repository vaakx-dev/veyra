import QtQuick
import QtQuick.Layouts
import "../config"

Rectangle {
    id: segmented

    property var options: []
    property string currentId: ""

    signal selected(string id)

    implicitWidth: segRow.implicitWidth + 6
    implicitHeight: 32
    Layout.preferredWidth: implicitWidth
    Layout.preferredHeight: 32
    radius: Theme.radiusControl
    color: Theme.surfaceAlt

    RowLayout {
        id: segRow
        anchors.centerIn: parent
        spacing: 2

        Repeater {
            model: segmented.options

            delegate: Rectangle {
                id: option
                required property var modelData
                activeFocusOnTab: true
                Accessible.role: Accessible.RadioButton
                Accessible.name: modelData.label
                Accessible.checked: active
                Keys.onSpacePressed: segmented.selected(modelData.id)
                Keys.onReturnPressed: segmented.selected(modelData.id)
                border.color: activeFocus ? Theme.fgMuted : "transparent"
                readonly property bool active: segmented.currentId === modelData.id

                implicitWidth: segLabel.implicitWidth + 20
                implicitHeight: 26
                Layout.preferredWidth: implicitWidth
                Layout.preferredHeight: 26
                radius: Theme.radiusInner
                color: active ? Theme.selection : hit.containsMouse ? Theme.highlight : "transparent"

                Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                Text {
                    id: segLabel
                    anchors.centerIn: parent
                    text: modelData.label
                    color: active ? Theme.fg : Theme.fgMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.sizeSm
                    font.weight: active ? Font.Medium : Font.Normal
                }

                MouseArea {
                    id: hit
                    hoverEnabled: true
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: segmented.selected(modelData.id)
                }
            }
        }
    }
}
