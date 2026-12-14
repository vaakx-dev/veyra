import QtQuick
import Quickshell
import Quickshell.Io
import "./OverlaySearch.js" as OverlaySearch

Item {
    id: clipboard

    readonly property alias loading: listing.running
    signal loaded(var clips)

    function refresh() {
        listing.running = true
    }

    function restore(clipId) {
        Quickshell.execDetached([
            "bash", "-o", "pipefail", "-c",
            "printf '%s\\t\\n' \"$1\" | cliphist decode | wl-copy", "restore", clipId
        ])
    }

    Process {
        id: listing
        command: ["cliphist", "-preview-width", "300", "list"]
        stdout: StdioCollector {
            onStreamFinished: clipboard.loaded(OverlaySearch.parseCliphistLines(text))
        }
    }
}
