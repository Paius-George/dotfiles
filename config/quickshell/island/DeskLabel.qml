// Small spaced capitals of the desktop clock (DeskClock.qml).
import QtQuick

Text {
    property color ink
    color: Qt.alpha(ink, 0.9)
    font { family: "JetBrainsMono Nerd Font"; pixelSize: 12; letterSpacing: 2.5 }
}
