import QtQuick
import "../config"

Text {
    property bool muted: false
    property bool subtle: false
    property bool mono: false

    color: subtle ? Theme.fgSubtle : muted ? Theme.fgMuted : Theme.fg
    font.family: mono ? Theme.fontMono : Theme.fontSans
    font.pixelSize: Theme.sizeSm
    textFormat: Text.PlainText
}
