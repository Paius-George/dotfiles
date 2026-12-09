//@ pragma DefaultEnv QS_NO_RELOAD_POPUP=1
// Calendar, styled after Serpantinum's calendar popup with its sun arc.
// Opens under the clock. Left/Right or scroll: change month, Home/T: today.
// Sunrise/sunset are computed locally (NOAA equations) from lat/lon below.

import QtQuick
import Quickshell

ShellRoot {
    Popup {
        id: pop
        name: "calendar"
        place: "top"
        cardWidth: 344

        // ---- your location for the sun arc (decimal degrees; NaN = hidden) ----
        readonly property real lat: NaN
        readonly property real lon: NaN

        property date now: new Date()
        property int year: now.getFullYear()
        property int month: now.getMonth()
        Timer { interval: 1000; running: true; repeat: true; onTriggered: pop.now = new Date() }

        function shift(n) {
            const d = new Date(year, month + n, 1);
            year = d.getFullYear(); month = d.getMonth();
        }
        function today() { year = now.getFullYear(); month = now.getMonth(); }

        // 42 cells, weeks start on Monday
        readonly property var cells: {
            const first = new Date(year, month, 1);
            const offset = (first.getDay() + 6) % 7;
            const out = [];
            for (let i = 0; i < 42; i++) out.push(new Date(year, month, 1 - offset + i));
            return out;
        }
        function isToday(d) {
            return d.getDate() === now.getDate() && d.getMonth() === now.getMonth() && d.getFullYear() === now.getFullYear();
        }
        function hhmm(d) { return Qt.formatTime(d, "HH:mm"); }

        // NOAA sunrise/sunset for the given day -> { rise, set } (Dates) or { polar: "day"|"night" }
        readonly property var sun: {
            if (isNaN(lat) || isNaN(lon)) return null;
            const d = now, rad = Math.PI / 180;
            const doy = Math.floor((new Date(d.getFullYear(), d.getMonth(), d.getDate()) - new Date(d.getFullYear(), 0, 1)) / 86400000) + 1;
            const g = 2 * Math.PI / 365 * (doy - 1);
            const eqt = 229.18 * (0.000075 + 0.001868 * Math.cos(g) - 0.032077 * Math.sin(g)
                                  - 0.014615 * Math.cos(2 * g) - 0.040849 * Math.sin(2 * g));
            const decl = 0.006918 - 0.399912 * Math.cos(g) + 0.070257 * Math.sin(g) - 0.006758 * Math.cos(2 * g)
                       + 0.000907 * Math.sin(2 * g) - 0.002697 * Math.cos(3 * g) + 0.00148 * Math.sin(3 * g);
            const cosH = Math.cos(90.833 * rad) / (Math.cos(lat * rad) * Math.cos(decl)) - Math.tan(lat * rad) * Math.tan(decl);
            if (cosH > 1) return { polar: "night" };
            if (cosH < -1) return { polar: "day" };
            const ha = Math.acos(cosH) / rad;
            const midnight = Date.UTC(d.getFullYear(), d.getMonth(), d.getDate());
            return {
                rise: new Date(midnight + (720 - 4 * (lon + ha) - eqt) * 60000),
                set:  new Date(midnight + (720 - 4 * (lon - ha) - eqt) * 60000)
            };
        }
        // 0 = sunrise, 1 = sunset; <0 before, >1 after
        readonly property real sunFrac: sun && sun.rise ? (now - sun.rise) / (sun.set - sun.rise) : -1

        Item {
            focus: true
            Keys.onPressed: (e) => {
                if (e.key === Qt.Key_Left || e.key === Qt.Key_PageUp) pop.shift(-1);
                else if (e.key === Qt.Key_Right || e.key === Qt.Key_PageDown) pop.shift(1);
                else if (e.key === Qt.Key_Home || e.key === Qt.Key_T) pop.today();
                else return;
                e.accepted = true;
            }
        }

        // ---- today ----
        Column {
            id: todayBox
            width: parent.width
            spacing: 2
            Text {
                text: Qt.formatTime(pop.now, "HH:mm")
                color: pop.theme.text
                font { family: "JetBrainsMono Nerd Font"; pixelSize: 34; bold: true }
            }
            Text {
                text: Qt.formatDate(pop.now, "dddd, d MMMM yyyy")
                color: pop.theme.subtext
                font { family: "JetBrainsMono Nerd Font"; pixelSize: 12 }
            }
        }

        // ---- month header ----
        Item {
            id: monthBar
            y: todayBox.height + 18
            width: parent.width; height: 32
            Text {
                anchors.verticalCenter: parent.verticalCenter
                x: 4
                text: Qt.formatDate(new Date(pop.year, pop.month, 1), "MMMM yyyy")
                color: pop.theme.text
                font { family: "JetBrainsMono Nerd Font"; pixelSize: 14; bold: true; capitalization: Font.Capitalize }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: pop.today() }
            }
            Row {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: 6
                Repeater {
                    model: [{ i: "chevron_left", n: -1 }, { i: "chevron_right", n: 1 }]
                    Rectangle {
                        required property var modelData
                        width: 30; height: 30; radius: 10
                        color: nav.containsMouse ? pop.theme.containerHigh : pop.theme.container
                        Text {
                            anchors.centerIn: parent
                            text: parent.modelData.i
                            color: pop.theme.text
                            font { family: "Material Symbols Rounded"; pixelSize: 20 }
                        }
                        MouseArea { id: nav; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: pop.shift(parent.modelData.n) }
                    }
                }
            }
        }

        // ---- grid ----
        Grid {
            id: grid
            y: monthBar.y + monthBar.height + 10
            columns: 7
            readonly property real cell: parent.width / 7

            Repeater {
                model: ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]
                Text {
                    required property string modelData
                    required property int index
                    width: grid.cell; height: 26
                    horizontalAlignment: Text.AlignHCenter
                    text: modelData
                    color: index >= 5 ? pop.theme.tertiary : pop.theme.subtext
                    font { family: "JetBrainsMono Nerd Font"; pixelSize: 11; bold: true }
                }
            }
            Repeater {
                model: pop.cells
                Item {
                    id: day
                    required property var modelData
                    readonly property bool inMonth: modelData.getMonth() === pop.month
                    readonly property bool today: pop.isToday(modelData)
                    width: grid.cell; height: 38
                    Rectangle {
                        anchors.centerIn: parent
                        width: 34; height: 34; radius: 17
                        color: day.today ? pop.theme.primary : (dayMa.containsMouse ? pop.theme.container : "transparent")
                    }
                    Text {
                        anchors.centerIn: parent
                        text: day.modelData.getDate()
                        color: day.today ? pop.theme.primaryText : pop.theme.text
                        opacity: day.inMonth ? 1 : 0.3
                        font { family: "JetBrainsMono Nerd Font"; pixelSize: 13; bold: day.today }
                    }
                    MouseArea { id: dayMa; anchors.fill: parent; hoverEnabled: true }
                }
            }
        }
        // scroll to change month (accumulate so touchpads aren't too fast)
        WheelHandler {
            target: null
            property real acc: 0
            onWheel: (e) => {
                acc += e.angleDelta.y;
                if (Math.abs(acc) >= 120) { pop.shift(acc > 0 ? -1 : 1); acc = 0; }
            }
        }

        // ---- sun arc ----
        Rectangle {
            id: sep
            y: grid.y + grid.height + 10
            width: parent.width; height: 1
            color: Qt.alpha(pop.theme.outline, 0.7)
        }

        Item {
            id: arcBox
            y: sep.y + 14
            width: parent.width
            height: pop.sun ? 96 : 34

            Text {
                visible: !pop.sun
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: "Set lat/lon in calendar.qml to see sunrise and sunset"
                color: Qt.alpha(pop.theme.subtext, 0.7)
                font { family: "JetBrainsMono Nerd Font"; pixelSize: 10 }
            }

            Canvas {
                id: arc
                visible: !!pop.sun
                width: parent.width; height: 70
                readonly property real frac: pop.sunFrac
                onFracChanged: requestPaint()
                Connections { target: pop.theme; function onPrimaryChanged() { arc.requestPaint(); } }

                // point on the arc for t in [0, 1]
                function pt(t) {
                    const cx = width / 2, r = width / 2 - 20, base = height - 6;
                    const a = Math.PI * (1 - t);
                    return { x: cx + r * Math.cos(a), y: base - (height - 16) * Math.sin(a) };
                }
                onPaint: {
                    const ctx = getContext("2d");
                    ctx.reset();
                    // horizon
                    ctx.strokeStyle = Qt.alpha(pop.theme.outline, 0.9);
                    ctx.lineWidth = 1;
                    ctx.beginPath(); ctx.moveTo(0, height - 6); ctx.lineTo(width, height - 6); ctx.stroke();
                    // dashed full path
                    ctx.setLineDash([3, 4]);
                    ctx.strokeStyle = Qt.alpha(pop.theme.subtext, 0.5);
                    ctx.beginPath();
                    for (let i = 0; i <= 60; i++) { const p = pt(i / 60); i ? ctx.lineTo(p.x, p.y) : ctx.moveTo(p.x, p.y); }
                    ctx.stroke();
                    // travelled part
                    const f = Math.max(0, Math.min(1, frac));
                    if (f > 0) {
                        ctx.setLineDash([]);
                        ctx.lineWidth = 2;
                        ctx.strokeStyle = pop.theme.primary;
                        ctx.beginPath();
                        const steps = Math.max(1, Math.round(60 * f));
                        for (let i = 0; i <= steps; i++) { const p = pt(f * i / steps); i ? ctx.lineTo(p.x, p.y) : ctx.moveTo(p.x, p.y); }
                        ctx.stroke();
                    }
                }

                // the sun (or moon, at night, resting on the horizon)
                Rectangle {
                    readonly property bool day: arc.frac >= 0 && arc.frac <= 1
                    readonly property var p: arc.pt(Math.max(0, Math.min(1, arc.frac)))
                    x: (day ? p.x : arc.width / 2) - width / 2
                    y: (day ? p.y : arc.height - 6) - height / 2
                    width: 16; height: 16; radius: 8
                    color: day ? pop.theme.primary : pop.theme.subtext
                    border.width: 3
                    border.color: Qt.alpha(color, 0.3)
                }
            }

            Item {
                visible: !!pop.sun
                y: arc.height + 6
                width: parent.width; height: 18
                Text {
                    text: pop.sun && pop.sun.rise ? "↑ " + pop.hhmm(pop.sun.rise) : (pop.sun?.polar === "day" ? "Sun up all day" : "")
                    color: pop.theme.subtext
                    font { family: "JetBrainsMono Nerd Font"; pixelSize: 11 }
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: {
                        if (!pop.sun || !pop.sun.rise) return pop.sun?.polar === "night" ? "Polar night" : "";
                        if (pop.sunFrac < 0) return "Sunrise in " + Math.ceil((pop.sun.rise - pop.now) / 60000 / 60) + " h";
                        if (pop.sunFrac > 1) return "Night";
                        const m = Math.round((pop.sun.set - pop.now) / 60000);
                        return Math.floor(m / 60) + "h " + (m % 60) + "m of daylight left";
                    }
                    color: pop.theme.text
                    font { family: "JetBrainsMono Nerd Font"; pixelSize: 11 }
                }
                Text {
                    anchors.right: parent.right
                    text: pop.sun && pop.sun.set ? pop.hhmm(pop.sun.set) + " ↓" : ""
                    color: pop.theme.subtext
                    font { family: "JetBrainsMono Nerd Font"; pixelSize: 11 }
                }
            }
        }
    }
}
