pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import "../config"

Variants {
    model: Quickshell.screens

    Scope {
        id: screenEdges
        required property var modelData

        component EdgeStrip: PanelWindow {
            required property bool isLeft

            screen: screenEdges.modelData
            anchors {
                left: isLeft
                right: !isLeft
                top: true
                bottom: true
            }
            margins {
                top: Config.barPosition !== "bottom" ? Config.barHeight : 0
                bottom: Config.barPosition === "bottom" ? Config.barHeight : 0
            }
            implicitWidth: 1
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            color: "transparent"

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton
                onClicked: Quickshell.execDetached([
                    "niri", "msg", "action",
                    isLeft ? "focus-column-left" : "focus-column-right"
                ])
            }
        }

        EdgeStrip { isLeft: true }
        EdgeStrip { isLeft: false }
    }
}
