// Shared frame for the on-demand popups in this folder (clipboard, power,
// calendar, capture, emoji, keybinds, launcher, control, windows, notepad). Each popup is its own `qs -p <file>.qml` process
// that exits when closed, so nothing stays in RAM.
//
// Fullscreen transparent layer: clicking outside the card or pressing Esc closes it.
// Children go inside the card; the card grows with them.

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

PanelWindow {
    id: win

    property string name: "popup"          // layer namespace (for Hyprland rules)
    property string place: "center"        // "center", "top" (under the bar) or "right" (side panel)
    property real cardHeight: 0            // 0 = grow with the content
    property real cardWidth: 460
    property real padding: 20
    property bool dim: false               // darken the rest of the screen
    default property alias content: body.data
    readonly property Theme theme: Theme {}

    // Closing plays a short fade/shrink first, then the process exits.
    property bool closing: false
    function close() {
        if (closing) return;
        closing = true;
        card.shown = false;
        quitTimer.start();
    }
    Timer { id: quitTimer; interval: 160; onTriggered: Qt.quit() }
    // `popup NAME` pressed again closes through here, so it animates too
    IpcHandler { target: "popup"; function close(): void { win.close(); } }

    // Run a command after the popup is gone (so it isn't in screenshots and
    // keyboard focus is back on the previous window).
    // Extra args are passed as $1, $2... so untrusted text never gets parsed by the shell.
    function runAfterClose(cmd, args) {
        Quickshell.execDetached(["sh", "-c", "sleep 0.2; " + cmd, "sh"].concat(args ?? []));
        win.close();
    }

    anchors { top: true; bottom: true; left: true; right: true }
    color: dim && card.shown ? Qt.rgba(0, 0, 0, 0.35) : "transparent"
    Behavior on color { ColorAnimation { duration: 260; easing.type: Easing.OutCubic } }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: name

    MouseArea { anchors.fill: parent; enabled: !win.closing; onClicked: win.close() }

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
        height: win.cardHeight > 0 ? win.cardHeight : body.childrenRect.height + 2 * win.padding
        x: win.place === "right" ? win.width - width - 10 + (shown ? 0 : 28) : (win.width - width) / 2
        y: win.place === "top" ? (shown ? 36 : 20)
         : win.place === "right" ? 42
         : (win.height - height) / 2 + (shown ? 0 : 16)
        radius: 18
        color: Qt.alpha(win.theme.surface, 0.88)
        border.width: 1
        border.color: Qt.alpha(win.theme.outline, 0.55)
        clip: true

        property bool shown: false
        Component.onCompleted: shown = true
        opacity: shown ? 1 : 0
        scale: shown ? 1 : 0.94
        // Material 3 motion: open on a long decelerate, close on a short accelerate
        readonly property var decel: [0.05, 0.7, 0.1, 1, 1, 1]
        readonly property var accel: [0.3, 0, 0.8, 0.15, 1, 1]
        Behavior on opacity { NumberAnimation { duration: card.shown ? 260 : 130; easing.type: Easing.BezierSpline; easing.bezierCurve: card.shown ? card.decel : card.accel } }
        Behavior on scale { NumberAnimation { duration: card.shown ? 400 : 150; easing.type: Easing.BezierSpline; easing.bezierCurve: card.shown ? card.decel : card.accel } }
        Behavior on x { NumberAnimation { duration: card.shown ? 420 : 150; easing.type: Easing.BezierSpline; easing.bezierCurve: card.shown ? card.decel : card.accel } }
        Behavior on y { NumberAnimation { duration: card.shown ? 420 : 150; easing.type: Easing.BezierSpline; easing.bezierCurve: card.shown ? card.decel : card.accel } }
        Behavior on height { NumberAnimation { duration: 260; easing.type: Easing.BezierSpline; easing.bezierCurve: card.decel } }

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
