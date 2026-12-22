// Quick Settings Control Center (on-demand popup, created in the island process and destroyed when closed).
// Left-click tiles to toggle, right-click Wi-Fi/BT to open nmtui/bluetui, drag sliders.
// State comes straight from the system services (NetworkManager, BlueZ, PipeWire, power-profiles)
// and is always current; the island keeps them connected, so the panel opens with the real values.

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import Quickshell.Bluetooth
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower

Popup {
    id: pop
    name: "control"
    place: "top"
    cardWidth: 440

    readonly property string bin: Quickshell.env("HOME") + "/.local/bin/"

    // ---- Wi-Fi, Bluetooth ----
    readonly property bool wifi: Networking.wifiEnabled
    readonly property string wifiName: {
        for (const d of Networking.devices.values) {
            if (d.type !== DeviceType.Wifi) continue;
            const n = d.networks.values.find(n => n.connected);
            if (n) return Quickshell.env("CONTROL_HIDE_SSID") === "1" ? "Connected" : n.name;
        }
        return "";
    }
    readonly property bool bt: Bluetooth.defaultAdapter?.enabled ?? false
    readonly property var btConnected: Bluetooth.devices.values.filter(d => d.connected)

    // ---- power profile: saver -> balanced -> performance ----
    readonly property int profile: PowerProfiles.profile
    function nextProfile() {
        PowerProfiles.profile = profile === PowerProfile.PowerSaver ? PowerProfile.Balanced
            : profile === PowerProfile.Balanced && PowerProfiles.hasPerformanceProfile ? PowerProfile.Performance
            : PowerProfile.PowerSaver;
    }

    // ---- volume, brightness ----
    readonly property PwNodeAudio audio: Pipewire.defaultAudioSink?.audio ?? null
    PwObjectTracker { objects: [Pipewire.defaultAudioSink] }
    property int brightness: 50
    readonly property string backlight: "/sys/class/backlight/intel_backlight/"
    FileView { id: blNow; path: pop.backlight + "brightness"; blockLoading: true }
    FileView { id: blMax; path: pop.backlight + "max_brightness"; blockLoading: true }
    Timer {   // at most one brightnessctl per 40 ms while dragging; the last value always lands
        id: lumTimer
        interval: 40
        onTriggered: Quickshell.execDetached(["brightnessctl", "-q", "set", pop.brightness + "%"])
    }

    // ---- background opacity of the apps (kitty, Zen, GTK), same level as SUPER+ALT+up/down ----
    property int bgOpacity: Number(opFile.text()) || 0
    FileView {
        id: opFile
        path: Quickshell.env("HOME") + "/.cache/hypr/opacity"
        blockLoading: true; printErrors: false
        watchChanges: true; onFileChanged: reload()
        onLoaded: if (!opSet.running) pop.bgOpacity = Number(text()) || 0
    }
    function setOpacity(v) { bgOpacity = v; if (!opSet.running) opSet.start(v); }
    Process {   // one `opacity set` at a time while dragging; the last value always lands
        id: opSet
        property int sent: -1
        function start(v) { sent = v; command = [pop.bin + "opacity", "set", String(v)]; running = true; }
        onExited: Qt.callLater(() => { if (!opSet.running && pop.bgOpacity !== opSet.sent) opSet.start(pop.bgOpacity); })
    }

    // ---- night light, do not disturb, dark / light ----
    property bool night: false
    Process { running: true; command: ["pgrep", "-x", "hyprsunset"]; onExited: code => pop.night = code === 0 }
    readonly property bool dnd: notifState.text().split(" ")[1] === "true"
    FileView {   // "count dnd waiting auto", written by ../Notifs.qml
        id: notifState
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/notifs.state"
        blockLoading: true; printErrors: false
        watchChanges: true; onFileChanged: reload()
    }
    readonly property bool light: modeFile.text().trim() === "light"
    FileView { id: modeFile; path: Quickshell.env("HOME") + "/.cache/wallpaper/mode"; blockLoading: true; printErrors: false }

    // ---- accent for black-and-white wallpapers (they have no color of their own) ----
    readonly property bool neutral: neutralFile.text().trim() === "yes"
    property string accent: accentFile.text().trim() || "gray"
    property var accents: []       // [{name, hex}]
    FileView { id: neutralFile; path: Quickshell.env("HOME") + "/.cache/wallpaper/neutral"; blockLoading: true; printErrors: false }
    FileView { id: accentFile; path: Quickshell.env("HOME") + "/.cache/wallpaper/accent"; blockLoading: true; printErrors: false }
    Process {
        running: pop.neutral
        command: [pop.bin + "wallpaper-palette", "--accents", pop.light ? "light" : "dark"]
        stdout: StdioCollector {
            onStreamFinished: pop.accents = text.trim().split("\n").map(l => ({ name: l.split(" ")[0], hex: l.split(" ")[1] }))
        }
    }

    Component.onCompleted: {
        const v = Number(blNow.text()) / Number(blMax.text());
        if (isFinite(v)) brightness = Math.round(v * 100);
    }

    function toggle(key) {
        if (key === "wifi") Networking.wifiEnabled = !wifi;
        else if (key === "bt") { if (Bluetooth.defaultAdapter) Bluetooth.defaultAdapter.enabled = !bt; }
        else if (key === "night") { night = !night; Quickshell.execDetached([bin + "nightlight", night ? "on" : "off"]); }
        else if (key === "dnd") Quickshell.execDetached(["qs", "-p", Quickshell.env("HOME") + "/.config/quickshell/island", "ipc", "call", "notifs", "toggleDnd"]);
        else if (key === "profile") nextProfile();
        else if (key === "theme") Quickshell.execDetached([bin + "wallpaper", "--toggle-mode"]);
    }

    readonly property string mono: "JetBrainsMono Nerd Font"

    // ---- header ----
    Item {
        id: header
        width: parent.width; height: 24
        Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 10
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "CONTROL"
                color: pop.theme.text
                font { family: pop.mono; pixelSize: 13; weight: Font.Bold; letterSpacing: 2 }
            }
        }
        Row {
            anchors { right: parent.right; rightMargin: -6; verticalCenter: parent.verticalCenter }
            spacing: 2
            Repeater {
                model: [
                    { icon: "monitor_heart", cmd: "uwsm app -- kitty --class=tui-float -e btop" },
                    { icon: "tune",          cmd: "uwsm app -- kitty --class=tui-float -e wiremix" },
                    { icon: "power_settings_new", cmd: "~/.local/bin/popup power" }
                ]
                Item {
                    id: hdrBtn
                    required property var modelData
                    width: 30; height: 28
                    Text {
                        anchors.centerIn: parent
                        text: hdrBtn.modelData.icon
                        color: hdrMa.containsMouse ? pop.theme.primary : pop.theme.subtext
                        font { family: "Material Symbols Rounded"; pixelSize: 18 }
                    }
                    MouseArea {
                        id: hdrMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: pop.runAfterClose(hdrBtn.modelData.cmd)
                    }
                }
            }
        }
    }

    // ---- toggles: a table with 1 px lines; the accent only marks what is on ----
    Rectangle {
        id: grid
        y: header.height + 14
        width: parent.width
        height: 3 * 54 + 4
        radius: 4
        color: pop.theme.outline            // shows through the 1 px gaps as the lines

        readonly property var tiles: [
            { key: "wifi", title: "Wi-Fi", active: pop.wifi, icon: pop.wifi ? "wifi" : "wifi_off",
              sub: pop.wifi ? (pop.wifiName || "On") : "Off",
              rclick: "uwsm app -- kitty --class=tui-float -e nmtui" },
            { key: "bt", title: "Bluetooth", active: pop.bt, icon: pop.bt ? "bluetooth" : "bluetooth_disabled",
              sub: !pop.bt ? "Off" : pop.btConnected.length === 0 ? "On"
                 : pop.btConnected.length === 1 ? pop.btConnected[0].name : pop.btConnected.length + " connected",
              rclick: "uwsm app -- kitty --class=tui-float -e bluetui" },
            { key: "night", title: "Night Light", active: pop.night, icon: pop.night ? "bedtime" : "wb_sunny",
              sub: pop.night ? "4000K" : "Off", rclick: "" },
            { key: "dnd", title: "Do Not Disturb", active: pop.dnd, icon: pop.dnd ? "notifications_off" : "notifications",
              sub: pop.dnd ? "On" : "Off", rclick: "qs -p ~/.config/quickshell/island ipc call notifs popLast" },
            { key: "profile", title: "Power Profile", active: pop.profile === PowerProfile.Performance,
              icon: pop.profile === PowerProfile.Performance ? "bolt" : pop.profile === PowerProfile.PowerSaver ? "eco" : "balance",
              sub: pop.profile === PowerProfile.Performance ? "Performance" : pop.profile === PowerProfile.PowerSaver ? "Power Saver" : "Balanced",
              rclick: "" },
            { key: "theme", title: "Color Mode", active: pop.light, icon: pop.light ? "light_mode" : "dark_mode",
              sub: pop.light ? "Light" : "Dark", rclick: "~/.local/bin/wallpaper" }
        ]

        Repeater {
            model: grid.tiles
            Rectangle {
                id: tile
                required property var modelData
                required property int index
                readonly property bool on: modelData.active
                readonly property real cellW: (grid.width - 3) / 2
                x: 1 + (index % 2) * (cellW + 1)
                y: 1 + Math.floor(index / 2) * 55
                width: cellW; height: 54
                topLeftRadius: index === 0 ? 3 : 0
                topRightRadius: index === 1 ? 3 : 0
                bottomLeftRadius: index === 4 ? 3 : 0
                bottomRightRadius: index === 5 ? 3 : 0
                color: tileMa.pressed ? pop.theme.containerHigh : tileMa.containsMouse ? pop.theme.container : pop.theme.surface

                Rectangle {                  // on: accent bar on the left edge
                    width: 2; height: tile.on ? 26 : 0
                    anchors.verticalCenter: parent.verticalCenter
                    color: pop.theme.primary
                    Behavior on height { NumberAnimation { duration: 140; easing.type: Easing.OutQuart } }
                }
                Text {
                    id: tileIcon
                    x: 16; anchors.verticalCenter: parent.verticalCenter
                    text: tile.modelData.icon
                    color: tile.on ? pop.theme.primary : pop.theme.subtext
                    font { family: "Material Symbols Rounded"; pixelSize: 20 }
                }
                Column {
                    anchors { left: tileIcon.right; leftMargin: 14; right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    spacing: 3
                    Text {
                        width: parent.width
                        text: tile.modelData.title.toUpperCase()
                        elide: Text.ElideRight
                        color: pop.theme.subtext
                        font { family: pop.mono; pixelSize: 9; letterSpacing: 1 }
                    }
                    Text {
                        width: parent.width
                        text: tile.modelData.sub
                        elide: Text.ElideRight
                        color: tile.on ? pop.theme.text : pop.theme.subtext
                        font { family: "Inter"; pixelSize: 13; weight: Font.Medium }
                    }
                }
                MouseArea {
                    id: tileMa
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: mouse => {
                        if (mouse.button === Qt.RightButton && tile.modelData.rclick !== "")
                            pop.runAfterClose(tile.modelData.rclick);
                        else
                            pop.toggle(tile.modelData.key);
                    }
                }
            }
        }
    }

    // ---- volume, brightness, background opacity ----
    Column {
        id: sliders
        y: grid.y + grid.height + 14
        width: parent.width
        spacing: 6
        Gauge {
            width: parent.width; theme: pop.theme
            label: "VOL"; value: Math.round((pop.audio?.volume ?? 0) * 100); off: pop.audio?.muted ?? false
            onLabelClicked: if (pop.audio) pop.audio.muted = !pop.audio.muted
            onMoved: v => { if (pop.audio) pop.audio.volume = v / 100; }
        }
        Gauge {
            width: parent.width; theme: pop.theme
            label: "LUM"; value: pop.brightness; min: 2
            onMoved: v => { pop.brightness = v; if (!lumTimer.running) lumTimer.start(); }
        }
        Gauge {   // click the label: solid / last glass level
            width: parent.width; theme: pop.theme
            label: "OPA"; value: pop.bgOpacity
            onLabelClicked: Quickshell.execDetached([pop.bin + "opacity", "toggle"])
            onMoved: v => pop.setOpacity(v)
        }
        Item {    // accent, only while the wallpaper is black-and-white
            visible: pop.neutral
            width: parent.width; height: 26
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "ACC"
                color: pop.theme.subtext
                font { family: pop.mono; pixelSize: 11; letterSpacing: 1; weight: Font.Medium }
            }
            Row {
                x: 48; height: parent.height
                Repeater {
                    model: pop.accents
                    Item {
                        id: swatch
                        required property var modelData
                        readonly property bool on: modelData.name === pop.accent
                        width: 28; height: 26
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: swatch.on ? 18 : swatchMa.containsMouse ? 15 : 12; height: width
                            radius: 2
                            color: swatch.modelData.hex
                            Behavior on width { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                        }
                        MouseArea {
                            id: swatchMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                pop.accent = swatch.modelData.name;
                                Quickshell.execDetached([pop.bin + "wallpaper", "--accent", pop.accent]);
                            }
                        }
                    }
                }
            }
        }
    }
}
