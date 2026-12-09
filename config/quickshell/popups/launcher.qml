//@ pragma DefaultEnv QS_NO_RELOAD_POPUP=1
// App launcher with built-in calculator (on-demand Quickshell replacement for wofi).
// Type to search apps (or start with "=" to calculate), Enter/click to launch or copy.

import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    Popup {
        id: pop
        name: "launcher"
        cardWidth: 560

        property var apps: []          // [{id, name, desc, exec, icon, terminal, search}]
        property string query: ""

        readonly property string calcResult: {
            const raw = query.trim();
            if (raw === "") return "";
            const explicit = raw.startsWith("=");
            const expr = explicit ? raw.slice(1).trim() : raw;
            if (expr === "") return "";
            // Require at least one operator unless explicit "="
            if (!explicit && !/[+\-*/%^()]/.test(expr)) return "";
            if (!explicit && !/\d/.test(expr)) return "";
            // Strict allowlist: digits, decimal points, whitespace, operators, and safe math names
            const clean = expr
                .replace(/\bpi\b/gi, "Math.PI")
                .replace(/\be\b/g, "Math.E")
                .replace(/\b(sqrt|abs|round|floor|ceil|sin|cos|tan|log|pow|min|max)\b/gi, m => "Math." + m.toLowerCase())
                .replace(/\^/g, "**");
            const stripped = clean.replace(/Math\.(PI|E|sqrt|abs|round|floor|ceil|sin|cos|tan|log|pow|min|max)/g, "");
            if (!/^[\d\s+\-*/%().,]+$/.test(stripped)) return "";
            try {
                const v = Function('"use strict"; return (' + clean + ')')();
                if (typeof v !== "number" || !isFinite(v)) return "";
                return Number(v.toFixed(10)).toString();
            } catch (e) {
                return "";
            }
        }

        readonly property var filtered: {
            const q = query.toLowerCase().trim();
            if (q === "") return apps;
            if (q.startsWith("=")) return [];
            const words = q.split(/\s+/);
            const scored = [];
            for (let i = 0; i < apps.length; i++) {
                const a = apps[i];
                if (!words.every(w => a.search.includes(w))) continue;
                const name = a.name.toLowerCase();
                const id = a.id.toLowerCase();
                let rank = 6;
                if (name === q) rank = 0;
                else if (name.startsWith(q)) rank = 1;
                else if (name.split(/[\s\-_]+/).some(p => p.startsWith(q))) rank = 2;
                else if (name.includes(q)) rank = 3;
                else if (words.every(w => name.includes(w))) rank = 4;
                else if (id.startsWith(q)) rank = 5;
                scored.push({ a, rank, i });
            }
            scored.sort((x, y) => (x.rank - y.rank) || (x.i - y.i));
            return scored.map(x => x.a);
        }

        function launch(a) {
            if (!a) return;
            pop.runAfterClose('~/.local/bin/apps-list --launch "$1"', [a.id]);
        }

        function copyCalc() {
            if (calcResult === "") return;
            pop.runAfterClose('printf "%s" "$1" | wl-copy && notify-send -u low "Calculator" "Copied: $1"', [calcResult]);
        }

        Process {
            command: [Quickshell.env("HOME") + "/.local/bin/apps-list"]
            running: true
            stdout: StdioCollector {
                onStreamFinished: {
                    try { pop.apps = JSON.parse(text); }
                    catch (e) { pop.apps = []; }
                }
            }
        }

        // ---- header ----
        Item {
            id: header
            width: parent.width; height: 28
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "Applications"
                color: pop.theme.text
                font { family: "JetBrainsMono Nerd Font"; pixelSize: 16; bold: true }
            }
            Text {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                text: pop.calcResult !== "" ? "Calculator" : (pop.filtered.length + " apps")
                color: pop.calcResult !== "" ? pop.theme.primary : pop.theme.subtext
                font { family: "JetBrainsMono Nerd Font"; pixelSize: 11 }
            }
        }

        // ---- search ----
        Rectangle {
            id: searchBox
            y: header.height + 12
            width: parent.width; height: 42
            radius: 12
            color: pop.theme.container
            border.width: search.activeFocus ? 1 : 0
            border.color: pop.theme.primary

            Text {
                id: searchIcon
                x: 12; anchors.verticalCenter: parent.verticalCenter
                text: pop.calcResult !== "" ? "calculate" : "search"
                color: pop.calcResult !== "" ? pop.theme.primary : pop.theme.subtext
                font { family: "Material Symbols Rounded"; pixelSize: 20 }
            }
            TextInput {
                id: search
                anchors { left: searchIcon.right; leftMargin: 8; right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                color: pop.theme.text
                font { family: "JetBrainsMono Nerd Font"; pixelSize: 13 }
                clip: true
                focus: true
                onTextChanged: { pop.query = text; list.currentIndex = 0; list.positionViewAtBeginning(); }

                Text {
                    visible: search.text === ""
                    text: "Search apps or calculate (=2+2)…"
                    color: Qt.alpha(pop.theme.subtext, 0.6)
                    font: search.font
                }

                Keys.onPressed: (e) => {
                    if (e.key === Qt.Key_Down || e.key === Qt.Key_Tab) { list.incrementCurrentIndex(); e.accepted = true; }
                    else if (e.key === Qt.Key_Up || e.key === Qt.Key_Backtab) { list.decrementCurrentIndex(); e.accepted = true; }
                    else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                        if (pop.calcResult !== "" && pop.filtered.length === 0) pop.copyCalc();
                        else if (pop.filtered.length > 0) pop.launch(pop.filtered[list.currentIndex]);
                        else if (pop.calcResult !== "") pop.copyCalc();
                        e.accepted = true;
                    }
                }
            }
        }

        // ---- calculator result banner ----
        Rectangle {
            id: calcCard
            visible: pop.calcResult !== ""
            y: searchBox.y + searchBox.height + 10
            width: parent.width
            height: visible ? 52 : 0
            radius: 12
            color: Qt.alpha(pop.theme.primary, 0.14)
            border.width: 1
            border.color: Qt.alpha(pop.theme.primary, 0.5)

            Text {
                id: calcEq
                x: 14; anchors.verticalCenter: parent.verticalCenter
                text: "= " + pop.calcResult
                color: pop.theme.primary
                font { family: "JetBrainsMono Nerd Font"; pixelSize: 18; bold: true }
            }
            Text {
                anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                text: "Enter / click to copy"
                color: pop.theme.subtext
                font { family: "JetBrainsMono Nerd Font"; pixelSize: 11 }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: pop.copyCalc()
            }
        }

        // ---- empty state ----
        Text {
            visible: pop.filtered.length === 0 && pop.calcResult === "" && pop.apps.length > 0
            y: searchBox.y + searchBox.height + 30
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: "No matching applications"
            color: pop.theme.subtext
            font { family: "JetBrainsMono Nerd Font"; pixelSize: 13 }
            bottomPadding: 30
        }

        // ---- app list ----
        ListView {
            id: list
            y: calcCard.visible ? (calcCard.y + calcCard.height + 8) : (searchBox.y + searchBox.height + 12)
            width: parent.width
            height: {
                if (pop.filtered.length === 0) return pop.calcResult !== "" ? 0 : 70;
                return Math.min(contentHeight, 416);
            }
            clip: true
            spacing: 4
            model: pop.filtered
            highlightMoveDuration: 100
            boundsBehavior: Flickable.StopAtBounds
            keyNavigationWraps: true

            highlight: Rectangle { radius: 12; color: pop.theme.containerHigh }

            delegate: Item {
                id: row
                required property var modelData
                required property int index
                width: list.width; height: 48

                Item {
                    id: iconBox
                    x: 10; anchors.verticalCenter: parent.verticalCenter
                    width: 30; height: 30

                    Image {
                        anchors.fill: parent
                        visible: row.modelData.icon !== ""
                        source: row.modelData.icon !== "" ? ("file://" + row.modelData.icon) : ""
                        sourceSize: Qt.size(64, 64)
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: row.modelData.icon === ""
                        text: row.modelData.terminal ? "terminal" : "apps"
                        color: row.index === list.currentIndex ? pop.theme.primary : pop.theme.subtext
                        font { family: "Material Symbols Rounded"; pixelSize: 22 }
                    }
                }

                Column {
                    anchors {
                        left: iconBox.right; leftMargin: 12
                        right: tuiBadge.visible ? tuiBadge.left : parent.right
                        rightMargin: 12
                        verticalCenter: parent.verticalCenter
                    }
                    spacing: 1
                    Text {
                        width: parent.width
                        text: row.modelData.name
                        elide: Text.ElideRight
                        color: pop.theme.text
                        font { family: "JetBrainsMono Nerd Font"; pixelSize: 13; bold: true }
                    }
                    Text {
                        visible: row.modelData.desc !== ""
                        width: parent.width
                        text: row.modelData.desc
                        elide: Text.ElideRight
                        color: pop.theme.subtext
                        font { family: "JetBrainsMono Nerd Font"; pixelSize: 10 }
                    }
                }

                Rectangle {
                    id: tuiBadge
                    visible: row.modelData.terminal
                    anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    width: 34; height: 20; radius: 6
                    color: Qt.alpha(pop.theme.primary, 0.14)
                    Text {
                        anchors.centerIn: parent
                        text: "TUI"
                        color: pop.theme.primary
                        font { family: "JetBrainsMono Nerd Font"; pixelSize: 9; bold: true }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: list.currentIndex = row.index
                    onClicked: pop.launch(row.modelData)
                }
            }
        }

        Text {
            y: list.y + list.height + 12
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: "Enter launch  ·  =math calculate  ·  Esc close"
            color: Qt.alpha(pop.theme.subtext, 0.7)
            font { family: "JetBrainsMono Nerd Font"; pixelSize: 10 }
        }
    }
}
