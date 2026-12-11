import QtQuick
import QtQuick.Layouts
import "../config"
import "../ui" as Ui

ColumnLayout {
    id: root

    property var appCatalog: []
    property var selectedApps: []

    signal toggleAppRequested(string appId)

    function isAppSelected(appId) {
        return selectedApps.indexOf(appId) !== -1
    }

    anchors.fill: parent
    anchors.margins: 24
    spacing: 12

    RowLayout {
        Layout.fillWidth: true

        ColumnLayout {
            spacing: 2

            Text {
                text: "Opt-in Apps"
                color: Theme.fg
                font.family: Theme.fontSans
                font.pixelSize: Theme.sizeLg
                font.weight: Font.Medium
            }

            Text {
                text: "All optional. Everything else stays clean."
                color: Theme.fgMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.sizeXs
            }
        }

        Item { Layout.fillWidth: true }

        Text {
            text: root.selectedApps.length + " selected"
            color: Theme.fgMuted
            font.family: Theme.fontMono
            font.pixelSize: Theme.sizeXs
        }
    }

    Flickable {
        Layout.fillWidth: true
        Layout.fillHeight: true
        contentWidth: width
        contentHeight: appsGrid.implicitHeight
        clip: true

        GridLayout {
            id: appsGrid
            width: parent.width
            columns: 2
            columnSpacing: 8
            rowSpacing: 8

            Repeater {
                model: root.appCatalog

                delegate: Rectangle {
                    required property var modelData
                    readonly property bool avail: !!modelData.available
                    readonly property bool checked: avail && root.isAppSelected(modelData.id)

                    Layout.fillWidth: true
                    Layout.preferredWidth: 0
                    Layout.preferredHeight: 50
                    implicitHeight: 50
                    radius: Theme.radiusControl
                    color: checked ? Theme.surfaceAlt : (appArea.containsMouse && avail ? Theme.surfaceHover : Theme.bg)
                    border.color: checked ? Theme.borderFocus : Theme.border
                    border.width: Theme.borderWidth
                    opacity: avail ? 1.0 : 0.42

                    Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 10

                        Rectangle {
                            implicitWidth: 14
                            implicitHeight: 14
                            Layout.preferredWidth: 14
                            Layout.preferredHeight: 14
                            radius: Theme.radiusInner
                            color: checked ? Theme.fg : "transparent"
                            border.color: checked ? Theme.fg : Theme.fgSubtle
                            border.width: 1

                            Text {
                                anchors.centerIn: parent
                                text: "x"
                                color: Theme.onAccent
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                visible: checked
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            Text {
                                Layout.fillWidth: true
                                text: modelData.name
                                color: Theme.fg
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.fontSize
                                font.weight: Font.Medium
                                elide: Text.ElideRight
                            }

                            Text {
                                Layout.fillWidth: true
                                text: avail ? modelData.description : "Unavailable"
                                color: Theme.fgSubtle
                                font.family: Theme.fontSans
                                font.pixelSize: 10
                                elide: Text.ElideRight
                            }
                        }

                        Ui.Badge {
                            text: avail ? modelData.method : "n/a"
                            badgeHeight: 18
                            horizontalPad: 10
                            fontSize: 10
                            fillColor: Theme.surface
                        }
                    }

                    MouseArea {
                        id: appArea
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: avail
                        cursorShape: avail ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: root.toggleAppRequested(modelData.id)
                    }
                }
            }
        }
    }
}
