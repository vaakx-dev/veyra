pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import "../../config"
import "../../ui" as Ui

Rectangle {
    id: card

    required property var entry
    property bool showDivider: false
    signal dismissed(int uid)

    readonly property bool isCritical: !!entry.critical

    implicitHeight: toastCol.implicitHeight + 20
    radius: Theme.radiusControl
    color: "transparent"
    clip: true

    Rectangle {
        anchors.top: parent.top
        width: parent.width
        height: 1
        color: Theme.hairline
        visible: card.showDivider
    }

    ColumnLayout {
        id: toastCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 10
        spacing: 4

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.gap

            Ui.Label {
                text: (card.isCritical ? "Urgent · " : "") + (card.entry.appName || "System")
                color: card.isCritical ? Theme.warning : Theme.fgMuted
                font.pixelSize: Theme.sizeXs
                elide: Text.ElideRight
                Layout.fillWidth: true
            }

            Ui.CloseButton {
                buttonSize: 26
                Accessible.name: "Dismiss"
                onClicked: card.dismissed(card.entry.uid)
            }
        }

        Ui.Label {
            text: card.entry.summary
            font.pixelSize: Theme.fontSize
            font.weight: Font.Medium
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }

        Ui.Label {
            visible: card.entry.body.length > 0
            text: card.entry.body
            muted: true
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }

        Flow {
            visible: card.entry.actions.length > 0
            Layout.fillWidth: true
            Layout.topMargin: 2
            spacing: 4

            Repeater {
                model: card.entry.actions || []

                Ui.Button {
                    required property var modelData
                    text: modelData.text || modelData.identifier || "Action"
                    width: Math.min(implicitWidth, card.width - 20)
                    compact: true
                    onClicked: {
                        const uid = card.entry.uid
                        if (modelData.invoke) modelData.invoke()
                        card.dismissed(uid)
                    }
                }
            }
        }
    }
}
