//@ pragma DefaultEnv QS_NO_RELOAD_POPUP=1
// Quick Notepad (SUPER+') - on-demand frosted scratchpad auto-saved to ~/.local/share/notepad.md.

import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    Popup {
        id: pop
        name: "notepad"
        cardWidth: 560

        readonly property string notePath: Quickshell.env("HOME") + "/.local/share/notepad.md"
        property bool loaded: false
        property bool dirty: false

        function saveNow() {
            if (!loaded || !dirty) return;
            dirty = false;
            Quickshell.execDetached([
                "python3", "-I", "-c",
                "import os,sys; p=sys.argv[1]; os.makedirs(os.path.dirname(p),exist_ok=True); open(p+'.tmp','w',encoding='utf-8').write(sys.argv[2]); os.replace(p+'.tmp',p)",
                notePath, editor.text
            ]);
        }

        Component.onDestruction: saveNow()

        Timer {
            id: saveTimer
            interval: 350
            repeat: false
            onTriggered: pop.saveNow()
        }

        Process {
            command: ["sh", "-c", 'cat "$1" 2>/dev/null || true', "sh", pop.notePath]
            running: true
            stdout: StdioCollector {
                onStreamFinished: {
                    editor.text = text;
                    editor.cursorPosition = editor.length;
                    pop.loaded = true;
                }
            }
        }

        // ---- header ----
        Item {
            id: header
            width: parent.width; height: 28
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "Notepad"
                color: pop.theme.text
                font { family: "JetBrainsMono Nerd Font"; pixelSize: 16; bold: true }
            }
            Row {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: 8
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: {
                        const t = editor.text.trim();
                        const words = t === "" ? 0 : t.split(/\s+/).length;
                        return words + (words === 1 ? " word" : " words");
                    }
                    color: pop.theme.subtext
                    font { family: "JetBrainsMono Nerd Font"; pixelSize: 11 }
                }
                Rectangle {
                    visible: editor.text.length > 0
                    width: copyLbl.implicitWidth + 14; height: 22; radius: 8
                    color: copyMa.containsMouse ? pop.theme.containerHigh : pop.theme.container
                    Text {
                        id: copyLbl
                        anchors.centerIn: parent
                        text: "Copy"
                        color: copyMa.containsMouse ? pop.theme.primary : pop.theme.subtext
                        font { family: "JetBrainsMono Nerd Font"; pixelSize: 11 }
                    }
                    MouseArea {
                        id: copyMa
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            pop.saveNow();
                            pop.runAfterClose('printf "%s" "$1" | wl-copy && notify-send -u low "Notepad" "Copied to clipboard"', [editor.text]);
                        }
                    }
                }
                Rectangle {
                    visible: editor.text.length > 0
                    width: clearLbl.implicitWidth + 14; height: 22; radius: 8
                    color: clearMa.containsMouse ? pop.theme.containerHigh : pop.theme.container
                    Text {
                        id: clearLbl
                        anchors.centerIn: parent
                        text: "Clear"
                        color: clearMa.containsMouse ? pop.theme.error : pop.theme.subtext
                        font { family: "JetBrainsMono Nerd Font"; pixelSize: 11 }
                    }
                    MouseArea {
                        id: clearMa
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            editor.text = "";
                            pop.dirty = true;
                            pop.saveNow();
                            editor.forceActiveFocus();
                        }
                    }
                }
            }
        }

        // ---- editor ----
        Rectangle {
            id: box
            y: header.height + 12
            width: parent.width
            height: 320
            radius: 14
            color: pop.theme.container
            border.width: editor.activeFocus ? 1 : 0
            border.color: pop.theme.primary

            Flickable {
                id: flick
                anchors.fill: parent
                anchors.margins: 12
                contentWidth: width
                contentHeight: Math.max(height, editor.paintedHeight)
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                TextEdit {
                    id: editor
                    width: flick.width
                    height: Math.max(flick.height, paintedHeight)
                    color: pop.theme.text
                    selectionColor: Qt.alpha(pop.theme.primary, 0.35)
                    selectedTextColor: pop.theme.text
                    font { family: "JetBrainsMono Nerd Font"; pixelSize: 13 }
                    wrapMode: TextEdit.Wrap
                    selectByMouse: true
                    focus: true
                    onTextChanged: {
                        if (!pop.loaded) return;
                        pop.dirty = true;
                        saveTimer.restart();
                    }
                    Keys.onEscapePressed: {
                        pop.saveNow();
                        pop.close();
                    }

                    Text {
                        visible: editor.text === ""
                        text: "Quick notes, commands, links… (auto-saved)"
                        color: Qt.alpha(pop.theme.subtext, 0.55)
                        font: editor.font
                    }
                }
            }
        }

        Text {
            y: box.y + box.height + 12
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: "~/.local/share/notepad.md  ·  Auto-saved  ·  Esc close"
            color: Qt.alpha(pop.theme.subtext, 0.7)
            font { family: "JetBrainsMono Nerd Font"; pixelSize: 10 }
        }
    }
}
