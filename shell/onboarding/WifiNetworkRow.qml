pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "../config"
import "../ui" as Ui

Rectangle {
    id: row

    required property var network
    property bool stepVisible: false
    property string selectedSsid: ""
    property string wifiPassword: ""
    property bool wifiConnecting: false

    signal ssidSelected(string ssid)
    signal wifiPasswordEdited(string password)
    signal connectRequested(string ssid, string password)

    readonly property string ssid: String(row.network.ssid || "")
    readonly property int sig: Number(row.network.signal || 0)
    readonly property bool secured: row.network.secured !== undefined
        ? !!row.network.secured
        : (String(row.network.security || "").length > 0 && String(row.network.security || "").toLowerCase() !== "open")
    readonly property bool isActive: !!(row.network.active || row.network.connected)
    readonly property bool expanded: row.selectedSsid === row.ssid && row.ssid.length > 0

    height: row.expanded ? 78 : 38
    radius: Theme.radiusControl
    color: row.expanded ? Theme.selection : (wifiItemArea.containsMouse ? Theme.highlight : "transparent")
    border.color: row.expanded ? Theme.borderFocus : (row.isActive ? Theme.border : "transparent")
    border.width: Theme.borderWidth

    Behavior on color { ColorAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        anchors.topMargin: 8
        anchors.bottomMargin: 8
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Text {
                Layout.fillWidth: true
                text: row.ssid || "(Hidden network)"
                color: Theme.fg
                font.family: Theme.fontSans
                font.pixelSize: Theme.fontSize
                font.weight: row.isActive ? Font.Medium : Font.Normal
                elide: Text.ElideRight
            }

            Text {
                visible: row.isActive
                text: "Connected"
                color: Theme.success
                font.family: Theme.fontMono
                font.pixelSize: Theme.sizeXs
            }

            Text {
                text: row.secured ? "Secured" : "Open"
                color: Theme.fgSubtle
                font.family: Theme.fontMono
                font.pixelSize: Theme.sizeXs
            }

            Text {
                text: row.sig + "%"
                color: Theme.fgMuted
                font.family: Theme.fontMono
                font.pixelSize: Theme.sizeXs
                Layout.preferredWidth: 34
                horizontalAlignment: Text.AlignRight
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            visible: row.expanded

            Ui.TextField {
                id: wifiPwField
                Layout.fillWidth: true
                fieldHeight: 30
                cornerRadius: Theme.radiusInner
                fontSize: Theme.sizeSm
                echoMode: TextInput.Password
                placeholder: row.secured ? "Wi-Fi password" : "No password required"
                value: row.wifiPassword
                tabFocus: row.stepVisible && row.expanded
                onEdited: function(v) { row.wifiPasswordEdited(v) }
                onAccepted: row.connectRequested(row.ssid, row.wifiPassword)
            }

            Ui.Button {
                variant: "primary"
                text: row.wifiConnecting ? "..." : "Connect"
                enabled: !row.wifiConnecting
                tabFocus: row.stepVisible && row.expanded
                cornerRadius: Theme.radiusInner
                implicitWidth: 84
                implicitHeight: 30
                Layout.preferredWidth: 84
                Layout.preferredHeight: 30
                onClicked: row.connectRequested(row.ssid, row.wifiPassword)
            }
        }
    }

    MouseArea {
        id: wifiItemArea
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: 38
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            if (row.selectedSsid === row.ssid) {
                row.ssidSelected("")
            } else {
                row.ssidSelected(row.ssid)
                row.wifiPasswordEdited("")
                if (!row.secured) {
                    row.connectRequested(row.ssid, "")
                } else {
                    Qt.callLater(function() { wifiPwField.inputItem.forceActiveFocus() })
                }
            }
        }
    }
}
