//@ pragma DefaultEnv QS_NO_RELOAD_POPUP=1
// Power menu, styled after Serpantinum's system panel power actions.
// Left/Right + Enter, the underlined letter, or click. Logout, reboot and
// shutdown ask for a second press so they can't happen by accident.

import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    Popup {
        id: pop
        name: "power"
        cardWidth: 5 * 92 + 4 * 10 + 40
        dim: true

        property int current: 0
        property int armed: -1              // index waiting for confirmation
        property string uptime: ""

        readonly property var actions: [
            { icon: "lock",                 label: "Lock",     key: Qt.Key_L, confirm: false, cmd: "loginctl lock-session" },
            { icon: "bedtime",              label: "Suspend",  key: Qt.Key_S, confirm: false, cmd: "systemctl suspend" },
            { icon: "logout",               label: "Logout",   key: Qt.Key_O, confirm: true,  cmd: "uwsm stop" },
            { icon: "restart_alt",          label: "Reboot",   key: Qt.Key_R, confirm: true,  cmd: "systemctl reboot" },
            { icon: "power_settings_new",   label: "Shutdown", key: Qt.Key_H, confirm: true,  cmd: "systemctl poweroff" }
        ]

        function activate(i) {
            current = i;
            const a = actions[i];
            if (a.confirm && armed !== i) { armed = i; return; }
            pop.runAfterClose(a.cmd);
        }

        Process {
            command: ["uptime", "-p"]
            running: true
            stdout: StdioCollector { onStreamFinished: pop.uptime = text.trim().replace(/^up /, "") }
        }

        Item {
            id: keys
            focus: true
            Keys.onPressed: (e) => {
                if (e.key === Qt.Key_Right || e.key === Qt.Key_Tab) { pop.current = (pop.current + 1) % 5; pop.armed = -1; }
                else if (e.key === Qt.Key_Left || e.key === Qt.Key_Backtab) { pop.current = (pop.current + 4) % 5; pop.armed = -1; }
                else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) pop.activate(pop.current);
                else {
                    const i = pop.actions.findIndex(a => a.key === e.key);
                    if (i < 0) return;
                    pop.activate(i);
                }
                e.accepted = true;
            }
        }

        Text {
            id: title
            width: parent.width
            text: "Goodbye?"
            color: pop.theme.text
            font { family: "JetBrainsMono Nerd Font"; pixelSize: 16; bold: true }
        }
        Text {
            anchors { right: parent.right; baseline: title.baseline }
            text: pop.uptime ? "up " + pop.uptime : ""
            color: pop.theme.subtext
            font { family: "JetBrainsMono Nerd Font"; pixelSize: 11 }
        }

        Row {
            id: buttons
            y: title.height + 16
            spacing: 10

            Repeater {
                model: pop.actions
                Rectangle {
                    id: btn
                    required property var modelData
                    required property int index
                    readonly property bool sel: index === pop.current
                    readonly property bool armed: index === pop.armed
                    readonly property bool danger: index === 4

                    width: 92; height: 104
                    radius: 16
                    color: armed ? pop.theme.error
                         : sel ? (danger ? Qt.alpha(pop.theme.error, 0.25) : pop.theme.primary)
                         : pop.theme.container
                    scale: ma.pressed ? 0.94 : (sel ? 1.04 : 1)
                    Behavior on color { ColorAnimation { duration: 150 } }
                    Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack } }

                    readonly property color fg: armed ? pop.theme.errorText
                                              : sel ? (danger ? pop.theme.error : pop.theme.primaryText)
                                              : pop.theme.text

                    Text {
                        anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 20 }
                        text: btn.modelData.icon
                        color: btn.fg
                        font { family: "Material Symbols Rounded"; pixelSize: 34; variableAxes: ({ "FILL": btn.sel ? 1 : 0 }) }
                    }
                    Text {
                        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 16 }
                        // underline the shortcut letter, e.g. "Re<u>b</u>oot"
                        textFormat: Text.StyledText
                        text: {
                            if (btn.armed) return "Confirm?";
                            const l = btn.modelData.label, k = String.fromCharCode(btn.modelData.key).toLowerCase();
                            const i = l.toLowerCase().indexOf(k);
                            return i < 0 ? l : l.slice(0, i) + "<u>" + l[i] + "</u>" + l.slice(i + 1);
                        }
                        color: btn.fg
                        font { family: "JetBrainsMono Nerd Font"; pixelSize: 12; bold: btn.sel }
                    }
                    MouseArea {
                        id: ma
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: { if (pop.current !== btn.index) { pop.current = btn.index; pop.armed = -1; } }
                        onClicked: pop.activate(btn.index)
                    }
                }
            }
        }

        Text {
            y: buttons.y + buttons.height + 14
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: pop.armed >= 0 ? "Press again to " + pop.actions[pop.armed].label.toLowerCase() : "Esc to cancel"
            color: pop.armed >= 0 ? pop.theme.error : Qt.alpha(pop.theme.subtext, 0.7)
            font { family: "JetBrainsMono Nerd Font"; pixelSize: 11 }
        }
    }
}
