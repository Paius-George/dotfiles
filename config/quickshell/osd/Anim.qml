// Port of caelestia-dots/shell components/Anim.qml (GPL-3.0).
// Durations and Material 3 easing curves copied from Caelestia's tokens.hpp.
import QtQuick

NumberAnimation {
    enum Type { StandardSmall, Standard, StandardLarge, StandardExtraLarge,
                EmphasizedSmall, Emphasized, EmphasizedLarge, EmphasizedExtraLarge,
                FastSpatial, DefaultSpatial, SlowSpatial, FastEffects, DefaultEffects, SlowEffects }

    property int type: Anim.DefaultSpatial

    readonly property var _durations: [200, 400, 600, 1000, 200, 400, 600, 1000, 350, 500, 650, 150, 200, 300]
    readonly property var _curves: ({
        standard:      [0.2, 0, 0, 1, 1, 1],
        emphasized:    [0.05, 0, 2.0 / 15.0, 0.06, 1.0 / 6.0, 0.4, 5.0 / 24.0, 0.82, 0.25, 1, 1, 1],
        fastSpatial:   [0.42, 1.67, 0.21, 0.9, 1, 1],
        defaultSpatial:[0.38, 1.21, 0.22, 1, 1, 1],
        slowSpatial:   [0.39, 1.29, 0.35, 0.98, 1, 1],
        fastEffects:   [0.31, 0.94, 0.34, 1, 1, 1],
        defaultEffects:[0.34, 0.8, 0.34, 1, 1, 1],
        slowEffects:   [0.34, 0.88, 0.34, 1, 1, 1]
    })

    duration: _durations[type]
    easing.type: Easing.BezierSpline
    easing.bezierCurve: {
        switch (type) {
        case Anim.FastSpatial:    return _curves.fastSpatial;
        case Anim.DefaultSpatial: return _curves.defaultSpatial;
        case Anim.SlowSpatial:    return _curves.slowSpatial;
        case Anim.FastEffects:    return _curves.fastEffects;
        case Anim.DefaultEffects: return _curves.defaultEffects;
        case Anim.SlowEffects:    return _curves.slowEffects;
        }
        return type >= Anim.EmphasizedSmall ? _curves.emphasized : _curves.standard;
    }
}
