import QtQuick
import QtQuick.Layouts
import "../../ui" as Ui

RowLayout {
    id: editor

    required property var entry
    required property real rowWidth

    Ui.TextField {
        id: field
        property bool dirty: false
        onEdited: dirty = text.trim() !== value
        onValueChanged: dirty = false
        Layout.preferredWidth: Math.min(230, editor.rowWidth * 0.40)
        value: String(editor.entry.value ?? "")
        placeholder: editor.entry.placeholder || ""
        Accessible.name: editor.entry.label
        onAccepted: if (save.enabled) editor.entry.apply(text.trim())
    }

    Ui.Button {
        id: save
        text: "Save"
        enabled: field.dirty
        onClicked: editor.entry.apply(field.text.trim())
    }
}
