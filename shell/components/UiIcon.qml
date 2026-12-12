import QtQuick
import QtQuick.Controls.impl as Impl
import "../config"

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
