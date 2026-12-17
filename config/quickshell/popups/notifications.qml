//@ pragma DefaultEnv QS_NO_RELOAD_POPUP=1
// Notification center (SUPER+I or the Waybar bell): dunst history grouped by app,
// sliding in from the right. Click a notification to show it again (with its actions),
// x removes it, "Clear" empties the history, the bell toggles do-not-disturb.

import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    Popup {
        id: pop
        name: "notifications"
        place: "right"
        cardWidth: 390
        cardHeight: height - 52
        padding: 18

        property int count: 0
        ListModel { id: notifModel }   // roles: nid, app, summary, body, icon, ago, urgency
        property bool paused: false
        readonly property string bin: Quickshell.env("HOME") + "/.local/bin/"

        function load() { reader.running = true; }
        function run(args) { runner.command = args; runner.running = true; }

        function ago(sec) {
            if (sec < 60) return "now";
            if (sec < 3600) return Math.floor(sec / 60) + " min";
            if (sec < 86400) return Math.floor(sec / 3600) + " h";
            return Math.floor(sec / 86400) + " d";
        }
        function plain(s) {
            return (s || "").replace(/<[^>]*>/g, "").replace(/&amp;/g, "&").replace(/&lt;/g, "<")
                            .replace(/&gt;/g, ">").replace(/&quot;/g, "\"").replace(/&#39;/g, "'").trim();
        }

        function build(d) {
            const up = Number(d.up);
            const raw = (d.items.data && d.items.data[0]) || [];
            const list = raw.map(n => ({
                nid: n.id.data,
                app: n.appname.data || "Other",
                summary: pop.plain(n.summary.data),
                body: pop.plain(n.body.data),
                icon: (n.icon_path && n.icon_path.data && n.icon_path.data.startsWith("/")) ? n.icon_path.data : "",
                urgency: n.urgency ? n.urgency.data : "NORMAL",
                t: n.timestamp.data / 1e6,
                ago: pop.ago(Math.max(0, up - n.timestamp.data / 1e6))
            }));
            // group by app (newest app first), newest first inside a group (sections need it)
            const newest = {};
            for (const n of list) newest[n.app] = Math.max(newest[n.app] ?? 0, n.t);
            list.sort((a, b) => (newest[b.app] - newest[a.app]) || a.app.localeCompare(b.app) || (b.t - a.t));
            notifModel.clear();
            for (const n of list) notifModel.append(n);
            pop.count = list.length;
            pop.paused = d.paused === true || d.paused === "true";
        }

        Process {
            id: reader
            running: true
            command: [pop.bin + "notifs", "list"]
            stdout: StdioCollector {
                onStreamFinished: { try { pop.build(JSON.parse(text)); } catch (e) { console.warn("notifications:", e); } }
            }
        }
        Process {
            id: runner
            onExited: { pop.load(); Quickshell.execDetached([pop.bin + "notifs", "signal"]); }
        }

        // ---- header ----
        Item {
            id: header
            width: parent.width; height: 34
            Column {
                anchors.verticalCenter: parent.verticalCenter
                Text {
                    text: "Notifications"
                    color: pop.theme.text
                    font { family: "Inter"; pixelSize: 16; bold: true }
                }
                Text {
                    text: pop.paused ? "Do not disturb is on" : (pop.count === 0 ? "Nothing new" : pop.count + (pop.count === 1 ? " notification" : " notifications"))
                    color: pop.paused ? pop.theme.tertiary : pop.theme.subtext
                    font { family: "Inter"; pixelSize: 11 }
                }
            }
            Row {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: 6
                Repeater {
                    model: [
                        { icon: pop.paused ? "notifications_off" : "notifications_active", tip: "dnd", on: pop.paused },
                        { icon: "clear_all", tip: "clear", on: false }
                    ]
                    delegate: Rectangle {
                        id: hbtn
                        required property var modelData
                        width: 34; height: 30; radius: 9
                        color: modelData.on ? pop.theme.primary : (hm.containsMouse ? pop.theme.containerHigh : pop.theme.container)
                        Text {
                            anchors.centerIn: parent
                            text: hbtn.modelData.icon
                            color: hbtn.modelData.on ? pop.theme.primaryText : pop.theme.text
                            font { family: "Material Symbols Rounded"; pixelSize: 18 }
                        }
                        MouseArea {
                            id: hm
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: hbtn.modelData.tip === "dnd"
                                ? pop.run(["dunstctl", "set-paused", "toggle"])
                                : pop.run(["dunstctl", "history-clear"])
                        }
                    }
                }
            }
        }

        // ---- list ----
        ListView {
            id: list
            y: header.height + 12
            width: parent.width
            height: pop.cardHeight - 2 * pop.padding - y - footer.height - 8
            clip: true
            spacing: 6
            model: notifModel
            boundsBehavior: Flickable.StopAtBounds

            section.property: "app"
            section.delegate: Text {
                required property string section
                width: list.width
                topPadding: 8; bottomPadding: 4
                text: section.toUpperCase()
                color: pop.theme.subtext
                font { family: "Inter"; pixelSize: 10; bold: true; letterSpacing: 1.2 }
            }

            delegate: Rectangle {
                id: row
                required property int nid
                required property string summary
                required property string body
                required property string icon
                required property string app
                required property string ago
                required property string urgency
                width: list.width
                height: Math.max(56, col.implicitHeight + 20)
                radius: 12
                color: rm.containsMouse ? pop.theme.containerHigh : pop.theme.container
                border.width: row.urgency === "CRITICAL" ? 1 : 0
                border.color: pop.theme.error
                Behavior on color { ColorAnimation { duration: 100 } }

                MouseArea {
                    id: rm
                    anchors.fill: parent
                    hoverEnabled: true
                    // show it again as a popup (with its actions, e.g. "open")
                    onClicked: pop.runAfterClose('dunstctl history-pop "$1"', [String(row.nid)])
                }

                Item {
                    id: iconBox
                    x: 10; y: 10
                    width: 36; height: 36
                    Image {
                        anchors.fill: parent
                        visible: row.icon !== ""
                        source: row.icon !== "" ? "file://" + row.icon : ""
                        sourceSize: Qt.size(72, 72)
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                    }
                    Rectangle {
                        anchors.fill: parent
                        visible: row.icon === ""
                        radius: 10
                        color: Qt.alpha(pop.theme.primary, 0.15)
                        Text {
                            anchors.centerIn: parent
                            text: "notifications"
                            color: pop.theme.primary
                            font { family: "Material Symbols Rounded"; pixelSize: 18 }
                        }
                    }
                }

                Column {
                    id: col
                    anchors { left: iconBox.right; leftMargin: 10; right: parent.right; rightMargin: 56; top: parent.top; topMargin: 10 }
                    spacing: 2
                    Text {
                        width: parent.width
                        text: row.summary || row.app
                        elide: Text.ElideRight
                        color: pop.theme.text
                        font { family: "Inter"; pixelSize: 13; bold: true }
                    }
                    Text {
                        width: parent.width
                        visible: text !== ""
                        text: row.body
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        color: pop.theme.subtext
                        font { family: "Inter"; pixelSize: 12 }
                    }
                }

                Text {
                    anchors { right: parent.right; rightMargin: 12; top: parent.top; topMargin: 11 }
                    visible: !rm.containsMouse
                    text: row.ago
                    color: pop.theme.subtext
                    font { family: "Inter"; pixelSize: 10 }
                }
                // remove from history
                Rectangle {
                    anchors { right: parent.right; rightMargin: 8; top: parent.top; topMargin: 8 }
                    visible: rm.containsMouse || xm.containsMouse
                    width: 22; height: 22; radius: 7
                    color: xm.containsMouse ? pop.theme.error : pop.theme.surface
                    Text {
                        anchors.centerIn: parent
                        text: "close"
                        color: xm.containsMouse ? pop.theme.errorText : pop.theme.subtext
                        font { family: "Material Symbols Rounded"; pixelSize: 14 }
                    }
                    MouseArea {
                        id: xm
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: pop.run(["dunstctl", "history-rm", String(row.nid)])
                    }
                }
            }

            // empty state
            Column {
                anchors.centerIn: parent
                visible: pop.count === 0
                spacing: 8
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: pop.paused ? "notifications_paused" : "notifications_off"
                    color: Qt.alpha(pop.theme.subtext, 0.6)
                    font { family: "Material Symbols Rounded"; pixelSize: 44 }
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "All caught up"
                    color: pop.theme.subtext
                    font { family: "Inter"; pixelSize: 13 }
                }
            }
        }

        Text {
            id: footer
            y: list.y + list.height + 8
            width: parent.width
            height: 14
            horizontalAlignment: Text.AlignHCenter
            text: "Click to reopen · x remove · right-click bell for DND · Esc close"
            color: pop.theme.subtext
            font { family: "Inter"; pixelSize: 10 }
        }
    }
}
