pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import "../../config"
import "../../ui" as Ui
import ".."

Item {
    id: cluster

    required property var sysStatus
    required property var weather
    required property var indicator
    required property string activeHint
    required property real availableWidth
    required property real barHeight

    signal showClock(bool forecast)

    anchors.fill: parent

    Ui.Label {
        anchors.centerIn: parent
        visible: !cluster.indicator.active && !!cluster.activeHint
        text: cluster.activeHint
        width: cluster.availableWidth
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
    }

    Row {
        anchors.centerIn: parent
        visible: !cluster.indicator.active && !cluster.activeHint && cluster.availableWidth >= width
        spacing: 2

        BarTool {
            barHeight: cluster.barHeight
            showHint: false
            implicitWidth: Config.nested("bar", "clock12", false) ? 80 : 52
            label: "Calendar " + cluster.sysStatus.clockTime
            onClicked: cluster.showClock(false)

            contentItem: Ui.Label {
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: cluster.sysStatus.clockTime
                font.weight: Font.Medium
            }
        }

        BarTool {
            id: weatherButton
            barHeight: cluster.barHeight
            showHint: false
            visible: !!cluster.weather.place
            implicitWidth: 26
            label: "Weather " + cluster.weather.temperature
            onClicked: cluster.showClock(true)

            contentItem: Item {
                UiIcon {
                    anchors.centerIn: parent
                    name: cluster.weather.current?.weather_code === 0
                        ? (cluster.weather.current.is_day ? "system/sun" : "system/moon") : "hardware/cloud"
                }

                Ui.Label {
                    anchors.left: parent.right
                    anchors.leftMargin: 5
                    anchors.verticalCenter: parent.verticalCenter
                    visible: weatherButton.hovered || weatherButton.visualFocus
                    text: cluster.weather.temperature
                }
            }
        }
    }

    RowLayout {
        anchors.centerIn: parent
        visible: cluster.indicator.active
        width: Math.min(implicitWidth, cluster.availableWidth)
        clip: true
        spacing: 8

        UiIcon {
            visible: name.length > 0
            name: cluster.indicator.label === "Volume"
                ? (cluster.indicator.muted ? "hardware/mute" : "hardware/volume")
                : cluster.indicator.label === "Brightness" ? "system/sun" : ""
        }

        Ui.Label {
            visible: cluster.indicator.label !== "Volume" && cluster.indicator.label !== "Brightness"
            text: cluster.indicator.label
            elide: Text.ElideRight
        }

        Rectangle {
            visible: cluster.indicator.progress >= 0 && cluster.availableWidth > 134
            implicitWidth: 92
            implicitHeight: 4
            radius: 2
            color: Theme.surfaceAlt

            Rectangle {
                width: parent.width * Math.max(0, Math.min(1, cluster.indicator.progress))
                height: parent.height
                radius: 2
                color: Theme.accent
                Behavior on width { NumberAnimation { duration: Theme.motionMs } }
            }
        }

        Ui.Label {
            visible: text.length > 0
            text: cluster.indicator.detail
            elide: Text.ElideRight
        }
    }
}
