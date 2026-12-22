//@ pragma DefaultEnv QS_NO_RELOAD_POPUP=1
// Dynamic island: a pill in the middle of the bar that morphs with what happens.
//   idle       -> clock + date (it replaces Waybar's clock); a red dot + timer while
//                 recording, little bars while music plays
//   volume     -> icon + level bar (PipeWire), brightness -> same (backlight uevents)
//   new track  -> drops down with cover, title and artist; hover to get the controls
//   notification -> app icon + summary for a few seconds (Notifs.qml, the notification daemon)
// Click: calendar (or the music popup while something plays). Always running
// (~70 MB); started by Hyprland, and while it runs osd-step doesn't start the OSD.
// Also: a screenshot thumbnail card, no clock over fullscreen windows, automatic
// Do Not Disturb (night, fullscreen, screen sharing), scroll gestures, and the desktop
// clocks (DeskClock.qml), so the whole shell is one Quickshell process.

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pipewire
import Quickshell.Services.Mpris
import Quickshell.Services.UPower
import Quickshell.Widgets
// so Quickshell scans popups/, musicpop/ and wallpicker/ and their files see each other (Popup,
// Theme, Glass); qualified, because this folder has its own Theme and Glass
import "popups" as PopupKit
import "musicpop" as MusicKit
import "wallpicker" as WallKit

ShellRoot {
    id: root

    Connections {
        target: Quickshell
        function onReloadCompleted() { Quickshell.inhibitReloadPopup(); }
        function onReloadFailed(error) { Quickshell.inhibitReloadPopup(); }
    }

    Theme { id: theme }
    readonly property string home: Quickshell.env("HOME")

    // ---- clock ----
    property date now: new Date()
    Timer { interval: 1000; running: true; repeat: true; onTriggered: root.now = new Date() }

    // ---- what the island shows: "idle" | "level" | "track" | "notif" | "toast" | "shot" ----
    property string mode: "idle"
    property bool hovered: false
    function flash(m, ms) { mode = m; back.interval = ms; back.restart(); }
    Timer { id: back; onTriggered: if (!root.hovered && !root.shotDragging) root.mode = "idle" }

    // ---- volume ----
    readonly property PwNode sink: Pipewire.defaultAudioSink
    readonly property real volume: sink?.audio?.volume ?? 0
    readonly property bool muted: sink?.audio?.muted ?? false
    PwObjectTracker { objects: [root.sink] }
    property bool audioReady: false
    Timer { interval: 1500; running: true; onTriggered: root.audioReady = true }   // skip startup values
    property string levelKind: "volume"
    property real level: 0
    function showLevel(kind, v) { levelKind = kind; level = v; flash("level", 1600); }
    onVolumeChanged: if (audioReady) showLevel("volume", volume)
    onMutedChanged: if (audioReady) showLevel("volume", volume)

    // ---- small toast: icon + text (battery saver on/off) ----
    property string toastIcon: ""
    property string toastText: ""
    // text on the glass pill: Apple's label colors, the same in light and dark themes
    readonly property color ink: "#f5f5f7"
    readonly property color inkDim: Qt.rgba(0.92, 0.92, 0.96, 0.6)
    property color toastColor: root.ink
    function toast(icon, text, color, ms) {
        toastIcon = icon; toastText = text; toastColor = color ?? root.ink;
        flash("toast", ms ?? 1500);
    }

    // ---- screenshot thumbnail (~/.local/bin/screenshot calls `island shot FILE`) ----
    property string shotPath: ""
    property size shotSize: Qt.size(16, 9)
    property bool shotDragging: false
    readonly property size shotThumb: {
        const k = Math.min(280 / shotSize.width, 168 / shotSize.height);
        return Qt.size(Math.round(shotSize.width * k), Math.round(shotSize.height * k));
    }

    // ---- fullscreen, screen sharing -> hide the idle clock there, automatic Do Not Disturb ----
    property var fsMonitors: []                   // monitors showing a fullscreen window
    property string focusedMon: ""
    property bool casting: false
    Timer { id: fsCheck; interval: 120; running: true; onTriggered: { fsProc.running = false; fsProc.running = true; } }
    Process {
        id: fsProc
        command: ["sh", "-c", "hyprctl -j monitors; printf '\\036'; hyprctl -j clients"]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.split("\x1e");
                let mons = [], clients = [];
                try { mons = JSON.parse(parts[0]); clients = JSON.parse(parts[1]); } catch (e) { return; }
                const out = [];
                for (const m of mons) {
                    if (m.focused) root.focusedMon = m.name;
                    if (clients.some(c => c.workspace.id === m.activeWorkspace.id && c.fullscreen >= 2)) out.push(m.name);
                }
                root.fsMonitors = out;
            }
        }
    }
    // Do Not Disturb from 23:00 to 08:00, in fullscreen (focused monitor) and while sharing
    // the screen. Only undone if it was turned on automatically (Notifs.autoDnd).
    readonly property bool nightHours: now.getHours() >= 23 || now.getHours() < 8
    readonly property bool wantDnd: nightHours || casting || fsMonitors.includes(focusedMon)
    onWantDndChanged: dndApply.restart()
    Timer {                                                  // debounced
        id: dndApply; interval: 3000; running: true
        onTriggered: {
            if (root.wantDnd && !Notifs.dnd) { Notifs.dnd = true; Notifs.autoDnd = true; }
            else if (!root.wantDnd && Notifs.autoDnd) { Notifs.autoDnd = false; Notifs.dnd = false; }
        }
    }

    // ---- charger plugged/unplugged (UPower): battery saver follows it right away
    // (~/.local/bin/battery-watch -> powersave; its timer alone would take up to 2 min)
    readonly property bool onAC: !UPower.onBattery
    property bool powerReady: false
    Timer { interval: 2500; running: true; onTriggered: root.powerReady = true }
    onOnACChanged: if (powerReady) saverCheck.restart()
    Timer { id: saverCheck; interval: 1500; onTriggered: Quickshell.execDetached([root.home + "/.local/bin/battery-watch"]) }

    // ---- Hyprland events: fullscreen changes, screen sharing ----
    Socket {
        path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/hypr/" + Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") + "/.socket2.sock"
        connected: true
        parser: SplitParser {
            onRead: line => {
                if (/^(fullscreen|workspacev2|focusedmon|closewindow|openwindow|movewindowv2)>>/.test(line)) fsCheck.restart();
                if (line.startsWith("screencast>>")) root.casting = line.slice(12).startsWith("1");
            }
        }
    }
    // ---- brightness: kernel uevents, then read sysfs (no polling) ----
    readonly property string backlight: "/sys/class/backlight/intel_backlight/"
    FileView { id: blNow; path: root.backlight + "brightness"; blockLoading: true }
    FileView { id: blMax; path: root.backlight + "max_brightness"; blockLoading: true }
    property real brightness: 0
    // ~/.local/bin/dim (idle fade) keeps this file while it works: don't pop up for that
    FileView { id: dimState; path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/dim.level"; blockLoading: true; printErrors: false }
    Process {
        running: true
        command: ["udevadm", "monitor", "--kernel", "-s", "backlight"]
        stdout: SplitParser {
            onRead: line => {
                if (!line.includes("change")) return;
                dimState.reload();
                if (dimState.text() !== "") return;
                blNow.reload();
                const v = Number(blNow.text()) / Number(blMax.text());
                if (isFinite(v)) { root.brightness = v; root.showLevel("brightness", v); }
            }
        }
    }

    // ---- media ----
    readonly property var players: Mpris.players.values.filter(p => !(p.dbusName ?? "").includes("playerctld"))
    readonly property MprisPlayer player: players.find(p => p.isPlaying) ?? players[0] ?? null
    readonly property bool playing: player?.isPlaying ?? false
    readonly property string trackKey: (player?.trackTitle ?? "") + "\n" + (player?.trackArtist ?? "")
    onTrackKeyChanged: if (audioReady && playing && (player?.trackTitle ?? "") !== "") flash("track", 3500)

    // ---- recording (~/.local/bin/record keeps this file while it runs) ----
    property bool recording: false
    property int recStart: 0
    FileView {
        id: recFile
        path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/record.file"
        printErrors: false
        onLoaded: if (!root.recording) { root.recording = true; root.recStart = Date.now(); }
        onLoadFailed: root.recording = false
    }
    Timer { interval: 2000; running: true; repeat: true; triggeredOnStart: true; onTriggered: recFile.reload() }
    function recTime() {
        const s = Math.max(0, Math.floor((now.getTime() - recStart) / 1000));
        return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0");
    }

    property bool hidden: false                   // focus mode
    property bool deskOn: true                    // desktop clocks (DeskClock.qml)
    DeskClock { shown: root.deskOn }

    // ---- notifications: cards top right (NotifCards.qml) + a flash in the pill ----
    NotifCards { screen: Quickshell.screens[0] ?? null }
    Connections {
        target: Notifs
        function onArrived(n) {
            if (root.wantDnd || Notifs.dnd) return;   // quiet hours / fullscreen / sharing / DND
            root.nApp = n.appName; root.nText = n.summary || n.body;
            root.nIcon = Notifs.imageOf(n) || Notifs.iconOf(n); root.nGlyph = "notifications";
            root.flash("notif", 3200);
        }
    }

    // ---- popups (popups/NAME.qml, musicpop/, wallpicker/), toggled by ~/.local/bin/popup,
    // musicpop and wallpaper over IPC, or by a click on the pill ----
    // Each one is created when it is opened and destroyed after its close animation:
    // it opens at once (this process is already running, no Quickshell start-up per
    // popup) and holds no memory while closed. Opening one closes the others.
    Variants {
        id: popups
        model: ["calendar", "capture", "clipboard", "control", "emoji", "keybinds",
                "launcher", "notepad", "notifications", "overview", "power", "windows", "musicpop", "wallpicker"]
        Scope {
            id: slot
            required property string modelData
            property bool open: false
            LazyLoader {
                id: loader
                active: slot.open
                source: Qt.resolvedUrl(slot.modelData === "musicpop" ? "musicpop/musicpop.qml"
                                     : slot.modelData === "wallpicker" ? "wallpicker/wallpicker.qml"
                                     : "popups/" + slot.modelData + ".qml")
            }
            Connections {
                target: loader.item
                ignoreUnknownSignals: true
                function onFinished() { slot.open = false; }
            }
            function close() { if (loader.item) loader.item.close(); else open = false; }
        }
    }
    function togglePopup(name) {
        for (const slot of popups.instances) {
            if (slot.modelData === name) {
                if (slot.open) slot.close(); else slot.open = true;
            } else if (slot.open) slot.close();
        }
    }
    IpcHandler {
        target: "popups"
        function toggle(name: string): void { root.togglePopup(name); }
        function close(): void { for (const slot of popups.instances) if (slot.open) slot.close(); }
    }

    // ---- notifications (the flash in the pill; see Notifs.qml) ----
    property string nApp: ""
    property string nText: ""
    property string nIcon: ""
    property string nGlyph: "notifications"       // Material Symbols name when there's no icon file

    // ---- greeting: once per login (the marker lives in XDG_RUNTIME_DIR, gone at logout) ----
    readonly property string greetMark: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/island.greeted"
    FileView {
        path: root.greetMark; printErrors: false
        onLoadFailed: greet.start()               // no marker: first start in this session
    }
    Timer {
        id: greet; interval: 1100                 // let the bar slide in first
        onTriggered: {
            const h = new Date().getHours();
            const part = h < 5 ? "Good night" : h < 12 ? "Good morning" : h < 18 ? "Good afternoon" : "Good evening";
            const user = Quickshell.env("USER");
            root.nApp = Qt.formatDate(new Date(), "dddd, d MMMM");
            root.nText = part + ", " + user.charAt(0).toUpperCase() + user.slice(1);
            root.nIcon = ""; root.nGlyph = h < 5 || h >= 20 ? "bedtime" : h < 12 ? "wb_sunny" : h < 18 ? "light_mode" : "waving_hand";
            root.flash("notif", 3600);
            Quickshell.execDetached(["touch", root.greetMark]);
        }
    }
    IpcHandler {
        target: "island"
        function notify(app: string, summary: string, icon: string): void {
            if (root.wantDnd) return;             // quiet hours / fullscreen / sharing
            root.nApp = app; root.nText = summary; root.nIcon = icon.startsWith("/") ? "file://" + icon : ""; root.nGlyph = "notifications";
            root.flash("notif", 3200);
        }
        function toast(icon: string, text: string): void { root.toast(icon, text, root.ink, 1800); }
        function shot(path: string, w: int, h: int): void {
            root.shotPath = path; root.shotSize = Qt.size(Math.max(1, w), Math.max(1, h));
            root.flash("shot", 4500);
        }
        // focus mode (~/.local/bin/focus): hide the pill without restarting the process
        function hide(on: bool): void { root.hidden = on; }
        // SUPER+SHIFT+C: desktop clocks on/off
        function desk(): void { root.deskOn = !root.deskOn; }
    }

    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: win
            required property var modelData
            screen: modelData
            anchors { top: true }
            implicitWidth: 440
            implicitHeight: 230
            // over a fullscreen window only the transient cards show, not the clock
            readonly property bool hideIdle: root.fsMonitors.includes(modelData.name) && root.mode === "idle"
            visible: !root.hidden && (!hideIdle || pill.opacity > 0.01)
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            WlrLayershell.namespace: "island"
            mask: Region { item: pill }   // only the pill takes clicks

            RectangularShadow {
                anchors.fill: pill
                opacity: pill.opacity
                radius: pill.radius
                blur: 24
                offset: Qt.vector2d(0, 6)
                color: Qt.rgba(0, 0, 0, root.mode === "idle" ? 0 : 0.3)
                Behavior on color { ColorAnimation { duration: 260; easing.type: Easing.OutCubic } }
            }

            Rectangle {
                id: pill
                // size per state
                readonly property size target: root.mode === "level" ? Qt.size(300, 26)
                    : root.mode === "track" ? Qt.size(380, 76)
                    : root.mode === "notif" ? Qt.size(400, 58)
                    : root.mode === "toast" ? Qt.size(toastRow.implicitWidth + 32, 30)
                    : root.mode === "shot" ? Qt.size(root.shotThumb.width + 16, root.shotThumb.height + 36)
                    : Qt.size(idleRow.implicitWidth + 28, 26)
                anchors.horizontalCenter: parent.horizontalCenter
                y: 2
                opacity: win.hideIdle ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                width: target.width
                height: target.height
                radius: Math.min(height / 2, 22)
                // liquid glass like the popups (Glass.qml; Hyprland blurs behind the "island"
                // layer); when idle only the clock is left, on the bar
                color: "transparent"
                clip: true
                Glass {
                    anchors.fill: parent
                    radius: pill.radius
                    veil: 0.34          // a bit darker than the popups: small text over any wallpaper
                    opacity: root.mode === "idle" ? 0 : 1
                    Behavior on opacity { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                }
                // spring: keeps its velocity when the target changes mid-morph (no jumps)
                Behavior on width { SpringAnimation { spring: 5.5; damping: 0.55; epsilon: 0.3 } }
                Behavior on height { SpringAnimation { spring: 5.5; damping: 0.6; epsilon: 0.3 } }

                // hover (also over the buttons inside): show the player while music plays
                HoverHandler {
                    onHoveredChanged: {
                        root.hovered = hovered;
                        if (hovered && root.playing && root.mode === "idle") root.mode = "track";
                        else if (!hovered && root.mode === "track") { back.interval = 120; back.restart(); }   // closes as soon as the pointer leaves
                        else if (!hovered && root.mode === "shot") { back.interval = 1500; back.restart(); }
                    }
                }
                // click: calendar (music popup while playing) | middle click: play/pause
                // scroll: volume | Shift+scroll: brightness
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                    property real acc: 0
                    onClicked: e => {
                        if (e.button === Qt.MiddleButton) { if (root.player) root.player.togglePlaying(); return; }
                        root.togglePopup(root.playing ? "musicpop" : "calendar");
                    }
                    onWheel: w => {
                        acc += w.angleDelta.y !== 0 ? w.angleDelta.y : w.angleDelta.x;
                        while (Math.abs(acc) >= 120) {
                            const up = acc > 0;
                            acc -= up ? 120 : -120;
                            if (w.modifiers & Qt.ShiftModifier)
                                Quickshell.execDetached(["brightnessctl", "-q", "set", up ? "5%+" : "5%-"]);
                            else if (root.sink?.audio) {
                                root.sink.audio.muted = false;
                                root.sink.audio.volume = Math.max(0, Math.min(1, Math.round((root.volume + (up ? 0.05 : -0.05)) * 20) / 20));
                            }
                        }
                    }
                }

                // ---- idle: Thu 17 Dec  HH:MM, centered on the screen; the recording and
                // music indicators sit to the left of it without pushing it off-center ----
                Item {
                    id: idleRow
                    anchors.fill: parent
                    // room on both sides for the indicators, so the clock stays in the middle
                    implicitWidth: clockRow.implicitWidth
                        + (indicators.implicitWidth > 0 ? 2 * (indicators.implicitWidth + 8) : 0)
                    opacity: root.mode === "idle" ? 1 : 0
                    visible: opacity > 0
                    Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

                    Row {
                        id: indicators
                        anchors.right: clockRow.left
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8
                        Row {
                            visible: root.recording
                            spacing: 5
                            anchors.verticalCenter: parent.verticalCenter
                            Rectangle {
                                width: 8; height: 8; radius: 4
                                anchors.verticalCenter: parent.verticalCenter
                                color: theme.error
                                SequentialAnimation on opacity {
                                    running: root.recording; loops: Animation.Infinite
                                    NumberAnimation { to: 0.3; duration: 700 }
                                    NumberAnimation { to: 1; duration: 700 }
                                }
                            }
                            Text {
                                text: root.recTime()
                                color: theme.error
                                font { family: "Inter"; pixelSize: 13; bold: true; features: { "tnum": 1 } }
                            }
                        }
                        // tiny equalizer while music plays
                        Row {
                            visible: root.playing
                            spacing: 2
                            anchors.verticalCenter: parent.verticalCenter
                            Repeater {
                                model: 3
                                Rectangle {
                                    required property int index
                                    width: 3; radius: 1.5
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: theme.primary
                                    height: 6
                                    SequentialAnimation on height {
                                        running: root.playing; loops: Animation.Infinite
                                        NumberAnimation { to: 12 - index * 2; duration: 260 + index * 90; easing.type: Easing.InOutSine }
                                        NumberAnimation { to: 4 + index; duration: 300 + index * 70; easing.type: Easing.InOutSine }
                                    }
                                }
                            }
                        }
                    }

                    Row {
                        id: clockRow
                        anchors.centerIn: parent
                        spacing: 8
                        // macOS menu bar order: dimmed date, then the time
                        Text {
                            text: Qt.formatDate(root.now, "ddd d MMM")
                            color: Qt.alpha(theme.text, 0.6)
                            // a soft shadow, like the bar's text, readable on any wallpaper
                            style: Text.Raised; styleColor: Qt.rgba(0, 0, 0, 0.35)
                            font { family: "Inter"; pixelSize: 13; weight: Font.Medium }
                        }
                        Text {
                            text: Qt.formatTime(root.now, "HH:mm")
                            color: theme.text
                            style: Text.Raised; styleColor: Qt.rgba(0, 0, 0, 0.35)
                            font { family: "Inter"; pixelSize: 14; weight: Font.DemiBold; features: { "tnum": 1 } }
                        }
                    }
                }

                // ---- level: icon + bar + percent ----
                Row {
                    anchors.centerIn: parent
                    spacing: 12
                    opacity: root.mode === "level" ? 1 : 0
                    visible: opacity > 0
                    Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.levelKind === "brightness" ? "light_mode"
                            : root.muted ? "volume_off" : root.level < 0.34 ? "volume_mute" : root.level < 0.67 ? "volume_down" : "volume_up"
                        color: theme.primary
                        font { family: "Material Symbols Rounded"; pixelSize: 18 }
                    }
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 190; height: 6; radius: 3
                        color: Qt.rgba(1, 1, 1, 0.14)
                        Rectangle {
                            height: parent.height; radius: 3
                            width: parent.width * Math.min(1, root.level)
                            color: root.muted && root.levelKind === "volume" ? root.inkDim : theme.primary
                            Behavior on width { SmoothedAnimation { velocity: 1200 } }
                        }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 30
                        text: Math.round(root.level * 100)
                        color: root.ink
                        font { family: "Inter"; pixelSize: 12; bold: true; features: { "tnum": 1 } }
                    }
                }

                // ---- track: cover, title, artist (+ controls on hover) ----
                Item {
                    anchors { fill: parent; margins: 10 }
                    opacity: root.mode === "track" ? 1 : 0
                    visible: opacity > 0
                    Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                    Rectangle {
                        id: coverBox
                        width: 56; height: 56; radius: 12
                        anchors.verticalCenter: parent.verticalCenter
                        color: Qt.rgba(1, 1, 1, 0.14)
                        clip: true
                        Image {
                            anchors.fill: parent
                            source: root.player?.trackArtUrl ?? ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            sourceSize: Qt.size(112, 112)
                        }
                    }
                    Column {
                        anchors { left: coverBox.right; leftMargin: 12; right: controls.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                        spacing: 2
                        Text {
                            width: parent.width
                            text: root.player?.trackTitle ?? ""
                            elide: Text.ElideRight
                            color: root.ink
                            font { family: "Inter"; pixelSize: 14; bold: true }
                        }
                        Text {
                            width: parent.width
                            text: root.player?.trackArtist ?? ""
                            elide: Text.ElideRight
                            color: root.inkDim
                            font { family: "Inter"; pixelSize: 12 }
                        }
                    }
                    Row {
                        id: controls
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        spacing: 2
                        Repeater {
                            model: [
                                { icon: "skip_previous", act: "prev" },
                                { icon: root.playing ? "pause" : "play_arrow", act: "toggle" },
                                { icon: "skip_next", act: "next" }
                            ]
                            delegate: Rectangle {
                                id: cbtn
                                required property var modelData
                                width: 30; height: 30; radius: 15
                                color: cm.containsMouse ? Qt.rgba(1, 1, 1, 0.14) : "transparent"
                                Text {
                                    anchors.centerIn: parent
                                    text: cbtn.modelData.icon
                                    color: root.ink
                                    font { family: "Material Symbols Rounded"; pixelSize: 20 }
                                }
                                MouseArea {
                                    id: cm
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: {
                                        const p = root.player;
                                        if (!p) return;
                                        if (cbtn.modelData.act === "prev") p.previous();
                                        else if (cbtn.modelData.act === "next") p.next();
                                        else p.togglePlaying();
                                    }
                                }
                            }
                        }
                    }
                }

                // ---- toast: icon + text ----
                Row {
                    id: toastRow
                    anchors.centerIn: parent
                    spacing: 8
                    opacity: root.mode === "toast" ? 1 : 0
                    visible: opacity > 0
                    Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.toastIcon
                        color: root.toastColor
                        font { family: "Material Symbols Rounded"; pixelSize: 17 }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.toastText
                        color: root.ink
                        font { family: "Inter"; pixelSize: 13; weight: Font.DemiBold }
                    }
                }

                // ---- screenshot: thumbnail; click = annotate, drag = drop the file anywhere ----
                Item {
                    anchors.fill: parent
                    opacity: root.mode === "shot" ? 1 : 0
                    visible: opacity > 0
                    Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                    ClippingRectangle {
                        id: shotBox
                        x: 8; y: 8
                        width: root.shotThumb.width; height: root.shotThumb.height
                        radius: 12
                        color: Qt.rgba(1, 1, 1, 0.14)
                        Image {
                            anchors.fill: parent
                            source: root.shotPath !== "" ? "file://" + root.shotPath : ""
                            cache: false
                            fillMode: Image.PreserveAspectFit
                            sourceSize: Qt.size(560, 336)
                            asynchronous: true
                        }
                        scale: shotMa.pressed ? 0.97 : 1
                        Behavior on scale { NumberAnimation { duration: 120 } }
                    }
                    Text {
                        anchors { horizontalCenter: parent.horizontalCenter; top: shotBox.bottom; topMargin: 6 }
                        text: "Click to edit · drag to share"
                        color: root.inkDim
                        font { family: "Inter"; pixelSize: 11 }
                    }
                    Item {
                        id: dragProxy
                        width: 1; height: 1
                        Drag.active: shotMa.drag.active
                        Drag.dragType: Drag.Automatic
                        Drag.supportedActions: Qt.CopyAction
                        Drag.mimeData: ({ "text/uri-list": "file://" + root.shotPath + "\r\n" })
                        Drag.onDragFinished: { root.shotDragging = false; root.mode = "idle"; }
                    }
                    MouseArea {
                        id: shotMa
                        anchors.fill: shotBox
                        drag.target: dragProxy
                        onPressed: { dragProxy.x = mouseX; dragProxy.y = mouseY; }
                        drag.onActiveChanged: if (drag.active) root.shotDragging = true
                        onClicked: {
                            root.mode = "idle";
                            Quickshell.execDetached(["satty", "--filename", root.shotPath, "--output-filename", root.shotPath,
                                                     "--copy-command", "wl-copy", "--early-exit"]);
                        }
                    }
                }

                // ---- notification ----
                Row {
                    anchors { left: parent.left; leftMargin: 14; right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                    spacing: 12
                    opacity: root.mode === "notif" ? 1 : 0
                    visible: opacity > 0
                    Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                    Item {
                        width: 34; height: 34
                        anchors.verticalCenter: parent.verticalCenter
                        Image {
                            anchors.fill: parent
                            visible: root.nIcon !== ""
                            source: root.nIcon
                            sourceSize: Qt.size(68, 68)
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                        }
                        Rectangle {
                            anchors.fill: parent
                            visible: root.nIcon === ""
                            radius: 17
                            color: Qt.alpha(theme.primary, 0.18)
                            Text {
                                anchors.centerIn: parent
                                text: root.nGlyph
                                color: theme.primary
                                font { family: "Material Symbols Rounded"; pixelSize: 18 }
                            }
                        }
                    }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 46
                        Text {
                            text: root.nApp
                            color: root.inkDim
                            font { family: "Inter"; pixelSize: 11; bold: true }
                        }
                        Text {
                            width: parent.width
                            text: root.nText
                            elide: Text.ElideRight
                            color: root.ink
                            font { family: "Inter"; pixelSize: 13; weight: Font.DemiBold }
                        }
                    }
                }
            }
        }
    }
}
