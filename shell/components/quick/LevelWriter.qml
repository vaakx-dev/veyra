import QtQuick
import Quickshell.Io

Process {
    id: writer

    required property var prefix
    property int pending: -1

    signal failed()

    function update(value) {
        pending = value
        if (!running) flush()
    }

    function flush() {
        command = prefix.concat([pending + "%"])
        pending = -1
        running = true
    }

    onExited: code => {
        if (pending >= 0) {
            Qt.callLater(() => {
                if (!running && pending >= 0) flush()
            })
        } else if (code !== 0) {
            writer.failed()
        }
    }
}
