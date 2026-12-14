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
        contentItem: Label {
            text: step.text
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            subtle: !step.enabled
            opacity: step.enabled ? 1 : 0.55
            font.pixelSize: Theme.sizeLg
        }
    }

    Label {
        Layout.fillWidth: true
        text: row.labelText
        wrapMode: Text.WordWrap
    }

    StepButton {
        enabled: row.value > row.minimum
        text: "−"
        Accessible.name: "Decrease " + row.labelText
        onClicked: row.decrement()
    }

    Label {
        Layout.preferredWidth: 54
        horizontalAlignment: Text.AlignHCenter
        text: row.value + " px"
        muted: true
    }

    StepButton {
        enabled: row.value < row.maximum
        text: "+"
        Accessible.name: "Increase " + row.labelText
        onClicked: row.increment()
    }
}
