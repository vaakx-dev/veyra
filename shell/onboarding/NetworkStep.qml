import QtQuick
import QtQuick.Layouts
import "../config"
import "../ui" as Ui

ColumnLayout {
    id: root

    property bool networkOnline: false
    property string networkType: ""
    property string networkSsid: ""
    property bool wifiScanning: false
    property bool wifiConnecting: false
    property string wifiStatusMessage: ""
    property bool wifiStatusError: false
    property var wifiNetworks: []
    property string selectedSsid: ""
    property string wifiPassword: ""

    signal refreshRequested()
    signal ssidSelected(string ssid)
    signal wifiPasswordEdited(string password)
    signal connectRequested(string ssid, string password)

    anchors.fill: parent
    anchors.margins: 24
    spacing: 14

    RowLayout {
        Layout.fillWidth: true
        spacing: 10

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            Text {
                text: "Network"
                color: Theme.fg
                font.family: Theme.fontSans
                font.pixelSize: Theme.sizeLg
                font.weight: Font.Medium
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Rectangle {
                    implicitWidth: 6
                    implicitHeight: 6
                    Layout.preferredWidth: 6
                    Layout.preferredHeight: 6
                    radius: 3
                    color: root.networkOnline ? Theme.success : Theme.fgSubtle
                }

                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: root.networkOnline
                        ? ("Connected" + (root.networkType ? " · " + root.networkType : "") + (root.networkSsid ? " (" + root.networkSsid + ")" : ""))
                        : "Offline"
                    color: root.networkOnline ? Theme.fg : Theme.fgMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.sizeSm
                }
            }
        }

        Ui.Button {
            variant: "secondary"
            text: root.wifiScanning ? "Scanning..." : "Refresh"
            enabled: !root.wifiScanning
            tabFocus: root.visible
            Layout.preferredHeight: 30
            implicitHeight: 30
            onClicked: root.refreshRequested()
        }
    }

    Text {
        Layout.fillWidth: true
        Layout.preferredHeight: 16
        opacity: root.wifiStatusMessage.length > 0 ? 1.0 : 0.0
        text: root.wifiStatusMessage
        color: root.wifiStatusError ? Theme.danger : Theme.fgMuted
        font.family: Theme.fontSans
        font.pixelSize: Theme.sizeXs
        elide: Text.ElideRight
    }

    Rectangle {
        Layout.fillWidth: true
        Layout.fillHeight: true
        radius: Theme.radiusControl
        color: Theme.bg
        border.color: Theme.border
        border.width: Theme.borderWidth
        clip: true

        Text {
            anchors.centerIn: parent
            visible: root.wifiNetworks.length === 0
            text: root.wifiScanning ? "Scanning for Wi-Fi networks..." : "No Wi-Fi networks found."
            color: Theme.fgMuted
            font.family: Theme.fontSans
            font.pixelSize: Theme.sizeSm
        }

        ListView {
            id: wifiList
            anchors.fill: parent
            anchors.margins: 6
            spacing: 4
            model: root.wifiNetworks
            clip: true

            delegate: Rectangle {
                required property var modelData
                readonly property string ssid: String(modelData.ssid || "")
                readonly property int sig: Number(modelData.signal || 0)
                readonly property bool secured: modelData.secured !== undefined
                    ? !!modelData.secured
                    : (String(modelData.security || "").length > 0 && String(modelData.security || "").toLowerCase() !== "open")
                readonly property bool isActive: !!(modelData.active || modelData.connected)
                readonly property bool expanded: root.selectedSsid === ssid && ssid.length > 0

                width: wifiList.width
                height: expanded ? 78 : 38
                radius: Theme.radiusControl
                color: expanded ? Theme.surfaceAlt : (wifiItemArea.containsMouse ? Theme.surface : "transparent")
                border.color: expanded ? Theme.borderFocus : (isActive ? Theme.border : "transparent")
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
                            text: ssid || "(Hidden network)"
                            color: Theme.fg
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.fontSize
                            font.weight: isActive ? Font.Medium : Font.Normal
                            elide: Text.ElideRight
                        }

                        Text {
                            visible: isActive
                            text: "Connected"
                            color: Theme.success
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.sizeXs
                        }

                        Text {
                            text: secured ? "LOCK" : "OPEN"
                            color: Theme.fgSubtle
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.sizeXs
                        }

                        Text {
                            text: sig + "%"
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
                        visible: expanded

                        Ui.TextField {
                            id: wifiPwField
                            Layout.fillWidth: true
                            fieldHeight: 30
                            cornerRadius: Theme.radiusInner
                            fontSize: Theme.sizeSm
                            echoMode: TextInput.Password
                            placeholder: secured ? "Wi-Fi password" : "No password required"
                            value: root.wifiPassword
                            tabFocus: root.visible && expanded
                            onEdited: function(v) { root.wifiPasswordEdited(v) }
                            onAccepted: root.connectRequested(ssid, root.wifiPassword)
                        }

                        Ui.Button {
                            variant: "primary"
                            text: root.wifiConnecting ? "..." : "Connect"
                            enabled: !root.wifiConnecting
                            tabFocus: root.visible && expanded
                            cornerRadius: Theme.radiusInner
                            implicitWidth: 84
                            implicitHeight: 30
                            Layout.preferredWidth: 84
                            Layout.preferredHeight: 30
                            onClicked: root.connectRequested(ssid, root.wifiPassword)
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
                        if (root.selectedSsid === ssid) {
                            root.ssidSelected("")
                        } else {
                            root.ssidSelected(ssid)
                            root.wifiPasswordEdited("")
                            if (!secured) {
                                root.connectRequested(ssid, "")
                            } else {
                                Qt.callLater(function() { wifiPwField.inputItem.forceActiveFocus() })
                            }
                        }
                    }
                }
            }
        }
    }
}
