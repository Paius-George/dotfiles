// Slider: a round bar, filled with the accent up to the value.
//   Gauge { label: "VOL"; value: 46; onMoved: v => ...; }
import QtQuick

Item {
    id: gauge
    property string label: ""
    property int value: 0
    property int min: 0
    property bool off: false               // muted: the bar turns grey
    property Theme theme
    signal moved(int v)
    signal labelClicked()
    height: 30

    Text {
        width: 40
        anchors.verticalCenter: parent.verticalCenter
        text: gauge.label
        color: gauge.off ? gauge.theme.error : labelMa.containsMouse ? gauge.theme.text : gauge.theme.subtext
        font { family: "Inter"; pixelSize: 11; letterSpacing: 0.8; weight: Font.Medium }
        MouseArea { id: labelMa; anchors.fill: parent; hoverEnabled: true; onClicked: gauge.labelClicked() }
    }
    Item {
        id: track
        x: 48
        width: gauge.width - 48 - 40
        height: parent.height
        Rectangle {
            id: rail
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            height: trackMa.containsMouse || trackMa.pressed ? 14 : 10
            radius: height / 2
            color: gauge.theme.containerHigh
            Behavior on height { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
            Rectangle {                        // never narrower than its round ends
                width: gauge.value > 0 ? Math.max(height, Math.round(parent.width * Math.min(100, gauge.value) / 100)) : 0
                height: parent.height
                radius: height / 2
                color: gauge.off ? gauge.theme.subtext : gauge.theme.primary
            }
        }
        MouseArea {
            id: trackMa
            anchors { fill: parent; leftMargin: -4; rightMargin: -4 }
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            function set(mx) { gauge.moved(Math.max(gauge.min, Math.min(100, Math.round((mx - 4) / track.width * 100)))); }
            onPressed: m => set(m.x)
            onPositionChanged: m => { if (pressed) set(m.x); }
        }
    }
    Text {
        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
        text: gauge.value
        color: gauge.theme.text
        font { family: "Inter"; pixelSize: 13; weight: Font.Medium; features: { "tnum": 1 } }
    }
}
