import QtQuick
import QtQuick.Layouts
import Quickshell
import "../config"

PanelWindow {
    id: osd

    property bool active: false
    property string label: ""
    property string detail: ""

    function show(nextLabel, nextDetail) {
        label = nextLabel
        detail = nextDetail
        active = true
        hideTimer.restart()
    }

    visible: active
    anchors {
        bottom: true
    }
    margins {
        bottom: 48
    }
    implicitWidth: Math.max(200, osdRow.implicitWidth + Theme.paddingLg * 2)
    implicitHeight: 40
    color: "transparent"

    Timer {
        id: hideTimer
        interval: Config.osdTimeoutMs
        repeat: false
        onTriggered: osd.active = false
    }

    Rectangle {
        anchors.fill: parent
        radius: Theme.radiusMd
        color: Theme.surface
        border.color: Theme.border
        border.width: Theme.borderWidth

        RowLayout {
            id: osdRow
            anchors.centerIn: parent
            spacing: Theme.gap

            Text {
                text: osd.label
                color: Theme.fg
                font.family: Theme.uiFamily
                font.pixelSize: Theme.sizeSm
                font.weight: Font.Medium
            }

            Text {
                text: osd.detail
                color: Theme.fgMuted
                font.family: Theme.monoFamily
                font.pixelSize: Theme.sizeXs
            }
        }
    }
}
