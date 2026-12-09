//@ pragma DefaultEnv QS_NO_RELOAD_POPUP=1
// Window switcher (SUPER+Tab) - jump to or close any open window across all workspaces.

import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    Popup {
        id: pop
        name: "windows"
        cardWidth: 580

        property var entries: []       // [{address, cls, title, ws, active, icon, search}]
        property string query: ""
        readonly property var filtered: {
            const q = query.toLowerCase().trim();
            if (q === "") return entries;
            const words = q.split(/\s+/);
            return entries.filter(w => words.every(word => w.search.includes(word)));
        }

        function load() { lister.running = true; }

        function focusWin(w) {
            if (!w) return;
            pop.runAfterClose('~/.local/bin/windows-list --focus "$1"', [w.address]);
        }

        function closeWin(w) {
            if (!w) return;
            closer.command = [Quickshell.env("HOME") + "/.local/bin/windows-list", "--close", w.address];
            closer.running = true;
        }

        Process {
            id: lister
            command: [Quickshell.env("HOME") + "/.local/bin/windows-list"]
            running: true
            stdout: StdioCollector {
                onStreamFinished: {
                    try {
                        pop.entries = JSON.parse(text);
                        // Pre-select the previously focused window (index 1) for instant Alt-Tab feel
                        if (pop.query === "" && pop.entries.length > 1) list.currentIndex = 1;
                    } catch (e) { pop.entries = []; }
                }
            }
        }
        Process { id: closer; onExited: pop.load() }

        // ---- header ----
        Item {
            id: header
            width: parent.width; height: 28
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "Windows"
                color: pop.theme.text
                font { family: "JetBrainsMono Nerd Font"; pixelSize: 16; bold: true }
            }
            Text {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                text: pop.filtered.length + " open"
                color: pop.theme.subtext
                font { family: "JetBrainsMono Nerd Font"; pixelSize: 11 }
            }
        }

        // ---- search ----
        Rectangle {
            id: searchBox
            y: header.height + 12
            width: parent.width; height: 40
            radius: 12
            color: pop.theme.container
            border.width: search.activeFocus ? 1 : 0
            border.color: pop.theme.primary

            Text {
                id: searchIcon
                x: 12; anchors.verticalCenter: parent.verticalCenter
                text: "search"
                color: pop.theme.subtext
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
                    text: "Switch window…"
                    color: Qt.alpha(pop.theme.subtext, 0.6)
                    font: search.font
                }

                Keys.onPressed: (e) => {
                    if (e.key === Qt.Key_Down || e.key === Qt.Key_Tab) { list.incrementCurrentIndex(); e.accepted = true; }
                    else if (e.key === Qt.Key_Up || e.key === Qt.Key_Backtab) { list.decrementCurrentIndex(); e.accepted = true; }
                    else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { pop.focusWin(pop.filtered[list.currentIndex]); e.accepted = true; }
                    else if (e.key === Qt.Key_Delete && (e.modifiers & Qt.ShiftModifier)) { pop.closeWin(pop.filtered[list.currentIndex]); e.accepted = true; }
                }
            }
        }

        // ---- empty state ----
        Text {
            visible: pop.filtered.length === 0
            y: searchBox.y + searchBox.height + 30
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: pop.entries.length === 0 ? "No open windows" : "No matching windows"
            color: pop.theme.subtext
            font { family: "JetBrainsMono Nerd Font"; pixelSize: 13 }
            bottomPadding: 30
        }

        // ---- list ----
        ListView {
            id: list
            y: searchBox.y + searchBox.height + 12
            width: parent.width
            height: pop.filtered.length === 0 ? 70 : Math.min(contentHeight, 420)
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
                    width: 28; height: 28

                    Image {
                        anchors.fill: parent
                        visible: row.modelData.icon !== ""
                        source: row.modelData.icon !== "" ? ("file://" + row.modelData.icon) : ""
                        sourceSize: Qt.size(56, 56)
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: row.modelData.icon === ""
                        text: "web_asset"
                        color: row.index === list.currentIndex ? pop.theme.primary : pop.theme.subtext
                        font { family: "Material Symbols Rounded"; pixelSize: 20 }
                    }
                }

                Column {
                    anchors {
                        left: iconBox.right; leftMargin: 12
                        right: wsPill.left; rightMargin: 12
                        verticalCenter: parent.verticalCenter
                    }
                    spacing: 1
                    Text {
                        width: parent.width
                        text: row.modelData.title
                        elide: Text.ElideRight
                        color: pop.theme.text
                        font { family: "JetBrainsMono Nerd Font"; pixelSize: 13; bold: row.modelData.active }
                    }
                    Text {
                        width: parent.width
                        text: row.modelData.cls + (row.modelData.active ? " · active" : "")
                        elide: Text.ElideRight
                        color: row.modelData.active ? pop.theme.primary : pop.theme.subtext
                        font { family: "JetBrainsMono Nerd Font"; pixelSize: 10 }
                    }
                }

                Rectangle {
                    id: wsPill
                    anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    width: 28; height: 24; radius: 7
                    color: row.modelData.active ? pop.theme.primary : pop.theme.container
                    Text {
                        anchors.centerIn: parent
                        text: row.modelData.ws
                        color: row.modelData.active ? pop.theme.primaryText : pop.theme.subtext
                        font { family: "JetBrainsMono Nerd Font"; pixelSize: 12; bold: true }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: list.currentIndex = row.index
                    onClicked: pop.focusWin(row.modelData)
                }
            }
        }

        Text {
            y: list.y + list.height + 12
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: "Enter focus  ·  Shift+Del close  ·  Esc cancel"
            color: Qt.alpha(pop.theme.subtext, 0.7)
            font { family: "JetBrainsMono Nerd Font"; pixelSize: 10 }
        }
    }
}
