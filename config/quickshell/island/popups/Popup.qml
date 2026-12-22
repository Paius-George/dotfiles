// Shared frame for the on-demand popups in this folder (clipboard, power, calendar,
// capture, emoji, keybinds, launcher, control, windows, notepad, overview, notifications).
// The island process (../shell.qml) creates a popup when it is opened and destroys it
// when it is closed: it opens at once (no new process to start) and frees its memory after.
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

    // Closing plays a short fade/shrink first, then `finished` tells the island to destroy it.
    signal finished()
    property bool closing: false
    function close() {
        if (closing) return;
        closing = true;
        card.shown = false;
        quitTimer.start();
    }
    Timer { id: quitTimer; interval: 220; onTriggered: win.finished() }   // after the close animation

    // Run a command after the popup is gone (so it isn't in screenshots and
    // keyboard focus is back on the previous window).
    // Extra args are passed as $1, $2... so untrusted text never gets parsed by the shell.
    function runAfterClose(cmd, args) {
        Quickshell.execDetached(["sh", "-c", "sleep 0.2; " + cmd, "sh"].concat(args ?? []));
        win.close();
    }

    anchors { top: true; bottom: true; left: true; right: true }
    color: dim && card.shown ? Qt.rgba(0, 0, 0, 0.35) : "transparent"
    Behavior on color { ColorAnimation { duration: 300; easing.type: Easing.OutCubic } }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: name

    MouseArea { anchors.fill: parent; enabled: !win.closing; onClicked: win.close() }

    // Start the open animation once the layer has its real size (Qt only starts
    // ticking it when the window is first shown, so no frame of it is lost)
    readonly property bool ready: width > 0 && height > 0
    onReadyChanged: if (ready && !closing) card.shown = true
    Component.onCompleted: if (ready) card.shown = true

    // The card and its shadow move as one. The position itself is never animated
    // (otherwise the card slides in from the corner while the layer gets its size):
    // only a short drop + zoom + fade, growing out of the clock for "top" popups,
    // out of the right edge for side panels, from the middle for centered ones.
    Item {
        id: panel
        width: card.width
        height: card.height
        x: win.place === "right" ? win.width - width - 10 : Math.round((win.width - width) / 2)
        y: win.place === "top" ? 36 : win.place === "right" ? 42 : Math.round((win.height - height) / 2)

        readonly property bool shown: card.shown
        // Opening: Hyprland fades the whole layer in (layer rule "popups"), so the blur
        // behind the glass fades in with it instead of popping on at once; here the card
        // only settles into place on a gentle ease-out (no fast start).
        // Closing: a short soft fade + shrink, then the process exits.
        readonly property var easeOut: [0.33, 1, 0.68, 1, 1, 1]     // ease-out cubic
        readonly property var easeIn:  [0.32, 0, 0.67, 0, 1, 1]     // ease-in cubic
        readonly property int openMs: 500
        readonly property int closeMs: 200

        opacity: win.closing ? 0 : 1
        scale: shown ? 1 : (win.place === "center" ? 0.95 : 0.97)
        transformOrigin: win.place === "top" ? Item.Top : win.place === "right" ? Item.TopRight : Item.Center
        transform: Translate {
            x: win.place === "right" && !panel.shown ? 16 : 0
            y: panel.shown || win.place === "right" ? 0 : win.place === "top" ? -10 : 8
            Behavior on x { NumberAnimation { duration: panel.shown ? panel.openMs : panel.closeMs; easing.type: Easing.BezierSpline; easing.bezierCurve: panel.shown ? panel.easeOut : panel.easeIn } }
            Behavior on y { NumberAnimation { duration: panel.shown ? panel.openMs : panel.closeMs; easing.type: Easing.BezierSpline; easing.bezierCurve: panel.shown ? panel.easeOut : panel.easeIn } }
        }
        Behavior on opacity { NumberAnimation { duration: panel.closeMs; easing.type: Easing.BezierSpline; easing.bezierCurve: panel.easeIn } }
        Behavior on scale { NumberAnimation { duration: panel.shown ? panel.openMs : panel.closeMs; easing.type: Easing.BezierSpline; easing.bezierCurve: panel.shown ? panel.easeOut : panel.easeIn } }

        // macOS-style panel shadow: wide, soft, falling slightly downward
        RectangularShadow {
            anchors.fill: card
            radius: card.radius
            blur: 48
            spread: 0
            offset: Qt.vector2d(0, 14)
            color: Qt.rgba(0, 0, 0, 0.30)
        }

        Rectangle {
            id: card
            width: win.cardWidth
            height: win.cardHeight > 0 ? win.cardHeight : body.childrenRect.height + 2 * win.padding
            radius: 18
            color: "transparent"
            clip: true

            // liquid glass (Glass.qml): Hyprland blurs what is behind (layer rule "popups")
            Glass { anchors.fill: parent; radius: card.radius }

            property bool shown: false
            Behavior on height { NumberAnimation { duration: 320; easing.type: Easing.BezierSpline; easing.bezierCurve: panel.easeOut } }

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
}
