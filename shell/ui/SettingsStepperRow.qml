pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import "../config"

RowLayout {
    id: row

    required property string labelText
    required property int value
    required property int minimum
    required property int maximum
    signal decrement()
    signal increment()

    Layout.fillWidth: true
    spacing: 4

    component StepButton: T.Button {
        id: step
        Layout.preferredWidth: 30
        Layout.preferredHeight: 30
        hoverEnabled: true
        focusPolicy: Qt.StrongFocus
        Keys.onReturnPressed: click()
        Keys.onEnterPressed: click()
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        background: Rectangle {
            radius: Theme.radiusControl
            color: step.down ? Theme.selection : step.hovered ? Theme.highlight : "transparent"
            border.width: step.visualFocus ? 1 : 0
            border.color: Theme.fgMuted
            Behavior on color { ColorAnimation { duration: Theme.motionMs } }
        }
        contentItem: Text {
            text: step.text
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            color: step.enabled ? Theme.fg : Theme.fgSubtle
            opacity: step.enabled ? 1 : 0.55
            font.family: Theme.fontSans
            font.pixelSize: Theme.sizeLg
        }
    }

    Text {
        Layout.fillWidth: true
        text: row.labelText
        color: Theme.fg
        font.family: Theme.fontSans
        font.pixelSize: Theme.sizeSm
        wrapMode: Text.WordWrap
    }

    StepButton {
        enabled: row.value > row.minimum
        text: "−"
        Accessible.name: "Decrease " + row.labelText
        onClicked: row.decrement()
    }

    Text {
        Layout.preferredWidth: 54
        horizontalAlignment: Text.AlignHCenter
        text: row.value + " px"
        color: Theme.fgMuted
        font.family: Theme.fontSans
        font.pixelSize: Theme.sizeSm
    }

    StepButton {
        enabled: row.value < row.maximum
        text: "+"
        Accessible.name: "Increase " + row.labelText
        onClicked: row.increment()
    }
}
