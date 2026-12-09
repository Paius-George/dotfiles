//@ pragma DefaultEnv QS_NO_RELOAD_POPUP=1
// Minimal editorial desktop clock widget on WlrLayer.Bottom
// (sits cleanly above static & video wallpapers, always below all windows, 100% click-through).

import QtQuick
import Quickshell
import Quickshell.Wayland

ShellRoot {
    id: root

    Connections {
        target: Quickshell
        function onReloadCompleted() { Quickshell.inhibitReloadPopup(); }
        function onReloadFailed(error) { Quickshell.inhibitReloadPopup(); }
    }

    Theme { id: theme }

    property string hours: Qt.formatDateTime(new Date(), "HH")
    property string mins:  Qt.formatDateTime(new Date(), "mm")
    property string dateStr: Qt.formatDateTime(new Date(), "dddd, dd MMMM")

    Timer {
        interval: 15000
        repeat: true
        running: true
        onTriggered: {
            const now = new Date();
            root.hours   = Qt.formatDateTime(now, "HH");
            root.mins    = Qt.formatDateTime(now, "mm");
            root.dateStr = Qt.formatDateTime(now, "dddd, dd MMMM");
        }
    }

    PanelWindow {
        anchors { left: true; bottom: true }
        margins { left: 36; bottom: 32 }
        implicitWidth: col.implicitWidth + 16
        implicitHeight: col.implicitHeight + 16
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Bottom
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        WlrLayershell.namespace: "deskclock"
        mask: Region {}   // 100% click-through

        Column {
            id: col
            anchors.centerIn: parent
            spacing: 2

            Row {
                spacing: 2
                Text {
                    text: root.hours
                    color: Qt.alpha(theme.primary, 0.92)
                    font { family: "JetBrainsMono Nerd Font"; pixelSize: 64; weight: Font.ExtraBold }
                    style: Text.Raised
                    styleColor: Qt.rgba(0, 0, 0, 0.45)
                }
                Text {
                    text: ":"
                    color: Qt.alpha(theme.text, 0.45)
                    font { family: "JetBrainsMono Nerd Font"; pixelSize: 60; weight: Font.Bold }
                    style: Text.Raised
                    styleColor: Qt.rgba(0, 0, 0, 0.4)
                }
                Text {
                    text: root.mins
                    color: Qt.alpha(theme.text, 0.90)
                    font { family: "JetBrainsMono Nerd Font"; pixelSize: 64; weight: Font.Light }
                    style: Text.Raised
                    styleColor: Qt.rgba(0, 0, 0, 0.45)
                }
            }

            Text {
                text: root.dateStr
                color: Qt.alpha(theme.subtext, 0.85)
                font { family: "JetBrainsMono Nerd Font"; pixelSize: 13; letterSpacing: 1.2 }
                style: Text.Raised
                styleColor: Qt.rgba(0, 0, 0, 0.45)
            }
        }
    }
}
