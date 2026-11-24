pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Preferências visuais e de posicionamento da tela de bloqueio / login
// (LockView.qml). Gravadas em ~/.config/hollow-wired/lock-config.json e
// refletidas em tempo real no preview interativo das Configurações.
QtObject {
    id: root

    readonly property var defaults: ({
        layout: "caelestia",      // caelestia | minimal | split
        clockStyle: "condensed",  // condensed | bold | mono
        clockFormat24: true,
        clockScale: 1.0,
        bgBlur: 0.75,
        bgDim: 0.22,
        cardOpacity: 0.88,
        cardRadius: 42,
        showWeather: true,
        showMedia: true,
        showStats: true,
        showNotifs: true,
        showGreeting: true,
        showProfile: true,
        parallax: true,
        // Offsets relativos em fração da tela (-0.30 .. +0.30) ajustáveis por arraste
        cardOffX: 0.0,
        cardOffY: 0.0,
        clockOffX: 0.0,
        clockOffY: 0.0,
        loginOffX: 0.0,
        loginOffY: 0.0
    })

    property var cfg: Object.assign({}, defaults)
    property bool ready: false
    signal updated()

    readonly property string layout: cfg.layout || "caelestia"
    readonly property string clockStyle: cfg.clockStyle || "condensed"
    readonly property bool clockFormat24: cfg.clockFormat24 !== false
    readonly property real clockScale: cfg.clockScale !== undefined ? cfg.clockScale : 1.0
    readonly property real bgBlur: cfg.bgBlur !== undefined ? cfg.bgBlur : 0.75
    readonly property real bgDim: cfg.bgDim !== undefined ? cfg.bgDim : 0.22
    readonly property real cardOpacity: cfg.cardOpacity !== undefined ? cfg.cardOpacity : 0.88
    readonly property int cardRadius: cfg.cardRadius !== undefined ? cfg.cardRadius : 42
    readonly property bool showWeather: cfg.showWeather !== false
    readonly property bool showMedia: cfg.showMedia !== false
    readonly property bool showStats: cfg.showStats !== false
    readonly property bool showNotifs: cfg.showNotifs !== false
    readonly property bool showGreeting: cfg.showGreeting !== false
    readonly property bool showProfile: cfg.showProfile !== false
    readonly property bool parallax: cfg.parallax !== false
    readonly property real cardOffX: cfg.cardOffX || 0
    readonly property real cardOffY: cfg.cardOffY || 0
    readonly property real clockOffX: cfg.clockOffX || 0
    readonly property real clockOffY: cfg.clockOffY || 0
    readonly property real loginOffX: cfg.loginOffX || 0
    readonly property real loginOffY: cfg.loginOffY || 0

    property FileView file: FileView {
        path: Quickshell.env("HOME") + "/.config/hollow-wired/lock-config.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const raw = text().trim();
                if (raw) {
                    const parsed = JSON.parse(raw);
                    if (parsed && typeof parsed === "object") {
                        root.cfg = Object.assign({}, root.defaults, parsed);
                        root.updated();
                    }
                }
            } catch (e) {}
            root.ready = true;
        }
        onLoadFailed: {
            root.ready = true;
        }
    }

    property Timer saveTimer: Timer {
        interval: 120
        onTriggered: {
            if (!root.ready) return;
            file.setText(JSON.stringify(root.cfg, null, 2) + "\n");
            root.updated();
        }
    }

    function set(key, val) {
        const next = Object.assign({}, root.cfg);
        next[key] = val;
        root.cfg = next;
        saveTimer.restart();
    }

    function setMany(obj) {
        root.cfg = Object.assign({}, root.cfg, obj);
        saveTimer.restart();
    }

    function resetPositions() {
        setMany({
            cardOffX: 0, cardOffY: 0,
            clockOffX: 0, clockOffY: 0,
            loginOffX: 0, loginOffY: 0
        });
    }

    function resetAll() {
        root.cfg = Object.assign({}, root.defaults);
        saveTimer.restart();
    }
}
