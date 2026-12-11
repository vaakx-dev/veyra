import QtQuick
import QtQuick.Layouts
import "../config"

Rectangle {
    id: control

    property string variant: "secondary"
    property string text: ""
    property bool compact: false
    property bool mono: false
    property bool tabFocus: true
    property int cornerRadius: Theme.radiusControl

    signal clicked()

    readonly property int targetHeight: compact ? 26 : 32
    readonly property int horizontalPad: compact ? 14 : 20
    readonly property bool hovered: mouseArea.containsMouse && enabled

    implicitWidth: labelText.implicitWidth + horizontalPad
    implicitHeight: targetHeight
    Layout.preferredHeight: targetHeight
    radius: cornerRadius
    border.width: Theme.borderWidth
    activeFocusOnTab: enabled && tabFocus

    color: {
        if (!enabled) {
            return variant === "ghost" ? "transparent" : Theme.surfaceAlt
        }
        if (variant === "primary") {
            return hovered ? "#ffffff" : Theme.fg
        }
        if (variant === "subtle") {
            return hovered ? Theme.surfaceAlt : Theme.bg
        }
        if (variant === "ghost") {
            return hovered ? Theme.surface : "transparent"
        }
        return hovered ? Theme.surfaceAlt : "transparent"
    }

    border.color: {
        if (!enabled) {
            return variant === "ghost" ? "transparent" : Theme.border
        }
        if (activeFocus) {
            return Theme.borderFocus
        }
        if (variant === "primary") {
            return "transparent"
        }
        if (variant === "ghost") {
            return hovered ? Theme.border : "transparent"
        }
        return Theme.border
    }

    Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }
    Behavior on border.color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

    Keys.onReturnPressed: function(event) {
        if (!enabled) return
        event.accepted = true
        clicked()
    }
    Keys.onEnterPressed: function(event) {
        if (!enabled) return
        event.accepted = true
        clicked()
    }
    Keys.onSpacePressed: function(event) {
        if (!enabled) return
        event.accepted = true
        clicked()
    }

    Text {
        id: labelText
        anchors.centerIn: parent
        text: control.text
        color: {
            if (!control.enabled) return Theme.fgSubtle
            if (control.variant === "primary") return Theme.onAccent
            if (control.variant === "ghost" || control.variant === "subtle") {
                return control.hovered ? Theme.fg : Theme.fgMuted
            }
            return Theme.fg
        }
        font.family: control.mono ? Theme.fontMono : Theme.fontSans
        font.pixelSize: control.compact ? Theme.sizeXs : Theme.sizeSm
        font.weight: control.variant === "primary" ? Font.Medium : Font.Normal
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        hoverEnabled: true
        enabled: control.enabled
        cursorShape: control.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: control.clicked()
    }
}
