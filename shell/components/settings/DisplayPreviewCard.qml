pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import "../../config"
import "../../ui" as Ui

Rectangle {
    id: card

    required property var display
    required property real maxPreviewWidth

    Layout.fillWidth: true
    implicitHeight: 144
    radius: Theme.radius
    color: Theme.surface

    RowLayout {
        anchors.fill: parent
        anchors.margins: 17
        spacing: 20

        Image {
            Layout.preferredWidth: Math.min(196, card.maxPreviewWidth)
            Layout.fillHeight: true
            source: "../../wallpapers/windows-black.jpg"
            sourceSize.width: 640
            fillMode: Image.PreserveAspectCrop
            clip: true

            Rectangle {
                anchors.centerIn: parent
                width: 94
                height: 60
                scale: Number(card.display.percent) / 100
                Behavior on scale { Ui.SlideMotion {} }
                color: Theme.bg
                radius: 3

                Column {
                    x: 9
                    y: 7
                    spacing: 6
                    SettingsLabel { text: "Veyra"; font.pixelSize: 9 }
                    Repeater {
                        model: [70, 74, 36]
                        Rectangle {
                            required property int modelData
                            width: modelData
                            height: 3
                            color: Theme.borderFocus
                        }
                    }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 7

            SettingsLabel {
                text: card.display.current?.name.startsWith("eDP") ? "Built-in display" : card.display.current?.name || ""
                font.pixelSize: Theme.sizeLg
                font.weight: Font.DemiBold
            }

            SettingsLabel {
                text: card.display.mode.replace("x", " × ").replace("@", "   ·   ") + " Hz"
                color: Theme.fgMuted
                font.pixelSize: Theme.sizeXs
            }

            SettingsLabel {
                text: card.display.workspace
                color: Theme.fgMuted
                font.pixelSize: Theme.sizeXs
            }
        }
    }
}
