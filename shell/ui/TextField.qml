import QtQuick
import QtQuick.Layouts
import "../config"

Item {
    id: field

    property string label: ""
    property string secondaryLabel: ""
    property string placeholder: ""
    property string value: ""
    property int echoMode: TextInput.Normal
    property string errorText: ""
    property bool hasError: errorText.length > 0
    property bool showHeader: label.length > 0 || secondaryLabel.length > 0
    property int fieldHeight: 34
    property color fillColor: "transparent"
    property color idleBorderColor: Theme.hairline
    property int fontSize: Theme.fontSize
    property int cornerRadius: Theme.radiusControl
    property bool inputEnabled: true
    property bool tabFocus: true
    property Item tabTarget: null
    property Item backtabTarget: null

    property alias inputItem: input
    property alias text: input.text

    signal edited(string text)
    signal accepted()

    implicitHeight: layout.implicitHeight
    Layout.fillWidth: true
    Layout.preferredHeight: layout.implicitHeight

    function setText(nextValue) {
        const s = nextValue === undefined || nextValue === null ? "" : String(nextValue)
        if (input.text !== s) {
            input.text = s
        }
    }

    onValueChanged: {
        if (input.text !== value) {
            input.text = value
        }
    }

    ColumnLayout {
        id: layout
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 6

        RowLayout {
            visible: field.showHeader
            Layout.fillWidth: true
            Layout.preferredHeight: 16
            spacing: 8

            Text {
                text: field.label
                color: Theme.fg
                font.family: Theme.fontSans
                font.pixelSize: Theme.sizeSm
                verticalAlignment: Text.AlignVCenter
            }

            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 16
                implicitHeight: 16

                Text {
                    anchors.fill: parent
                    horizontalAlignment: Text.AlignRight
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                    opacity: field.errorText.length > 0 ? 1.0 : 0.0
                    text: field.errorText
                    color: Theme.danger
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.sizeXs
                }

                Text {
                    anchors.fill: parent
                    horizontalAlignment: Text.AlignRight
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                    opacity: field.errorText.length === 0 && field.secondaryLabel.length > 0 ? 1.0 : 0.0
                    text: field.secondaryLabel
                    color: Theme.fg
                    font.family: Theme.fontMono
                    font.pixelSize: Theme.sizeXs
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: field.fieldHeight
            Layout.preferredHeight: field.fieldHeight
            radius: field.cornerRadius
            color: field.fillColor
            border.color: field.hasError
                ? Theme.danger
                : (input.activeFocus ? Theme.fgMuted : field.idleBorderColor)
            border.width: Theme.borderWidth

            Behavior on border.color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

            TextInput {
                id: input
                Accessible.name: field.label || field.placeholder
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                verticalAlignment: Text.AlignVCenter
                color: Theme.fg
                selectionColor: Theme.selection
                selectedTextColor: Theme.fg
                font.family: Theme.fontSans
                font.pixelSize: field.fontSize
                echoMode: field.echoMode
                enabled: field.inputEnabled
                clip: true
                activeFocusOnTab: field.tabFocus && field.inputEnabled
                KeyNavigation.tab: field.tabTarget
                KeyNavigation.backtab: field.backtabTarget

                Component.onCompleted: {
                    if (field.value.length > 0 && text !== field.value) {
                        text = field.value
                    }
                }

                onTextEdited: {
                    field.edited(text)
                }

                Keys.onReturnPressed: function(event) {
                    event.accepted = true
                    field.accepted()
                }
                Keys.onEnterPressed: function(event) {
                    event.accepted = true
                    field.accepted()
                }

                Text {
                    anchors.fill: parent
                    verticalAlignment: Text.AlignVCenter
                    text: field.placeholder
                    color: Theme.fgSubtle
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.sizeSm
                    visible: input.text.length === 0 && field.placeholder.length > 0
                }
            }
        }
    }
}
