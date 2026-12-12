pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import "../config"
import "../ui" as Ui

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
    component Label: Text {
        textFormat: Text.PlainText
        font.family: Theme.fontSans
        font.pixelSize: Theme.fontSize
        color: Theme.fg
        elide: Text.ElideRight
        verticalAlignment: Text.AlignVCenter
    }
    Loader {
        id: loader
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        sourceComponent: {
            switch (line.entry.kind) {
            case "section": return section
            case "city": return city
            case "step": return step
            case "apply": return apply
            default: return ordinary
            }
        }
    }
    Component {
        id: section
        Label {
            text: line.entry.label || ""
            color: Theme.fgMuted
            font.pixelSize: Theme.sizeSm
            font.weight: Font.Medium
            topPadding: 12
        }
    }
    Component { id: city; CityPicker { weather: line.weather } }
    Component {
        id: step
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
        id: apply
        RowLayout {
            Item { Layout.fillWidth: true }
            Ui.Button { text: "Discard"; variant: "ghost"; onClicked: line.discardDisplay() }
            Ui.Button { text: "Try changes"; variant: "primary"; onClicked: line.applyDisplay() }
        }
    }
    Component {
        id: ordinary
        RowLayout {
            spacing: 10
            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 110
                spacing: 3
                Label { Layout.fillWidth: true; text: line.entry.label || ""; wrapMode: Text.Wrap }
                Label { Layout.fillWidth: true; visible: !!text; text: line.entry.hint || ""; color: Theme.fgMuted; font.pixelSize: Theme.sizeXs; wrapMode: Text.Wrap }
            }
            Loader {
                Layout.maximumWidth: line.controlLimit
                Layout.preferredWidth: line.segmented ? line.segmentWidth : implicitWidth
                sourceComponent: {
                    switch (line.entry.kind) {
                    case "choice": return line.segmented ? choices : dropdown
                    case "edit": return editor
                    case "forget": return forget
                    case "link": return link
                    case "toggle": return toggle
                    case "level": return level
                    default: return fact
                    }
                }
            }
        }
    }
    Component {
        id: editor
        RowLayout {
            Ui.TextField {
                id: field
                property bool dirty: false
                onEdited: dirty = text.trim() !== value
                onValueChanged: dirty = false
                Layout.preferredWidth: Math.min(230,line.width*0.40)
                value: String(line.entry.value ?? "")
                placeholder: line.entry.placeholder || ""
                Accessible.name: line.entry.label
                onAccepted: if (save.enabled) line.entry.apply(text.trim())
            }
            Ui.Button {
                id: save
                text: "Save"
                enabled: field.dirty
                onClicked: line.entry.apply(field.text.trim())
            }
        }
    }
    Component {
        id: fact
        Label { text: String(line.entry.value ?? ""); color: Theme.fgMuted; font.pixelSize: Theme.sizeSm; wrapMode: Text.Wrap }
    }
    Component {
        id: forget
        Ui.Button {
            property bool armed: false
            text: armed ? "Confirm removal" : "Forget"
            onClicked: if (armed) line.entry.apply(); else armed=true
            onActiveFocusChanged: if (!activeFocus) armed=false
        }
    }
    Component {
        id: link
        Ui.Button { text: String(line.entry.value); onClicked: line.entry.apply() }
    }
    Component {
        id: choices
        Ui.LabeledSegmentedControl {
            track: Theme.surface
            accessibleTitle: line.entry.label
            items: (line.entry.options || []).map(v=>({id:v,label:v}))
            activeId: String(line.entry.value)
            onSelected: id => line.entry.apply(id)
        }
    }
    Component {
        id: dropdown
        Controls.ComboBox {
            id: combo
            implicitWidth: Math.min(270, line.width*0.6)
            implicitHeight: 32
            model: line.entry.options || []
            currentIndex: model.indexOf(line.entry.value)
            Accessible.name: line.entry.label
            onActivated: index => line.entry.apply(model[index])
            background: Rectangle { color: Theme.surface; radius: Theme.radiusControl; border.color: combo.visualFocus ? Theme.fgMuted : "transparent" }
            contentItem: Label { leftPadding: 8; rightPadding: 24; text: combo.displayText; font.pixelSize: Theme.sizeSm }
            indicator: UiIcon { anchors.right: parent.right; anchors.rightMargin: 6; anchors.verticalCenter: parent.verticalCenter; name: "navigation/chevron-down" }
            delegate: Controls.ItemDelegate {
                id: option
                required property string modelData
                required property int index
                width: combo.width-8
                height: 34
                contentItem: Label { text: option.modelData; font.pixelSize: Theme.sizeSm }
                background: Rectangle {
                    radius: Theme.radiusControl
                    color: option.index===combo.currentIndex ? Theme.selection : option.hovered || option.index===combo.highlightedIndex ? Theme.highlight : "transparent"
                }
            }
            popup: Controls.Popup {
                y: combo.height + 3
                width: combo.width
                padding: 4
                implicitHeight: Math.min(225,list.contentHeight+8)
                background: Rectangle { color: Theme.surface; radius: Theme.radius }
                contentItem: ListView {
                    id: list
                    clip: true
                    model: combo.delegateModel
                    spacing: 3
                    currentIndex: combo.highlightedIndex
                }
            }
        }
    }
    Component {
        id: toggle
        Controls.Button {
            id: button
            implicitWidth: 34
            implicitHeight: 30
            Accessible.name: line.entry.label
            Accessible.role: Accessible.CheckBox
            Accessible.checked: !!line.entry.value
            onClicked: line.entry.apply(!line.entry.value)
            background: Item {
                Rectangle {
                    anchors.centerIn: parent
                    width: 34; height: 20; radius: 10
                    color: line.entry.value ? Theme.accent : Theme.surfaceHover
                    border.color: button.visualFocus ? Theme.fgMuted : "transparent"
                    Rectangle {
                        x: line.entry.value ? 17 : 3
                        y: 3
                        width: 14; height: 14; radius: 7
                        color: line.entry.value ? Theme.onAccent : Theme.fgMuted
                        Behavior on x { Ui.SlideMotion {} }
                    }
                }
            }
        }
    }
    Component {
        id: level
        RowLayout {
            Controls.Slider {
                id: slider
                Accessible.name: line.entry.label
                implicitWidth: Math.min(210,line.width*0.4)
                implicitHeight: 30
                from: 0; to: 100; stepSize: 1
                value: Number(line.entry.value)
                onPressedChanged: if (!pressed && line.entry.kind === "level") line.entry.apply(Math.round(value))
                onMoved: if (!pressed) line.entry.apply(Math.round(value))
                background: Rectangle {
                    x: slider.leftPadding
                    y: (slider.height-height)/2
                    width: slider.availableWidth
                    height: 4; radius: 2; color: Theme.surfaceHover
                    Rectangle { height: 4; radius: 2; width: parent.width*slider.position; color: Theme.accent }
                }
                handle: Rectangle {
                    x: slider.leftPadding+slider.position*(slider.availableWidth-width)
                    y: (slider.height-height)/2
                    implicitWidth: 15; implicitHeight: 15; radius: 8
                    color: Theme.accent
                    scale: slider.visualFocus || slider.pressed ? 1.15 : 1
                }
            }
            Label { Layout.preferredWidth: 41; horizontalAlignment: Text.AlignRight; color: Theme.fgMuted; text: Math.round(slider.value)+"%"; font.pixelSize: Theme.sizeSm }
        }
    }
}
