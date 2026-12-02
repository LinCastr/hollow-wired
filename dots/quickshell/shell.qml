import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import "."

ShellRoot {
    id: shellRoot
    readonly property bool hasFullscreen: (Hyprland.focusedWorkspace && Hyprland.focusedWorkspace.hasFullscreen) || false
    readonly property bool launcherOpen: launcher.open

    // Auto-pause do Waywallen APENAS quando existe uma janela em tela cheia real
    // (não pausa em janelas tiled/espaçadas nem em terminal transparente).
    property bool _wwPausedByFs: false
    Timer {
        id: wwFsDebounce
        interval: 450
        onTriggered: {
            const wantPause = shellRoot.hasFullscreen;
            if (wantPause === shellRoot._wwPausedByFs) return;
            shellRoot._wwPausedByFs = wantPause;
            Quickshell.execDetached([
                "busctl", "--user", "call",
                "org.waywallen.waywallen.Daemon",
                "/org/waywallen/waywallen/Daemon",
                "org.waywallen.waywallen.Daemon1",
                wantPause ? "Pause" : "Resume"
            ]);
        }
    }
    onHasFullscreenChanged: wwFsDebounce.restart()
    // Pollers de CPU/GPU/RAM/disco só rodam com o hub aberto ou quando o workspace ativo possui widget de stats (pausado em fullscreen).
    Binding {
        target: SysStats
        property: "active"
        value: hub.visible || (dw.hasStatsWidget && !shellRoot.hasFullscreen) || lockScreen.active
    }

    // Tela de bloqueio (Super + L, inatividade, "Ir para a tela de login").
    LockScreen { id: lockScreen }

    // ---------- fechar o hub clicando fora ----------
    // Camada transparente cobrindo a tela inteira no layer "Top" (abaixo do
    // hub, que fica em "Overlay"). Só existe enquanto o hub está aberto.
    // A sidebar não usa isso: ela fecha sozinha quando o mouse sai dela.
    PanelWindow {
        id: clickCatcher
        visible: hub.open
        screen: hub.screen
        color: "transparent"
        focusable: false

        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore

        WlrLayershell.namespace: "quickshell-hub-catcher"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        MouseArea {
            anchors.fill: parent
            onClicked: hub.open = false
        }
    }

    property var extraDwByName: ({})
    function dwForScreen(scr) {
        const name = scr ? scr.name : "";
        if (name && shellRoot.extraDwByName[name]) return shellRoot.extraDwByName[name];
        return dw;
    }

    DesktopWidgets {
        id: dw
        screen: shellRoot.primaryScreen
        paused: shellRoot.hasFullscreen
        onDesktopRightClicked: (x, y) => desktopMenu.popup(x, y, shellRoot.primaryScreen)
    }
    IpcHandler {
        target: "desktopwidgets"
        function toggleEdit(): void { shellRoot.dwForScreen(Theme.focusedScreen()).toggleEdit(); }
        function add(type: string): void { shellRoot.dwForScreen(Theme.focusedScreen()).addWidget(type); }
        function snap(): void {
            const target = shellRoot.dwForScreen(Theme.focusedScreen());
            target.snapToGrid = !target.snapToGrid;
        }
        function select(id: string): void { shellRoot.dwForScreen(Theme.focusedScreen()).selectedWidgetId = id; }
    }
    DesktopMenu {
        id: desktopMenu
        onEditWidgetsRequested: scr => shellRoot.dwForScreen(scr).toggleEdit()
    }
    Frame { id: frameScope }
    WallpaperFade { id: wallFade }

    // Área especial (Super + A) reaparecendo sozinha ao clicar fora de um
    // painel. Quando um painel do shell fecha, o Hyprland devolve o foco à
    // última janela usada; se ela é a da área especial (escondida com
    // Super + A, sobretudo com o workspace atual vazio), focar nela reabre a
    // área especial — e a pessoa "é mandada" para o app. Se a área especial
    // abrir logo depois de uma camada do shell fechar, sem ter sido aberta
    // antes, ela é escondida de novo. Abrir pelo atalho continua normal: aí
    // não há camada fechando no mesmo instante.
    Item {
        id: specialGuard
        property real layerClosedAt: 0
        // Área especial aberta em cada monitor. Começa lida do Hyprland: sem
        // isso o shell nasceria achando que tudo está fechado e esconderia uma
        // área especial que a pessoa tinha aberto de propósito.
        property var openSpecial: ({})

        Process {
            running: true
            command: ["hyprctl", "monitors", "-j"]
            stdout: StdioCollector {
                onStreamFinished: {
                    try {
                        const m = {};
                        for (const mon of JSON.parse(text))
                            m[mon.name] = (mon.specialWorkspace && mon.specialWorkspace.name) || "";
                        specialGuard.openSpecial = m;
                    } catch (e) {}
                }
            }
        }

        Connections {
            target: Hyprland
            function onRawEvent(event) {
                const n = event.name;
                const data = String(event.data);
                if (n === "closelayer") {
                    if (data.startsWith("quickshell") || data.startsWith("hollow"))
                        specialGuard.layerClosedAt = Date.now();
                } else if (n === "activespecial") {
                    const parts = data.split(",");
                    const name = parts[0];
                    const mon = parts[1] || "";
                    const wasOpen = specialGuard.openSpecial[mon] || "";
                    const m = Object.assign({}, specialGuard.openSpecial);
                    m[mon] = name;
                    if (name !== "" && wasOpen === "" && Date.now() - specialGuard.layerClosedAt < 500) {
                        Hyprland.dispatch('hl.dsp.workspace.toggle_special("' + name.replace(/^special:/, "") + '")');
                        m[mon] = "";
                    }
                    specialGuard.openSpecial = m;
                }
            }
        }
    }

    // Link aberto no navegador que está em outra área de trabalho: o
    // Hyprland só marca a janela como "urgente" (não pula para ela), então o
    // rice-browser-notice avisa com uma notificação que leva até a aba. O
    // evento chega duas vezes por link (uma por troca de título); o intervalo
    // por janela evita notificação dobrada.
    Item {
        id: browserNotice
        property var lastAt: ({})
        Connections {
            target: Hyprland
            function onRawEvent(event) {
                if (event.name !== "urgent") return;
                const addr = String(event.data);
                const now = Date.now();
                if (now - (browserNotice.lastAt[addr] || 0) < 4000) return;
                const m = Object.assign({}, browserNotice.lastAt);
                m[addr] = now;
                browserNotice.lastAt = m;
                Quickshell.execDetached(["rice-browser-notice", addr]);
            }
        }
    }

    // Dicas de uso (rice-tips): uma de cada vez, a primeira 4 minutos depois
    // de entrar e depois a cada 20. Cada dica aparece no máximo duas vezes e o
    // script não faz nada quando elas estão desligadas ou já se esgotaram.
    // Com jogo ou vídeo em tela cheia, espera a próxima rodada.
    Timer {
        interval: 4 * 60 * 1000
        running: true
        repeat: true
        onTriggered: {
            interval = 20 * 60 * 1000;
            if (!shellRoot.hasFullscreen)
                Quickshell.execDetached(["rice-tips", "random"]);
        }
    }

    // Luz noturna agendada. O `rice-nightlight auto` decide sozinho se o filtro
    // deve estar ligado no horário atual e não faz nada quando o agendamento
    // está desligado — por isso dá para chamar sempre, sem daemon novo nem
    // serviço que o usuário precise habilitar.
    Timer {
        interval: 5 * 60 * 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: Quickshell.execDetached(["rice-nightlight", "auto"])
    }

    // ---------- modo de captura limpa ----------
    // `qs ipc call capture hide` esconde tudo que o Quickshell desenha por cima
    // do wallpaper (barra, moldura, dock e widgets) para que o
    // rice-sddm-sync-wallpaper capture o papel de parede puro, sem nenhum
    // pedaço da interface nem conteúdo de janelas na foto da tela de login.
    // `qs ipc call capture restore` devolve tudo ao estado anterior.
    property bool captureMode: false

    Binding { target: topbar; property: "visible"; value: false; when: shellRoot.captureMode; restoreMode: Binding.RestoreBindingOrValue }
    Binding { target: dock;   property: "visible"; value: false; when: shellRoot.captureMode; restoreMode: Binding.RestoreBindingOrValue }
    Binding { target: dw;     property: "visible"; value: false; when: shellRoot.captureMode; restoreMode: Binding.RestoreBindingOrValue }
    Binding { target: frameScope; property: "hidden"; value: true; when: shellRoot.captureMode; restoreMode: Binding.RestoreBindingOrValue }

    IpcHandler {
        target: "capture"

        // "show" não pode ser usado como nome aqui: `qs ipc call <alvo> show`
        // é engolido pelo próprio CLI do Quickshell e só lista as funções.
        function hide(): void { shellRoot.captureMode = true; }
        function restore(): void { shellRoot.captureMode = false; }
        function state(): string { return shellRoot.captureMode ? "hidden" : "shown"; }
    }

    Launcher {
        id: launcher
        // Sem isso o launcher engole os cliques destinados à dock e à sidebar.
        dockShown: dock.shown
        sidebarOpen: sidebar.open
        barPopupOpen: topbar.pop !== ""
    }

    // ---------- várias telas ----------
    // Ordem das telas e faixa de workspaces de cada uma (rice-monitors, mesma
    // regra do hyprland.lua). Barra e dock "principais" ficam na primeira; as
    // outras telas ganham cópias (Variants abaixo).
    property var monOrder: []
    property bool perMonitorWs: true
    function screenNamed(name) {
        const list = Quickshell.screens;
        for (let i = 0; i < list.length; i++) if (list[i].name === name) return list[i];
        return null;
    }
    function wsOffsetFor(name) {
        for (const m of shellRoot.monOrder) if (m.name === name) return m.offset;
        return 0;
    }
    readonly property string primaryName: monOrder.length > 0 ? monOrder[0].name : ""
    readonly property var primaryScreen: screenNamed(primaryName)
    readonly property var extraScreens: Quickshell.screens.filter(s => shellRoot.primaryName !== "" && s.name !== shellRoot.primaryName)
    Process {
        id: monOrderProc
        command: ["rice-monitors", "order"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    shellRoot.monOrder = d.monitors || [];
                    shellRoot.perMonitorWs = d.per_monitor !== false;
                } catch (e) {}
            }
        }
    }
    Connections {
        target: Hyprland
        function onRawEvent(ev) {
            if (["monitoradded", "monitoraddedv2", "monitorremoved", "monitorremovedv2", "configreloaded"].indexOf(ev.name) >= 0)
                monOrderRefresh.restart();
        }
    }
    Timer { id: monOrderRefresh; interval: 600; onTriggered: monOrderProc.running = true }
    Binding { target: Theme; property: "primaryScreen"; value: shellRoot.primaryScreen }

    // Troca de telas (Super + P, cabo): o Quickshell não leva as janelas que já
    // existem para uma tela que voltou a ligar (barra, dock e a confirmação do
    // Super + P ficavam só na tela que apagou). Com o conjunto de telas
    // diferente do que estava ao subir, recarrega com as telas novas.
    property string screenSig: ""
    function sigNow() { return Quickshell.screens.map(s => s.name).sort().join(","); }
    Timer {
        interval: 2500
        running: true
        onTriggered: shellRoot.screenSig = shellRoot.sigNow()
    }
    Timer {
        id: screenWatch
        interval: 1200
        onTriggered: { if (shellRoot.sigNow() !== shellRoot.screenSig && !lockScreen.active) Quickshell.reload(false); }
    }
    Connections {
        target: Quickshell
        function onScreensChanged() { if (shellRoot.screenSig !== "") screenWatch.restart(); }
    }

    TopBar {
        id: topbar
        screen: shellRoot.primaryScreen
        wsOffset: shellRoot.wsOffsetFor(shellRoot.primaryName)
        energy: sidebar
        launcherOpen: shellRoot.launcherOpen
        recording: sidebar.recording
        hubOpen: hub.open
        controlOpen: controlCenter.open
        onClockClicked: hub.open = !hub.open
        onVisualConfigClicked: shellRoot.toggleVisualConfig()
        onControlClicked: controlCenter.clickToggle()
        onControlHovered: on => on ? controlCenter.hoverEnter() : controlCenter.hoverLeave()
        onBtPageRequested: controlCenter.openPage("bt")
        onStopRecording: Quickshell.execDetached(["rice-record", "stop"])
    }

    // Alternativa vertical à barra de cima: só carrega/compila quando o layout
    // vertical está realmente ativo (economiza RAM/QML no modo barra horizontal).
    LazyLoader {
        id: vbarLoader
        active: ShellLayout.barEnabled && ShellLayout.barVertical
        source: Qt.resolvedUrl("VerticalBar.qml")
        onItemChanged: {
            if (!item) return;
            item.screen = Qt.binding(() => shellRoot.primaryScreen);
            item.wsOffset = Qt.binding(() => shellRoot.wsOffsetFor(shellRoot.primaryName));
            item.energy = sidebar;
            item.launcherOpen = Qt.binding(() => shellRoot.launcherOpen);
        }
    }
    Connections {
        target: vbarLoader.item
        function onClockClicked() { hub.open = !hub.open; }
        function onVisualConfigClicked() { shellRoot.toggleVisualConfig(); }
        function onControlClicked() { controlCenter.clickToggle(); }
        function onControlHovered(on) { on ? controlCenter.hoverEnter() : controlCenter.hoverLeave(); }
    }

    EnergySidebar {
        id: sidebar
        launcherOpen: shellRoot.launcherOpen
        onAvatarClicked: {
            sidebar.open = false;
            shellRoot._runSysInfo(it => { it.open = true; });
        }
    }

    Dock {
        id: dock
        screen: shellRoot.primaryScreen
        energy: sidebar
        launcherOpen: shellRoot.launcherOpen
    }

    // Cópias da barra e do dock nas telas extras. Os popups globais (hub,
    // painel, central de controle) abrem na tela com foco (Theme.focusedScreen).
    Variants {
        model: shellRoot.extraScreens
        delegate: Scope {
            id: extra
            required property var modelData
            // Paleta do wallpaper desta tela (rice-screen-colors); sem arquivo,
            // usa a principal.
            ThemePalette { id: extraPal; screenName: extra.modelData.name }
            readonly property var pal: extraPal.valid ? extraPal : Theme
            TopBar {
                screen: extra.modelData
                secondary: true
                pal: extra.pal
                wsOffset: shellRoot.wsOffsetFor(extra.modelData.name)
                energy: sidebar
                launcherOpen: shellRoot.launcherOpen
                recording: sidebar.recording
                onClockClicked: hub.open = !hub.open
                onVisualConfigClicked: shellRoot.toggleVisualConfig()
                onControlClicked: controlCenter.clickToggle()
                onControlHovered: on => on ? controlCenter.hoverEnter() : controlCenter.hoverLeave()
                onBtPageRequested: controlCenter.openPage("bt")
                onStopRecording: Quickshell.execDetached(["rice-record", "stop"])
            }
            LazyLoader {
                active: ShellLayout.barEnabled && ShellLayout.barVertical
                VerticalBar {
                    screen: extra.modelData
                    secondary: true
                    pal: extra.pal
                    wsOffset: shellRoot.wsOffsetFor(extra.modelData.name)
                    energy: sidebar
                    launcherOpen: shellRoot.launcherOpen
                    onClockClicked: hub.open = !hub.open
                    onVisualConfigClicked: shellRoot.toggleVisualConfig()
                    onControlClicked: controlCenter.clickToggle()
                    onControlHovered: on => on ? controlCenter.hoverEnter() : controlCenter.hoverLeave()
                }
            }
            Dock {
                screen: extra.modelData
                secondary: true
                pal: extra.pal
                energy: sidebar
                launcherOpen: shellRoot.launcherOpen
            }
            DesktopWidgets {
                id: extraDw
                screen: extra.modelData
                visible: !shellRoot.captureMode
                paused: {
                    const m = Hyprland.monitorFor(extra.modelData);
                    return (m && m.activeWorkspace && m.activeWorkspace.hasFullscreen) || false;
                }
                onDesktopRightClicked: (x, y) => desktopMenu.popup(x, y, extra.modelData)
                Component.onCompleted: {
                    const map = Object.assign({}, shellRoot.extraDwByName);
                    map[extra.modelData.name] = extraDw;
                    shellRoot.extraDwByName = map;
                }
                Component.onDestruction: {
                    const map = Object.assign({}, shellRoot.extraDwByName);
                    if (map[extra.modelData.name] === extraDw) delete map[extra.modelData.name];
                    shellRoot.extraDwByName = map;
                }
            }
        }
    }


    // SystemInfo sob demanda (source URL: nem compila o arquivo no boot)
    property var _siPending: null
    function _runSysInfo(fn) {
        siUnloadTimer.stop();
        if (sysinfoLoader.item) fn(sysinfoLoader.item);
        else { shellRoot._siPending = fn; sysinfoLoader.active = true; }
    }
    Timer {
        id: siUnloadTimer
        interval: 30000
        onTriggered: if (sysinfoLoader.item && !sysinfoLoader.item.open) { sysinfoLoader.active = false; gc(); }
    }
    LazyLoader {
        id: sysinfoLoader
        active: false
        source: Qt.resolvedUrl("SystemInfo.qml")
        onItemChanged: {
            if (item && shellRoot._siPending) {
                const fn = shellRoot._siPending; shellRoot._siPending = null; fn(item);
            }
        }
    }
    Connections {
        target: sysinfoLoader.item
        function onOpenChanged() { if (!sysinfoLoader.item.open) siUnloadTimer.restart(); else siUnloadTimer.stop(); }
    }
    IpcHandler {
        target: "sysinfo"
        function toggle(): void {
            if (sysinfoLoader.item && sysinfoLoader.item.open) sysinfoLoader.item.open = false;
            else shellRoot._runSysInfo(it => { it.open = true; });
        }
    }

    // ---------- Carregamento sob demanda (LazyLoader por URL) para telas pesadas ----------
    // Usar `source: Qt.resolvedUrl(...)` evita compilar os ~20 mil linhas de QML no boot.
    property var _vcPending: null
    function _runVc(fn) {
        vcUnloadTimer.stop();
        if (visualConfigLoader.item) {
            fn(visualConfigLoader.item);
        } else {
            shellRoot._vcPending = fn;
            visualConfigLoader.active = true;
        }
    }
    function toggleVisualConfig() {
        if (visualConfigLoader.item && visualConfigLoader.item.open) {
            visualConfigLoader.item.open = false;
        } else {
            shellRoot._runVc(it => { it.open = true; });
        }
    }
    Timer {
        id: vcUnloadTimer
        interval: 45000
        onTriggered: {
            if (visualConfigLoader.item && !visualConfigLoader.item.open) {
                visualConfigLoader.active = false;
                gc();
            }
        }
    }
    LazyLoader {
        id: visualConfigLoader
        active: false
        source: Qt.resolvedUrl("VisualConfigPanel.qml")
        onItemChanged: {
            if (item && shellRoot._vcPending) {
                const fn = shellRoot._vcPending;
                shellRoot._vcPending = null;
                fn(item);
            }
        }
    }
    Connections {
        target: visualConfigLoader.item
        function onOpenChanged() { if (!visualConfigLoader.item.open) vcUnloadTimer.restart(); else vcUnloadTimer.stop(); }
    }
    GlobalShortcut {
        appid: "quickshell"
        name: "visualconfig"
        description: Theme.t("settings.shortcut_desc", "Abrir ou fechar o painel de configurações")
        onPressed: shellRoot.toggleVisualConfig()
    }
    IpcHandler {
        target: "visualconfig"
        function toggle(): void { shellRoot.toggleVisualConfig(); }
        function open(): void { shellRoot._runVc(it => { it.open = true; }); }
        function close(): void { if (visualConfigLoader.item) visualConfigLoader.item.open = false; }
        function tab(index: string): void { shellRoot._runVc(it => it.openTab(index)); }
        function scrollDisplay(y: string): void { shellRoot._runVc(it => it.scrollDisplay(y)); }
        function scrollInput(y: string): void { shellRoot._runVc(it => it.scrollInput(y)); }
        function refresh(): void { shellRoot._runVc(it => it.refreshPanel()); }
    }

    AltTab {}
    Overview {}
    OSD {}

    // Cheatsheet sob demanda
    property var _csPending: null
    function _runCs(fn) {
        csUnloadTimer.stop();
        if (cheatsheetLoader.item) fn(cheatsheetLoader.item);
        else { shellRoot._csPending = fn; cheatsheetLoader.active = true; }
    }
    Timer {
        id: csUnloadTimer
        interval: 30000
        onTriggered: if (cheatsheetLoader.item && !cheatsheetLoader.item.open) { cheatsheetLoader.active = false; gc(); }
    }
    LazyLoader {
        id: cheatsheetLoader
        active: false
        source: Qt.resolvedUrl("Cheatsheet.qml")
        onItemChanged: {
            if (item && shellRoot._csPending) {
                const fn = shellRoot._csPending; shellRoot._csPending = null; fn(item);
            }
        }
    }
    Connections {
        target: cheatsheetLoader.item
        function onOpenChanged() { if (!cheatsheetLoader.item.open) csUnloadTimer.restart(); else csUnloadTimer.stop(); }
    }
    IpcHandler {
        target: "cheatsheet"
        function toggle(): void {
            if (cheatsheetLoader.item && cheatsheetLoader.item.open) cheatsheetLoader.item.open = false;
            else shellRoot._runCs(it => { it.open = true; });
        }
        function show(): void { shellRoot._runCs(it => { it.open = true; }); }
        function hide(): void { if (cheatsheetLoader.item) cheatsheetLoader.item.open = false; }
    }

    // Seletor visual para mover a janela ativa entre telas e workspaces (Super + Alt + X), sob demanda.
    property var _wmPending: null
    function _runWm(fn) {
        wmUnloadTimer.stop();
        if (workspaceMoveLoader.item) fn(workspaceMoveLoader.item);
        else { shellRoot._wmPending = fn; workspaceMoveLoader.active = true; }
    }
    Timer {
        id: wmUnloadTimer
        interval: 30000
        onTriggered: if (workspaceMoveLoader.item && !workspaceMoveLoader.item.open) { workspaceMoveLoader.active = false; gc(); }
    }
    LazyLoader {
        id: workspaceMoveLoader
        active: false
        source: Qt.resolvedUrl("WorkspaceMove.qml")
        onItemChanged: {
            if (!item) return;
            item.monOrder = Qt.binding(() => shellRoot.monOrder);
            item.perMonitor = Qt.binding(() => shellRoot.perMonitorWs);
            if (shellRoot._wmPending) {
                const fn = shellRoot._wmPending; shellRoot._wmPending = null; fn(item);
            }
        }
    }
    Connections {
        target: workspaceMoveLoader.item
        function onOpenChanged() { if (!workspaceMoveLoader.item.open) wmUnloadTimer.restart(); else wmUnloadTimer.stop(); }
    }
    IpcHandler {
        target: "workspacemove"
        function toggle(): void {
            if (workspaceMoveLoader.item && workspaceMoveLoader.item.open) workspaceMoveLoader.item.open = false;
            else shellRoot._runWm(it => { it.open = true; });
        }
        function open(): void { shellRoot._runWm(it => { it.open = true; }); }
        function hide(): void { if (workspaceMoveLoader.item) workspaceMoveLoader.item.open = false; }
    }

    Clipboard {}

    // Welcome: só carrega no boot se o marcador .welcome-done ainda não existir.
    property var _welPending: null
    function _runWelcome(fn) {
        welUnloadTimer.stop();
        if (welcomeLoader.item) {
            fn(welcomeLoader.item);
        } else {
            shellRoot._welPending = fn;
            welcomeLoader.active = true;
        }
    }
    FileView {
        id: welcomeDoneProbe
        path: Quickshell.env("HOME") + "/.config/quickshell/.welcome-done"
        printErrors: false
        onLoadFailed: {
            shellRoot._runWelcome(it => { it.open = true; });
        }
        onLoaded: {
            if (text().trim() === "") shellRoot._runWelcome(it => { it.open = true; });
        }
    }
    Timer {
        id: welUnloadTimer
        interval: 30000
        onTriggered: {
            if (welcomeLoader.item && !welcomeLoader.item.open) {
                welcomeLoader.active = false;
                gc();
            }
        }
    }
    LazyLoader {
        id: welcomeLoader
        active: false
        source: Qt.resolvedUrl("Welcome.qml")
        onItemChanged: {
            if (item && shellRoot._welPending) {
                const fn = shellRoot._welPending;
                shellRoot._welPending = null;
                fn(item);
            }
        }
    }
    Connections {
        target: welcomeLoader.item
        function onOpenChanged() { if (!welcomeLoader.item.open) welUnloadTimer.restart(); else welUnloadTimer.stop(); }
    }
    IpcHandler {
        target: "welcome"
        function open(): void { shellRoot._runWelcome(it => { it.open = true; }); }
        function hide(): void { if (welcomeLoader.item) welcomeLoader.item.open = false; }
        function toggle(): void {
            if (welcomeLoader.item && welcomeLoader.item.open) welcomeLoader.item.open = false;
            else shellRoot._runWelcome(it => { it.open = true; });
        }
        function page(p: int): void { shellRoot._runWelcome(it => { it.page = p; }); }
        function reset(): void { shellRoot._runWelcome(it => it.resetDone()); }
    }

    // Atualizações por origem (sob demanda).
    property var _updPending: null
    function _runUpd(fn) {
        updUnloadTimer.stop();
        if (updaterLoader.item) fn(updaterLoader.item);
        else { shellRoot._updPending = fn; updaterLoader.active = true; }
    }
    Timer {
        id: updUnloadTimer
        interval: 30000
        onTriggered: if (updaterLoader.item && !updaterLoader.item.open) { updaterLoader.active = false; gc(); }
    }
    LazyLoader {
        id: updaterLoader
        active: false
        source: Qt.resolvedUrl("Updater.qml")
        onItemChanged: {
            if (item && shellRoot._updPending) {
                const fn = shellRoot._updPending; shellRoot._updPending = null; fn(item);
            }
        }
    }
    Connections {
        target: updaterLoader.item
        function onOpenChanged() { if (!updaterLoader.item.open) updUnloadTimer.restart(); else updUnloadTimer.stop(); }
    }
    IpcHandler {
        target: "updater"
        function open(): void { shellRoot._runUpd(it => { it.open = true; }); }
        function hide(): void { if (updaterLoader.item) updaterLoader.item.open = false; }
        function toggle(): void {
            if (updaterLoader.item && updaterLoader.item.open) updaterLoader.item.open = false;
            else shellRoot._runUpd(it => { it.open = true; });
        }
    }

    // Monitor do sistema próprio (Super + Esc; Super + Shift + ' desce do topo).
    property var _tmPending: null
    function _runTm(fn) {
        tmUnloadTimer.stop();
        if (taskManagerLoader.item) {
            fn(taskManagerLoader.item);
        } else {
            shellRoot._tmPending = fn;
            taskManagerLoader.active = true;
        }
    }
    Timer {
        id: tmUnloadTimer
        interval: 45000
        onTriggered: {
            if (taskManagerLoader.item && !taskManagerLoader.item.anyOpen) {
                taskManagerLoader.active = false;
                gc();
            }
        }
    }
    LazyLoader {
        id: taskManagerLoader
        active: false
        source: Qt.resolvedUrl("TaskManager.qml")
        onItemChanged: {
            if (item && shellRoot._tmPending) {
                const fn = shellRoot._tmPending;
                shellRoot._tmPending = null;
                fn(item);
            }
        }
    }
    Connections {
        target: taskManagerLoader.item
        function onAnyOpenChanged() { if (!taskManagerLoader.item.anyOpen) tmUnloadTimer.restart(); else tmUnloadTimer.stop(); }
    }
    IpcHandler {
        target: "taskmanager"
        function app(): void { shellRoot._runTm(it => it.toggleApp()); }
        function window(): void { shellRoot._runTm(it => it.toggleApp()); }
        function toggle(): void { shellRoot._runTm(it => it.toggleApp()); }
        function drop(): void { shellRoot._runTm(it => it.toggleDrop()); }
        function hide(): void { if (taskManagerLoader.item) { taskManagerLoader.item.appOpen = false; taskManagerLoader.item.dropOpen = false; } }
        function tab(name: string): void { shellRoot._runTm(it => it.openTab(name)); }
    }

    // Modo das telas (Super + P), como o Win + P.
    DisplayMode {}

    // Bloco de Notas Rápido (sob demanda)
    property var _qnPending: null
    function _runQn(fn) {
        qnUnloadTimer.stop();
        if (quickNotesLoader.item) fn(quickNotesLoader.item);
        else { shellRoot._qnPending = fn; quickNotesLoader.active = true; }
    }
    Timer {
        id: qnUnloadTimer
        interval: 45000
        onTriggered: if (quickNotesLoader.item && !quickNotesLoader.item.open) { quickNotesLoader.active = false; gc(); }
    }
    LazyLoader {
        id: quickNotesLoader
        active: false
        source: Qt.resolvedUrl("QuickNotes.qml")
        onItemChanged: {
            if (item && shellRoot._qnPending) {
                const fn = shellRoot._qnPending; shellRoot._qnPending = null; fn(item);
            }
        }
    }
    Connections {
        target: quickNotesLoader.item
        function onOpenChanged() { if (!quickNotesLoader.item.open) qnUnloadTimer.restart(); else qnUnloadTimer.stop(); }
    }
    IpcHandler {
        target: "quicknotes"
        function toggle(): void {
            if (quickNotesLoader.item && quickNotesLoader.item.open) quickNotesLoader.item.open = false;
            else shellRoot._runQn(it => it.openPanel());
        }
        function open(): void { shellRoot._runQn(it => it.openPanel()); }
        function show(): void { shellRoot._runQn(it => it.openPanel()); }
        function hide(): void { if (quickNotesLoader.item) quickNotesLoader.item.open = false; }
    }

    StickyNote {}
    SessionDialog {}

    // Assistente de IA (Super + Ctrl + A, sob demanda)
    property var _aiPending: null
    function _runAi(fn) {
        aiUnloadTimer.stop();
        if (aiLoader.item) fn(aiLoader.item);
        else { shellRoot._aiPending = fn; aiLoader.active = true; }
    }
    Timer {
        id: aiUnloadTimer
        interval: 45000
        onTriggered: if (aiLoader.item && !aiLoader.item.open) { aiLoader.active = false; gc(); }
    }
    LazyLoader {
        id: aiLoader
        active: false
        source: Qt.resolvedUrl("AiSidebar.qml")
        onItemChanged: {
            if (item && shellRoot._aiPending) {
                const fn = shellRoot._aiPending; shellRoot._aiPending = null; fn(item);
            }
        }
    }
    Connections {
        target: aiLoader.item
        function onOpenChanged() { if (!aiLoader.item.open) aiUnloadTimer.restart(); else aiUnloadTimer.stop(); }
    }
    IpcHandler {
        target: "ai"
        function toggle(): void {
            if (aiLoader.item && aiLoader.item.open) aiLoader.item.open = false;
            else shellRoot._runAi(it => { it.open = true; });
        }
        function open(): void { shellRoot._runAi(it => { it.open = true; }); }
        function close(): void { if (aiLoader.item) aiLoader.item.open = false; }
    }
    NotifToasts { screen: shellRoot.primaryScreen }
    PolkitDialog {}
    EditMode {}
    PowerMenu { id: powerMenu }

    ControlCenter {
        id: controlCenter
        onSettingsRequested: shellRoot._runVc(it => { it.open = true; })
    }

    PanelWindow {
        id: hub
        visible: false
        focusable: true
        // Abre na tela com foco (várias telas).
        property var targetScreen: null
        screen: targetScreen || Theme.primaryScreen
        color: "transparent"

        // Colado logo abaixo da waybar, sem vão: o card tem o mesmo fundo da
        // barra (background alpha 0.85 + blur) e cantos invertidos em cima,
        // então parece que desce DE DENTRO da barra, como na Caelestia.
        anchors.top: true
        margins.top: sideMode ? Theme.frameThickness + Theme.gap : Theme.waybarHeight
        // Barra na lateral: o hub sai do lado dela, em vez de descer de cima
        // (onde não tem barra nenhuma).
        readonly property bool sideMode: ShellLayout.barEnabled && ShellLayout.barVertical
        readonly property bool sideLeft: ShellLayout.barPosition === "left"
        anchors.left: sideMode && sideLeft
        anchors.right: sideMode && !sideLeft
        margins.left: sideMode ? 52 + Theme.frameThickness + Theme.gap : 0
        margins.right: sideMode ? 52 + Theme.frameThickness + Theme.gap : 0

        implicitWidth: Theme.panelWidth + Theme.radius * 2
        implicitHeight: Theme.panelHeight

        WlrLayershell.namespace: "quickshell-hub"
        WlrLayershell.layer: WlrLayer.Overlay
        // Sem isso o Hyprland encolhe as janelas tiled pra abrir espaço — o
        // painel deve só SOBREPOR.
        exclusionMode: ExclusionMode.Ignore

        // `open` é o estado lógico; `visible` só desliga depois que a
        // animação de recolher termina.
        property bool open: false
        onOpenChanged: {
            if (open) {
                hub.targetScreen = Theme.focusedScreen();
                closeTimer.stop();
                hub.visible = true;
            } else {
                closeTimer.restart();
            }
        }
        Timer {
            id: closeTimer
            interval: 260
            onTriggered: hub.visible = false
        }

        // Barra em cima: o hub "cresce" do relógio, como na Caelestia. O
        // `slide` é uma janela de recorte que começa estreita e baixa no
        // centro da barra e abre até o tamanho cheio; o conteúdo fica parado
        // dentro dela (x compensado), então nada escorrega, só aparece.
        // Barra na lateral: continua deslizando do lado dela.
        Item {
            id: slide
            readonly property real closedW: 240
            width: hub.sideMode || hub.open ? parent.width : Math.min(closedW, parent.width)
            height: hub.sideMode || hub.open ? parent.height : 0
            y: 0
            x: hub.sideMode
                ? (hub.open ? 0 : (hub.sideLeft ? -parent.width : parent.width))
                : (parent.width - width) / 2
            clip: !hub.sideMode
            opacity: hub.open ? 1 : 0
            Behavior on height { NumberAnimation { duration: Theme.ms(300); easing.type: Easing.OutCubic } }
            Behavior on width { NumberAnimation { duration: Theme.ms(260); easing.type: Easing.OutQuart } }
            // Em cima o x só acompanha a largura (centraliza); animar o x também
            // atrasava a posição e a abertura saía torta para a direita.
            Behavior on x { enabled: hub.sideMode; NumberAnimation { duration: Theme.ms(260); easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: Theme.ms(hub.open ? 120 : 220) } }

            Item {
            id: slideContent
            x: hub.sideMode ? 0 : -slide.x
            width: hub.width
            height: hub.height

            // ---------- cantos invertidos (junção com a waybar) ----------
            Canvas {
                id: cornerLeft
                visible: !hub.sideMode
                x: 0
                width: Theme.radius
                height: Theme.radius
                onPaint: {
                    const ctx = getContext("2d");
                    const r = width;
                    ctx.reset();
                    ctx.fillStyle = ShellCustomization.getBgColor("hub");
                    ctx.beginPath();
                    ctx.moveTo(0, 0);
                    ctx.lineTo(r, 0);
                    ctx.lineTo(r, r);
                    ctx.arc(0, r, r, 0, -Math.PI / 2, true);
                    ctx.closePath();
                    ctx.fill();
                }
            }
            Canvas {
                id: cornerRight
                visible: !hub.sideMode
                x: parent.width - width
                width: Theme.radius
                height: Theme.radius
                onPaint: {
                    const ctx = getContext("2d");
                    const r = width;
                    ctx.reset();
                    ctx.fillStyle = ShellCustomization.getBgColor("hub");
                    ctx.beginPath();
                    ctx.moveTo(r, 0);
                    ctx.lineTo(0, 0);
                    ctx.lineTo(0, r);
                    ctx.arc(r, r, r, Math.PI, 3 * Math.PI / 2, false);
                    ctx.closePath();
                    ctx.fill();
                }
            }
            Connections {
                target: Theme
                function onBackgroundChanged() {
                    cornerLeft.requestPaint();
                    cornerRight.requestPaint();
                }
            }
            Connections {
                target: ShellCustomization
                function onUpdated() {
                    cornerLeft.requestPaint();
                    cornerRight.requestPaint();
                }
            }

            Rectangle {
                id: card
                x: Theme.radius
                width: Theme.panelWidth
                height: parent.height
                scale: ShellCustomization.getScale("hub")
                transformOrigin: Item.Top
                color: ShellCustomization.getBgColor("hub")
                border.width: hub.sideMode ? ShellCustomization.getBorderWidth("hub") : 0
                border.color: ShellCustomization.getBorderColor("hub")
                topLeftRadius: hub.sideMode ? Theme.radius : 0
                topRightRadius: hub.sideMode ? Theme.radius : 0
                bottomLeftRadius: Theme.radius
                bottomRightRadius: Theme.radius

                // Quando acoplado abaixo da barra superior, contorna apenas
                // laterais e base (sem linha atravessando a junção no topo).
                Rectangle {
                    visible: !hub.sideMode && ShellCustomization.getBorderWidth("hub") > 0
                    anchors.fill: parent
                    anchors.topMargin: -2
                    color: "transparent"
                    border.width: 1
                    border.color: Theme.withAlpha(Theme.outline, 0.32)
                    bottomLeftRadius: card.bottomLeftRadius
                    bottomRightRadius: card.bottomRightRadius
                }

                Rectangle {
                    visible: ShellCustomization.getStyle("hub") === "glow"
                    anchors.fill: parent
                    anchors.margins: -3
                    bottomLeftRadius: card.bottomLeftRadius + 3
                    bottomRightRadius: card.bottomRightRadius + 3
                    color: "transparent"
                    border.color: Theme.withAlpha(ShellCustomization.getAccent("hub"), 0.4)
                    border.width: 1
                    z: -1
                }

                property int currentTab: 0
                readonly property var tabs: [
                    { icon: Theme.icons.dashboard, label: Theme.t("hub.tab_dashboard", "Dashboard") },
                    { icon: Theme.icons.media, label: Theme.t("hub.tab_media", "Mídia") },
                    { icon: Theme.icons.performance, label: Theme.t("hub.tab_performance", "Performance") },
                    { icon: Theme.icons.record, label: Theme.t("hub.tab_recording", "Gravação") }
                ]

                ColumnLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.gap * 2
                    anchors.rightMargin: Theme.gap * 2
                    anchors.bottomMargin: Theme.gap * 2
                    anchors.topMargin: Theme.gap
                    spacing: Theme.gap + 4

                    // ---------- abas: ícone em cima, rótulo embaixo, indicador deslizante ----------
                    Item {
                        id: tabBar
                        Layout.fillWidth: true
                        Layout.preferredHeight: 54

                        Row {
                            id: tabRow
                            anchors.fill: parent
                            anchors.bottomMargin: 1

                            Repeater {
                                id: tabRepeater
                                model: card.tabs
                                delegate: Item {
                                    id: tabDelegate
                                    required property var modelData
                                    required property int index
                                    readonly property bool active: card.currentTab === index
                                    readonly property real labelWidth: tabLabel.implicitWidth

                                    width: tabRow.width / card.tabs.length
                                    height: tabRow.height

                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.margins: 2
                                        anchors.bottomMargin: 4
                                        radius: ShellCustomization.controlRadius
                                        color: tabArea.pressed ? Theme.withAlpha(Theme.primary, 0.2)
                                             : (tabArea.containsMouse
                                                ? Theme.withAlpha(tabDelegate.active ? Theme.primary : Theme.textColor, 0.12)
                                                : "transparent")
                                        border.width: tabArea.containsMouse ? 1 : 0
                                        border.color: Theme.withAlpha(Theme.primary, 0.3)
                                        scale: tabArea.pressed ? 0.96 : 1
                                        Behavior on color { ColorAnimation { duration: Theme.ms(110) } }
                                        Behavior on scale { NumberAnimation { duration: Theme.ms(85) } }
                                    }

                                    Column {
                                        anchors.centerIn: parent
                                        anchors.verticalCenterOffset: -2
                                        spacing: 1
                                        Text {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: tabDelegate.modelData.icon
                                            font.family: Theme.iconFontFamily
                                            font.pixelSize: 20
                                            color: tabDelegate.active ? Theme.primary : Theme.subtext
                                            Behavior on color { ColorAnimation { duration: Theme.ms(150) } }
                                        }
                                        Text {
                                            id: tabLabel
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: tabDelegate.modelData.label
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 12
                                            font.weight: tabDelegate.active ? Font.DemiBold : Font.Normal
                                            color: tabDelegate.active ? Theme.primary : Theme.subtext
                                            Behavior on color { ColorAnimation { duration: Theme.ms(150) } }
                                        }
                                    }

                                    MouseArea {
                                        id: tabArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: card.currentTab = tabDelegate.index
                                    }
                                }
                            }
                        }

                        Rectangle {
                            anchors.bottom: parent.bottom
                            width: parent.width
                            height: 1
                            color: Theme.withAlpha(Theme.outline, 0.35)
                        }

                        Rectangle {
                            id: indicator
                            readonly property real tabWidth: tabBar.width / card.tabs.length
                            readonly property Item activeTab: tabRepeater.itemAt(card.currentTab)
                            width: activeTab ? activeTab.labelWidth + 12 : 60
                            height: 3
                            radius: 1.5
                            anchors.bottom: parent.bottom
                            x: tabWidth * card.currentTab + (tabWidth - width) / 2
                            color: Theme.primary
                            Behavior on x { NumberAnimation { duration: Theme.ms(220); easing.type: Easing.OutCubic } }
                            Behavior on width { NumberAnimation { duration: Theme.ms(220); easing.type: Easing.OutCubic } }
                        }
                    }

                    // Abas lado a lado: trocar desliza, e dá para arrastar com o
                    // mouse (a aba acompanha o dedo; passou de ~18% da largura,
                    // troca). Nas pontas o arraste tem resistência.
                    Item {
                        id: tabStage
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        property real dragOff: 0
                        function place(i) { return (i - card.currentTab) * width + dragOff; }

                        DragHandler {
                            id: swipe
                            target: null
                            yAxis.enabled: false
                            dragThreshold: 18
                            onTranslationChanged: {
                                let d = translation.x;
                                const last = card.tabs.length - 1;
                                if ((card.currentTab === 0 && d > 0) || (card.currentTab === last && d < 0)) d *= 0.3;
                                tabStage.dragOff = d;
                            }
                            onActiveChanged: {
                                if (active) return;
                                const d = tabStage.dragOff, lim = tabStage.width * 0.18;
                                if (d < -lim && card.currentTab < card.tabs.length - 1) card.currentTab++;
                                else if (d > lim && card.currentTab > 0) card.currentTab--;
                                tabStage.dragOff = 0;
                            }
                        }

                        Dashboard {
                            hubShown: hub.visible
                            width: tabStage.width; height: tabStage.height
                            x: tabStage.place(0)
                            visible: Math.abs(x) < width
                            Behavior on x { enabled: !swipe.active; NumberAnimation { duration: Theme.ms(220); easing.type: Easing.OutCubic } }
                        }
                        Loader {
                            active: hub.visible || card.currentTab === 1
                            width: tabStage.width; height: tabStage.height
                            x: tabStage.place(1)
                            visible: Math.abs(x) < width
                            Behavior on x { enabled: !swipe.active; NumberAnimation { duration: Theme.ms(220); easing.type: Easing.OutCubic } }
                            sourceComponent: Component { Media { hubShown: hub.visible } }
                        }
                        Loader {
                            active: hub.visible || card.currentTab === 2
                            width: tabStage.width; height: tabStage.height
                            x: tabStage.place(2)
                            visible: Math.abs(x) < width
                            Behavior on x { enabled: !swipe.active; NumberAnimation { duration: Theme.ms(220); easing.type: Easing.OutCubic } }
                            sourceComponent: Component { Monitoring {} }
                        }
                        Loader {
                            active: hub.visible && (card.currentTab === 3 || Math.abs(x) < width)
                            width: tabStage.width; height: tabStage.height
                            x: tabStage.place(3)
                            visible: Math.abs(x) < width && hub.visible
                            Behavior on x { enabled: !swipe.active; NumberAnimation { duration: Theme.ms(220); easing.type: Easing.OutCubic } }
                            sourceComponent: Component { Recording {} }
                        }
                    }
                }
            }
            }
        }

        // IPC: `qs ipc call hub toggle|show|hide|tab N` — toggle é usado pelo
        // on-click do módulo clock na waybar (ver config.jsonc).
        IpcHandler {
            target: "hub"

            function toggle(): void { hub.open = !hub.open; }
            function show(): void { hub.open = true; }
            function hide(): void { hub.open = false; }
            function tab(index: string): void { card.currentTab = parseInt(index) || 0; }
        }

        IpcHandler {
            target: "notif"

            function toggleDnd(): void { NotifService.toggleDnd(); }
            function refresh(): void { NotifService.refresh(); }
            // Lido pelo rice-lock-info (linha de notificações do hyprlock, que
            // é a tela de bloqueio de reserva).
            function count(): string { return String(NotifService.unreadCount); }
            function clear(): void { NotifService.setCleared(NotifService.maxId); }
            function open(): void {
                if (ShellLayout.barVertical && vbarLoader.item) vbarLoader.item.openNotifs();
                else topbar.openNotifs();
            }
        }
    }
}
