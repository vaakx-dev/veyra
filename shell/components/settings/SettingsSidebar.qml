pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import "../../config"
import "../../ui" as Ui
import ".."

Rectangle {
    id: sidebar

    required property var pages
    required property int page
    required property string query
    required property var results
    required property real panelWidth
    required property var isSupported

    readonly property string searchText: search.text

    signal navigateRequested(int index, var row)
    signal appearanceRequested()

    function clearSearch() {
        search.setText("")
    }

    function focusSearch() {
        search.inputItem.forceActiveFocus()
        search.inputItem.selectAll()
    }

    color: Theme.surface
    Layout.fillHeight: true
    Layout.preferredWidth: panelWidth < 820 ? 191 : 220

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 10
        spacing: 9

        RowLayout {
            Layout.leftMargin: 8
            Layout.topMargin: 8
            Layout.bottomMargin: 6
            spacing: 10
            UiIcon { name: "system/settings"; implicitWidth: 20; implicitHeight: 20 }
            SettingsLabel { text: "Settings"; font.pixelSize: Theme.sizeLg; font.weight: Font.DemiBold }
        }

        Ui.TextField {
            id: search
            Layout.leftMargin: 4
            Layout.rightMargin: 4
            placeholder: "Search settings"
            fontSize: Theme.sizeSm
            fillColor: Theme.bg
            idleBorderColor: "transparent"
            onAccepted: {
                const result = sidebar.results[0]
                if (result) sidebar.navigateRequested(result.i, result.j)
            }
        }

        Flickable {
            id: rail
            Layout.fillHeight: true
            Layout.fillWidth: true
            contentHeight: menu.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            property real hoverY: 0
            property bool tracking: false

            HoverHandler { onHoveredChanged: if (!hovered) rail.tracking = false }

            Rectangle {
                y: rail.hoverY
                width: rail.width
                height: 34
                color: Theme.highlight
                radius: Theme.radiusControl
                opacity: rail.tracking ? 1 : 0
                Behavior on y { enabled: rail.tracking; Ui.SlideMotion {} }
                Behavior on opacity { NumberAnimation { duration: Theme.motionMs / 2 } }
            }

            Column {
                id: menu
                width: rail.width
                spacing: 3

                Repeater {
                    model: sidebar.pages
                    delegate: Column {
                        id: category
                        required property int index
                        required property var modelData
                        visible: sidebar.isSupported(index)
                        width: menu.width

                        Item {
                            visible: !!category.modelData.divider
                            width: parent.width
                            height: 17
                            Rectangle {
                                anchors.centerIn: parent
                                width: parent.width - 18
                                height: 1
                                color: Theme.hairline
                            }
                        }

                        SettingsNavButton {
                            width: parent.width
                            text: category.modelData.title
                            glyph: category.modelData.icon
                            selected: sidebar.page === category.index && !sidebar.query
                            inRail: true
                            onHoveredChanged: if (hovered) {
                                rail.hoverY = category.y + y
                                rail.tracking = true
                            }
                            onClicked: sidebar.navigateRequested(category.index, undefined)
                            onVisualFocusChanged: if (visualFocus) {
                                const top = category.y + y
                                rail.contentY = Math.max(0, Math.min(top, Math.max(rail.contentY, top + height - rail.height)))
                            }
                        }
                    }
                }
            }
        }

        SettingsNavButton {
            Layout.fillWidth: true
            glyph: "system/contrast"
            text: "Appearance"
            onClicked: sidebar.appearanceRequested()
        }
    }
}
