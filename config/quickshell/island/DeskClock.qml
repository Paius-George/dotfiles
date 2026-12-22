// Desktop clocks, part of the island process (was its own Quickshell instance).
// On WlrLayer.Bottom: above static & video wallpapers, below all windows, click-through.
//
// Depth effect: when ~/.local/bin/depthclock has cut the wallpaper's subject out
// (~/.cache/wallpaper/depth.json), a big clock is drawn on every screen *behind* the
// subject: clock first, then the cut-out on top, aligned like awww's crop-to-fill.
// Otherwise (videos, no clear subject) the bottom-left block is shown: clock, month,
// the day as a 24 h scale and how far the year is, like the browser's start page.
// SUPER+SHIFT+C (`island desk`): on a matte card, straight on the wallpaper, hidden.

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

Scope {
    id: root
    // "card" (on a matte panel), "free" (straight on the wallpaper) or "off"; remembered
    property string style: ["card", "free", "off"].includes(saved.text().trim()) ? saved.text().trim() : "card"
    readonly property bool shown: style !== "off"
    readonly property bool card: style !== "free"
    readonly property color ink: card ? theme.text : theme.clockInk
    FileView {
        id: saved
        path: Quickshell.env("HOME") + "/.cache/deskclock"
        blockLoading: true
        printErrors: false
    }
    function cycle(): void {
        // the depth clock has no card
        style = style === "off" ? "card" : style === "card" && !depthOn ? "free" : "off";
        saved.setText(style + "\n");
    }

    // fade in when the session starts instead of popping in
    property bool started: false
    Timer { interval: 450; running: true; onTriggered: root.started = true }

    Theme { id: theme }

    property date now: new Date()     // moves once a minute
    readonly property string hours: Qt.formatDateTime(now, "HH")
    readonly property string mins:  Qt.formatDateTime(now, "mm")
    readonly property string dateStr: Qt.formatDateTime(now, "dddd, dd MMMM")

    // changes once a day, so the month and the year scale are not rebuilt every minute
    readonly property string today: Qt.formatDateTime(now, "yyyy-MM-dd")
    readonly property var month: {
        const [y, m, d] = today.split("-").map(Number);
        const blanks = (new Date(y, m - 1, 1).getDay() + 6) % 7;   // weeks start on Monday
        const start = Date.UTC(y, 0, 1);
        // ISO week: the one that holds this week's Thursday
        const thu = new Date(Date.UTC(y, m - 1, d + 3 - (new Date(y, m - 1, d).getDay() + 6) % 7));
        const week = Math.floor((thu - Date.UTC(thu.getUTCFullYear(), 0, 1)) / 6048e5) + 1;
        return {
            year: y, day: d, blanks: blanks, week: week,
            cells: blanks + new Date(y, m, 0).getDate(),
            yearDay: Math.round((Date.UTC(y, m - 1, d) - start) / 864e5) + 1,
            yearDays: Math.round((Date.UTC(y + 1, 0, 1) - start) / 864e5)
        };
    }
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
        interval: 60000 - Date.now() % 60000 + 50     // right after the next full minute
        repeat: true
        running: true
        onTriggered: {
            root.now = new Date();
            interval = 60000 - Date.now() % 60000 + 50;
        }
    }

    PanelWindow {
        visible: root.shown && ((!root.depthOn && root.started) || col.opacity > 0.01)
        anchors { left: true; bottom: true }
        margins { left: 36; bottom: 32 }
        implicitWidth: col.implicitWidth + (root.card ? 56 : 16)
        implicitHeight: col.implicitHeight + (root.card ? 48 : 16)
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Bottom
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        WlrLayershell.namespace: "deskclock"
        mask: Region {}   // 100% click-through

        Rectangle {   // matte card, so the small text can be read on any picture
            visible: root.card
            anchors.fill: parent
            opacity: col.opacity
            color: theme.surface
            radius: 5
            border { width: 1; color: theme.outline }
        }
        Column {
            id: col
            anchors.centerIn: parent
            opacity: root.depthOn || !root.started ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: 900; easing.type: Easing.InOutQuad } }
            spacing: 14

            Row {
                id: head
                spacing: 34
                Column {
                    anchors.bottom: parent.bottom
                    spacing: 2
                    DeskLabel { ink: root.ink; text: root.dateStr.toUpperCase() }
                    Text {
                        text: root.hours + ":" + root.mins
                        color: root.ink
                        font { family: root.mono; pixelSize: 118; weight: Font.Light; letterSpacing: -7 }
                        lineHeight: 0.92
                    }
                }
                Rectangle { width: 1; height: parent.height - 8; anchors.bottom: parent.bottom; color: Qt.alpha(root.ink, 0.35) }
                Column {
                  spacing: 10
                  DeskLabel { ink: root.ink; x: 9; text: "WEEK " + root.month.week }
                  Grid {
                    columns: 7
                    Repeater {
                        model: ["M", "T", "W", "T", "F", "S", "S"]
                        Text {
                            required property string modelData
                            width: 28; height: 22
                            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                            text: modelData
                            color: Qt.alpha(root.ink, 0.65)
                            font { family: root.mono; pixelSize: 11 }
                        }
                    }
                    Repeater {
                        model: root.month.cells
                        Rectangle {
                            id: cell
                            required property int index
                            readonly property int day: index - root.month.blanks + 1
                            readonly property bool on: day === root.month.day
                            width: 28; height: 22; radius: 3
                            color: on ? theme.primary : "transparent"
                            Text {
                                anchors.centerIn: parent
                                visible: cell.day > 0
                                text: cell.day
                                color: cell.on ? theme.primaryText : Qt.alpha(root.ink, cell.index % 7 > 4 ? 0.65 : 0.95)
                                font { family: root.mono; pixelSize: 12; weight: cell.on ? Font.Bold : Font.Normal }
                            }
                        }
                    }
                  }
                }
            }
            // the day as a 24 h scale: one tick per half hour
            Item {
                id: dayScale
                width: head.width; height: 30
                DeskScale { ink: root.ink; accent: theme.primary; width: parent.width; pos: (root.now.getHours() + root.now.getMinutes() / 60) / 24 }
                Repeater {
                    model: ["00", "06", "12", "18", "24"]
                    Text {
                        required property string modelData
                        required property int index
                        x: index === 0 ? 0 : index === 4 ? dayScale.width - width : index * dayScale.width / 4 - width / 2
                        y: 17
                        text: modelData
                        color: Qt.alpha(root.ink, 0.8)
                        font { family: root.mono; pixelSize: 10 }
                    }
                }
            }
            // the year, one tick per week
            Row {
                spacing: 18
                DeskLabel { id: yearLabel; ink: root.ink; text: `${root.month.year}  ${root.month.yearDay}/${root.month.yearDays}` }
                DeskScale { ink: root.ink; accent: theme.primary;
                    anchors.verticalCenter: parent.verticalCenter
                    width: head.width - yearLabel.width - parent.spacing
                    count: 53; major: 52
                    pos: root.month.yearDay / root.month.yearDays
                }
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
