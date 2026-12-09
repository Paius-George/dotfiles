//@ pragma DefaultEnv QS_NO_RELOAD_POPUP=1
// Keybinds cheatsheet - parsed live from ~/.config/hypr/hyprland.lua.
// Type to filter by shortcut, description, or category; Esc or click outside to close.

import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    Popup {
        id: pop
        name: "keybinds"
        cardWidth: 620

        property var entries: []       // [{cat, keys, desc}]
        property string query: ""
        readonly property var filtered: {
            const q = query.toLowerCase().trim();
            if (q === "") return entries;
            const words = q.split(/\s+/);
            return entries.filter(e => {
                const hay = (e.cat + " " + e.keys + " " + e.desc).toLowerCase();
                return words.every(w => hay.includes(w));
            });
        }

        Process {
            command: [Quickshell.env("HOME") + "/.local/bin/keybinds-list"]
            running: true
            stdout: StdioCollector {
                onStreamFinished: {
                    try { pop.entries = JSON.parse(text); }
                    catch (e) { pop.entries = []; }
                }
            }
        }

        // ---- header ----
        Item {
            id: header
            width: parent.width; height: 28
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "Keybinds"
                color: pop.theme.text
                font { family: "JetBrainsMono Nerd Font"; pixelSize: 16; bold: true }
            }
            Text {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                text: pop.filtered.length + " shortcuts"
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
                    text: "Search shortcuts… (e.g. screenshot, workspace, media)"
                    color: Qt.alpha(pop.theme.subtext, 0.6)
                    font: search.font
                }

                Keys.onPressed: (e) => {
                    if (e.key === Qt.Key_Down) { list.incrementCurrentIndex(); e.accepted = true; }
                    else if (e.key === Qt.Key_Up) { list.decrementCurrentIndex(); e.accepted = true; }
                }
            }
        }

        // ---- empty state ----
        Text {
            visible: pop.filtered.length === 0
            y: searchBox.y + searchBox.height + 30
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: "No matching shortcuts"
            color: pop.theme.subtext
            font { family: "JetBrainsMono Nerd Font"; pixelSize: 13 }
            bottomPadding: 30
        }

        // ---- list ----
        ListView {
            id: list
            y: searchBox.y + searchBox.height + 12
            width: parent.width
            height: pop.filtered.length === 0 ? 70 : Math.min(contentHeight, 440)
            clip: true
            spacing: 4
            model: pop.filtered
            highlightMoveDuration: 100
            boundsBehavior: Flickable.StopAtBounds
            keyNavigationWraps: true

            highlight: Rectangle { radius: 10; color: pop.theme.containerHigh }

            delegate: Item {
                id: row
                required property var modelData
                required property int index
                width: list.width; height: 38

                Rectangle {
                    id: catPill
                    x: 8; anchors.verticalCenter: parent.verticalCenter
                    width: 78; height: 22; radius: 7
                    color: Qt.alpha(pop.theme.primary, row.index === list.currentIndex ? 0.22 : 0.10)
                    Text {
                        anchors.centerIn: parent
                        text: row.modelData.cat
                        color: pop.theme.primary
                        font { family: "JetBrainsMono Nerd Font"; pixelSize: 10; bold: true }
                    }
                }

                Text {
                    id: descText
                    anchors {
                        left: catPill.right; leftMargin: 10
                        right: keyPill.left; rightMargin: 12
                        verticalCenter: parent.verticalCenter
                    }
                    text: row.modelData.desc
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    color: pop.theme.text
                    font { family: "JetBrainsMono Nerd Font"; pixelSize: 12 }
                }

                Rectangle {
                    id: keyPill
                    anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    width: keyText.implicitWidth + 16; height: 24; radius: 7
                    color: pop.theme.container
                    border.width: 1
                    border.color: Qt.alpha(pop.theme.outline, 0.5)
                    Text {
                        id: keyText
                        anchors.centerIn: parent
                        text: row.modelData.keys
                        color: pop.theme.text
                        font { family: "JetBrainsMono Nerd Font"; pixelSize: 11; bold: true }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    onEntered: list.currentIndex = row.index
                }
            }
        }

        Text {
            y: list.y + list.height + 12
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: "Type to filter  ·  ↑/↓ scroll  ·  Esc close"
            color: Qt.alpha(pop.theme.subtext, 0.7)
            font { family: "JetBrainsMono Nerd Font"; pixelSize: 10 }
        }
    }
}
