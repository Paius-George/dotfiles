// Copy of popups/Glass.qml (QML files only see types from their own folder): keep the copies in sync.
// Matte panel: flat near-black, a 1 px line, round corners. No blur, sheen or shadow, so
// nothing behind it has to be redrawn while it moves.
import QtQuick

Rectangle {
    id: glass
    property color line: "#2c2c30"         // callers pass their theme's outline and surface
    radius: 16                             // Theme.corner
    color: "#0d0d0f"
    border { width: 1; color: line }
}
