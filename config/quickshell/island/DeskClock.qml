// Desktop clock, part of the island process (was its own Quickshell instance).
//
// A normal window (title "deskclock", so it can be moved, tiled with SUPER+V, sent to
// another workspace or closed) with the clock, the month, the day as a 24 h scale and how
// far the year is. Its background follows the opacity level of SUPER+A like the terminals.
// SUPER+SHIFT+C (`island desk`) opens and closes it; that is remembered for the next login.
// It does not get in the way: on an empty workspace it floats in the corner and hides as
// soon as another window opens there, until the workspace is empty again; opened with the
// shortcut next to other windows it is tiled. Floated by hand (SUPER+V) next to windows it
// stays above those, and only steps aside for the next one that opens.
//
// Depth effect: when ~/.local/bin/depthclock has cut the wallpaper's subject out
// (~/.cache/wallpaper/depth.json), a big clock is drawn on every screen *behind* the
// subject, below all windows and click-through: clock first, then the cut-out on top,
// aligned like awww's crop-to-fill.

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: root
    property bool open: saved.text().trim() !== "off"
    FileView {
        id: saved
        path: Quickshell.env("HOME") + "/.cache/deskclock"
        blockLoading: true
        printErrors: false
    }
    function setOpen(on: bool): void {
        open = on;
        saved.setText(on ? "on\n" : "off\n");
    }
    function toggle(): void {
        const on = !state.shown;
        if (on) state.home = Hyprland.focusedWorkspace?.id ?? 1;
        state.beside = on && others > 0;
        state.allowed = 0;
        state.wasTiled = state.beside;
        state.shown = on;
        setOpen(on);
    }

    // ---- stepping aside; kept when the shell reloads (every wallpaper change) ----
    PersistentProperties {
        id: state
        reloadableId: "deskclock"
        property bool shown: false
        property bool beside: false    // opened next to other windows, so tiled
        property bool wasTiled: false
        property int allowed: 0        // windows it may cover, because it was floated over them
        property int home: 0       // the workspace it is on, or was on when it was hidden
    }
    readonly property var own: Hyprland.toplevels.values.find(t => t.title === win.title) ?? null
    readonly property int ownWorkspace: own?.workspace?.id ?? 0
    readonly property int focusedWorkspace: Hyprland.focusedWorkspace?.id ?? 0
    // what Hyprland says (undefined until it was asked), else how the window was opened
    readonly property var reported: own?.lastIpcObject?.floating
    readonly property bool floating: reported ?? !(state.beside || state.wasTiled)
    readonly property int others: Hyprland.toplevels.values.filter(t => t !== own && t.workspace?.id === state.home).length
    onOwnChanged: if (own) Hyprland.refreshToplevels()
    onReportedChanged: {
        if (reported === undefined) return;
        if (reported && state.wasTiled) {
            state.allowed = others;
            // opened tiled, it has no floating size yet and would keep that of the tile
            if (state.beside) {
                const w = `window = "address:0x${own.address}"`;
                Quickshell.execDetached(["hyprctl", "--batch",
                    `dispatch hl.dsp.window.resize({ x = 640, y = 296, ${w} }) ; dispatch hl.dsp.window.center({ ${w} })`]);
            }
        }
        state.wasTiled = !reported;
        place();
    }
    onOwnWorkspaceChanged: if (ownWorkspace > 0) state.home = ownWorkspace     // moved by hand
    onFocusedWorkspaceChanged: place()
    onOthersChanged: { state.allowed = Math.min(state.allowed, others); place(); }
    function place(): void {
        if (!open || focusedWorkspace === 0) return;
        if (state.home === 0) state.home = focusedWorkspace;
        if (state.shown) {
            if (state.beside && others === 0) {     // alone now: back to the corner
                state.shown = false;
                Qt.callLater(place);
            } else if (floating && others > state.allowed) state.shown = false;
        } else if (others === 0 && focusedWorkspace === state.home) {
            state.beside = false;
            state.allowed = 0;
            state.wasTiled = false;
            state.shown = true;
        }
    }
    // Quickshell learns that a window was tiled or floated only when it asks again
    Connections {
        target: Hyprland
        function onRawEvent(e) { if (e.name === "changefloatingmode") Hyprland.refreshToplevels(); }
    }

    // background level in percent, written by ~/.local/bin/opacity
    readonly property real level: {
        const n = parseInt(levelFile.text());
        return isNaN(n) ? 1 : Math.max(0, Math.min(100, n)) / 100;
    }
    FileView {
        id: levelFile
        path: Quickshell.env("HOME") + "/.cache/hypr/opacity"
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
    }

    // fade in when the session starts instead of popping in
    property bool started: false
    Timer { interval: 450; running: true; onTriggered: { root.started = true; root.place(); } }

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

    FloatingWindow {
        id: win
        // Hyprland floats the first one (window rule in hyprland.lua) and tiles the other
        title: state.beside ? "deskclock-tiled" : "deskclock"
        visible: state.shown
        implicitWidth: col.implicitWidth + 56
        implicitHeight: col.implicitHeight + 48
        minimumSize: Qt.size(300, 150)
        color: Qt.alpha(theme.surface, root.level)
        surfaceFormat { opaque: false }
        onClosed: { state.shown = false; root.setOpen(false); }

        Column {
            id: col
            anchors.centerIn: parent
            // follows the window when it is tiled or resized
            scale: Math.min(1.6, (win.width - 40) / implicitWidth, (win.height - 32) / implicitHeight)
            spacing: 14

            Row {
                id: head
                spacing: 34
                Column {
                    anchors.bottom: parent.bottom
                    spacing: 2
                    DeskLabel { ink: theme.text; text: root.dateStr.toUpperCase() }
                    Text {
                        text: root.hours + ":" + root.mins
                        color: theme.text
                        font { family: root.mono; pixelSize: 118; weight: Font.Light; letterSpacing: -7 }
                        lineHeight: 0.92
                    }
                }
                Rectangle { width: 1; height: parent.height - 8; anchors.bottom: parent.bottom; color: Qt.alpha(theme.text, 0.35) }
                Column {
                  spacing: 10
                  DeskLabel { ink: theme.text; x: 9; text: "WEEK " + root.month.week }
                  Grid {
                    columns: 7
                    Repeater {
                        model: ["M", "T", "W", "T", "F", "S", "S"]
                        Text {
                            required property string modelData
                            width: 28; height: 22
                            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                            text: modelData
                            color: Qt.alpha(theme.text, 0.65)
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
                            width: 28; height: 22; radius: 11
                            color: on ? theme.primary : "transparent"
                            Text {
                                anchors.centerIn: parent
                                visible: cell.day > 0
                                text: cell.day
                                color: cell.on ? theme.primaryText : Qt.alpha(theme.text, cell.index % 7 > 4 ? 0.65 : 0.95)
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
                DeskScale { ink: theme.text; accent: theme.primary; width: parent.width; pos: (root.now.getHours() + root.now.getMinutes() / 60) / 24 }
                Repeater {
                    model: ["00", "06", "12", "18", "24"]
                    Text {
                        required property string modelData
                        required property int index
                        x: index === 0 ? 0 : index === 4 ? dayScale.width - width : index * dayScale.width / 4 - width / 2
                        y: 17
                        text: modelData
                        color: Qt.alpha(theme.text, 0.8)
                        font { family: root.mono; pixelSize: 10 }
                    }
                }
            }
            // the year, one tick per week
            Row {
                spacing: 18
                DeskLabel { id: yearLabel; ink: theme.text; text: `${root.month.year}  ${root.month.yearDay}/${root.month.yearDays}` }
                DeskScale { ink: theme.text; accent: theme.primary;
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
            visible: root.depthOn || big.opacity > 0.01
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
