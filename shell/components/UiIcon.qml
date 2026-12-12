import QtQuick
import QtQuick.Controls.impl as Impl
import "../config"

// Use Qt's mask tint so currentColor SVGs work with both palettes and software rendering.
Item {
    id: icon
    property string name: ""
    property color color: Theme.fg
    implicitWidth: 16
    implicitHeight: 16

    Impl.ColorImage {
        anchors.fill: parent
        source: icon.name ? Qt.resolvedUrl("../icons/" + icon.name + ".svg") : ""
        sourceSize.width: Math.ceil(icon.width * Screen.devicePixelRatio)
        sourceSize.height: Math.ceil(icon.height * Screen.devicePixelRatio)
        fillMode: Image.PreserveAspectFit
        color: icon.color
    }
}
