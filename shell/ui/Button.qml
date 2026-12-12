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

    Accessible.role: Accessible.Button
    Accessible.name: text
    Accessible.onPressAction: if (enabled) clicked()

    color: {
        if (!enabled) return variant === "ghost" ? "transparent" : Theme.surfaceAlt
        if (variant === "primary") return mouseArea.pressed ? Qt.tint(Theme.accent, "#30000000")
            : hovered ? Qt.tint(Theme.accent, Qt.rgba(Theme.onAccent.r, Theme.onAccent.g, Theme.onAccent.b, 0.09)) : Theme.accent
        if (mouseArea.pressed) return Theme.selection
        if (hovered) return Theme.surfaceHover
        return variant === "secondary" ? Theme.surfaceAlt : "transparent"
    }
    border.color: activeFocus && enabled ? Theme.fgMuted : "transparent"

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
        width: Math.min(implicitWidth, Math.max(0, control.width - 8))
        elide: Text.ElideRight
        textFormat: Text.PlainText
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
