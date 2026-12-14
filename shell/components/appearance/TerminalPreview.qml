import QtQuick
import QtQuick.Layouts
import "../../config"
import "../../ui" as Ui

Rectangle {
    id: preview

    required property string surfaceMode

    Layout.fillWidth: true
    implicitHeight: 146
    color: Theme.bg
    clip: true

    Image {
        anchors.fill: parent
        source: "../../wallpapers/windows-black.jpg"
        fillMode: Image.PreserveAspectCrop
        sourceSize.width: 900
    }

    Rectangle {
        anchors.centerIn: parent
        width: parent.width * 0.76
        height: 96
        radius: Theme.radius
        color: Qt.alpha(Theme.bg, preview.surfaceMode === "opaque" ? 1 : preview.surfaceMode === "glassy" ? 0.76 : 0.88)
        border.color: Theme.borderFocus

        Column {
            x: 14
            y: 13
            spacing: 6

            Ui.Label { mono: true; text: "~  ls" }
            Ui.Label { mono: true; muted: true; text: "Downloads   Projects" }
            Ui.Label { mono: true; text: "~  ▍" }
        }
    }
}
