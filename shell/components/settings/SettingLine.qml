pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import "../../config"
import "../../ui" as Ui
import ".."

Item {
    id: line

    required property var entry
    required property var weather

    signal applyDisplay()
    signal discardDisplay()

    Layout.fillWidth: true
    visible: !entry.hidden
    implicitHeight: Math.max(entry.kind === "section" ? 47 : 52, loader.implicitHeight + 12)

    function flash() { pulse.restart() }

    FontMetrics {
        id: optionMetrics
        font.family: Theme.fontSans
        font.pixelSize: Theme.sizeSm
        font.weight: Font.Medium
    }

    readonly property real controlLimit: width * 0.68
    readonly property real segmentWidth: {
        if (entry.kind !== "choice") return 0
        const widths = entry.options.map(label => optionMetrics.advanceWidth(label))
        const cell = Math.ceil(Math.max(...widths)) + 22
        return Math.max(144, cell * widths.length)
    }
    readonly property bool segmented: entry.kind === "choice"
        && entry.options.length <= 5 && segmentWidth <= controlLimit

    Rectangle {
        id: highlight
        anchors.fill: parent
        opacity: 0
        color: Theme.highlight
        radius: Theme.radiusControl
        NumberAnimation { id: pulse; property: "opacity"; target: highlight; from: 1; to: 0; duration: Theme.motionMs ? 750 : 0 }
    }

    Rectangle {
        anchors.bottom: parent.bottom
        height: 1
        width: parent.width
        color: Theme.hairline
        opacity: line.entry.kind === "section" ? 1 : 0.45
    }

    Loader {
        id: loader
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        sourceComponent: {
            switch (line.entry.kind) {
            case "section": return sectionComp
            case "city": return cityComp
            case "step": return stepComp
            case "apply": return applyComp
            default: return ordinaryComp
            }
        }
    }

    Component {
        id: sectionComp
        SettingsLabel {
            text: line.entry.label || ""
            color: Theme.fgMuted
            font.pixelSize: Theme.sizeSm
            font.weight: Font.Medium
            topPadding: 12
        }
    }

    Component { id: cityComp; CityPicker { weather: line.weather } }

    Component {
        id: stepComp
        Ui.SettingsStepperRow {
            labelText: line.entry.label
            value: line.entry.kind === "step" ? line.entry.value : 0
            minimum: line.entry.min ?? 0
            maximum: line.entry.max ?? 0
            onIncrement: line.entry.apply(1)
            onDecrement: line.entry.apply(-1)
        }
    }

    Component {
        id: applyComp
        RowLayout {
            Item { Layout.fillWidth: true }
            Ui.Button { text: "Discard"; variant: "ghost"; onClicked: line.discardDisplay() }
            Ui.Button { text: "Try changes"; variant: "primary"; onClicked: line.applyDisplay() }
        }
    }

    Component {
        id: ordinaryComp
        RowLayout {
            spacing: 10
            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 110
                spacing: 3
                SettingsLabel { Layout.fillWidth: true; text: line.entry.label || ""; wrapMode: Text.Wrap }
                SettingsLabel {
                    Layout.fillWidth: true
                    visible: !!text
                    text: line.entry.hint || ""
                    color: Theme.fgMuted
                    font.pixelSize: Theme.sizeXs
                    wrapMode: Text.Wrap
                }
            }
            Loader {
                Layout.maximumWidth: line.controlLimit
                Layout.preferredWidth: line.segmented ? line.segmentWidth : implicitWidth
                sourceComponent: {
                    switch (line.entry.kind) {
                    case "choice": return line.segmented ? choicesComp : dropdownComp
                    case "edit": return editorComp
                    case "forget": return forgetComp
                    case "link": return linkComp
                    case "toggle": return toggleComp
                    case "level": return sliderComp
                    default: return factComp
                    }
                }
            }
        }
    }

    Component { id: editorComp; SettingEditor { entry: line.entry; rowWidth: line.width } }
    Component { id: dropdownComp; SettingDropdown { entry: line.entry; rowWidth: line.width } }
    Component { id: toggleComp; SettingToggle { entry: line.entry } }
    Component { id: sliderComp; SettingSlider { entry: line.entry; rowWidth: line.width } }
    Component { id: linkComp; Ui.Button { text: String(line.entry.value); onClicked: line.entry.apply() } }
    Component {
        id: factComp
        SettingsLabel { text: String(line.entry.value ?? ""); color: Theme.fgMuted; font.pixelSize: Theme.sizeSm; wrapMode: Text.Wrap }
    }
    Component {
        id: forgetComp
        Ui.Button {
            property bool armed: false
            text: armed ? "Confirm removal" : "Forget"
            onClicked: if (armed) line.entry.apply(); else armed = true
            onActiveFocusChanged: if (!activeFocus) armed = false
        }
    }
    Component {
        id: choicesComp
        Ui.LabeledSegmentedControl {
            track: Theme.surface
            accessibleTitle: line.entry.label
            items: (line.entry.options || []).map(v => ({ id: v, label: v }))
            activeId: String(line.entry.value)
            onSelected: id => line.entry.apply(id)
        }
    }
}
