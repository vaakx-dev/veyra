pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "../config"
import "../ui" as Ui

PanelWindow {
    id: panel
    required property var weather
    required property var controls
    property bool open: false
    signal appearance()
    signal shortcuts()
    function toggle() { open = !open }
    onOpenChanged: if (open) {
        scroll.contentY = 0
        city.editing = false
        appear.restart()
    }
    SettingsStore { id: store }
    visible: open
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    color: "transparent"

    component Label: Text {
        color: Theme.fg
        font.family: Theme.fontSans
        font.pixelSize: Theme.sizeSm
    }
    component Section: RowLayout {
        required property string glyph
        required property string title
        Layout.fillWidth: true
        Layout.topMargin: 7
        spacing: 8
        UiIcon { name: parent.glyph; color: Theme.fgMuted }
        Label { text: parent.title; font.weight: Font.DemiBold; font.pixelSize: Theme.fontSize }
        Rectangle { Layout.fillWidth: true; height: 1; color: Theme.hairline }
    }
    MouseArea { anchors.fill: parent; onClicked: panel.open = false }
    Rectangle {
        id: sheet
        anchors.right: parent.right
        width: Math.min(358, parent.width)
        height: parent.height
        color: Theme.surface
        focus: true
        Keys.onEscapePressed: panel.open = false
        NumberAnimation { id: appear; target: sheet; property: "opacity"; from: 0.3; to: 1; duration: Theme.motionMs }
        MouseArea { anchors.fill: parent }
        Flickable {
            id: scroll
            anchors.fill: parent
            contentHeight: body.implicitHeight + 36
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ColumnLayout {
                id: body
                x: 18
                y: 18
                width: scroll.width - 36
                spacing: 12
                RowLayout {
                    Label { text: "Settings"; font.weight: Font.DemiBold; font.pixelSize: Theme.sizeXl; Layout.fillWidth: true }
                    Ui.Button { text: "Done"; variant: "ghost"; onClicked: panel.open = false }
                }
                RowLayout {
                    Ui.Button { Layout.fillWidth: true; text: "Appearance"; onClicked: panel.appearance() }
                    Ui.Button { Layout.fillWidth: true; text: "Keyboard shortcuts"; onClicked: panel.shortcuts() }
                }
                Section { title: "Desktop"; glyph: "hardware/display" }
                Ui.LabeledSegmentedControl {
                    title: "Bar position"
                    items: store.barPositions
                    activeId: Config.barPosition
                    onSelected: id => store.setBarPosition(id)
                }
                Ui.SettingsStepperRow {
                    labelText: "Bar height"
                    value: Config.barHeight
                    minimum: 24
                    maximum: 44
                    onDecrement: store.stepBarHeight(-2)
                    onIncrement: store.stepBarHeight(2)
                }
                Ui.LabeledSegmentedControl {
                    title: "Application launcher"
                    items: [{id:"false",label:"Names only"}, {id:"true",label:"With descriptions"}]
                    activeId: String(Config.launcherShowDescriptions)
                    onSelected: id => store.runVeyra([["config","set","launcher.showDescriptions",id]])
                }
                Section { title: "Notifications"; glyph: "communication/bell" }
                Ui.LabeledSegmentedControl {
                    title: "Do not disturb"
                    items: [{id:"false",label:"Off"}, {id:"true",label:"On"}]
                    activeId: String(panel.controls.quiet)
                    onSelected: id => panel.controls.quiet = id === "true"
                }
                Section { title: "Weather"; glyph: "hardware/cloud" }
                CityPicker { id: city; weather: panel.weather }
                Section { title: "Configuration"; glyph: "files/file-code" }
                RowLayout {
                    Repeater {
                        model: [Config.userPath, Theme.userPath]
                        Ui.Button {
                            required property string modelData
                            Layout.fillWidth: true
                            text: modelData.split("/").pop()
                            mono: true
                            onClicked: {
                                Quickshell.execDetached(["ghostty", "-e", "micro", modelData])
                                panel.open = false
                            }
                        }
                    }
                }
                Label { text: store.statusText; visible: !!text; color: Theme.danger; wrapMode: Text.Wrap; Layout.fillWidth: true }
            }
        }
    }
}
