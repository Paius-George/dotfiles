// Shared frame for the on-demand popups in this folder (clipboard, power, calendar,
// capture, emoji, keybinds, launcher, control, windows, notepad, overview, notifications).
// The island process (../shell.qml) creates a popup when it is opened and destroys it
// when it is closed: it opens at once (no new process to start) and frees its memory after.
//
// Fullscreen transparent layer: clicking outside the card or pressing Esc closes it.
// Children go inside the card; the card grows with them.

import QtQuick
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

    // Closing plays the drawer backwards first, then `finished` tells the island to destroy it.
    signal finished()
    property bool closing: false
    function close() {
        if (closing) return;
        closing = true;
        card.shown = false;
        quitTimer.start();
    }
    Timer { id: quitTimer; interval: win.closeMs + 20; onTriggered: win.finished() }   // after the close animation

    // Run a command after the popup is gone (so it isn't in screenshots and
    // keyboard focus is back on the previous window).
    // Extra args are passed as $1, $2... so untrusted text never gets parsed by the shell.
    function runAfterClose(cmd, args) {
        Quickshell.execDetached(["sh", "-c", "sleep 0.2; " + cmd, "sh"].concat(args ?? []));
        win.close();
    }

    anchors { top: true; bottom: true; left: true; right: true }
    color: dim && card.shown ? Qt.rgba(0, 0, 0, 0.35) : "transparent"
    Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: name

    MouseArea { anchors.fill: parent; enabled: !win.closing; onClicked: win.close() }

    // Start the open animation on the first drawn frame. Earlier than that (onCompleted) the
    // Behaviors below are not active yet and the panel would jump open without any motion.
    FrameAnimation { running: !card.shown && !win.closing; onTriggered: card.shown = true }

    // Every panel opens out of a line, like a drawer: "top" and "right" ones out of the
    // bar's bottom edge, centered ones out of their middle. The
    // frame grows, the content stays still and appears just after it. Nothing is scaled
    // or blurred, so each frame is cheap.
    readonly property int openMs: 170
    readonly property int closeMs: 110

    Item {
        id: panel
        readonly property bool side: win.place === "right"
        property real reveal: card.shown ? 1 : 0
        Behavior on reveal {
            NumberAnimation {
                duration: card.shown ? win.openMs : win.closeMs
                easing.type: card.shown ? Easing.OutQuart : Easing.InQuad
            }
        }
        clip: true
        visible: reveal > 0
        width: card.width
        height: Math.max(1, Math.round(card.height * reveal))
        x: side ? win.width - width - 6 : Math.round((win.width - width) / 2)
        // on the bar's bottom line (6 px gap + 30 px bar)
        y: win.place !== "center" ? 35 : Math.round((win.height - height) / 2)

        Glass {
            anchors.fill: parent
            color: win.theme.surface; line: win.theme.outline
            topLeftRadius: win.place === "center" ? 5 : 0
            topRightRadius: topLeftRadius
        }

        Item {
            id: card
            property bool shown: false
            width: win.cardWidth
            height: win.cardHeight > 0 ? win.cardHeight : body.childrenRect.height + 2 * win.padding
            y: win.place === "center" ? Math.round((panel.height - height) / 2) : 0
            Behavior on height { NumberAnimation { duration: 140; easing.type: Easing.OutQuart } }

            MouseArea { anchors.fill: parent }   // clicks on the card don't close it

            FocusScope {
                id: body
                x: win.padding; y: win.padding
                width: card.width - 2 * win.padding
                height: childrenRect.height
                focus: true
                opacity: card.shown ? 1 : 0
                Behavior on opacity {
                    SequentialAnimation {
                        PauseAnimation { duration: card.shown ? 50 : 0 }
                        NumberAnimation { duration: card.shown ? 110 : 70 }
                    }
                }
                Component.onCompleted: forceActiveFocus()
                Keys.onEscapePressed: win.close()
            }
        }
    }
}
