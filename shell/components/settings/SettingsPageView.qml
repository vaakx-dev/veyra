pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import "../../config"
import "../../ui" as Ui

Item {
    id: view

    required property var pages
    required property int page
    required property string pageKey
    required property string query
    required property var results
    required property var entries
    required property var display
    required property var weather
    required property string statusText

    signal closeRequested()
    signal navigateRequested(int index, var row)

    function resetScroll() {
        scroll.contentY = 0
        showPage.restart()
    }

    function scrollToRow(row) {
        Qt.callLater(() => {
            const item = lines.itemAt(row) as SettingLine
            if (!item) return
            scroll.contentY = Math.max(0, Math.min(item.y - 55, scroll.contentHeight - scroll.height))
            item.flash()
        })
    }

    Layout.fillHeight: true
    Layout.fillWidth: true

    Flickable {
        id: scroll
        anchors.fill: parent
        contentHeight: pageContent.implicitHeight + 54
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Controls.ScrollBar.vertical: Controls.ScrollBar {}

        ColumnLayout {
            id: pageContent
            y: 24
            width: Math.min(750, scroll.width - (scroll.width < 600 ? 36 : 72))
            x: (scroll.width - width) / 2
            spacing: 0

            NumberAnimation {
                id: showPage
                target: pageContent
                property: "y"
                from: 28
                to: 24
                duration: Theme.motionMs
                easing.type: Easing.OutCubic
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.bottomMargin: view.pageKey === "display" ? 18 : 4

                SettingsLabel {
                    Layout.fillWidth: true
                    text: view.query ? "Search results" : view.pages[view.page].title
                    font.pixelSize: Theme.sizeXl
                    font.weight: Font.DemiBold
                }

                Ui.Button { text: "Done"; variant: "ghost"; onClicked: view.closeRequested() }
            }

            SettingsLabel {
                visible: view.query.length > 0 && !view.results.length
                text: "No matching settings"
                color: Theme.fgMuted
            }

            Repeater {
                model: view.results
                delegate: SettingsNavButton {
                    required property var modelData
                    Layout.fillWidth: true
                    glyph: view.pages[modelData.i].icon
                    text: modelData.name + (modelData.j === undefined ? "" : "   /   " + view.pages[modelData.i].title)
                    onClicked: view.navigateRequested(modelData.i, modelData.j)
                }
            }

            DisplayPreviewCard {
                visible: view.pageKey === "display" && !view.query && !!view.display.current
                display: view.display
                maxPreviewWidth: pageContent.width * 0.4
            }

            SettingsLabel {
                visible: view.pageKey === "display" && !!view.display.error
                text: view.display.error
                color: Theme.danger
                Layout.fillWidth: true
                wrapMode: Text.Wrap
            }

            Repeater {
                id: lines
                model: view.entries.length
                delegate: SettingLine {
                    required property int index
                    entry: view.entries[index] || ({})
                    weather: view.weather
                    onApplyDisplay: view.display.preview()
                    onDiscardDisplay: view.display.select(view.display.index)
                }
            }
        }
    }

    Rectangle {
        visible: !!view.statusText
        anchors.bottom: parent.bottom
        width: parent.width
        height: 36
        color: Theme.surface

        SettingsLabel {
            anchors.centerIn: parent
            text: view.statusText
            color: view.statusText === "Saved" ? Theme.fg : Theme.danger
        }
    }
}
