//@ pragma DefaultEnv QS_NO_RELOAD_POPUP=1
// Quick Settings Control Center (on-demand Quickshell popup, zero RAM when closed).
// Left-click tiles to toggle, right-click Wi-Fi/BT to open nmtui/bluetui, drag sliders.

import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    Popup {
        id: pop
        name: "control"
        place: "top"
        cardWidth: 440

        readonly property string stateCmd: Quickshell.env("HOME") + "/.local/bin/control-state"
        property var st: ({
            wifi: false, wifiName: "", bt: false, btDevices: 0,
            nightlight: false, dnd: false, profile: "balanced",
            themeMode: "dark", scheme: "smart", volume: 50, muted: false, brightness: 50, opacity: 100
        })

        function applyState(raw) {
            try {
                const parsed = JSON.parse(raw);
                if (parsed && typeof parsed === "object") pop.st = parsed;
            } catch (e) {}
        }

        function runCmd(args) {
            if (mutator.running) return;
            mutator.command = [stateCmd].concat(args);
            mutator.running = true;
        }

        // Fast non-blocking slider apply (never drops final drag value or snaps back)
        property string pendingSliderKey: ""
        property int pendingSliderVal: -1

        function flushSlider() {
            if (pendingSliderKey === "" || pendingSliderVal < 0) return;
            const k = pendingSliderKey, v = pendingSliderVal;
            pendingSliderKey = "";
            pendingSliderVal = -1;
            if (k === "volume") {
                Quickshell.execDetached(["wpctl", "set-volume", "-l", "1", "@DEFAULT_AUDIO_SINK@", v + "%"]);
            } else if (k === "brightness") {
                Quickshell.execDetached(["brightnessctl", "-q", "set", Math.max(2, v) + "%"]);
            } else if (k === "opacity") {
                Quickshell.execDetached([Quickshell.env("HOME") + "/.local/bin/opacity", "set", String(Math.max(55, v))]);
            }
        }

        function setSlider(key, val) {
            pendingSliderKey = key;
            pendingSliderVal = val;
            if (!sliderTimer.running) sliderTimer.start();
        }

        Timer {
            id: sliderTimer
            interval: 40
            repeat: false
            onTriggered: pop.flushSlider()
        }

        function profileLabel(p) {
            if (p === "performance") return "Performance";
            if (p === "power-saver") return "Power Saver";
            return "Balanced";
        }
        function profileIcon(p) {
            if (p === "performance") return "bolt";
            if (p === "power-saver") return "eco";
            return "balance";
        }

        Process {
            id: loader
            command: [pop.stateCmd]
            running: true
            stdout: StdioCollector { onStreamFinished: pop.applyState(text) }
        }
        Process {
            id: mutator
            stdout: StdioCollector { onStreamFinished: pop.applyState(text) }
        }

        // ---- header ----
        Item {
            id: header
            width: parent.width; height: 28
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Control Center"
                    color: pop.theme.text
                    font { family: "JetBrainsMono Nerd Font"; pixelSize: 16; bold: true }
                }
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: schemeRow.implicitWidth + 14; height: 22; radius: 8
                    color: schemeMa.containsMouse ? pop.theme.containerHigh : Qt.alpha(pop.theme.primary, 0.14)
                    Row {
                        id: schemeRow
                        anchors.centerIn: parent
                        spacing: 4
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "palette"
                            color: pop.theme.primary
                            font { family: "Material Symbols Rounded"; pixelSize: 13 }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: pop.st.scheme || "smart"
                            color: pop.theme.primary
                            font { family: "JetBrainsMono Nerd Font"; pixelSize: 10; bold: true }
                        }
                    }
                    MouseArea {
                        id: schemeMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: pop.runCmd(["toggle", "scheme"])
                    }
                }
            }
            Row {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: 6
                Repeater {
                    model: [
                        { icon: "monitor_heart", tip: "btop",  cmd: "uwsm app -- kitty --class=tui-float -e btop" },
                        { icon: "tune",          tip: "audio", cmd: "uwsm app -- kitty --class=tui-float -e wiremix" },
                        { icon: "power_settings_new", tip: "power", cmd: "~/.local/bin/popup power" }
                    ]
                    Rectangle {
                        id: hdrBtn
                        required property var modelData
                        width: 28; height: 28; radius: 8
                        color: hdrMa.containsMouse ? pop.theme.containerHigh : pop.theme.container
                        Text {
                            anchors.centerIn: parent
                            text: hdrBtn.modelData.icon
                            color: hdrMa.containsMouse ? pop.theme.primary : pop.theme.subtext
                            font { family: "Material Symbols Rounded"; pixelSize: 17 }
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

        // ---- 3x2 quick toggles ----
        Grid {
            id: grid
            y: header.height + 14
            columns: 2
            spacing: 10

            readonly property var tiles: [
                {
                    key: "wifi",
                    icon: pop.st.wifi ? "wifi" : "wifi_off",
                    title: "Wi-Fi",
                    sub: pop.st.wifi ? (pop.st.wifiName !== "" ? pop.st.wifiName : "On") : "Off",
                    active: pop.st.wifi,
                    rclick: "uwsm app -- kitty --class=tui-float -e nmtui"
                },
                {
                    key: "bt",
                    icon: pop.st.bt ? "bluetooth" : "bluetooth_disabled",
                    title: "Bluetooth",
                    sub: pop.st.bt ? (pop.st.btDevices > 0 ? (pop.st.btDevices + " connected") : "On") : "Off",
                    active: pop.st.bt,
                    rclick: "uwsm app -- kitty --class=tui-float -e bluetui"
                },
                {
                    key: "nightlight",
                    icon: pop.st.nightlight ? "bedtime" : "wb_sunny",
                    title: "Night Light",
                    sub: pop.st.nightlight ? "4000K" : "Off",
                    active: pop.st.nightlight,
                    rclick: ""
                },
                {
                    key: "dnd",
                    icon: pop.st.dnd ? "notifications_off" : "notifications",
                    title: "Do Not Disturb",
                    sub: pop.st.dnd ? "Muted" : "Active",
                    active: pop.st.dnd,
                    rclick: "dunstctl history-pop"
                },
                {
                    key: "profile",
                    icon: pop.profileIcon(pop.st.profile),
                    title: "Power Profile",
                    sub: pop.profileLabel(pop.st.profile),
                    active: pop.st.profile === "performance",
                    rclick: ""
                },
                {
                    key: "theme",
                    icon: pop.st.themeMode === "light" ? "light_mode" : "dark_mode",
                    title: "Color Mode",
                    sub: pop.st.themeMode === "light" ? "Light" : "Dark",
                    active: pop.st.themeMode === "light",
                    rclick: "~/.local/bin/wallpaper"
                }
            ]

            Repeater {
                model: grid.tiles
                Rectangle {
                    id: tile
                    required property var modelData
                    readonly property bool on: modelData.active
                    readonly property color fg: on ? pop.theme.primaryText : pop.theme.text
                    readonly property color subFg: on ? Qt.alpha(pop.theme.primaryText, 0.78) : pop.theme.subtext

                    width: (pop.cardWidth - 2 * pop.padding - 10) / 2
                    height: 62
                    radius: 14
                    color: on ? pop.theme.primary : (tileMa.containsMouse ? pop.theme.containerHigh : pop.theme.container)
                    scale: tileMa.pressed ? 0.96 : 1
                    Behavior on color { ColorAnimation { duration: 150 } }
                    Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutBack } }

                    Text {
                        id: tileIcon
                        x: 14; anchors.verticalCenter: parent.verticalCenter
                        text: tile.modelData.icon
                        color: tile.fg
                        font { family: "Material Symbols Rounded"; pixelSize: 24; variableAxes: ({ "FILL": tile.on ? 1 : 0 }) }
                    }
                    Column {
                        anchors { left: tileIcon.right; leftMargin: 12; right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                        spacing: 1
                        Text {
                            width: parent.width
                            text: tile.modelData.title
                            elide: Text.ElideRight
                            color: tile.fg
                            font { family: "JetBrainsMono Nerd Font"; pixelSize: 12; bold: true }
                        }
                        Text {
                            width: parent.width
                            text: tile.modelData.sub
                            elide: Text.ElideRight
                            color: tile.subFg
                            font { family: "JetBrainsMono Nerd Font"; pixelSize: 10 }
                        }
                    }

                    MouseArea {
                        id: tileMa
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: (mouse) => {
                            if (mouse.button === Qt.RightButton && tile.modelData.rclick !== "") {
                                pop.runAfterClose(tile.modelData.rclick);
                            } else {
                                pop.runCmd(["toggle", tile.modelData.key]);
                            }
                        }
                    }
                }
            }
        }

        // ---- sliders (volume + brightness) ----
        Column {
            id: sliders
            y: grid.y + grid.height + 16
            width: parent.width
            spacing: 12

            // Volume slider
            Row {
                width: parent.width; height: 32; spacing: 10
                Rectangle {
                    width: 32; height: 32; radius: 10
                    color: pop.st.muted ? pop.theme.containerHigh : pop.theme.container
                    Text {
                        anchors.centerIn: parent
                        text: pop.st.muted ? "volume_off" : (pop.st.volume > 50 ? "volume_up" : "volume_down")
                        color: pop.st.muted ? pop.theme.error : pop.theme.primary
                        font { family: "Material Symbols Rounded"; pixelSize: 19 }
                    }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: pop.runCmd(["toggle", "mute"])
                    }
                }
                Rectangle {
                    id: volTrack
                    width: parent.width - 32 - 44 - 20; height: 14
                    anchors.verticalCenter: parent.verticalCenter
                    radius: 7
                    color: pop.theme.container
                    Rectangle {
                        width: parent.width * (pop.st.volume / 100)
                        height: parent.height; radius: 7
                        color: pop.st.muted ? pop.theme.outline : pop.theme.primary
                        Behavior on width { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }
                    }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        function setFromX(mx) {
                            const pct = Math.max(0, Math.min(100, Math.round((mx / width) * 100)));
                            pop.st = Object.assign({}, pop.st, { volume: pct });
                            pop.setSlider("volume", pct);
                        }
                        onPressed: (m) => setFromX(m.x)
                        onPositionChanged: (m) => { if (pressed) setFromX(m.x); }
                        onReleased: pop.flushSlider()
                    }
                }
                Text {
                    width: 44; anchors.verticalCenter: parent.verticalCenter
                    horizontalAlignment: Text.AlignRight
                    text: pop.st.volume + "%"
                    color: pop.theme.subtext
                    font { family: "JetBrainsMono Nerd Font"; pixelSize: 11; bold: true }
                }
            }

            // Brightness slider
            Row {
                width: parent.width; height: 32; spacing: 10
                Rectangle {
                    width: 32; height: 32; radius: 10
                    color: pop.theme.container
                    Text {
                        anchors.centerIn: parent
                        text: "brightness_6"
                        color: pop.theme.primary
                        font { family: "Material Symbols Rounded"; pixelSize: 19 }
                    }
                }
                Rectangle {
                    id: briTrack
                    width: parent.width - 32 - 44 - 20; height: 14
                    anchors.verticalCenter: parent.verticalCenter
                    radius: 7
                    color: pop.theme.container
                    Rectangle {
                        width: parent.width * (pop.st.brightness / 100)
                        height: parent.height; radius: 7
                        color: pop.theme.primary
                        Behavior on width { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }
                    }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        function setFromX(mx) {
                            const pct = Math.max(2, Math.min(100, Math.round((mx / width) * 100)));
                            pop.st = Object.assign({}, pop.st, { brightness: pct });
                            pop.setSlider("brightness", pct);
                        }
                        onPressed: (m) => setFromX(m.x)
                        onPositionChanged: (m) => { if (pressed) setFromX(m.x); }
                        onReleased: pop.flushSlider()
                    }
                }
                Text {
                    width: 44; anchors.verticalCenter: parent.verticalCenter
                    horizontalAlignment: Text.AlignRight
                    text: pop.st.brightness + "%"
                    color: pop.theme.subtext
                    font { family: "JetBrainsMono Nerd Font"; pixelSize: 11; bold: true }
                }
            }

            // Window Opacity slider (55% - 100%; click icon to toggle Glass / Solid)
            Row {
                width: parent.width; height: 32; spacing: 10
                Rectangle {
                    width: 32; height: 32; radius: 10
                    color: pop.st.opacity < 98 ? pop.theme.primary : pop.theme.container
                    Text {
                        anchors.centerIn: parent
                        text: "blur_on"
                        color: pop.st.opacity < 98 ? pop.theme.primaryText : pop.theme.primary
                        font { family: "Material Symbols Rounded"; pixelSize: 19 }
                    }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: pop.runCmd(["toggle", "opacity"])
                    }
                }
                Rectangle {
                    id: opTrack
                    width: parent.width - 32 - 44 - 20; height: 14
                    anchors.verticalCenter: parent.verticalCenter
                    radius: 7
                    color: pop.theme.container
                    Rectangle {
                        width: parent.width * Math.max(0, Math.min(1, (pop.st.opacity - 55) / 45))
                        height: parent.height; radius: 7
                        color: pop.theme.primary
                        Behavior on width { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }
                    }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        function setFromX(mx) {
                            const pct = Math.max(55, Math.min(100, Math.round(55 + (mx / width) * 45)));
                            pop.st = Object.assign({}, pop.st, { opacity: pct });
                            pop.setSlider("opacity", pct);
                        }
                        onPressed: (m) => setFromX(m.x)
                        onPositionChanged: (m) => { if (pressed) setFromX(m.x); }
                        onReleased: pop.flushSlider()
                    }
                }
                Text {
                    width: 44; anchors.verticalCenter: parent.verticalCenter
                    horizontalAlignment: Text.AlignRight
                    text: pop.st.opacity + "%"
                    color: pop.theme.subtext
                    font { family: "JetBrainsMono Nerd Font"; pixelSize: 11; bold: true }
                }
            }
        }

        Text {
            y: sliders.y + sliders.height + 14
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: "Click toggle  ·  Right-click settings  ·  Esc close"
            color: Qt.alpha(pop.theme.subtext, 0.7)
            font { family: "JetBrainsMono Nerd Font"; pixelSize: 10 }
        }
    }
}
