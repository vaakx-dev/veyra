pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "../config"
import "../ui" as Ui

ColumnLayout {
    id: picker

    required property OnboardingState setup
    property bool stepVisible: false
    property Item backtabTarget: null
    readonly property alias filterInput: tzFilterField.inputItem

    spacing: 10

    ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 4

        Ui.TextField {
            id: tzFilterField
            label: "Timezone"
            secondaryLabel: picker.setup.timezoneValue
            placeholder: "Filter timezones..."
            value: picker.setup.timezoneFilter
            fieldHeight: 30
            fontSize: Theme.sizeSm
            tabFocus: picker.stepVisible
            backtabTarget: picker.backtabTarget
            onEdited: function(v) { picker.setup.timezoneFilter = v }
            onAccepted: picker.setup.selectTopTimezone()
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: Theme.radiusControl
            color: "transparent"
            border.color: Theme.hairline
            border.width: Theme.borderWidth
            clip: true

            ListView {
                id: tzList
                anchors.fill: parent
                anchors.margins: 4
                spacing: 2
                model: picker.setup.filteredTimezones()
                clip: true

                delegate: Rectangle {
                    id: tzItem
                    required property string modelData
                    readonly property bool selected: picker.setup.timezoneValue === tzItem.modelData

                    width: tzList.width
                    height: 26
                    radius: Theme.radiusInner
                    color: tzItem.selected ? Theme.selection : (tzArea.containsMouse ? Theme.highlight : "transparent")

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.leftMargin: 8
                        anchors.right: parent.right
                        anchors.rightMargin: 8
                        elide: Text.ElideRight
                        text: tzItem.modelData
                        color: tzItem.selected ? Theme.fg : Theme.fgMuted
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.sizeXs
                    }

                    MouseArea {
                        id: tzArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: picker.setup.timezoneValue = tzItem.modelData
                    }
                }
            }
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 4

        Text {
            text: "Keymap"
            color: Theme.fgMuted
            font.family: Theme.fontSans
            font.pixelSize: Theme.sizeXs
        }

        Flow {
            Layout.fillWidth: true
            spacing: 4

            Repeater {
                model: picker.setup.keymaps.slice(0, 12)

                delegate: Rectangle {
                    id: kmItem
                    required property string modelData
                    readonly property bool selected: picker.setup.keymapValue === kmItem.modelData

                    implicitWidth: kmLabel.implicitWidth + 14
                    height: 24
                    radius: Theme.radiusInner
                    color: kmItem.selected ? Theme.fg : Theme.bg
                    border.color: kmItem.selected ? Theme.fg : Theme.border
                    border.width: Theme.borderWidth

                    Text {
                        id: kmLabel
                        anchors.centerIn: parent
                        text: kmItem.modelData
                        color: kmItem.selected ? Theme.onAccent : Theme.fgMuted
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.sizeXs
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: picker.setup.keymapValue = kmItem.modelData
                    }
                }
            }
        }
    }
}
