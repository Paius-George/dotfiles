// Shared frame for the on-demand popups in this folder (clipboard, power,
// calendar, capture, emoji, keybinds, launcher, control, windows, notepad). Each popup is its own `qs -p <file>.qml` process
// that exits when closed, so nothing stays in RAM.
//
// Fullscreen transparent layer: clicking outside the card or pressing Esc closes it.
// Children go inside the card; the card grows with them.

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: win

    property string name: "popup"          // layer namespace (for Hyprland rules)
    property string place: "center"        // "center" or "top" (under the bar)
    property real cardWidth: 460
    property real padding: 20
    property bool dim: false               // darken the rest of the screen
    default property alias content: body.data
    readonly property Theme theme: Theme {}

    function close() { Qt.quit(); }

    // Run a command after the popup is gone (so it isn't in screenshots and
    // keyboard focus is back on the previous window).
    // Extra args are passed as $1, $2... so untrusted text never gets parsed by the shell.
    function runAfterClose(cmd, args) {
        Quickshell.execDetached(["sh", "-c", "sleep 0.2; " + cmd, "sh"].concat(args ?? []));
        Qt.quit();
    }

    anchors { top: true; bottom: true; left: true; right: true }
    color: dim ? Qt.rgba(0, 0, 0, 0.35) : "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: name

    MouseArea { anchors.fill: parent; onClicked: win.close() }

    RectangularShadow {
        anchors.fill: card
        radius: card.radius
        blur: 30
        spread: 0
        color: Qt.alpha(win.theme.shadow, 0.5)
        opacity: card.opacity
    }

    Rectangle {
        id: card
        width: win.cardWidth
        height: body.childrenRect.height + 2 * win.padding
        x: (win.width - width) / 2
        y: win.place === "top" ? (shown ? 46 : 26) : (win.height - height) / 2 + (shown ? 0 : 16)
        radius: 18
        color: Qt.alpha(win.theme.surface, 0.88)
        border.width: 1
        border.color: Qt.alpha(win.theme.outline, 0.55)
        clip: true

        property bool shown: false
        Component.onCompleted: shown = true
        opacity: shown ? 1 : 0
        scale: shown ? 1 : 0.96
        Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 320; easing.type: Easing.OutBack } }
        Behavior on y { NumberAnimation { duration: 320; easing.type: Easing.OutBack } }
        Behavior on height { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

        MouseArea { anchors.fill: parent }   // clicks on the card don't close it

        FocusScope {
            id: body
            x: win.padding; y: win.padding
            width: card.width - 2 * win.padding
            height: childrenRect.height
            focus: true
            Component.onCompleted: forceActiveFocus()
            Keys.onEscapePressed: win.close()
        }
    }
}
