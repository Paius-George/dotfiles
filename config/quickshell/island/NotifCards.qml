// Notification cards, top right under the bar (Notifs.qml decides what is on screen).
// Liquid glass like the popups; a card slides in from the screen edge, the others move
// down to make room, and it slides back out after its timeout (paused while hovered).
//   click: run its default action and close   right-click: close all
//   x (on hover): close                       buttons: the app's actions
// Closed cards stay in the notification center (SUPER+I).

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Notifications

PanelWindow {
    id: win

    readonly property real cardW: 360
    readonly property real pad: 24                   // room for the shadow
    readonly property color ink: "#f5f5f7"
    readonly property color inkDim: Qt.rgba(0.92, 0.92, 0.96, 0.62)
    readonly property var easeOut: [0.32, 0.72, 0, 1, 1, 1]
    readonly property var easeIn: [0.3, 0, 0.8, 0.15, 1, 1]
    readonly property Theme theme: Theme {}

    WlrLayershell.namespace: "notif-cards"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    anchors { top: true; right: true }
    margins { top: 36 - pad + 4; right: 8 - pad + 4 }
    implicitWidth: cardW + 2 * pad
    implicitHeight: (screen?.height ?? 1200) * 0.8
    color: "transparent"
    // mapped only while there are cards; clicks outside the cards go to the windows below
    visible: Notifs.cards.length > 0
    mask: Region { item: hitArea }
    Item { id: hitArea; x: stack.x - 8; y: stack.y - 8; width: stack.width + 16; height: stack.height + 16 }

    Column {
        id: stack
        x: win.pad; y: win.pad - 4
        width: win.cardW

        Repeater {
            model: ScriptModel { values: Notifs.cards }

            Item {
                id: slot
                required property var modelData
                readonly property var n: modelData
                readonly property bool critical: n.urgency === NotificationUrgency.Critical
                readonly property var actions: (n.actions ?? []).filter(a => a.identifier !== "default")
                readonly property var defaultAction: (n.actions ?? []).find(a => a.identifier === "default") ?? null
                readonly property string image: Notifs.imageOf(n)
                readonly property string icon: Notifs.iconOf(n)
                readonly property var progress: n.hints?.value

                property bool entered: false
                property bool leaving: false
                width: win.cardW
                height: entered && !leaving ? card.height + 10 : 0
                Behavior on height { NumberAnimation { duration: 420; easing.type: Easing.BezierSpline; easing.bezierCurve: win.easeOut } }
                Component.onCompleted: entered = true

                function leave() { if (!leaving) { leaving = true; gone.start(); } }
                Timer { id: gone; interval: 280; onTriggered: Notifs.hide(slot.n) }
                Timer {
                    id: life
                    interval: Notifs.timeoutMs(slot.n)
                    running: interval > 0 && !hover.hovered && !slot.leaving
                    onTriggered: slot.leave()
                }
                Connections {
                    target: Notifs
                    function onLeaveAll() { slot.leave(); }
                    function onRefreshed(x) { if (x === slot.n) life.restart(); }
                }

                Item {
                    id: card
                    width: win.cardW
                    height: Math.max(66, body.implicitHeight + 28)
                    x: slot.entered && !slot.leaving ? 0 : win.cardW + win.pad + 8
                    Behavior on x {
                        NumberAnimation {
                            duration: slot.leaving ? 260 : 520
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: slot.leaving ? win.easeIn : win.easeOut
                        }
                    }

                    RectangularShadow {
                        anchors.fill: parent
                        radius: 18
                        blur: 30
                        offset: Qt.vector2d(0, 8)
                        color: Qt.rgba(0, 0, 0, 0.26)
                    }
                    Glass { anchors.fill: parent; radius: 18; veil: 0.3 }
                    Rectangle {                           // critical: a red rim
                        anchors.fill: parent
                        visible: slot.critical
                        radius: 18
                        color: "transparent"
                        border { width: 1; color: Qt.alpha(win.theme.error, 0.8) }
                    }

                    HoverHandler { id: hover }
                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: mouse => {
                            if (mouse.button === Qt.RightButton) { Notifs.leaveAll(); return; }
                            if (slot.defaultAction) slot.defaultAction.invoke();
                            slot.leave();
                        }
                    }

                    // icon: the notification's image, else the app icon, else a bell
                    Item {
                        id: iconBox
                        x: 14; y: 14
                        width: 38; height: 38
                        Image {
                            id: pic
                            anchors.fill: parent
                            source: slot.image !== "" ? slot.image : slot.icon
                            sourceSize: Qt.size(76, 76)
                            fillMode: slot.image !== "" ? Image.PreserveAspectCrop : Image.PreserveAspectFit
                            asynchronous: true
                            visible: false
                        }
                        MultiEffect {                      // rounded corners for photos/covers
                            anchors.fill: parent
                            source: pic
                            visible: pic.status === Image.Ready
                            maskEnabled: slot.image !== ""
                            maskSource: roundMask
                        }
                        Rectangle {
                            id: roundMask
                            anchors.fill: parent
                            radius: 10
                            visible: false
                            layer.enabled: true
                        }
                        Rectangle {
                            anchors.fill: parent
                            visible: pic.status !== Image.Ready
                            radius: 19
                            color: Qt.rgba(1, 1, 1, 0.12)
                            Text {
                                anchors.centerIn: parent
                                text: slot.critical ? "error" : "notifications"
                                color: win.ink
                                font { family: "Material Symbols Rounded"; pixelSize: 20 }
                            }
                        }
                    }

                    Column {
                        id: body
                        anchors { left: iconBox.right; leftMargin: 12; right: parent.right; rightMargin: 16; top: parent.top; topMargin: 14 }
                        spacing: 2
                        Item {
                            width: parent.width; height: appText.implicitHeight
                            Text {
                                id: appText
                                width: parent.width - 40
                                text: slot.n.appName || "Notification"
                                elide: Text.ElideRight
                                color: win.inkDim
                                font { family: "Inter"; pixelSize: 11; weight: Font.DemiBold }
                            }
                            Text {
                                anchors.right: parent.right
                                text: "now"
                                color: win.inkDim
                                font { family: "Inter"; pixelSize: 10 }
                            }
                        }
                        Text {
                            width: parent.width
                            visible: text !== ""
                            text: slot.n.summary
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                            color: win.ink
                            font { family: "Inter"; pixelSize: 13; weight: Font.DemiBold }
                        }
                        Text {
                            width: parent.width
                            visible: text !== ""
                            text: slot.n.body
                            wrapMode: Text.Wrap
                            maximumLineCount: 4
                            elide: Text.ElideRight
                            textFormat: Text.StyledText
                            color: Qt.rgba(0.96, 0.96, 0.97, 0.82)
                            font { family: "Inter"; pixelSize: 12 }
                        }
                        // progress hint (e.g. a download)
                        Rectangle {
                            visible: slot.progress !== undefined
                            width: parent.width; height: 4; radius: 2
                            color: Qt.rgba(1, 1, 1, 0.16)
                            Rectangle {
                                width: parent.width * Math.max(0, Math.min(100, Number(slot.progress ?? 0))) / 100
                                height: parent.height; radius: 2
                                color: win.ink
                                Behavior on width { NumberAnimation { duration: 200 } }
                            }
                        }
                        // the app's buttons
                        Row {
                            visible: slot.actions.length > 0
                            topPadding: 6
                            spacing: 6
                            Repeater {
                                model: slot.actions
                                Rectangle {
                                    id: btn
                                    required property var modelData
                                    width: Math.min(140, label.implicitWidth + 24); height: 26; radius: 9
                                    color: bm.containsMouse ? Qt.rgba(1, 1, 1, 0.22) : Qt.rgba(1, 1, 1, 0.12)
                                    Behavior on color { ColorAnimation { duration: 120 } }
                                    Text {
                                        id: label
                                        anchors.centerIn: parent
                                        width: Math.min(implicitWidth, 116)
                                        text: btn.modelData.text
                                        elide: Text.ElideRight
                                        color: win.ink
                                        font { family: "Inter"; pixelSize: 12; weight: Font.Medium }
                                    }
                                    MouseArea {
                                        id: bm
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: { btn.modelData.invoke(); slot.leave(); }
                                    }
                                }
                            }
                        }
                    }

                    // close button in the top-left corner, on hover (as on macOS)
                    Rectangle {
                        x: -6; y: -6
                        width: 22; height: 22; radius: 11
                        opacity: hover.hovered || xm.containsMouse ? 1 : 0
                        visible: opacity > 0
                        Behavior on opacity { NumberAnimation { duration: 150 } }
                        color: xm.containsMouse ? Qt.rgba(0.32, 0.32, 0.34, 1) : Qt.rgba(0.2, 0.2, 0.22, 0.92)
                        border { width: 1; color: Qt.rgba(1, 1, 1, 0.18) }
                        Text {
                            anchors.centerIn: parent
                            text: "close"
                            color: win.ink
                            font { family: "Material Symbols Rounded"; pixelSize: 14; weight: Font.DemiBold }
                        }
                        MouseArea {
                            id: xm
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: slot.leave()
                        }
                    }
                }
            }
        }
    }
}
