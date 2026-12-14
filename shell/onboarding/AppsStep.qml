pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "../config"
import "../ui" as Ui

ColumnLayout {
    id: root

    required property OnboardingState setup

    anchors.fill: parent
    anchors.margins: 24
    spacing: 12

    RowLayout {
        Layout.fillWidth: true

        ColumnLayout {
            spacing: 2

            Text {
                text: "Optional apps"
                color: Theme.fg
                font.family: Theme.fontSans
                font.pixelSize: Theme.sizeLg
                font.weight: Font.Medium
            }

            Text {
                text: "Select the apps you want to install."
                color: Theme.fgMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.sizeXs
            }
        }

        Item { Layout.fillWidth: true }

        Text {
            text: root.setup.selectedApps.length + " selected"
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
                model: root.setup.appCatalog

                delegate: Rectangle {
                    id: appItem
                    required property var modelData
                    readonly property bool avail: !!appItem.modelData.available
                    readonly property bool checked: appItem.avail && root.setup.isAppSelected(appItem.modelData.id)

                    Layout.fillWidth: true
                    Layout.preferredWidth: 0
                    Layout.preferredHeight: 50
                    implicitHeight: 50
                    radius: Theme.radiusControl
                    color: appItem.checked
                        ? Theme.selection
                        : (appArea.containsMouse && appItem.avail ? Theme.highlight : "transparent")
                    border.color: activeFocus ? Theme.fgMuted : "transparent"
                    border.width: Theme.borderWidth
                    opacity: appItem.avail ? 1.0 : 0.42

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
                            color: appItem.checked ? Theme.fg : "transparent"
                            border.color: appItem.checked ? Theme.fg : Theme.fgSubtle
                            border.width: 1

                            Text {
                                anchors.centerIn: parent
                                text: "✓"
                                color: Theme.onAccent
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                visible: appItem.checked
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            Text {
                                Layout.fillWidth: true
                                text: appItem.modelData.name
                                color: Theme.fg
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.fontSize
                                font.weight: Font.Medium
                                elide: Text.ElideRight
                            }

                            Text {
                                Layout.fillWidth: true
                                text: appItem.avail ? appItem.modelData.description : "Unavailable"
                                color: Theme.fgSubtle
                                font.family: Theme.fontSans
                                font.pixelSize: 10
                                elide: Text.ElideRight
                            }
                        }

                        Ui.Badge {
                            text: appItem.avail ? appItem.modelData.method : "n/a"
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
                        enabled: appItem.avail
                        cursorShape: appItem.avail ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: root.setup.toggleApp(appItem.modelData.id)
                    }
                }
            }
        }
    }
}
