//@ pragma DefaultEnv QS_NO_RELOAD_POPUP=1
// Clipboard history (cliphist), styled after Serpantinum's clipboard panel.
// Type to search, Up/Down to move, Enter or click to paste, Shift+Delete to remove.

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io

ShellRoot {
    Popup {
        id: pop
        name: "clipboard"
        cardWidth: 540

        property var entries: []       // [{line, id, text, image, thumb}]
        property string query: ""
        readonly property var filtered: {
            const q = query.toLowerCase();
            return q === "" ? entries : entries.filter(e => e.text.toLowerCase().includes(q));
        }

        function load() { lister.running = true; }

        function paste(e) {
            if (e) pop.runAfterClose('cliphist decode "$1" | ~/.local/bin/clip-paste', [e.id]);
        }

        function remove(e) {
            if (!e) return;
            deleter.command = ["sh", "-c", 'printf "%s\\n" "$1" | cliphist delete', "sh", e.line];
            deleter.running = true;
        }

        function wipe() {
            if (entries.length === 0) return;
            deleter.command = ["cliphist", "wipe"];
            deleter.running = true;
        }

        Process {
            id: lister
            command: [Quickshell.env("HOME") + "/.local/bin/clip-list"]
            running: true
            stdout: StdioCollector {
                onStreamFinished: {
                    try { pop.entries = JSON.parse(text); }
                    catch (e) { pop.entries = []; }
                }
            }
        }
        Process { id: deleter; onExited: pop.load() }

        // ---- header ----
        Item {
            id: header
            width: parent.width; height: 28
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "Clipboard"
                color: pop.theme.text
                font { family: "JetBrainsMono Nerd Font"; pixelSize: 16; bold: true }
            }
            Row {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: 10
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: pop.filtered.length + " items"
                    color: pop.theme.subtext
                    font { family: "JetBrainsMono Nerd Font"; pixelSize: 11 }
                }
                Rectangle {
                    visible: pop.entries.length > 0
                    width: clearLabel.implicitWidth + 14; height: 22
                    radius: 8
                    color: clearMouse.containsMouse ? pop.theme.containerHigh : pop.theme.container
                    Text {
                        id: clearLabel
                        anchors.centerIn: parent
                        text: "Clear"
                        color: clearMouse.containsMouse ? pop.theme.primary : pop.theme.subtext
                        font { family: "JetBrainsMono Nerd Font"; pixelSize: 11 }
                    }
                    MouseArea {
                        id: clearMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: pop.wipe()
                    }
                }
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
                onTextChanged: { pop.query = text; list.currentIndex = 0; }

                Text {
                    visible: search.text === ""
                    text: "Search clipboard…"
                    color: Qt.alpha(pop.theme.subtext, 0.6)
                    font: search.font
                }

                Keys.onPressed: (e) => {
                    if (e.key === Qt.Key_Down) { list.incrementCurrentIndex(); e.accepted = true; }
                    else if (e.key === Qt.Key_Up) { list.decrementCurrentIndex(); e.accepted = true; }
                    else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { pop.paste(pop.filtered[list.currentIndex]); e.accepted = true; }
                    else if (e.key === Qt.Key_Delete && (e.modifiers & Qt.ShiftModifier)) { pop.remove(pop.filtered[list.currentIndex]); e.accepted = true; }
                }
            }
        }

        // ---- list ----
        Text {
            visible: pop.filtered.length === 0
            y: searchBox.y + searchBox.height + 30
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: pop.entries.length === 0 ? "Clipboard history is empty" : "No matches"
            color: pop.theme.subtext
            font { family: "JetBrainsMono Nerd Font"; pixelSize: 13 }
            bottomPadding: 30
        }

        ListView {
            id: list
            y: searchBox.y + searchBox.height + 12
            width: parent.width
            height: pop.filtered.length === 0 ? 70 : Math.min(contentHeight, 420)
            clip: true
            spacing: 4
            model: pop.filtered
            highlightMoveDuration: 120
            boundsBehavior: Flickable.StopAtBounds
            keyNavigationWraps: true

            highlight: Rectangle { radius: 10; color: pop.theme.containerHigh }

            delegate: Item {
                id: row
                required property var modelData
                required property int index
                readonly property bool hasThumb: row.modelData.image && row.modelData.thumb !== ""
                width: list.width; height: hasThumb ? 52 : 40

                Item {
                    id: thumbBox
                    visible: row.hasThumb
                    x: 8; anchors.verticalCenter: parent.verticalCenter
                    width: 64; height: 38

                    Rectangle {
                        id: thumbMask
                        anchors.fill: parent
                        radius: 6
                        visible: false
                        layer.enabled: true
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: 6
                        color: pop.theme.container
                    }

                    Item {
                        anchors.fill: parent
                        layer.enabled: row.hasThumb
                        layer.effect: MultiEffect { maskEnabled: true; maskSource: thumbMask }

                        Image {
                            anchors.fill: parent
                            source: row.hasThumb ? ("file://" + row.modelData.thumb) : ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            sourceSize: Qt.size(128, 76)
                        }
                    }
                }

                Text {
                    id: kind
                    visible: !row.hasThumb
                    x: 10; anchors.verticalCenter: parent.verticalCenter
                    text: row.modelData.image ? "image" : "content_paste"
                    color: row.index === list.currentIndex ? pop.theme.primary : pop.theme.subtext
                    font { family: "Material Symbols Rounded"; pixelSize: 18 }
                }
                Text {
                    anchors {
                        left: row.hasThumb ? thumbBox.right : kind.right
                        leftMargin: 10
                        right: parent.right; rightMargin: 10
                        verticalCenter: parent.verticalCenter
                    }
                    text: row.modelData.text
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    color: pop.theme.text
                    font { family: "JetBrainsMono Nerd Font"; pixelSize: 13 }
                }
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: list.currentIndex = row.index
                    onClicked: pop.paste(row.modelData)
                }
            }
        }

        Text {
            y: list.y + list.height + 12
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: "Enter paste  ·  Shift+Del remove  ·  Esc close"
            color: Qt.alpha(pop.theme.subtext, 0.7)
            font { family: "JetBrainsMono Nerd Font"; pixelSize: 10 }
        }
    }
}
