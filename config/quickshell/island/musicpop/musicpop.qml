// Music popup - on-demand MPRIS controller with synced lyrics, styled after
// Serpantinum's music panel (spinning vinyl cover, seek bar, lyrics tab).
// Written from scratch; lyrics come only from lrclib.net (open source).
//
// Toggled by ~/.local/bin/musicpop (SUPER+M, or a click on the island while music plays).
// The island process (../shell.qml) creates it when opened and destroys it when closed,
// so it opens at once and uses no RAM in the background.
//   Space: play/pause   n / p: next / previous   Left / Right: seek 5s
//   Lyrics: click a line to jump there; Shift+click the line you hear, or [ and ], to line
//   them up with the song (videos often have an intro). Remembered per song.
//   Esc or click outside: close

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Mpris

Scope {
    id: root
    // closing: the drawer slides back, then the island destroys this popup
    signal finished()
    function close() { card.shown = false; quitTimer.start(); }
    Timer { id: quitTimer; interval: 130; onTriggered: root.finished() }

    // wallpaper-palette rewrites Theme.qml on every wallpaper change and Quickshell hot-reloads
    // the config to pick up the new colors; hide its "config reloaded" popup.
    Connections {
        target: Quickshell
        function onReloadCompleted() { Quickshell.inhibitReloadPopup(); }
        function onReloadFailed(error) { Quickshell.inhibitReloadPopup(); }
    }

    Theme { id: theme }   // generated from the current wallpaper

    // ---- player: the one playing, else the first one ----
    // playerctld is only a proxy for the real players; skip it to avoid duplicates
    readonly property var players: Mpris.players.values.filter(p => !(p.dbusName ?? "").includes("playerctld"))
    readonly property MprisPlayer player: players.find(p => p.isPlaying) ?? players[0] ?? null
    readonly property bool playing: player?.isPlaying ?? false
    // 0 = unknown: some browser videos send no "mpris:length" at all
    readonly property real length: (player && player.metadata["mpris:length"]) ? player.length : 0

    // MPRIS doesn't push position updates; poll while visible and playing
    Timer {
        interval: 250; repeat: true
        running: root.playing
        onTriggered: root.player.positionChanged()
    }

    // ---- live audio visualizer (cava, runs ONLY while musicpop is open & playing) ----
    property var cavaBars: [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]
    property bool cavaReady: false

    Process {
        id: cavaProc
        running: root.playing
        command: ["sh", "-c", "command -v cava >/dev/null || exit 0; cfg=\"${XDG_RUNTIME_DIR:-/tmp}/musicpop-cava.conf\"; printf '[general]\\nframerate=30\\nbars=28\\n[input]\\nmethod=pipewire\\n[output]\\nmethod=raw\\nraw_target=/dev/stdout\\ndata_format=ascii\\nascii_max_range=100\\n' > \"$cfg\"; exec cava -p \"$cfg\""]
        stdout: SplitParser {
            onRead: (line) => {
                const parts = line.trim().split(";").filter(p => p.length > 0);
                if (parts.length < 28) return;
                root.cavaReady = true;
                root.cavaBars = parts.slice(0, 28).map(v => Math.max(0, Math.min(100, parseInt(v, 10) || 0)));
            }
        }
        onExited: root.cavaBars = root.cavaBars.map(() => 0)
    }

    function fmt(s) {
        if (!isFinite(s) || s < 0) s = 0;
        const m = Math.floor(s / 60), sec = Math.floor(s % 60);
        return m + ":" + (sec < 10 ? "0" : "") + sec;
    }

    // ---- lyrics (lrclib.net), kept in ~/.cache/lyrics so a known song needs no network ----
    property var lyrics: []             // [{t: seconds, text}] (t = -1 for unsynced)
    property string lyricsStatus: ""    // shown when there is nothing to scroll
    property string lyricsKey: ""
    property real shift: 0              // seconds the lyrics are moved by, set by hand
    readonly property bool synced: lyrics.length > 0 && lyrics[0].t >= 0
    readonly property real lead: 0.12   // light up just before the line is sung: half the fade
    property int lyricIndex: -1

    // Find the current line, then sleep exactly until the next one is due. Also called on
    // every position update, which corrects it after a seek or a pause.
    function follow() {
        if (!synced || !player) { lyricIndex = -1; nextLine.stop(); return; }
        const pos = player.position + lead - shift;
        let lo = 0, hi = lyrics.length - 1, ans = -1;
        while (lo <= hi) {
            const mid = (lo + hi) >> 1;
            if (lyrics[mid].t <= pos) { ans = mid; lo = mid + 1; } else hi = mid - 1;
        }
        lyricIndex = ans;
        if (playing && ans + 1 < lyrics.length) {
            nextLine.interval = Math.max(1, Math.ceil((lyrics[ans + 1].t - pos) * 1000));
            nextLine.restart();
        } else nextLine.stop();
    }
    Timer { id: nextLine; onTriggered: root.follow() }
    onLyricsChanged: follow()
    onPlayingChanged: follow()
    function setShift(v) {
        if (!synced) return;
        shift = Math.abs(v) < 0.05 ? 0 : Math.round(v * 10) / 10;
        follow();
        store();
    }

    Process { running: true; command: ["mkdir", "-p", Quickshell.env("HOME") + "/.cache/lyrics"] }
    FileView { id: cache; blockLoading: true; blockWrites: true; printErrors: false }
    function store() { cache.setText(JSON.stringify({ track: lyricsKey, shift: shift, lines: lyrics })); }

    // YouTube-style titles: "Artist - Title (Official Video)" with the channel as artist
    function cleanTrack() {
        let title = player?.trackTitle ?? "", artist = player?.trackArtist ?? "";
        const junk = /\s*[\(\[][^\)\]]*(official|video|audio|lyric|visualizer|hd|4k|remaster|mv)[^\)\]]*[\)\]]/gi;
        title = title.replace(junk, "").trim();
        // in a browser the "artist" is usually just the uploader's channel name
        const browser = /firefox|librewolf|chrom|brave|vivaldi|zen/i.test((player?.identity ?? "") + (player?.dbusName ?? ""));
        title = title.replace(/\s+/g, " ");
        if (title.indexOf(" - ") > 0 && (browser || artist === "" || artist.endsWith("VEVO") || artist.endsWith(" - Topic"))) {
            const parts = title.split(" - ");
            artist = parts.shift().trim();
            title = parts.join(" - ").trim();
        }
        artist = artist.replace(/VEVO$| - Topic$/, "").trim();
        return { title, artist };
    }

    function parseLrc(raw) {
        const out = [];
        for (const line of raw.split("\n")) {
            // (QML's JS engine has no String.matchAll, so loop with exec)
            const re = /\[(\d+):(\d+(?:\.\d+)?)\]/g;
            const text = line.replace(/\[[^\]]*\]/g, "").trim();
            let m;
            while ((m = re.exec(line)) !== null) out.push({ t: Number(m[1]) * 60 + Number(m[2]), text: text || "♪" });
        }
        return out.sort((a, b) => a.t - b.t);
    }

    function get(url, done) {
        const xhr = new XMLHttpRequest();
        xhr.onreadystatechange = () => {
            if (xhr.readyState !== XMLHttpRequest.DONE) return;
            let data = null;
            try { data = xhr.status === 200 ? JSON.parse(xhr.responseText) : null; } catch (e) {}
            done(data);
        };
        xhr.open("GET", url);
        xhr.setRequestHeader("User-Agent", "musicpop (Quickshell widget)");
        xhr.send();
    }

    function useResult(r, key) {
        if (key !== lyricsKey) return false;                // track changed meanwhile
        if (!r) return false;
        if (r.instrumental) { lyrics = []; lyricsStatus = "♪ Instrumental"; return true; }
        if (r.syncedLyrics) lyrics = parseLrc(r.syncedLyrics);
        else if (r.plainLyrics) lyrics = r.plainLyrics.split("\n").map(l => ({ t: -1, text: l }));
        else return false;
        lyricsStatus = "";
        store();
        return true;
    }

    // Another recording (remix, live) has other timings: take the synced one whose length
    // is closest to the song that plays.
    function pick(list) {
        if (!Array.isArray(list)) return null;
        const good = list.filter(x => x.syncedLyrics);
        if (length > 0) good.sort((a, b) => Math.abs(a.duration - length) - Math.abs(b.duration - length));
        return good[0] ?? list[0] ?? null;
    }

    function fetchLyrics() {
        if (!player || !player.trackTitle) { lyrics = []; lyricsStatus = ""; lyricsKey = ""; return; }
        const { title, artist } = cleanTrack();
        const key = artist + "|" + title + "|" + Math.round(length);
        if (key === lyricsKey) return;
        lyricsKey = key; shift = 0;

        cache.path = Quickshell.env("HOME") + "/.cache/lyrics/" + Qt.md5(key) + ".json";
        try {
            const c = JSON.parse(cache.text());
            if (c.track === key && c.lines.length > 0) { shift = c.shift; lyricsStatus = ""; lyrics = c.lines; return; }
        } catch (e) {}
        lyrics = []; lyricsStatus = "Searching lyrics…";

        // The exact match and the looser search start together, so a song that needs the
        // search does not wait for two requests in a row. The exact match wins.
        const q = "track_name=" + encodeURIComponent(title) + "&artist_name=" + encodeURIComponent(artist);
        let exact, found, done = false;                     // undefined = still on its way
        const decide = () => {
            if (done || key !== lyricsKey || exact === undefined) return;
            if (exact?.syncedLyrics || exact?.instrumental) { done = true; useResult(exact, key); return; }
            if (found === undefined) return;
            done = true;
            const best = pick(found);
            if (best?.syncedLyrics && useResult(best, key)) return;
            if (!useResult(exact, key) && !useResult(best, key)) lyricsStatus = "No lyrics found";
        };
        get("https://lrclib.net/api/get?" + q + (length > 0 ? "&duration=" + Math.round(length) : ""), r => { exact = r; decide(); });
        get("https://lrclib.net/api/search?" + q, r => { found = r; decide(); });
    }

    // refetch when the track changes (debounced: metadata arrives in pieces)
    Timer { id: refetch; interval: 150; onTriggered: root.fetchLyrics() }
    Connections {
        target: root.player
        function onTrackTitleChanged() { refetch.restart(); }
        function onTrackArtistChanged() { refetch.restart(); }
        function onPositionChanged() { root.follow(); }
    }
    onPlayerChanged: refetch.restart()
    onLengthChanged: refetch.restart()
    Component.onCompleted: fetchLyrics()     // opened: everything is known already, no waiting

    // ---- window: fullscreen and transparent so a click outside the card closes it ----
    PanelWindow {
        id: win
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
        WlrLayershell.namespace: "musicpop"

        MouseArea { anchors.fill: parent; onClicked: root.close() }

        Item {
            id: keys
            focus: true
            Component.onCompleted: forceActiveFocus()
            Keys.onPressed: (e) => {
                const p = root.player;
                if (e.key === Qt.Key_Escape) root.close();
                else if (!p) return;
                else if (e.key === Qt.Key_Space) p.togglePlaying();
                else if (e.key === Qt.Key_N && p.canGoNext) p.next();
                else if (e.key === Qt.Key_P && p.canGoPrevious) p.previous();
                else if (e.key === Qt.Key_BracketRight) root.setShift(root.shift + 0.5);
                else if (e.key === Qt.Key_BracketLeft) root.setShift(root.shift - 0.5);
                else if (e.key === Qt.Key_Right && p.canSeek) p.position = Math.min(root.length, p.position + 5);
                else if (e.key === Qt.Key_Left && p.canSeek) p.position = Math.max(0, p.position - 5);
                else return;
                e.accepted = true;
            }
        }

        // ---- the card (top right, under Waybar) ----
        Rectangle {
            id: card
            width: 440
            x: win.width - width - 8
            y: 46                          // under the bar, like the popups
            height: Math.max(1, Math.round(fullHeight * reveal))
            readonly property real fullHeight: column.implicitHeight + 40
            property real reveal: shown ? 1 : 0
            property bool shown: false
            FrameAnimation { running: !card.shown && !quitTimer.running; onTriggered: card.shown = true }   // see popups/Popup.qml
            Behavior on reveal {
                NumberAnimation { duration: card.shown ? 170 : 110; easing.type: card.shown ? Easing.OutQuart : Easing.InQuad }
            }
            color: "transparent"
            clip: true
            Glass { anchors.fill: parent; color: theme.surface; line: theme.outline; radius: Math.min(theme.corner, height / 2) }

            MouseArea { anchors.fill: parent }   // swallow clicks so they don't close the popup

            Column {
                id: column
                x: 20; y: 20
                width: card.width - 40
                spacing: 16

                Text {
                    visible: !root.player
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    topPadding: 30; bottomPadding: 30
                    text: "Nothing is playing"
                    color: theme.subtext
                    font.family: "Inter"
                    font.pixelSize: 14
                }

                // ---- cover + info ----
                Row {
                    visible: !!root.player
                    spacing: 20

                    // spinning vinyl
                    Item {
                        id: vinyl
                        width: 150; height: 150

                        Item {
                            id: disc
                            anchors.fill: parent

                            NumberAnimation on rotation {
                                from: 0; to: 360; duration: 12000
                                loops: Animation.Infinite
                                running: true
                                paused: !root.playing
                            }

                            Rectangle { id: discMask; anchors.fill: parent; radius: width / 2; visible: false; layer { enabled: true; smooth: true; textureSize: Qt.size(400, 400) } }
                            Rectangle { anchors { fill: parent; margins: 1 } radius: width / 2; color: "#111111" }
                            Image {
                                anchors.fill: parent
                                source: root.player?.trackArtUrl ?? ""
                                fillMode: Image.PreserveAspectCrop
                                sourceSize: Qt.size(300, 300)
                                asynchronous: true
                                layer { enabled: true; smooth: true; textureSize: Qt.size(400, 400) }   // it turns: filter it
                                layer.effect: MultiEffect { maskEnabled: true; maskSource: discMask; maskThresholdMin: 0.5; maskSpreadAtMin: 1 }   // soft edge, no steps
                            }
                            // grooves
                            Repeater {
                                model: 5
                                Rectangle {
                                    required property int index
                                    anchors.centerIn: parent
                                    width: disc.width * (0.42 + index * 0.12); height: width
                                    radius: width / 2
                                    color: "transparent"
                                    border.width: 1
                                    border.color: Qt.rgba(1, 1, 1, 0.07)
                                }
                            }
                            // label + spindle hole
                            Rectangle {
                                anchors.centerIn: parent
                                width: 34; height: 34; radius: 17
                                color: theme.surface
                                border.width: 2
                                border.color: Qt.alpha(theme.primary, 0.6)
                                Rectangle { anchors.centerIn: parent; width: 8; height: 8; radius: 4; color: "#000000" }
                            }
                        }
                    }

                    Column {
                        width: column.width - vinyl.width - 20
                        spacing: 6
                        anchors.verticalCenter: parent.verticalCenter

                        Text {
                            width: parent.width
                            text: root.cleanTrack().title || "Unknown title"   // without "(Official Video)" etc.
                            color: theme.text
                            font.family: "Inter"
                            font.pixelSize: 17
                            font.bold: true
                            elide: Text.ElideRight
                            maximumLineCount: 2
                            wrapMode: Text.Wrap
                        }
                        Text {
                            width: parent.width
                            text: root.cleanTrack().artist || "Unknown artist"
                            color: theme.subtext
                            font.family: "Inter"
                            font.pixelSize: 12
                            elide: Text.ElideRight
                        }
                        Text {
                            width: parent.width
                            text: root.player?.identity ?? ""
                            color: Qt.alpha(theme.subtext, 0.7)
                            font { family: "Inter"; pixelSize: 11 }
                            elide: Text.ElideRight
                        }

                        Item { width: 1; height: 4 }

                        // seek bar
                        Item {
                            id: seek
                            width: parent.width
                            height: 16
                            readonly property real frac: root.length > 0 ? Math.min(1, (root.player?.position ?? 0) / root.length) : 0

                            // the same round bar as the control center's sliders
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width; height: seekArea.containsMouse ? 8 : 6
                                radius: height / 2
                                color: theme.containerHigh
                                Behavior on height { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                Rectangle {
                                    width: seek.frac > 0 ? Math.max(height, parent.width * seek.frac) : 0
                                    height: parent.height; radius: height / 2
                                    color: theme.primary
                                }
                            }
                            MouseArea {
                                id: seekArea
                                anchors.fill: parent
                                hoverEnabled: true
                                enabled: (root.player?.canSeek ?? false) && root.length > 0
                                cursorShape: Qt.PointingHandCursor
                                function go(mx) { root.player.position = Math.max(0, Math.min(1, mx / width)) * root.length; }
                                onPressed: (m) => go(m.x)
                                onPositionChanged: (m) => { if (pressed) go(m.x); }
                            }
                        }
                        Item {
                            width: parent.width; height: 14
                            Text { text: root.fmt(root.player?.position ?? 0); color: theme.subtext; font.family: "Inter"; font.features: { "tnum": 1 }; font.pixelSize: 11 }
                            Text { anchors.right: parent.right; text: root.length > 0 ? root.fmt(root.length) : "--:--"; color: theme.subtext; font.family: "Inter"; font.features: { "tnum": 1 }; font.pixelSize: 11 }
                        }

                        // controls
                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: 12
                            CtrlButton { icon: "󰒮"; anchors.verticalCenter: parent.verticalCenter; enabled: root.player?.canGoPrevious ?? false; onClicked: root.player.previous() }
                            CtrlButton { icon: root.playing ? "󰏤" : "󰐊"; big: true; onClicked: root.player.togglePlaying() }
                            CtrlButton { icon: "󰒭"; anchors.verticalCenter: parent.verticalCenter; enabled: root.player?.canGoNext ?? false; onClicked: root.player.next() }
                        }
                    }
                }

                // ---- live cava equalizer bars (auto-hidden if cava isn't installed) ----
                Item {
                    visible: !!root.player && root.cavaReady
                    width: parent.width
                    height: 34

                    Row {
                        anchors.fill: parent
                        spacing: 4
                        Repeater {
                            model: 28
                            Item {
                                required property int index
                                width: (parent.width - 27 * 4) / 28
                                height: parent.height
                                Rectangle {
                                    anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
                                    height: Math.max(width, parent.height * ((root.cavaBars[index] ?? 0) / 100))
                                    radius: width / 2
                                    color: Qt.alpha(theme.primary, 0.35 + 0.65 * ((root.cavaBars[index] ?? 0) / 100))
                                    Behavior on height { NumberAnimation { duration: 75; easing.type: Easing.OutCubic } }
                                }
                            }
                        }
                    }
                }

                Rectangle { visible: !!root.player; width: parent.width; height: 1; color: Qt.alpha(theme.outline, 0.7) }

                // ---- lyrics ----
                Item {
                    visible: !!root.player
                    width: parent.width
                    height: 230

                    Text {
                        id: lyricsChip
                        text: "Lyrics"
                        color: theme.subtext
                        font { family: "Inter"; pixelSize: 12; weight: Font.DemiBold }
                    }
                    // lyrics too early / too late: move them (click the number: back to 0)
                    Row {
                        anchors { right: parent.right; verticalCenter: lyricsChip.verticalCenter }
                        visible: root.synced
                        spacing: 2
                        Repeater {
                            model: [{ label: "−", step: -0.5 }, { label: "", step: 0 }, { label: "+", step: 0.5 }]
                            Rectangle {
                                id: shiftBtn
                                required property var modelData
                                width: modelData.step ? 22 : 48; height: 22; radius: 11
                                color: shiftMa.containsMouse ? theme.containerHigh : "transparent"
                                Text {
                                    anchors.centerIn: parent
                                    text: shiftBtn.modelData.step ? shiftBtn.modelData.label
                                        : (root.shift > 0 ? "+" : root.shift < 0 ? "−" : "") + Math.abs(root.shift).toFixed(1) + " s"
                                    color: root.shift !== 0 && !shiftBtn.modelData.step ? theme.primary : theme.subtext
                                    font { family: "Inter"; pixelSize: shiftBtn.modelData.step ? 14 : 11; features: { "tnum": 1 } }
                                }
                                MouseArea {
                                    id: shiftMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.setShift(shiftBtn.modelData.step ? root.shift + shiftBtn.modelData.step : 0)
                                }
                            }
                        }
                    }

                    Text {
                        anchors.centerIn: lyricsView
                        visible: root.lyrics.length === 0
                        text: root.lyricsStatus
                        color: theme.subtext
                        font.family: "Inter"
                        font.pixelSize: 13
                    }

                    ListView {
                        id: lyricsView
                        anchors { top: lyricsChip.bottom; topMargin: 10; left: parent.left; right: parent.right; bottom: parent.bottom }
                        clip: true
                        model: root.lyrics
                        spacing: 8
                        currentIndex: root.lyricIndex
                        highlightRangeMode: root.lyricIndex >= 0 ? ListView.ApplyRange : ListView.NoHighlightRange
                        preferredHighlightBegin: height * 0.35
                        preferredHighlightEnd: height * 0.35 + 30
                        highlightMoveDuration: 200
                        boundsBehavior: Flickable.StopAtBounds

                        delegate: Text {
                            required property var modelData
                            required property int index
                            readonly property bool active: index === root.lyricIndex
                            readonly property bool past: root.lyricIndex >= 0 && index < root.lyricIndex
                            width: lyricsView.width
                            wrapMode: Text.Wrap
                            text: modelData.text
                            color: active ? theme.primary : theme.text
                            opacity: active ? 1 : (root.lyricIndex < 0 ? 0.85 : (past ? 0.3 : 0.55))
                            font.family: "Inter"
                            // the same size for all: a line that grows would push the others around
                            font.pixelSize: 15
                            font.weight: Font.DemiBold
                            Behavior on opacity { NumberAnimation { duration: 120 } }

                            // click a synced line to jump there; Shift+click: this is the line I hear
                            MouseArea {
                                anchors.fill: parent
                                enabled: parent.modelData.t >= 0 && !!root.player
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: mouse => {
                                    if (mouse.modifiers & Qt.ShiftModifier) root.setShift(root.player.position - parent.modelData.t);
                                    else root.player.position = Math.max(0, parent.modelData.t + root.shift);
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    component CtrlButton: Rectangle {
        id: btn
        required property string icon
        property bool big: false
        signal clicked()
        width: big ? 44 : 36; height: width
        radius: width / 2
        color: big ? theme.primary : theme.container
        opacity: enabled ? 1 : 0.4
        scale: ma.pressed ? 0.9 : (ma.containsMouse ? 1.06 : 1)
        Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
        Text {
            anchors.centerIn: parent
            text: btn.icon
            color: btn.big ? theme.primaryText : theme.text
            // Nerd Font: filled Material Symbols come out with holes at this scale
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: btn.big ? 24 : 19
        }
        MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: btn.clicked() }
    }
}
