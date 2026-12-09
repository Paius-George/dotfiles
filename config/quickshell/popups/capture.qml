//@ pragma DefaultEnv QS_NO_RELOAD_POPUP=1
// Capture menu, after Serpantinum's screenshot overlay: screenshots
// (area / window / screen / annotate / 3s delay), screen recording, OCR and color picker.
// Arrows + Enter, the number keys 1-9, or click.

import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    Popup {
        id: pop
        name: "capture"
        cardWidth: 3 * 118 + 2 * 10 + 40

        property int current: 0
        property bool recording: false
        readonly property string bin: "~/.local/bin/"

        readonly property var actions: recording ? [
            { section: "Recording", icon: "stop_circle", label: "Stop", cmd: bin + "record stop", danger: true }
        ] : [
            { section: "Screenshot", icon: "crop",             label: "Area",     cmd: bin + "screenshot area" },
            { section: "Screenshot", icon: "web_asset",        label: "Window",   cmd: bin + "screenshot window" },
            { section: "Screenshot", icon: "fullscreen",       label: "Screen",   cmd: bin + "screenshot screen" },
            { section: "Screenshot", icon: "draw",             label: "Annotate", cmd: bin + "screenshot annotate" },
            { section: "Screenshot", icon: "timer",            label: "Delay 3s", cmd: "sleep 3 && " + bin + "screenshot screen" },
            { section: "Tools",      icon: "document_scanner", label: "OCR Text", cmd: bin + "ocr" },
            { section: "Record",     icon: "videocam",         label: "Area",     cmd: bin + "record area" },
            { section: "Record",     icon: "desktop_windows",  label: "Screen",   cmd: bin + "record screen" },
            { section: "Tools",      icon: "colorize",         label: "Color",    cmd: bin + "colorpick" }
        ]

        Process {
            command: ["pgrep", "-x", "wf-recorder"]
            running: true
            onExited: (code) => pop.recording = code === 0
        }

        Item {
            focus: true
            Keys.onPressed: (e) => {
                const n = pop.actions.length;
                if (e.key === Qt.Key_Right || e.key === Qt.Key_Tab) pop.current = (pop.current + 1) % n;
                else if (e.key === Qt.Key_Left || e.key === Qt.Key_Backtab) pop.current = (pop.current + n - 1) % n;
                else if (e.key === Qt.Key_Down) pop.current = Math.min(n - 1, pop.current + 3);
                else if (e.key === Qt.Key_Up) pop.current = Math.max(0, pop.current - 3);
                else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) pop.runAfterClose(pop.actions[pop.current].cmd);
                else if (e.key >= Qt.Key_1 && e.key < Qt.Key_1 + n) pop.runAfterClose(pop.actions[e.key - Qt.Key_1].cmd);
                else return;
                e.accepted = true;
            }
        }

        Text {
            id: title
            text: pop.recording ? "Recording in progress" : "Capture"
            color: pop.recording ? pop.theme.error : pop.theme.text
            font { family: "JetBrainsMono Nerd Font"; pixelSize: 16; bold: true }
        }

        Grid {
            id: grid
            y: title.height + 16
            columns: 3
            spacing: 10

            Repeater {
                model: pop.actions
                Rectangle {
                    id: btn
                    required property var modelData
                    required property int index
                    readonly property bool sel: index === pop.current
                    readonly property color fg: sel ? (modelData.danger ? pop.theme.errorText : pop.theme.primaryText) : pop.theme.text

                    width: 118; height: 92
                    radius: 16
                    color: sel ? (modelData.danger ? pop.theme.error : pop.theme.primary) : pop.theme.container
                    scale: ma.pressed ? 0.94 : (sel ? 1.03 : 1)
                    Behavior on color { ColorAnimation { duration: 150 } }
                    Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack } }

                    Text {
                        x: 12; y: 10
                        text: (btn.index + 1)
                        color: Qt.alpha(btn.fg, 0.5)
                        font { family: "JetBrainsMono Nerd Font"; pixelSize: 10 }
                    }
                    Text {
                        anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 14 }
                        text: btn.modelData.icon
                        color: btn.fg
                        font { family: "Material Symbols Rounded"; pixelSize: 30; variableAxes: ({ "FILL": btn.sel ? 1 : 0 }) }
                    }
                    Column {
                        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 10 }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: btn.modelData.label
                            color: btn.fg
                            font { family: "JetBrainsMono Nerd Font"; pixelSize: 12; bold: true }
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: btn.modelData.section
                            color: Qt.alpha(btn.fg, 0.65)
                            font { family: "JetBrainsMono Nerd Font"; pixelSize: 9 }
                        }
                    }
                    MouseArea {
                        id: ma
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: pop.current = btn.index
                        onClicked: pop.runAfterClose(btn.modelData.cmd)
                    }
                }
            }
        }

        Text {
            y: grid.y + grid.height + 14
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: "1-9 or click  ·  Esc to cancel"
            color: Qt.alpha(pop.theme.subtext, 0.7)
            font { family: "JetBrainsMono Nerd Font"; pixelSize: 10 }
        }
    }
}
