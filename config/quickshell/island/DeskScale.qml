// A row of ticks of the desktop clock (DeskClock.qml): bright up to `pos` (0..1), where the
// accent needle stands. A file of its own because Quickshell does not find inline
// components (`component X: ...`) again when it reloads a changed file.
import QtQuick

Item {
    id: ticks
    property color ink
    property color accent
    property int count: 49
    property int major: 12
    property real pos: 0
    height: 12
    Repeater {
        model: ticks.count
        Rectangle {
            required property int index
            readonly property real at: index / (ticks.count - 1)
            x: Math.round(at * (ticks.width - 1))
            width: 1; height: index % ticks.major === 0 ? 12 : 6
            color: Qt.alpha(ticks.ink, at <= ticks.pos ? 0.95 : 0.45)
        }
    }
    Rectangle { x: Math.round(ticks.pos * ticks.width) - 1; y: -4; width: 2; height: 19; color: ticks.accent }
}
