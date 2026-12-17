//@ pragma DefaultEnv QS_NO_RELOAD_POPUP=1
// Workspace overview (SUPER+grave): every workspace as a miniature of its monitor
// with live window previews. Click a window to focus it, click a workspace to go
// there, drag a window onto another workspace (or the "+" tile) to move it.
// Keys: 1-9 / 0 jump to that workspace, Esc closes.
//
// Data comes from hyprctl (Quickshell's Hyprland module gets no data from the
// Lua-configured Hyprland 0.57); previews from the foreign-toplevel protocol.

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    Popup {
        id: pop
        name: "overview"
        dim: true
        padding: 22
        cardWidth: Math.min(width - 160, Math.max(flow.implicitW, 420) + 2 * padding)

        readonly property var kanji: ["", "一", "二", "三", "四", "五", "六", "七", "八", "九", "十"]
        readonly property real tileH: Math.min(220, (height - 260) / 2.4)
        readonly property string home: Quickshell.env("HOME")

        property var monitors: ({})   // name -> {x, y, w, h} in logical pixels
        property var tiles: []        // [{id, name, monitor, active, focused, windows: [...]}]
        property int nextFree: 0      // id for the "+" tile (0 = none left)

        function load() { reader.running = true; }

        function dispatch(lua) {
            Quickshell.execDetached(["hyprctl", "dispatch", lua]);
        }
        function gotoWorkspace(id) {
            pop.runAfterClose("hyprctl dispatch \"hl.dsp.focus({ workspace = $1 })\" >/dev/null", [String(id)]);
        }
        function focusWindow(addr) {
            pop.runAfterClose(pop.home + '/.local/bin/windows-list --focus "$1"', [addr]);
        }
        function moveWindow(addr, ws) {
            if (!/^0x[0-9a-f]+$/.test(addr)) return;
            mover.command = ["hyprctl", "dispatch",
                `hl.dsp.window.move({ workspace = ${Number(ws)}, window = "address:${addr}", follow = false })`];
            mover.running = true;
        }

        // Wayland toplevel (for the preview) of a client: the dup-th one with the same
        // app id + title. Re-evaluated when the toplevel list arrives or changes.
        function toplevelFor(w) {
            const same = ToplevelManager.toplevels.values.filter(t => t.appId === w.cls && t.title === w.title);
            return same[w.dup] ?? null;
        }

        function build(data) {
            const mons = {};
            for (const m of data.m) {
                const rot = m.transform % 2 === 1;
                const w = (rot ? m.height : m.width) / m.scale, h = (rot ? m.width : m.height) / m.scale;
                mons[m.name] = { x: m.x, y: m.y, w: w, h: h, active: m.activeWorkspace.id, focused: m.focused };
            }
            const icons = {};
            for (const e of data.i) icons[e.address] = e.icon;

            const seen = {};
            const byWs = {};
            for (const c of data.c) {
                if (c.workspace.id < 1 || c.mapped === false || c.hidden === true) continue;
                const mon = mons[data.m.find(m => m.id === c.monitor)?.name] ?? null;
                if (!mon) continue;
                if (!byWs[c.workspace.id]) byWs[c.workspace.id] = [];
                const key = c["class"] + "\n" + c.title;
                seen[key] = (seen[key] ?? -1) + 1;
                byWs[c.workspace.id].push({
                    address: c.address, cls: c["class"], title: c.title,
                    x: c.at[0] - mon.x, y: c.at[1] - mon.y, w: c.size[0], h: c.size[1],
                    floating: c.floating, focus: c.focusHistoryID, icon: icons[c.address] ?? "",
                    dup: seen[key]
                });
            }

            const list = [];
            for (const w of data.w) {
                if (w.id < 1) continue;
                const mon = mons[w.monitor];
                if (!mon) continue;
                const wins = (byWs[w.id] ?? []).sort((a, b) => (a.floating - b.floating) || (b.focus - a.focus));
                list.push({ id: w.id, name: w.name, monitor: mon, windows: wins,
                            active: mon.active === w.id, focused: mon.active === w.id && mon.focused });
            }
            list.sort((a, b) => a.id - b.id);
            const ids = new Set(list.map(t => t.id));
            let free = 0;
            for (let i = 1; i <= 10; i++) if (!ids.has(i)) { free = i; break; }
            pop.monitors = mons;
            pop.tiles = list;
            pop.nextFree = free;
        }

        Process {
            id: reader
            running: true
            command: ["sh", "-c", 'printf \'{"c":%s,"w":%s,"m":%s,"i":%s}\' "$(hyprctl -j clients)" "$(hyprctl -j workspaces)" "$(hyprctl -j monitors)" "$("$HOME/.local/bin/windows-list" 2>/dev/null || echo "[]")"']
            stdout: StdioCollector {
                onStreamFinished: { try { pop.build(JSON.parse(text)); } catch (e) { console.warn("overview:", e); } }
            }
        }
        Process { id: mover; onExited: pop.load() }

        // ---- header ----
        Item {
            width: parent.width; height: 28
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "Overview"
                color: pop.theme.text
                font { family: "Inter"; pixelSize: 16; bold: true }
            }
            Text {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                text: pop.tiles.length + (pop.tiles.length === 1 ? " workspace" : " workspaces")
                color: pop.theme.subtext
                font { family: "Inter"; pixelSize: 11 }
            }
        }

        // ---- workspace tiles ----
        Flow {
            id: flow
            y: 40
            width: parent.width
            spacing: 14
            // natural width of all tiles in one row (the card shrinks to it)
            readonly property real implicitW: {
                let w = 0;
                for (const t of pop.tiles) w += pop.tileH * t.monitor.w / t.monitor.h + spacing;
                if (pop.nextFree) w += pop.tileH * 0.5 + spacing;
                return w - spacing;
            }

            Repeater {
                model: pop.tiles
                delegate: Rectangle {
                    id: tile
                    required property var modelData
                    readonly property real k: height / modelData.monitor.h
                    width: pop.tileH * modelData.monitor.w / modelData.monitor.h
                    height: pop.tileH
                    radius: 12
                    color: drop.containsDrag ? Qt.alpha(pop.theme.primary, 0.18) : pop.theme.container
                    border.width: modelData.focused || drop.containsDrag ? 2 : 1
                    border.color: modelData.focused || drop.containsDrag ? pop.theme.primary
                                : (tileMouse.containsMouse ? Qt.alpha(pop.theme.primary, 0.5) : Qt.alpha(pop.theme.outline, 0.6))
                    clip: true
                    Behavior on color { ColorAnimation { duration: 120 } }

                    MouseArea {
                        id: tileMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: pop.gotoWorkspace(tile.modelData.id)
                    }
                    DropArea {
                        id: drop
                        anchors.fill: parent
                        onDropped: d => pop.moveWindow(d.source.address, tile.modelData.id)
                    }

                    Repeater {
                        model: tile.modelData.windows
                        delegate: Item {
                            id: winItem
                            required property var modelData
                            required property int index
                            readonly property string address: modelData.address
                            property bool wasDragged: false
                            x: modelData.x * tile.k; y: modelData.y * tile.k
                            width: Math.max(modelData.w * tile.k, 18); height: Math.max(modelData.h * tile.k, 14)
                            z: modelData.floating ? 2 : 1

                            Drag.active: winMouse.drag.active
                            Drag.source: winItem
                            Drag.hotSpot: Qt.point(width / 2, height / 2)

                            Rectangle {
                                id: frame
                                anchors.fill: parent
                                radius: 6
                                color: pop.theme.containerHigh
                                border.width: winMouse.containsMouse || winMouse.drag.active ? 2 : 1
                                border.color: winMouse.containsMouse || winMouse.drag.active ? pop.theme.primary : Qt.alpha(pop.theme.outline, 0.8)
                                clip: true

                                ScreencopyView {
                                    id: preview
                                    anchors { fill: parent; margins: 1 }
                                    captureSource: pop.toplevelFor(winItem.modelData)
                                    live: true
                                    visible: hasContent
                                }
                                Image {
                                    anchors.centerIn: parent
                                    visible: !preview.hasContent && winItem.modelData.icon !== ""
                                    width: Math.min(parent.width, parent.height) * 0.45; height: width
                                    source: winItem.modelData.icon !== "" ? "file://" + winItem.modelData.icon : ""
                                    sourceSize: Qt.size(64, 64)
                                    fillMode: Image.PreserveAspectFit
                                    asynchronous: true
                                }
                            }

                            MouseArea {
                                id: winMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                                drag.target: winItem
                                drag.threshold: 6
                                onPressed: winItem.wasDragged = false
                                onReleased: {
                                    if (winItem.wasDragged) {
                                        winItem.Drag.drop();
                                        pop.load();
                                    }
                                }
                                onClicked: if (!winItem.wasDragged) pop.focusWindow(winItem.address)
                                drag.onActiveChanged: {
                                    if (drag.active) {
                                        winItem.wasDragged = true;
                                        // lift the window out of its (clipping) tile while dragging
                                        const p = winItem.mapToItem(dragLayer, 0, 0);
                                        winItem.parent = dragLayer;
                                        winItem.x = p.x; winItem.y = p.y;
                                        winItem.z = 10;
                                    }
                                }
                            }
                        }
                    }

                    // workspace label
                    Rectangle {
                        anchors { left: parent.left; bottom: parent.bottom; margins: 6 }
                        z: 5
                        width: label.implicitWidth + 12; height: 20; radius: 6
                        color: tile.modelData.focused ? pop.theme.primary : Qt.alpha(pop.theme.surface, 0.85)
                        Text {
                            id: label
                            anchors.centerIn: parent
                            text: (pop.kanji[tile.modelData.id] ?? "") + "  " + tile.modelData.name
                            color: tile.modelData.focused ? pop.theme.primaryText : pop.theme.text
                            font { family: "Inter"; pixelSize: 11; bold: true }
                        }
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: tile.modelData.windows.length === 0
                        text: "Empty"
                        color: pop.theme.subtext
                        font { family: "Inter"; pixelSize: 11 }
                    }
                }
            }

            // "+" tile: drop a window here to send it to a new workspace
            Rectangle {
                visible: pop.nextFree > 0
                width: pop.tileH * 0.5; height: pop.tileH
                radius: 12
                color: newDrop.containsDrag ? Qt.alpha(pop.theme.primary, 0.18) : "transparent"
                border.width: newDrop.containsDrag ? 2 : 1
                border.color: newDrop.containsDrag ? pop.theme.primary : Qt.alpha(pop.theme.outline, 0.8)
                Column {
                    anchors.centerIn: parent
                    spacing: 2
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "add"
                        color: pop.theme.subtext
                        font { family: "Material Symbols Rounded"; pixelSize: 22 }
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: pop.kanji[pop.nextFree] ?? ""
                        color: pop.theme.subtext
                        font { family: "Inter"; pixelSize: 11; bold: true }
                    }
                }
                MouseArea { anchors.fill: parent; onClicked: pop.gotoWorkspace(pop.nextFree) }
                DropArea {
                    id: newDrop
                    anchors.fill: parent
                    onDropped: d => pop.moveWindow(d.source.address, pop.nextFree)
                }
            }
        }

        // footer
        Text {
            y: flow.y + flow.height + 14
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: "Click to focus · Drag to move · 1-9 jump · Esc close"
            color: pop.theme.subtext
            font { family: "Inter"; pixelSize: 10 }
        }
        Item { y: flow.y + flow.height + 30; width: 1; height: 1 }   // bottom spacing for the card

        // the dragged miniature is lifted here: above every tile, not clipped by them
        Item { id: dragLayer; z: 100 }

        // number keys: jump to workspace
        Item {
            focus: true
            Keys.onPressed: e => {
                const n = e.key === Qt.Key_0 ? 10 : e.key - Qt.Key_0;
                if (n >= 1 && n <= 10) { pop.gotoWorkspace(n); e.accepted = true; }
            }
        }
    }
}
