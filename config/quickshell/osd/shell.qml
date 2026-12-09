//@ pragma DefaultEnv QS_NO_RELOAD_POPUP=1
// Volume / brightness OSD - port of caelestia-dots/shell modules/osd (GPL-3.0).
// Content.qml + Wrapper.qml logic, FilledSlider, Elevation and Anim are taken
// from Caelestia; their C++ "blob" background (the jelly deform) is replaced by
// a static shape with the same radii that merges into the screen edge.
//
// Runs only on demand: ~/.local/bin/osd-step starts it on a volume/brightness
// key and it opens right away; it quits once hidden, so it uses no RAM in between.
// While running it also shows on volume/mute changes (PipeWire) and brightness
// IPC calls, and stays open while hovered. Hides 2s after the last change.
//   qs -p ~/.config/quickshell/osd ipc call osd brightness

import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pipewire

ShellRoot {
    id: root

    // matugen rewrites Theme.qml on every wallpaper change and Quickshell hot-reloads
    // the config to pick up the new colors; hide its "config reloaded" popup.
    Connections {
        target: Quickshell
        function onReloadCompleted() { Quickshell.inhibitReloadPopup(); }
        function onReloadFailed(error) { Quickshell.inhibitReloadPopup(); }
    }

    Theme { id: theme }   // matugen -> Material 3 roles

    // ---- Caelestia tokens ----
    readonly property int sliderWidth: 30          // Tokens.sizes.osd.sliderWidth
    readonly property int sliderHeight: 150        // Tokens.sizes.osd.sliderHeight
    readonly property int paddingLarge: 16         // Tokens.padding.large
    readonly property int spacingMedium: 12        // Tokens.spacing.medium
    readonly property int borderThickness: 10      // Config.border.thickness (their frame; here empty space to the edge)
    readonly property int panelRadius: 28          // Tokens.rounding.extraLarge (PanelBg radius)
    readonly property int edgeRadius: 25           // Config.border.rounding (fillet into the edge)
    readonly property int hideDelay: 2000          // Config.osd.hideDelay
    readonly property real audioIncrement: 0.1
    readonly property real brightnessIncrement: 0.1

    // Content.qml: width = layout + padding.large + offset*2, offset = clamp(16 - border, 0, 16) / 2
    readonly property real contentOffset: Math.max(0, Math.min(paddingLarge, paddingLarge - borderThickness)) / 2
    readonly property real contentWidth: sliderWidth + paddingLarge + contentOffset * 2
    readonly property real contentHeight: sliderHeight * 2 + spacingMedium + paddingLarge * 2
    readonly property real panelWidth: contentWidth + borderThickness

    // ---- state (Wrapper.qml) ----
    property bool osdOpen: false
    property bool hovered: false
    property bool armed: false                     // skip PipeWire's burst of signals at startup
    property real brightness: 0

    readonly property PwNode sink: Pipewire.defaultAudioSink
    readonly property real volume: sink?.audio?.volume ?? 0
    readonly property bool muted: sink?.audio?.muted ?? false
    PwObjectTracker { objects: [root.sink] }

    function show(): void {
        if (!armed) return;
        osdOpen = true;
        timer.restart();
    }

    onVolumeChanged: show()
    onMutedChanged: show()

    Timer { interval: 1500; running: true; onTriggered: root.armed = true }

    // started by a key press: open immediately (the change happened before we loaded)
    Component.onCompleted: { osdOpen = true; timer.restart(); }

    // once hidden and the slide-out animation is done, exit completely
    onOsdOpenChanged: if (!osdOpen) quitTimer.restart()
    Timer { id: quitTimer; interval: 1200; onTriggered: if (!root.osdOpen && !root.hovered) Qt.quit() }

    Timer {
        id: timer
        interval: root.hideDelay
        onTriggered: if (!root.hovered) root.osdOpen = false
    }

    // Leaving the panel (or the edge strip) hides it, like Caelestia's Interactions.qml
    onHoveredChanged: {
        if (hovered) { osdOpen = true; timer.stop(); }
        else leaveTimer.restart();
    }
    Timer { id: leaveTimer; interval: 300; onTriggered: if (!root.hovered) root.osdOpen = false }

    // Brightness: read the backlight straight from sysfs (no process per read).
    // Polled while the OSD runs (it only runs for a few seconds after a key press),
    // so brightness keys need no IPC call: a change here shows the OSD.
    readonly property string backlight: "/sys/class/backlight/intel_backlight/"
    FileView { id: blNow; path: root.backlight + "brightness"; blockLoading: true }
    FileView { id: blMax; path: root.backlight + "max_brightness"; blockLoading: true }
    function readBrightness(): void {
        blNow.reload();
        const v = Number(blNow.text()) / Number(blMax.text());
        if (!isFinite(v)) return;
        if (Math.abs(v - brightness) > 0.0005) { brightness = v; show(); }
    }
    Timer { interval: 60; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.readBrightness() }

    IpcHandler {
        target: "osd"
        function brightness(): void { root.readBrightness(); root.show(); }
        function show(): void { root.show(); }
    }

    function setVolume(v: real): void {
        if (!sink?.audio) return;
        sink.audio.muted = false;
        sink.audio.volume = Math.max(0, Math.min(1, v));   // services.maxVolume = 1
    }
    function setBrightness(v: real): void {
        v = Math.max(0.01, Math.min(1, v));
        brightness = v;
        Quickshell.execDetached(["brightnessctl", "-q", "set", Math.round(v * 100) + "%"]);
    }

    // Icons.getVolumeIcon
    function volumeIcon(v: real, isMuted: bool): string {
        if (isMuted) return "no_sound";
        if (v >= 0.5) return "volume_up";
        if (v > 0) return "volume_down";
        return "volume_mute";
    }

    // ---- invisible 1px strip on the right edge: touching it opens the OSD ----
    PanelWindow {
        anchors.right: true
        implicitWidth: 1
        implicitHeight: root.contentHeight + root.edgeRadius * 2
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "osd-trigger"
        HoverHandler { onHoveredChanged: root.hovered = hovered || panelHover.hovered }
    }

    // ---- the drawer ----
    PanelWindow {
        id: win
        anchors.right: true
        implicitWidth: root.panelWidth
        implicitHeight: root.contentHeight + root.edgeRadius * 2
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "osd"
        visible: wrapper.offsetScale < 1

        Item {
            id: wrapper
            // Wrapper.qml: offsetScale 0 = open, 1 = hidden; slides right and fades
            property real offsetScale: root.osdOpen ? 0 : 1
            Behavior on offsetScale { Anim {} }

            width: root.panelWidth
            height: win.height
            x: Math.max(0, (root.panelWidth + 5) * offsetScale)   // no gap at the edge during the overshoot
            opacity: 1 - offsetScale

            HoverHandler { id: panelHover; onHoveredChanged: root.hovered = hovered }

            // Background: rounded panel that flows into the screen edge
            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    id: bg
                    readonly property real w: wrapper.width
                    readonly property real e: root.edgeRadius
                    readonly property real p: root.panelRadius
                    readonly property real top: e
                    readonly property real bot: e + root.contentHeight
                    fillColor: theme.m3surface
                    strokeWidth: -1
                    startX: bg.w; startY: 0
                    PathArc  { x: bg.w - bg.e; y: bg.top; radiusX: bg.e; radiusY: bg.e; direction: PathArc.Clockwise }
                    PathLine { x: bg.p; y: bg.top }
                    PathArc  { x: 0; y: bg.top + bg.p; radiusX: bg.p; radiusY: bg.p; direction: PathArc.Counterclockwise }
                    PathLine { x: 0; y: bg.bot - bg.p }
                    PathArc  { x: bg.p; y: bg.bot; radiusX: bg.p; radiusY: bg.p; direction: PathArc.Counterclockwise }
                    PathLine { x: bg.w - bg.e; y: bg.bot }
                    PathArc  { x: bg.w; y: bg.bot + bg.e; radiusX: bg.e; radiusY: bg.e; direction: PathArc.Clockwise }
                    PathLine { x: bg.w; y: 0 }
                }
            }

            // Content.qml
            Column {
                x: (root.contentWidth - root.sliderWidth) / 2 + root.contentOffset
                anchors.verticalCenter: parent.verticalCenter
                spacing: root.spacingMedium

                // Speaker volume
                ScrollArea {
                    onStep: (up) => root.setVolume(root.volume + (up ? 1 : -1) * root.audioIncrement)
                    FilledSlider {
                        anchors.fill: parent
                        icon: root.volumeIcon(value, root.muted)
                        value: root.volume
                        to: 1
                        onMoved: root.setVolume(value)
                    }
                }

                // Brightness
                ScrollArea {
                    onStep: (up) => root.setBrightness(root.brightness + (up ? 1 : -1) * root.brightnessIncrement)
                    FilledSlider {
                        anchors.fill: parent
                        icon: `brightness_${(Math.round(value * 6) + 1)}`
                        value: root.brightness
                        onMoved: root.setBrightness(value)
                    }
                }
            }
        }
    }

    // CustomMouseArea: wheel deltas accumulate to 120 per step
    component ScrollArea: MouseArea {
        signal step(bool up)
        property int acc: 0
        implicitWidth: root.sliderWidth
        implicitHeight: root.sliderHeight
        acceptedButtons: Qt.NoButton
        onWheel: (e) => {
            if (Math.sign(e.angleDelta.y) !== Math.sign(acc)) acc = 0;
            acc += e.angleDelta.y;
            if (Math.abs(acc) >= 120) { step(acc > 0); acc = 0; }
        }
    }
}
