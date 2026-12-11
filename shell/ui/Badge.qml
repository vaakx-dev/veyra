import QtQuick
import QtQuick.Layouts
import "../config"

Rectangle {
    id: badge

    property string label: ""
    property string text: ""
    property bool mono: true
    property int badgeHeight: 20
    property int horizontalPad: 12
    property int fontSize: Theme.sizeXs
    property color fillColor: Theme.surfaceAlt
    property color textColor: Theme.fgMuted

    implicitWidth: contentRow.implicitWidth + horizontalPad
    implicitHeight: badgeHeight
    Layout.preferredWidth: implicitWidth
    Layout.preferredHeight: badgeHeight
    radius: Theme.radiusInner
    color: fillColor
    border.color: Theme.border
    border.width: Theme.borderWidth

    RowLayout {
        id: contentRow
        anchors.centerIn: parent
        spacing: 6

        Text {
            visible: badge.label.length > 0
            text: badge.label
            color: Theme.fgSubtle
            font.family: Theme.fontMono
            font.pixelSize: badge.fontSize
        }

        Text {
            text: badge.text
            color: badge.textColor
            font.family: badge.mono ? Theme.fontMono : Theme.fontSans
            font.pixelSize: badge.fontSize
            font.weight: badge.label.length > 0 ? Font.Medium : Font.Normal
        }
    }
}
