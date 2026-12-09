//@ pragma DefaultEnv QS_NO_RELOAD_POPUP=1
// Emoji picker, like the emoji search in Serpantinum's launcher.
// Type to search by name, arrows to move, Enter or click to paste.

import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    Popup {
        id: pop
        name: "emoji"
        cardWidth: 480

        property var all: []            // [{c, n}]
        property string query: ""
        readonly property var filtered: {
            const q = query.toLowerCase().trim();
            if (q === "") return all;
            const words = q.split(/\s+/);
            return all.filter(e => words.every(w => e.n.includes(w)));
        }
        readonly property var current: filtered[grid.currentIndex]

        function paste(e) { if (e) pop.runAfterClose('printf "%s" "$1" | ~/.local/bin/clip-paste', [e.c]); }

        Process {
            command: [Quickshell.env("HOME") + "/.local/bin/emoji-list"]
            running: true
            stdout: StdioCollector {
                onStreamFinished: pop.all = text.split("\n").filter(l => l).map(l => {
                    const [c, n] = l.split("\t");
                    return { c, n };
                })
            }
        }

        // ---- search ----
        Rectangle {
            id: searchBox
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
                onTextChanged: { pop.query = text; grid.currentIndex = 0; grid.positionViewAtBeginning(); }

                Text {
                    visible: search.text === ""
                    text: "Search emoji… (e.g. heart, smile, fire)"
                    color: Qt.alpha(pop.theme.subtext, 0.6)
                    font: search.font
                }

                Keys.onPressed: (e) => {
                    if (e.key === Qt.Key_Right) grid.moveCurrentIndexRight();
                    else if (e.key === Qt.Key_Left) grid.moveCurrentIndexLeft();
                    else if (e.key === Qt.Key_Down) grid.moveCurrentIndexDown();
                    else if (e.key === Qt.Key_Up) grid.moveCurrentIndexUp();
                    else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) pop.paste(pop.current);
                    else return;
                    e.accepted = true;
                }
            }
        }

        // ---- grid ----
        GridView {
            id: grid
            y: searchBox.height + 12
            width: parent.width
            height: 7 * 48
            cellWidth: width / 9; cellHeight: 48
            clip: true
            model: pop.filtered
            highlightMoveDuration: 100
            boundsBehavior: Flickable.StopAtBounds

            highlight: Rectangle { radius: 12; color: pop.theme.containerHigh; border.width: 1; border.color: Qt.alpha(pop.theme.primary, 0.6) }

            delegate: Item {
                id: cell
                required property var modelData
                required property int index
                width: grid.cellWidth; height: grid.cellHeight
                Text {
                    anchors.centerIn: parent
                    text: cell.modelData.c
                    font { family: "Noto Color Emoji"; pixelSize: 26 }
                    scale: ma.containsMouse ? 1.2 : 1
                    Behavior on scale { NumberAnimation { duration: 120 } }
                }
                MouseArea {
                    id: ma
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: grid.currentIndex = cell.index
                    onClicked: pop.paste(cell.modelData)
                }
            }

            Text {
                anchors.centerIn: parent
                visible: pop.filtered.length === 0 && pop.all.length > 0
                text: "No emoji found"
                color: pop.theme.subtext
                font { family: "JetBrainsMono Nerd Font"; pixelSize: 13 }
            }
        }

        // ---- name of the selected emoji ----
        Text {
            y: grid.y + grid.height + 10
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: pop.current ? pop.current.n : " "
            color: pop.theme.subtext
            font { family: "JetBrainsMono Nerd Font"; pixelSize: 11; capitalization: Font.Capitalize }
        }
    }
}
