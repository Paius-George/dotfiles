// Notification center (SUPER+I or the Waybar bell): the island's notification history
// (../Notifs.qml) grouped by app, sliding in from the right. Click a notification to
// show it again as a card (with its actions), x removes it, "Clear" empties the history,
// the bell toggles do-not-disturb.

import QtQuick
import Quickshell
import Quickshell.Services.Notifications
import ".." as Island

Popup {
    id: pop
    name: "notifications"
    place: "right"
    cardWidth: 390
    cardHeight: height - 52
    padding: 18

    readonly property var store: Island.Notifs
    readonly property int count: store.history.length
    readonly property bool paused: store.dnd

    // groups by app, newest app first, newest first inside a group
    readonly property var groups: {
        const out = [], at = {};
        for (const n of store.history) {
            const app = n.appName || "Other";
            if (at[app] === undefined) { at[app] = out.length; out.push({ app: app, items: [] }); }
            out[at[app]].items.push(n);
        }
        return out;
    }
    // re-read "5 min" while open
    property int tick: 0
    Timer { interval: 30000; running: true; repeat: true; onTriggered: pop.tick++ }

    // ---- header ----
    Item {
        id: header
        width: parent.width; height: 34
        Column {
            anchors.verticalCenter: parent.verticalCenter
            Text {
                text: "Notifications"
                color: pop.theme.text
                font { family: "JetBrainsMono Nerd Font"; pixelSize: 13; weight: Font.Bold; letterSpacing: 2; capitalization: Font.AllUppercase }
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
                    width: 34; height: 30; radius: 4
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
                        onClicked: hbtn.modelData.tip === "dnd" ? pop.store.dnd = !pop.store.dnd : pop.store.clear()
                    }
                }
            }
        }
    }

    // ---- list ----
    Flickable {
        id: list
        y: header.height + 12
        width: parent.width
        height: pop.cardHeight - 2 * pop.padding - y - footer.height - 8
        clip: true
        contentHeight: groupsCol.implicitHeight
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: groupsCol
            width: list.width
            spacing: 6
            Repeater {
                model: pop.groups
                Column {
                    id: group
                    required property var modelData
                    width: groupsCol.width
                    spacing: 6
                    Text {
                        width: parent.width
                        topPadding: 8; bottomPadding: 0
                        text: group.modelData.app.toUpperCase()
                        color: pop.theme.subtext
                        font { family: "Inter"; pixelSize: 10; bold: true; letterSpacing: 1.2 }
                    }
                    Repeater {
                        model: group.modelData.items
                        delegate: Rectangle {
                            id: row
                            required property var modelData
                            readonly property var n: modelData
                            readonly property string summary: n.summary
                            readonly property string body: n.body.replace(/<[^>]*>/g, "")
                            readonly property string icon: pop.store.imageOf(n) || pop.store.iconOf(n)
                            readonly property string app: n.appName
                            readonly property string ago: (pop.tick, pop.store.age(n))
                            readonly property bool critical: n.urgency === NotificationUrgency.Critical
                            width: group.width
                            height: Math.max(56, col.implicitHeight + 20)
                            radius: 4
                            color: rm.containsMouse ? pop.theme.containerHigh : pop.theme.container
                            border.width: row.critical ? 1 : 0
                            border.color: pop.theme.error
                            Behavior on color { ColorAnimation { duration: 100 } }

                            MouseArea {
                                id: rm
                                anchors.fill: parent
                                hoverEnabled: true
                                // show it again as a card (with its actions, e.g. "open")
                                onClicked: { pop.store.show(row.n); pop.close(); }
                            }

                            Item {
                                id: iconBox
                                x: 10; y: 10
                                width: 36; height: 36
                                Image {
                                    id: rowPic
                                    anchors.fill: parent
                                    visible: status === Image.Ready
                                    source: row.icon
                                    sourceSize: Qt.size(72, 72)
                                    fillMode: Image.PreserveAspectFit
                                    asynchronous: true
                                }
                                Rectangle {
                                    anchors.fill: parent
                                    visible: rowPic.status !== Image.Ready
                                    radius: 4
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
                                width: 22; height: 22; radius: 4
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
                                    onClicked: row.n.dismiss()
                                }
                            }
                        }
                    }
                }
            }
        }

        // empty state
        Column {
            x: (list.width - width) / 2
            y: (list.height - height) / 2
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
