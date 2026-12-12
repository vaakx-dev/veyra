import QtQuick
import QtQuick.Layouts
import "../config"

LabeledSegmentedControl {
    id: segmented
    property alias options: segmented.items
    property alias currentId: segmented.activeId
    Layout.fillWidth: false
    Layout.preferredWidth: 190
    track: Theme.surfaceAlt
}
