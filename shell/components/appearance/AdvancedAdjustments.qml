pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import "../../config"
import "../../ui" as Ui

ColumnLayout {
    id: controls

    required property var store
    readonly property bool durationFocused: durationInput.activeFocus
    signal focusClose()

    Layout.fillWidth: true
    spacing: 14

    Ui.LabeledSegmentedControl {
        title: "Additional themes"
        items: controls.store.presets.slice(3)
        activeId: controls.store.activeThemeId
        onSelected: id => controls.store.applyPreset(id)
    }

    Ui.LabeledSegmentedControl {
        title: "Density"
        items: controls.store.layoutPresets
        activeId: controls.store.activeLayoutId
        onSelected: id => controls.store.applyLayoutPreset(id)
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 2

        Ui.SettingsStepperRow {
            labelText: "Text size"
            value: Theme.fontSize
            minimum: 11
            maximum: 16
            onDecrement: controls.store.stepFontSize(-1)
            onIncrement: controls.store.stepFontSize(1)
        }

        Ui.SettingsStepperRow {
            labelText: "Control corners"
            value: Theme.radiusControl
            minimum: 0
            maximum: 12
            onDecrement: controls.store.stepCornerRadius(-1)
            onIncrement: controls.store.stepCornerRadius(1)
        }

        Ui.SettingsStepperRow {
            labelText: "Window gaps"
            value: Theme.gap
            minimum: 0
            maximum: 16
            onDecrement: controls.store.stepGaps(-1)
            onIncrement: controls.store.stepGaps(1)
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        Ui.LabeledSegmentedControl {
            title: "Motion"
            items: [{id: "0", label: "Off"}, {id: "120", label: "120"}, {id: "320", label: "320"}]
            activeId: durationInput.activeFocus ? durationInput.text : String(Theme.motionMs)
            onSelected: id => controls.store.setMotion(Number(id))
        }

        Rectangle {
            Layout.alignment: Qt.AlignBottom
            implicitHeight: Math.max(34, Theme.fontSize + 20)
            implicitWidth: 92
            color: "transparent"
            radius: Theme.radiusControl
            border.color: durationInput.activeFocus ? Theme.fgMuted : Theme.border

            RowLayout {
                anchors.fill: parent
                anchors.margins: 8
                spacing: 4

                TextInput {
                    id: durationInput
                    Layout.fillWidth: true
                    Accessible.name: "Custom motion duration in milliseconds"
                    inputMethodHints: Qt.ImhDigitsOnly
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.sizeSm
                    text: String(Theme.motionMs)
                    color: Theme.fg
                    selectionColor: Theme.selection
                    selectedTextColor: Theme.fg
                    horizontalAlignment: TextInput.AlignRight
                    activeFocusOnTab: true
                    selectByMouse: true
                    clip: true
                    validator: RegularExpressionValidator { regularExpression: /[0-9]{1,6}/ }
                    onEditingFinished: if (acceptableInput) controls.store.setMotion(Number(text))
                    Keys.onEscapePressed: {
                        text = Qt.binding(() => String(Theme.motionMs))
                        controls.focusClose()
                    }
                    onActiveFocusChanged: {
                        if (activeFocus) selectAll()
                        else if (!acceptableInput) text = Qt.binding(() => String(Theme.motionMs))
                    }
                }

                Ui.Label { text: "ms"; muted: true }
            }
        }
    }
}
