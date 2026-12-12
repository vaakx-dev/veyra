pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import "../config"

ColumnLayout {
    id: control

    property string title: ""
    property var items: []
    property string activeId: ""
    signal selected(string id)

    Layout.fillWidth: true
    spacing: 6

    Text {
        visible: control.title.length > 0
        text: control.title
        color: Theme.fg
        font.family: Theme.fontSans
        font.pixelSize: Theme.sizeSm
        font.weight: Font.Medium
    }

    Rectangle {
        Layout.fillWidth: true
        implicitHeight: Math.max(34, Theme.fontSize + 20)
        radius: Theme.radiusControl
        color: Theme.bg

        RowLayout {
            anchors.fill: parent
            anchors.margins: 3
            spacing: 3
            uniformCellSizes: true

            Repeater {
                id: choices
                model: control.items

                T.Button {
                    id: choice
                    required property int index
                    required property var modelData
                    readonly property bool selected: control.activeId === modelData.id

                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    hoverEnabled: true
                    focusPolicy: Qt.StrongFocus
                    Accessible.role: Accessible.RadioButton
                    Accessible.name: control.title + " " + text
                    Accessible.checked: selected
                    text: modelData.label
                    onClicked: if (!selected) control.selected(modelData.id)
                    Keys.onReturnPressed: click()
                    Keys.onEnterPressed: click()
                    KeyNavigation.left: index > 0 ? choices.itemAt(index - 1) : null
                    KeyNavigation.right: index + 1 < choices.count ? choices.itemAt(index + 1) : null
                    HoverHandler { cursorShape: Qt.PointingHandCursor }

                    background: Rectangle {
                        radius: Theme.radiusInner
                        color: choice.down ? Theme.surfaceHover : choice.selected ? Theme.selection
                            : choice.hovered ? Theme.highlight : "transparent"
                        border.width: choice.visualFocus ? 1 : 0
                        border.color: Theme.fgMuted
                        Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }
                    }
                    contentItem: Text {
                        text: choice.text
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        color: choice.selected || choice.hovered ? Theme.fg : Theme.fgMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.sizeSm
                        font.weight: choice.selected ? Font.Medium : Font.Normal
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }
}
