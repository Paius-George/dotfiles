// Wallpaper picker - a recreation of Serpantinum's "classic" picker
// (github.com/ilyamiro/serpantinum, AGPL-3.0, by ilyamiro). Geometry, timings
// and color filters follow src/quickshell/wallpaper/WallpaperPicker.qml, so this
// file is likewise under AGPL-3.0. Sizes are Serpantinum's 1920px values scaled
// to the current screen width.
//
// Toggled by ~/.local/bin/wallpaper (SUPER+W). The island process (../shell.qml) creates
// it when opened and destroys it after a pick or Esc, so it opens at once.
//   Left/Right, h/l, scroll : browse        Enter / click a card : apply
//   Esc                     : close (or leave search first)

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Io

Scope {
    id: root

    // closing: tell the island to destroy this picker
    signal finished()
    function close() { finished(); }

    readonly property string home: Quickshell.env("HOME")
    property var allItems: []        // [{name, path, hex, bucket}] from wallpaper-colors
    property var history: []         // recently applied paths, newest first
    property string current: ""      // active wallpaper
    property string currentFilter: "All"
    property string searchQuery: ""
    property bool searchOpen: false
    property bool isReady: false
    property int loadsPending: 2

    Theme { id: theme }   // generated from the current wallpaper

    // "All", "History" and one filter per color that at least one wallpaper has; each shows the
    // accent the desktop takes from the first of them
    readonly property var filterData: {
        const out = [{ name: "All", hex: "", icon: "󰕰", iconSize: 15 },
                     { name: "History", hex: "", icon: "󰦛", iconSize: 16 }];
        for (const b of ["Red", "Orange", "Yellow", "Green", "Blue", "Purple", "Pink", "Monochrome"]) {
            const first = allItems.find(i => i.bucket === b);
            if (first) out.push({ name: b, hex: first.hex, icon: "", iconSize: 0 });
        }
        return out;
    }

    ListModel { id: wallModel }

    // ---- data loading -------------------------------------------------------
    Process {
        running: true
        command: [root.home + "/.local/bin/wallpaper-colors"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.allItems = JSON.parse(text); } catch (e) { root.allItems = []; }
                root.loaded();
            }
        }
    }

    Process {
        running: true
        command: ["sh", "-c", "readlink -f \"$HOME/.cache/wallpaper/current\"; echo ---; cat \"$HOME/.cache/wallpaper/history\" 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.split("---\n");
                root.current = (parts[0] || "").trim();
                root.history = (parts[1] || "").split("\n").filter(l => l.length > 0);
                root.loaded();
            }
        }
    }

    function loaded() {
        if (--loadsPending > 0) return;
        applyFilter(true);
        isReady = true;
    }

    function applyFilter(focusCurrent) {
        let list;
        if (currentFilter === "History") {
            const byPath = {};
            allItems.forEach(i => byPath[i.path] = i);
            list = history.map(p => byPath[p]).filter(i => i !== undefined);
        } else {
            list = allItems.filter(i => currentFilter === "All" || i.bucket === currentFilter);
        }
        const q = searchQuery.toLowerCase();
        if (q !== "") list = list.filter(i => i.name.toLowerCase().indexOf(q) !== -1);

        const keep = (!focusCurrent && view.currentIndex >= 0 && view.currentIndex < wallModel.count)
                     ? wallModel.get(view.currentIndex).path : current;
        wallModel.clear();
        list.forEach(i => wallModel.append(i));

        const idx = Math.max(0, list.findIndex(i => i.path === keep));
        view.currentIndex = idx;
        // the cards change width while they are laid out, and the enforced range then picks
        // whichever ends up in the middle: hold the range back until the layout has settled
        view.settled = false;
        settle.target = idx;
        settle.restart();
    }

    Timer {
        id: settle
        property int target: 0
        interval: 30
        onTriggered: {
            view.currentIndex = target;
            view.positionViewAtIndex(target, ListView.Center);
            view.settled = true;
            view.currentIndex = target;
        }
    }

    function setFilter(name) {
        currentFilter = (currentFilter === name && name !== "All") ? "All" : name;
        applyFilter(false);
    }

    function apply(path) {
        Quickshell.execDetached([root.home + "/.local/bin/wallpaper", path]);
        root.close();
    }

    // ---- window -------------------------------------------------------------
    PanelWindow {
        id: win
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
        WlrLayershell.namespace: "wallpicker"

        // Serpantinum's numbers are in 1920px-wide units
        function s(v) { return v * width / 1920; }

        readonly property real itemWidth: s(400)
        readonly property real itemHeight: s(420)
        readonly property real borderWidth: s(3)
        readonly property real skew: -0.35
        readonly property real selectedCenterOffset: (skew * itemHeight) / 2
        readonly property real classicImageWidth: (itemWidth * 1.5) + ((itemHeight + s(30)) * Math.abs(skew)) + s(50)
        readonly property real classicImageHeight: itemHeight + s(30)

        // ---- carousel ----
        ListView {
            id: view
            anchors.fill: parent
            opacity: root.isReady ? 1.0 : 0.0
            anchors.margins: root.isReady ? 0 : win.s(40)
            Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
            Behavior on anchors.margins { NumberAnimation { duration: 190; easing.type: Easing.OutQuart } }

            model: wallModel
            spacing: 0
            orientation: ListView.Horizontal
            clip: false
            cacheBuffer: win.width
            property bool settled: false
            highlightRangeMode: settled ? ListView.StrictlyEnforceRange : ListView.NoHighlightRange
            preferredHighlightBegin: (width / 2) - ((win.itemWidth * 1.5 + win.s(4)) / 2) + win.selectedCenterOffset
            preferredHighlightEnd:   (width / 2) + ((win.itemWidth * 1.5 + win.s(4)) / 2) + win.selectedCenterOffset
            highlightMoveDuration: 190
            focus: true
            Component.onCompleted: forceActiveFocus()

            Keys.onPressed: (e) => {
                if (e.key === Qt.Key_Escape) root.close();
                else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { if (currentItem) root.apply(currentItem.path); }
                else if (e.key === Qt.Key_Left  || e.key === Qt.Key_H) decrementCurrentIndex();
                else if (e.key === Qt.Key_Right || e.key === Qt.Key_L) incrementCurrentIndex();
                else if (e.key === Qt.Key_Slash) { root.searchOpen = true; searchInput.forceActiveFocus(); }
                else return;
                e.accepted = true;
            }

            // Click on empty space closes the picker
            TapHandler { onTapped: root.close() }

            // Wheel: accumulate deltas (touchpads send small ones), throttled like Serpantinum
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.NoButton
                property real accum: 0
                onWheel: (w) => {
                    if (throttle.running) return;
                    accum += (w.angleDelta.y !== 0 ? w.angleDelta.y : w.angleDelta.x);
                    if (Math.abs(accum) < 45) return;
                    if (accum > 0) view.decrementCurrentIndex(); else view.incrementCurrentIndex();
                    accum = 0;
                    throttle.restart();
                }
                Timer { id: throttle; interval: 140 }
            }

            delegate: Item {
                id: d
                required property int index
                required property string path
                required property string thumb
                required property bool video
                required property string name

                readonly property bool enlarged: index === view.currentIndex
                readonly property int rawDist: Math.abs(index - view.currentIndex)
                readonly property int dist: Math.min(6, rawDist)
                readonly property real sideScale: Math.max(0.58, Math.pow(0.88, Math.max(0, dist - 1)))
                // corners get slightly tighter further from the center (borderRadius 16)
                readonly property real cornerRadius: {
                    const baseR = 16, k = Math.min(1.0, Math.pow(baseR / 48, 2));
                    const decay = Math.max(0.45, Math.pow(0.85, dist));
                    return win.s(baseR * (1.0 - k * (1.0 - decay)));
                }

                width:  enlarged ? (win.itemWidth * 1.5 + win.s(4)) : (win.itemWidth * 0.48 * sideScale)
                height: enlarged ? (win.itemHeight + win.s(30))
                                 : (win.itemHeight * Math.max(0.62, Math.pow(0.90, Math.max(0, dist - 1))))
                anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                anchors.verticalCenterOffset: win.s(25)
                z: enlarged ? 100 : Math.max(1, 50 - rawDist)

                Behavior on width  { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
                Behavior on height { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }

                // The card is sheared into a parallelogram...
                Item {
                    id: skewed
                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: -(win.skew * height) / 2
                    width: parent.width
                    height: parent.height
                    transform: Matrix4x4 { matrix: Qt.matrix4x4(1, win.skew, 0, 0,  0, 1, 0, 0,  0, 0, 1, 0,  0, 0, 0, 1) }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { view.currentIndex = d.index; root.apply(d.path); }
                    }

                    Item {
                        id: frame
                        anchors.fill: parent
                        anchors.margins: win.borderWidth

                        Rectangle { anchors.fill: parent; radius: d.cornerRadius; color: theme.surface0 }

                        Rectangle {
                            id: roundMask
                            anchors.fill: parent
                            radius: d.cornerRadius
                            visible: false
                            layer.enabled: true
                        }

                        Item {
                            anchors.fill: parent
                            layer.enabled: true
                            layer.effect: MultiEffect { maskEnabled: true; maskSource: roundMask; maskThresholdMin: 0.5; maskSpreadAtMin: 1 }

                            // ...and the image is sheared back so it looks straight
                            Image {
                                anchors.centerIn: parent
                                anchors.horizontalCenterOffset: win.s(-50)
                                width: win.classicImageWidth
                                height: win.classicImageHeight
                                fillMode: Image.PreserveAspectCrop
                                source: "file://" + (d.thumb || d.path)
                                asynchronous: true
                                sourceSize.width: Math.round(win.classicImageWidth)   // decode small = fast, low RAM
                                sourceSize.height: Math.round(win.classicImageHeight)
                                opacity: status === Image.Ready ? 1.0 : 0.0
                                Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                transform: Matrix4x4 { matrix: Qt.matrix4x4(1, -win.skew, 0, 0,  0, 1, 0, 0,  0, 0, 1, 0,  0, 0, 0, 1) }
                            }
                        }

                        // Subtle LIVE badge on animated video wallpapers (.mp4/.webm/.mkv)
                        Rectangle {
                            visible: d.video
                            anchors { right: parent.right; bottom: parent.bottom; margins: win.s(10) }
                            width: liveRow.implicitWidth + win.s(14)
                            height: win.s(24)
                            radius: height / 2
                            color: Qt.alpha(theme.base, 0.85)
                            transform: Matrix4x4 { matrix: Qt.matrix4x4(1, -win.skew, 0, 0,  0, 1, 0, 0,  0, 0, 1, 0,  0, 0, 0, 1) }
                            Row {
                                id: liveRow
                                anchors.centerIn: parent
                                spacing: win.s(3)
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "play_arrow"
                                    color: theme.primary
                                    font { family: "Material Symbols Rounded"; pixelSize: win.s(14) }
                                }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "LIVE"
                                    color: theme.text
                                    font { family: "Inter"; pixelSize: win.s(10); bold: true }
                                }
                            }
                        }
                    }
                }
            }
        }

        Text {
            anchors.centerIn: parent
            visible: root.isReady && wallModel.count === 0
            text: root.allItems.length === 0 ? "No wallpapers in ~/Pictures/Wallpapers" : "Nothing matches this filter"
            color: theme.subtext
            font.family: "Inter"
            font.pixelSize: win.s(16)
        }

        // ---- toolbar ----
        Rectangle {
            id: bar
            anchors.top: parent.top
            anchors.topMargin: root.isReady ? win.s(65) : win.s(-75)
            anchors.horizontalCenter: parent.horizontalCenter
            opacity: root.isReady ? 1.0 : 0.0
            Behavior on anchors.topMargin { NumberAnimation { duration: 190; easing.type: Easing.OutQuart } }
            Behavior on opacity { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
            z: 200
            height: win.s(48)
            width: row.width + win.s(20)
            radius: height / 2
            color: theme.base
            border { width: 1; color: theme.surface2 }

            Row {
                id: row
                anchors.centerIn: parent
                spacing: win.s(8)

                // Current filter label
                Rectangle {
                    height: win.s(34)
                    width: label.implicitWidth + win.s(24)
                    radius: height / 2
                    color: theme.surface0
                    Behavior on width { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    Text {
                        id: label
                        anchors.centerIn: parent
                        text: root.searchQuery !== "" ? "“" + root.searchQuery + "”" : root.currentFilter
                        color: theme.text
                        font.family: "Inter"
                        font.pixelSize: win.s(13)
                        font.bold: true
                    }
                }

                Repeater {
                    model: root.filterData
                    delegate: Rectangle {
                        id: chip
                        required property var modelData
                        readonly property bool isColor: modelData.hex !== ""
                        readonly property bool active: root.currentFilter === modelData.name
                        width: win.s(34)
                        height: win.s(34)
                        radius: height / 2
                        color: active || chipMouse.containsMouse ? theme.surface2 : theme.surface0
                        scale: chipMouse.pressed ? 0.94 : 1.0
                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                        Behavior on color { ColorAnimation { duration: 120 } }

                        Rectangle {
                            visible: chip.isColor
                            anchors.centerIn: parent
                            width: chip.active ? win.s(18) : win.s(12); height: width
                            radius: width / 2
                            color: chip.isColor ? chip.modelData.hex : "transparent"
                            Behavior on width { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                        }
                        Text {
                            visible: !chip.isColor
                            anchors.centerIn: parent
                            text: chip.modelData.icon
                            color: chip.active ? theme.primary : theme.text
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: win.s(chip.modelData.iconSize)
                        }
                        MouseArea {
                            id: chipMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.setFilter(chip.modelData.name)
                        }
                    }
                }

                // Search: icon that expands into a text field ("/" also opens it)
                Rectangle {
                    height: win.s(34)
                    width: root.searchOpen ? win.s(200) : win.s(34)
                    radius: height / 2
                    clip: true
                    color: root.searchOpen ? theme.surface2 : theme.surface0
                    Behavior on width { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    Behavior on color { ColorAnimation { duration: 120 } }

                    Text {
                        id: searchIcon
                        width: win.s(34)
                        height: parent.height
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: "󰍉"
                        color: theme.text
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: win.s(16)
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.searchOpen = !root.searchOpen;
                                if (root.searchOpen) searchInput.forceActiveFocus();
                                else { searchInput.text = ""; view.forceActiveFocus(); }
                            }
                        }
                    }

                    TextInput {
                        id: searchInput
                        anchors.left: searchIcon.right
                        anchors.right: parent.right
                        anchors.rightMargin: win.s(10)
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.searchOpen
                        color: theme.text
                        selectionColor: theme.primary
                        font.family: "Inter"
                        font.pixelSize: win.s(13)
                        clip: true
                        onTextChanged: { root.searchQuery = text; root.applyFilter(false); }
                        Keys.onPressed: (e) => {
                            if (e.key === Qt.Key_Escape) {
                                text = ""; root.searchOpen = false; view.forceActiveFocus();
                            } else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                                if (view.currentItem) root.apply(view.currentItem.path);
                            } else if (e.key === Qt.Key_Down || e.key === Qt.Key_Tab) {
                                view.forceActiveFocus();
                            } else return;
                            e.accepted = true;
                        }
                    }
                }
            }
        }
    }
}
