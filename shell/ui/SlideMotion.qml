import QtQuick
import "../config"

NumberAnimation {
    duration: Theme.motionMs
    easing.type: Easing.BezierSpline
    easing.bezierCurve: [0.18, 0.85, 0.24, 1, 1, 1]
}
