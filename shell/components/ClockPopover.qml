pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "../config"
import "../ui" as Ui

PanelWindow {
    id: panel

    required property var weather
    property bool open: false
    property bool forecast: false
    property date today: new Date()
    property date month: today

    readonly property bool sunday: Config.nested("region", "week", "Monday") === "Sunday"
    readonly property int offset: (new Date(month.getFullYear(), month.getMonth(), 1).getDay() + (sunday ? 0 : 6)) % 7

    function showWeather(value) {
        forecast = value
        today = new Date()
        month = today
        city.editing = false
        open = true
        appear.restart()
    }

    function step(n) {
        month = new Date(month.getFullYear(), month.getMonth() + n, 1)
    }

    Timer {
        running: panel.open && !panel.forecast
        interval: 30000
        repeat: true
        onTriggered: {
            const now = new Date()
            if (panel.month.toDateString() === panel.today.toDateString()) panel.month = now
            panel.today = now
        }
    }

    visible: open
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"

    MouseArea { anchors.fill: parent; onClicked: panel.open = false }

    Rectangle {
        id: card
        anchors.horizontalCenter: parent.horizontalCenter
        y: Config.barPosition === "bottom" ? parent.height - height - Config.barHeight - 8 : Config.barHeight + 8
        width: 310
        height: body.implicitHeight + 28
        color: Theme.surface
        radius: Theme.radius
        focus: true
        Keys.onEscapePressed: panel.open = false
        NumberAnimation { id: appear; target: card; property: "opacity"; from: 0; to: 1; duration: Theme.motionMs }

        MouseArea { anchors.fill: parent }

        ColumnLayout {
            id: body
            x: 14
            y: 14
            width: parent.width - 28
            spacing: 10

            RowLayout {
                visible: !panel.forecast
                spacing: 3

                Ui.Label {
                    Layout.fillWidth: true
                    text: Qt.formatDate(panel.month, "MMMM yyyy")
                    font.pixelSize: Theme.sizeLg
                    font.weight: Font.DemiBold
                }

                Ui.Button { text: "Today"; compact: true; variant: "ghost"; onClicked: panel.month = panel.today }

                Repeater {
                    model: [-1, 1]

                    Ui.Button {
                        id: arrow
                        required property int modelData
                        compact: true
                        variant: "ghost"
                        Layout.preferredWidth: targetHeight
                        Accessible.name: modelData < 0 ? "Previous month" : "Next month"
                        onClicked: panel.step(modelData)

                        UiIcon {
                            anchors.centerIn: parent
                            name: arrow.modelData < 0 ? "navigation/chevron-left" : "navigation/chevron-right"
                            color: arrow.hovered ? Theme.fg : Theme.fgMuted
                        }
                    }
                }
            }

            Grid {
                visible: !panel.forecast
                columns: 7
                spacing: 3

                Repeater {
                    model: 49

                    Rectangle {
                        required property int index
                        readonly property date dateValue: new Date(panel.month.getFullYear(), panel.month.getMonth(), index - 6 - panel.offset)
                        readonly property bool current: index >= 7 && dateValue.toDateString() === panel.today.toDateString()
                        readonly property bool inMonth: dateValue.getMonth() === panel.month.getMonth()
                        width: 37
                        height: 28
                        radius: Theme.radiusControl
                        color: current ? Theme.accent : "transparent"

                        Ui.Label {
                            anchors.centerIn: parent
                            text: parent.index < 7
                                ? ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"][(parent.index + (panel.sunday ? 6 : 0)) % 7]
                                : String(parent.dateValue.getDate())
                            color: parent.current ? Theme.onAccent
                                : parent.index < 7 ? Theme.fgMuted
                                : parent.inMonth ? Theme.fg : Theme.fgSubtle
                            opacity: parent.index >= 7 && !parent.inMonth ? 0.55 : 1
                        }
                    }
                }
            }

            CityPicker { id: city; visible: panel.forecast; weather: panel.weather }

            ColumnLayout {
                visible: panel.forecast && !!panel.weather.place && !city.editing
                Layout.fillWidth: true
                spacing: 9
                readonly property var now: panel.weather.current

                Ui.Label {
                    visible: !!parent.now
                    font.pixelSize: Theme.sizeXl
                    text: parent.now ? panel.weather.temperature + "   " + panel.weather.condition(parent.now.weather_code) : ""
                }

                Ui.Label {
                    visible: !!parent.now
                    muted: true
                    text: parent.now
                        ? "Feels like " + panel.weather.degrees(parent.now.apparent_temperature) + "°    Wind " + Math.round(parent.now.wind_speed_10m) + " km/h"
                        : ""
                }

                Ui.Rule {}

                RowLayout {
                    visible: !!panel.weather.daily

                    Ui.Label { text: "Forecast"; muted: true; Layout.fillWidth: true; font.pixelSize: Theme.sizeXs }

                    Repeater {
                        model: ["Rain", "Low", "High"]

                        Ui.Label {
                            required property string modelData
                            text: modelData
                            Layout.preferredWidth: 32
                            horizontalAlignment: Text.AlignRight
                            muted: true
                            font.pixelSize: Theme.sizeXs
                        }
                    }
                }

                Repeater {
                    model: panel.weather.daily?.time || []

                    RowLayout {
                        required property int index
                        required property string modelData
                        readonly property var days: panel.weather.daily
                        Layout.fillWidth: true

                        Ui.Label { Layout.preferredWidth: 50; text: parent.index ? Qt.formatDate(new Date(parent.modelData + "T12:00:00"), "ddd") : "Today" }
                        Ui.Label { Layout.fillWidth: true; text: panel.weather.condition(parent.days.weather_code[parent.index]); elide: Text.ElideRight }
                        Ui.Label { muted: true; text: (parent.days.precipitation_probability_max[parent.index] ?? "–") + "%" }
                        Ui.Label { Layout.preferredWidth: 32; horizontalAlignment: Text.AlignRight; muted: true; text: panel.weather.degrees(parent.days.temperature_2m_min[parent.index]) + "°" }
                        Ui.Label { Layout.preferredWidth: 32; horizontalAlignment: Text.AlignRight; text: panel.weather.degrees(parent.days.temperature_2m_max[parent.index]) + "°" }
                    }
                }

                RowLayout {
                    Ui.Label {
                        Layout.fillWidth: true
                        muted: true
                        font.pixelSize: Theme.sizeXs
                        text: panel.weather.error || "Open-Meteo  ·  " + (panel.weather.current?.time.slice(-5) || "Loading…")
                    }

                    Ui.Button { text: "Refresh"; compact: true; variant: "ghost"; enabled: !panel.weather.loading; onClicked: panel.weather.refresh() }
                }
            }
        }
    }
}
