pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import QtQuick.Controls.impl as Impl
import "../config"

T.Button {
    id: control

    property int buttonSize: 28
    property int iconSize: 16

    implicitWidth: buttonSize
    implicitHeight: buttonSize
    Layout.preferredWidth: buttonSize
    Layout.preferredHeight: buttonSize
    padding: 0
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus
    Accessible.name: "Close"
    Keys.onReturnPressed: click()
    Keys.onEnterPressed: click()
    HoverHandler { cursorShape: Qt.PointingHandCursor }

    background: Rectangle {
        radius: Theme.radiusControl
        color: control.hovered ? Theme.highlight : "transparent"
        border.width: control.visualFocus ? 1 : 0
        border.color: Theme.fgMuted
    }

    contentItem: Item {
        Impl.ColorImage {
            anchors.centerIn: parent
            width: control.iconSize
            height: control.iconSize
            source: Qt.resolvedUrl("../icons/actions/close.svg")
            sourceSize.width: Math.ceil(width * Screen.devicePixelRatio)
            sourceSize.height: Math.ceil(height * Screen.devicePixelRatio)
            fillMode: Image.PreserveAspectFit
            color: control.hovered ? Theme.fg : Theme.fgMuted
        }
    }
}
