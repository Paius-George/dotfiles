pragma Singleton
// Notification daemon of the desktop (it replaced dunst): owns org.freedesktop.Notifications
// inside the island process. Keeps the history (until dismissed, max 50), the cards on
// screen (NotifCards.qml), do-not-disturb and the Waybar bell state.
//   island   -> shell.qml flashes new ones in the pill (signal `arrived`)
//   center   -> popups/notifications.qml reads `history` and calls the functions below
//   Waybar   -> reads $XDG_RUNTIME_DIR/notifs.state ("count dnd waiting auto"), gets signal 10
//   scripts  -> qs -p ~/.config/quickshell/island ipc call notifs toggleDnd|setDnd|isDnd|
//               closeAll|popLast|clear  (Waybar counter, control center, focus, SUPER+N)

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications

Singleton {
    id: store

    property bool dnd: false
    property bool autoDnd: false  // turned on by the island (night, fullscreen, sharing), so it may undo it
    readonly property var tracked: server.trackedNotifications.values   // oldest first
    readonly property var history: tracked.slice().reverse()            // newest first
    property var cards: []        // on screen as cards, newest first
    property var waiting: []      // arrived during do-not-disturb, shown when it ends
    property var times: ({})      // id -> arrival time (ms), for "5 min" in the center
    readonly property int maxCards: 4
    readonly property int maxHistory: 50

    signal arrived(var n)         // a new one (the island flashes it)
    signal refreshed(var n)       // an app replaced one that is on screen: restart its timer
    signal leaveAll()             // SUPER+SHIFT+N / right-click: every card slides out

    NotificationServer {
        id: server
        keepOnReload: true
        persistenceSupported: true
        actionsSupported: true
        imageSupported: true
        bodyMarkupSupported: true
        bodyHyperlinksSupported: false
        bodyImagesSupported: false
        onNotification: n => store.add(n)
    }

    function add(n) {
        const fresh = !n.tracked;
        n.tracked = true;
        if (fresh) {
            times[n.id] = Date.now();
            n.closed.connect(() => store.forget(n));
            while (tracked.length > maxHistory) tracked[0].expire();
            arrived(n);
        }
        if (dnd) { if (!waiting.includes(n)) waiting = waiting.concat([n]); }
        else show(n);
        sync();
    }
    // card on screen (again); an app replacing a visible one only restarts its timer
    function show(n) {
        if (cards.includes(n)) { refreshed(n); return; }
        cards = [n].concat(cards).slice(0, maxCards);
    }
    // a card finished sliding out: it stays in the history (transient ones don't)
    function hide(n) {
        cards = cards.filter(x => x !== n);
        if (n.transient) n.expire();
    }
    function forget(n) {
        cards = cards.filter(x => x !== n);
        waiting = waiting.filter(x => x !== n);
        delete times[n.id];
        sync();
    }
    function clear() { for (const n of tracked.slice()) n.dismiss(); }
    // SUPER+N: the newest notification that isn't on screen, as a card again
    function popLast() {
        const n = history.find(x => !cards.includes(x));
        if (n) show(n);
    }
    function age(n) {
        const s = Math.max(0, (Date.now() - (times[n.id] ?? Date.now())) / 1000);
        return s < 60 ? "now" : s < 3600 ? Math.floor(s / 60) + " min"
             : s < 86400 ? Math.floor(s / 3600) + " h" : Math.floor(s / 86400) + " d";
    }
    // how long a card stays: the app's timeout, else 4 s (low) / 6 s (normal); critical stays
    function timeoutMs(n) {
        if (n.urgency === NotificationUrgency.Critical) return 0;
        if (n.expireTimeout > 0) return Math.max(2000, n.expireTimeout * 1000);
        return n.urgency === NotificationUrgency.Low ? 4000 : 6000;
    }
    // app icon: a path, or an icon name from the theme
    function iconOf(n) {
        const i = n.appIcon || n.desktopEntry || "";
        if (i === "") return "";
        if (i.startsWith("/")) return "file://" + i;
        if (i.includes("://")) return i;
        return Quickshell.iconPath(i, true);
    }
    function imageOf(n) {
        const i = n.image || "";
        return i.startsWith("/") ? "file://" + i : i;
    }

    onDndChanged: {
        if (!dnd) { for (const n of waiting) show(n); waiting = []; }
        sync();
    }
    onTrackedChanged: sync()
    onAutoDndChanged: sync()

    // ---- Waybar bell: a one-line state file + signal 10 (debounced) ----
    readonly property string statePath: Quickshell.env("XDG_RUNTIME_DIR") + "/notifs.state"
    FileView { id: stateFile; path: store.statePath; blockLoading: true; printErrors: false }
    function sync() { syncTimer.restart(); }
    Timer {
        id: syncTimer
        interval: 80
        onTriggered: {
            stateFile.setText([store.tracked.length, store.dnd, store.waiting.length, store.autoDnd].join(" ") + "\n");
            Quickshell.execDetached(["pkill", "-RTMIN+10", "-x", "waybar"]);
        }
    }
    // do-not-disturb survives an island restart (the file lives until logout)
    Component.onCompleted: {
        const f = stateFile.text().trim().split(" ");
        dnd = f[1] === "true";
        autoDnd = f[3] === "true";
    }

    IpcHandler {
        target: "notifs"
        function toggleDnd(): void { store.dnd = !store.dnd; store.autoDnd = false; }
        function setDnd(on: bool): void { store.dnd = on; store.autoDnd = false; }
        function isDnd(): bool { return store.dnd; }
        function closeAll(): void { store.leaveAll(); }
        function popLast(): void { store.popLast(); }
        function clear(): void { store.clear(); }
    }
}
