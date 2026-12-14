pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import "../../config"
import ".."

Rectangle {
    id: row

    required property var entry
    required property string appId
    required property bool selected
    required property bool confirming
    required property bool stackedKeys
    required property bool showCategory

    signal activated()
    signal focused()

    readonly property string hint: entry.shortcut || entry.keys || ""
    readonly property bool actionable: !!(entry.cmd || entry.action || entry.veyra || appId || entry.clipId)

    radius: Theme.radiusControl
    color: rowMouse.pressed ? Theme.surfaceHover : selected ? Theme.selection : rowMouse.containsMouse ? Theme.highlight : "transparent"
    Accessible.role: Accessible.ListItem
    Accessible.name: title.text + " " + hint
    Accessible.selected: selected
    Accessible.onPressAction: activated()
    Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 10
        anchors.rightMargin: 10
        anchors.bottomMargin: row.stackedKeys ? Theme.sizeSm + 5 : 0
        spacing: 12

        UiIcon {
            visible: name.length > 0
            name: row.entry.glyph || ""
            color: row.confirming ? Theme.danger : row.selected ? Theme.fg : Theme.fgMuted
            Layout.preferredWidth: 18
            Layout.preferredHeight: 18
        }

        Item {
            visible: row.appId.length > 0
            Layout.preferredWidth: 18
            Layout.preferredHeight: 18

            Image {
                id: appImage
                anchors.fill: parent
                readonly property string original: row.entry.appIcon || ""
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
                text: visible ? row.entry.label.charAt(0).toUpperCase() : ""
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
            text: row.confirming ? row.entry.confirm : row.entry.label
            textFormat: Text.PlainText
            maximumLineCount: 1
            elide: Text.ElideRight
            font.family: Theme.fontSans
            font.pixelSize: Theme.fontSize
            font.weight: row.selected ? Theme.weightSemibold : Theme.weightRegular
            color: row.confirming ? Theme.danger : Theme.fg
        }

        Text {
            visible: !!text && !row.confirming && row.width >= (row.entry.keys ? Theme.sizeSm * 51 : 440)
            Layout.maximumWidth: row.width * (row.appId ? 0.45 : 0.21)
            text: row.showCategory ? (row.entry.category || "") : ""
            textFormat: Text.PlainText
            maximumLineCount: 1
            elide: Text.ElideRight
            font.family: Theme.fontSans
            font.pixelSize: Theme.sizeSm
            color: Theme.fgSubtle
        }

        Text {
            visible: !row.stackedKeys && !row.appId && !row.entry.clipId
            text: row.confirming ? "Confirm" : row.hint
            Layout.preferredWidth: row.width >= 440 ? (row.entry.keys ? Math.ceil(Theme.sizeSm * 19.7) : 150) : Math.min(implicitWidth, row.width * 0.45)
            Layout.maximumWidth: row.width * 0.46
            font.family: Theme.fontMono
            font.pixelSize: Theme.sizeSm
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignRight
            color: row.selected ? Theme.fg : Theme.fgMuted
        }
    }

    Text {
        visible: row.stackedKeys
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
            if (row.actionable) row.activated()
            else row.focused()
        }
    }
}
