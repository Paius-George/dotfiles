// Desktop clocks, part of the island process (was its own Quickshell instance).
// On WlrLayer.Bottom: above static & video wallpapers, below all windows, click-through.
//
// Depth effect: when ~/.local/bin/depthclock has cut the wallpaper's subject out
// (~/.cache/wallpaper/depth.json), a big clock is drawn on every screen *behind* the
// subject: clock first, then the cut-out on top, aligned like awww's crop-to-fill.
// Otherwise (videos, no clear subject) the small bottom-left clock is shown.
// SUPER+SHIFT+C toggles them (`island desk`).

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

Scope {
    id: root
    property bool shown: true

    // fade in when the session starts instead of popping in
    property bool started: false
    Timer { interval: 450; running: true; onTriggered: root.started = true }

    Theme { id: theme }

    property string hours: Qt.formatDateTime(new Date(), "HH")
    property string mins:  Qt.formatDateTime(new Date(), "mm")
    property string dateStr: Qt.formatDateTime(new Date(), "dddd, dd MMMM")
    readonly property string mono: "JetBrainsMono Nerd Font"

    // ---- depth state from depthclock ----
    property var depth: ({ depth: false })
    readonly property bool depthOn: depth.depth === true && depth.bbox !== undefined
    FileView {
        id: depthFile
        path: Quickshell.env("HOME") + "/.cache/wallpaper/depth.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { try { root.depth = JSON.parse(text()); } catch (e) { root.depth = { depth: false }; } }
        onLoadFailed: root.depth = { depth: false }
    }

    Timer {
        interval: 15000
        repeat: true
        running: true
        onTriggered: {
            const now = new Date();
            root.hours   = Qt.formatDateTime(now, "HH");
            root.mins    = Qt.formatDateTime(now, "mm");
            root.dateStr = Qt.formatDateTime(now, "dddd, dd MMMM");
        }
    }

    PanelWindow {
        visible: root.shown && ((!root.depthOn && root.started) || col.opacity > 0.01)
        anchors { left: true; bottom: true }
        margins { left: 36; bottom: 32 }
        implicitWidth: col.implicitWidth + 16
        implicitHeight: col.implicitHeight + 16
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Bottom
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        WlrLayershell.namespace: "deskclock"
        mask: Region {}   // 100% click-through

        Column {
            id: col
            anchors.centerIn: parent
            opacity: root.depthOn || !root.started ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: 900; easing.type: Easing.InOutQuad } }
            spacing: 2

            Text {
                text: root.dateStr.toUpperCase()
                color: Qt.alpha(theme.clockInk, 0.75)
                font { family: root.mono; pixelSize: 12; letterSpacing: 2.5 }
            }
            Text {
                id: digits
                text: root.hours + ":" + root.mins
                color: theme.clockInk
                font { family: root.mono; pixelSize: 118; weight: Font.Light; letterSpacing: -7 }
                lineHeight: 0.92
            }
            // the day as a 24 h scale: one tick per half hour, the accent needle is now
            Item {
                id: dayScale
                width: digits.implicitWidth - 12; height: 34
                readonly property real pos: (Number(root.hours) + Number(root.mins) / 60) / 24
                Repeater {
                    model: 49
                    Rectangle {
                        required property int index
                        x: Math.round(index * (dayScale.width - 1) / 48)
                        width: 1; height: index % 12 === 0 ? 12 : 6
                        color: Qt.alpha(theme.clockInk, index / 48 <= dayScale.pos ? 0.85 : 0.35)
                    }
                }
                Repeater {
                    model: ["00", "06", "12", "18", "24"]
                    Text {
                        required property string modelData
                        required property int index
                        x: index === 0 ? 0 : index === 4 ? dayScale.width - width : index * dayScale.width / 4 - width / 2
                        y: 17
                        text: modelData
                        color: Qt.alpha(theme.clockInk, 0.6)
                        font { family: root.mono; pixelSize: 10 }
                    }
                }
                Rectangle { x: Math.round(dayScale.pos * dayScale.width) - 1; y: -5; width: 2; height: 20; color: theme.primary }
            }
        }
    }

    // ---- depth-effect clock, one per screen ----
    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: dwin
            required property var modelData
            screen: modelData
            // stays mapped while fading out
            visible: root.shown && (root.depthOn || big.opacity > 0.01)
            anchors { top: true; bottom: true; left: true; right: true }
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Bottom
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            WlrLayershell.namespace: "deskclock"
            mask: Region {}

            // image -> screen mapping (crop to fill, centered, like awww)
            readonly property real iw: root.depth.w ?? 1
            readonly property real ih: root.depth.h ?? 1
            readonly property real k: Math.max(width / iw, height / ih)
            readonly property real ox: (width - iw * k) / 2
            readonly property real oy: (height - ih * k) / 2
            readonly property var bb: root.depth.bbox ?? [0, 0, 0, 0]
            readonly property real sx0: ox + bb[0] * iw * k
            readonly property real sx1: ox + bb[2] * iw * k
            readonly property real sy0: oy + bb[1] * ih * k

            // Subject's top edge (screen y) at screen x, from the 96-column contour
            function topAt(sx) {
                const t = root.depth.top ?? [];
                if (!t.length) return height;
                const fx = (sx - ox) / (iw * k);
                if (fx < 0 || fx >= 1) return height;
                return oy + t[Math.floor(fx * t.length)] * ih * k;
            }
            // Best spot: the subject should hide ~10% of the clock (the "depth" look),
            // never so much that it can't be read. Tries positions across the screen,
            // lowering the clock until the subject's top reaches into the digits.
            readonly property point spot: {
                const w = big.width, h = big.height;
                if (w <= 0 || !root.depthOn) return Qt.point(48, 52);
                let best = Qt.point(48, 52), bestScore = 1e9;
                const cx = (sx0 + sx1) / 2;
                for (let x = 48; x <= width - w - 48; x += 24) {
                    let minTop = height;
                    for (let c = 0; c < 24; c++) minTop = Math.min(minTop, topAt(x + w * (c + 0.5) / 24));
                    const y = Math.min(height * 0.45, Math.max(52, minTop + h * 0.35 - h));
                    let cov = 0;
                    for (let c = 0; c < 24; c++) cov += Math.max(0, Math.min(h, y + h - topAt(x + w * (c + 0.5) / 24)));
                    cov /= 24 * h;
                    const score = Math.abs(cov - 0.1) * 4 + (cov > 0.18 ? 10 : 0) + 0.3 * Math.abs(x + w / 2 - cx) / width;
                    if (score < bestScore) { bestScore = score; best = Qt.point(x, y); }
                }
                return best;
            }

            Column {
                id: big
                readonly property real px: dwin.height * 0.19
                opacity: root.depthOn && root.started ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 900; easing.type: Easing.InOutQuad } }
                x: dwin.spot.x
                y: dwin.spot.y
                spacing: -px * 0.08

                Text {
                    x: 6
                    text: root.dateStr
                    color: Qt.alpha(theme.text, 0.9)
                    font { family: "Inter"; pixelSize: big.px * 0.13; weight: Font.DemiBold; letterSpacing: 1.5 }
                }
                Row {
                    Text {
                        text: root.hours
                        color: Qt.alpha(theme.primary, 0.96)
                        font { features: { "tnum": 1 }; family: "Inter"; pixelSize: big.px; weight: Font.Black }
                    }
                    Text {
                        text: ":"
                        color: Qt.alpha(theme.text, 0.55)
                        font { family: "Inter"; pixelSize: big.px * 0.92; weight: Font.Bold }
                    }
                    Text {
                        text: root.mins
                        color: Qt.alpha(theme.text, 0.96)
                        font { features: { "tnum": 1 }; family: "Inter"; pixelSize: big.px; weight: Font.Black }
                    }
                }
            }

            // the subject, on top of the clock
            Image {
                anchors.fill: parent
                source: root.depthOn ? "file://" + root.depth.png : ""
                fillMode: Image.PreserveAspectCrop
                horizontalAlignment: Image.AlignHCenter
                verticalAlignment: Image.AlignVCenter
                smooth: true
                cache: false
                opacity: big.opacity
            }
        }
    }
}
