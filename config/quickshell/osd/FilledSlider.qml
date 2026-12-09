// Port of caelestia-dots/shell components/controls/FilledSlider.qml (GPL-3.0).
// Same structure, colors, sizes and animations; Caelestia's singletons replaced
// by the matugen-generated `theme` object.
import QtQuick
import QtQuick.Templates

Slider {
    id: root

    required property string icon
    property real oldValue
    property bool initialized

    orientation: Qt.Vertical

    background: Rectangle {
        color: theme.m3surfaceContainer
        radius: width / 2                                   // Tokens.rounding.full
        Behavior on color { ColorAnimation { duration: 400 } }

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            y: root.handle.y
            implicitHeight: parent.height - y
            color: theme.m3secondary
            radius: parent.radius
        }
    }

    handle: Item {
        id: handle

        property alias moving: icon.moving

        y: root.visualPosition * (root.availableHeight - height)
        implicitWidth: root.width
        implicitHeight: root.width

        Elevation {
            anchors.fill: parent
            radius: rect.radius
            level: handleInteraction.containsMouse ? 2 : 1
        }

        Rectangle {
            id: rect
            anchors.fill: parent
            color: theme.m3inverseSurface
            radius: width / 2

            MouseArea {
                id: handleInteraction
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.NoButton
            }

            Text {
                id: icon

                property bool moving

                anchors.centerIn: parent
                anchors.verticalCenterOffset: 1
                text: moving ? Math.round(root.value * 100) : root.icon
                color: theme.m3inverseOnSurface
                renderType: Text.NativeRendering
                // Tokens.font.icon.medium = Material Symbols Rounded 18pt / body.small = 12pt
                font.family: moving ? "Noto Sans" : "Material Symbols Rounded"
                font.pointSize: moving ? 12 : 18
                font.variableAxes: moving ? ({}) : ({ "FILL": 0, "GRAD": -25 })

                Behavior on moving {
                    SequentialAnimation {
                        Anim { target: icon; property: "scale"; to: 0.3; duration: 100
                               easing.bezierCurve: [0.3, 0, 1, 1, 1, 1] }        // standardAccel
                        PropertyAction {}
                        Anim { target: icon; property: "scale"; to: 1; duration: 200
                               easing.bezierCurve: [0, 0, 0, 1, 1, 1] }          // standardDecel
                    }
                }
            }
        }
    }

    onPressedChanged: handle.moving = pressed

    onValueChanged: {
        if (!initialized) { initialized = true; return; }
        if (Math.abs(value - oldValue) < 0.01) return;
        oldValue = value;
        handle.moving = true;
        stateChangeDelay.restart();
    }

    Timer {
        id: stateChangeDelay
        interval: 500
        onTriggered: if (!root.pressed) handle.moving = false
    }

    Behavior on value { Anim { type: Anim.StandardLarge } }
}
