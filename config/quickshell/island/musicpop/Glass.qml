// Copy of ../popups/Glass.qml (QML files only see types from their own folder): keep the copies in sync.
// Liquid-glass panel in the macOS Tahoe style, shared by every popup (musicpop and the island have copies).
// Hyprland blurs what is behind the layer (layer rules "popups" / "musicpop"); this
// adds a light veil so white text stays readable, a soft sheen across the top and a
// bright rim that catches the light on the top-left edge and fades downwards.
import QtQuick
import QtQuick.Shapes

Item {
    id: glass
    property real radius: 18
    // veil: dark enough for white text on a bright wallpaper, light enough to see through
    property real veil: 0.26
    property real tint: 0.07

    Rectangle {
        anchors.fill: parent
        radius: glass.radius
        color: Qt.rgba(0, 0, 0, glass.veil)
    }
    // white tint + sheen: brighter at the top, like light falling on glass
    Rectangle {
        anchors.fill: parent
        radius: glass.radius
        gradient: Gradient {
            GradientStop { position: 0.0;  color: Qt.rgba(1, 1, 1, glass.tint + 0.08) }
            GradientStop { position: 0.35; color: Qt.rgba(1, 1, 1, glass.tint) }
            GradientStop { position: 1.0;  color: Qt.rgba(1, 1, 1, glass.tint * 0.6) }
        }
    }
    // rim: a 1 px edge, bright at the top-left, faint at the sides, a little light again
    // at the bottom-right (the reflection). A GPU shape, so it costs nothing while the
    // panel changes size (the island morphs every frame).
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeWidth: 1
            fillColor: "transparent"
            strokeGradient: LinearGradient {
                x1: 0; y1: 0
                x2: glass.width * 0.6; y2: glass.height
                GradientStop { position: 0.0;  color: Qt.rgba(1, 1, 1, 0.55) }
                GradientStop { position: 0.25; color: Qt.rgba(1, 1, 1, 0.22) }
                GradientStop { position: 0.6;  color: Qt.rgba(1, 1, 1, 0.08) }
                GradientStop { position: 1.0;  color: Qt.rgba(1, 1, 1, 0.22) }
            }
            PathRectangle {
                x: 0.5; y: 0.5
                width: glass.width - 1; height: glass.height - 1
                radius: Math.max(0, Math.min(glass.radius, glass.height / 2, glass.width / 2) - 0.5)
            }
        }
    }
}
