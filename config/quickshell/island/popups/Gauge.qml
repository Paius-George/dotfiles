// Instrument-style slider: a row of thin ticks, lit in the accent up to the value.
//   Gauge { label: "VOL"; value: 46; onMoved: v => ...; }
import QtQuick

Item {
    id: gauge
    property string label: ""
    property int value: 0
    property int min: 0
    property bool off: false               // muted: lit ticks turn grey
    property Theme theme
    signal moved(int v)
    signal labelClicked()
    readonly property int ticks: 50
    readonly property string mono: "JetBrainsMono Nerd Font"
    height: 26

    Text {
        width: 40
        anchors.verticalCenter: parent.verticalCenter
        text: gauge.label
        color: gauge.off ? gauge.theme.error : labelMa.containsMouse ? gauge.theme.text : gauge.theme.subtext
        font { family: gauge.mono; pixelSize: 11; letterSpacing: 1; weight: Font.Medium }
        MouseArea { id: labelMa; anchors.fill: parent; hoverEnabled: true; onClicked: gauge.labelClicked() }
    }
    Item {
        id: track
        x: 48
        width: gauge.width - 48 - 40
        height: parent.height
        readonly property int lit: Math.round(gauge.value / 100 * gauge.ticks)
        Repeater {
            model: gauge.ticks
            Rectangle {
                required property int index
                readonly property bool on: index < track.lit
                x: Math.round(index * (track.width - 2) / (gauge.ticks - 1))
                anchors.verticalCenter: parent.verticalCenter
                width: 2
                height: index === track.lit - 1 ? 18 : 10      // the needle
                color: on ? (gauge.off ? gauge.theme.subtext : gauge.theme.primary) : gauge.theme.outline
            }
        }
        MouseArea {
            anchors { fill: parent; leftMargin: -4; rightMargin: -4 }
            cursorShape: Qt.PointingHandCursor
            function set(mx) { gauge.moved(Math.max(gauge.min, Math.min(100, Math.round((mx - 4) / track.width * 100)))); }
            onPressed: m => set(m.x)
            onPositionChanged: m => { if (pressed) set(m.x); }
        }
    }
    Text {
        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
        text: String(gauge.value).padStart(3, "0")
        color: gauge.theme.text
        font { family: gauge.mono; pixelSize: 13; weight: Font.Medium }
    }
}
