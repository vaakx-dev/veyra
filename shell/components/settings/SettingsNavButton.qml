import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import "../../config"
import ".."

Controls.Button {
    id: nav

    property string glyph: ""
    property bool selected: false
    property bool inRail: false

    hoverEnabled: true
    padding: 8
    implicitHeight: 34

    background: Rectangle {
        color: nav.selected ? Theme.surfaceHover : !nav.inRail && nav.hovered ? Theme.highlight : "transparent"
        radius: Theme.radiusControl
        border.color: nav.visualFocus ? Theme.fgMuted : "transparent"
    }

    contentItem: RowLayout {
        spacing: 10
        UiIcon { name: nav.glyph; color: nav.selected ? Theme.fg : Theme.fgMuted }
        SettingsLabel { Layout.fillWidth: true; text: nav.text; font.pixelSize: Theme.sizeSm }
    }
}
