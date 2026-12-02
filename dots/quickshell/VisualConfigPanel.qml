import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import Quickshell.Services.Pipewire
import "."

// Painel de Configurações Visuais do Rice (Rice Control Center):
// - 0. Fastfetch (Logos em ~/Imagens/FastFetch, dimensões, módulos, preview no terminal)
// - 1. Kitty Terminal (Opacidade, fonte, padding, blur, cursor, áudio)
// - 2. Mako Notificações (Posição 3x2, timeout, bordas, raio, teste)
// - 3. Tela & Monitores (Detecção eDP-1, 144Hz vs 60Hz, VRR FreeSync, slider de brilho)
// - 4. Áudio & Som (Saída padrão, microfone padrão, volume, teste de som estéreo E/D)
// - 5. Teclado & Mouse (ABNT2 vs US Intl, sensibilidade, aceleração Flat vs Adaptativa, NumLock)
// - 6. Energia & Bateria (Perfis Desempenho/Equilíbrio/Economia, saúde da bateria %, ciclos)
// - 7. Inicialização / Autostart (Gerenciador de apps no boot com toggles e adicionar apps)
// - 8. Cores & Wallust (Paleta completa de 16 cores com cópia HEX, regenerar cores, switcher)
// - 9. Efeitos & Janelas (Luz noturna, dim inativo, arredondamento, gaps, animações, SDDM/Limine)
// - 10. Sistema & Restauração (Snapshots Btrfs com 1 clique, reiniciar áudio, destravar pacman, Doctor)
PanelWindow {
    id: win

    property bool open: false
    visible: false
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    focusable: true

    WlrLayershell.namespace: "quickshell-visualconfig"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    // OnDemand (não Exclusive): com Exclusive a outra tela ficava sem clique
    // até fechar. Abre na tela com foco, escolhida no momento de abrir.
    property var targetScreen: null
    screen: targetScreen || Theme.primaryScreen
    readonly property bool _openForScreen: open
    on_OpenForScreenChanged: if (_openForScreen) targetScreen = Theme.focusedScreen()

    onOpenChanged: {
        if (open) {
            closeTimer.stop();
            visible = true;
            win.refreshAll();
        } else {
            closeTimer.restart();
        }
    }
    Timer { id: closeTimer; interval: 220; onTriggered: win.visible = false }
    Component.onCompleted: win.refreshAll()

    // ================= DADOS & ESTADO =================
    // Abre na primeira categoria da navegação (Cores & Wallust). Antes abria no
    // Fastfetch, que é a configuração mais nichada de todas.
    // Abre no Guia de Atalhos, o primeiro da categoria Ajuda.
    // (A aba 19 "Jeito de Usar" — estilo Windows — está guardada: fora do
    // menu até o modo ficar estável.)
    property int currentTab: 20
    property string highlightedOption: ""
    Timer { id: highlightClearTimer; interval: 6000; onTriggered: win.highlightedOption = "" }

    // Fastfetch
    property var ffConfig: ({})
    property var ffImages: []
    property string ffCurrentLogo: ""
    property int ffWidth: 32
    property int ffHeight: 14
    property var ffActiveModules: []

    // Kitty
    property real kittyOpacity: 0.85
    property real kittyFontSize: 11.0
    property int kittyPadding: 12
    property bool kittyBlur: false
    property string kittyCursor: "beam"
    property bool kittyBell: false

    // Mako
    property string makoAnchor: "top-right"
    property int makoTimeout: 5
    property var makoProblems: []
    property int makoRadius: 8
    property int makoBorder: 2

    // Tela & Monitores
    property string monitorName: ""
    property string monitorModel: ""
    property string monitorRes: ""
    property int monitorHz: 60
    property real monitorScale: 1.0
    property bool vrrEnabled: false
    property int screenBrightness: 40
    property var availableHzList: []

    // Lista completa de monitores (saída do `hyprctl monitors -j`) e qual deles
    // está sendo configurado. Antes o painel só enxergava o primeiro monitor:
    // quem usa duas telas não conseguia configurar a segunda.
    property var monitorsData: []
    property string selectedMonitor: ""
    property bool hasBacklight: false

    // ---------- helpers de monitor ----------
    function monitorObj() {
        for (let i = 0; i < monitorsData.length; i++) {
            if (monitorsData[i].name === selectedMonitor) return monitorsData[i];
        }
        return monitorsData.length > 0 ? monitorsData[0] : null;
    }

    function currentResolution() {
        const m = monitorObj();
        return m ? (m.width + "x" + m.height) : "";
    }
    function currentRefresh() {
        const m = monitorObj();
        return m ? (m.refreshRate || 0) : 0;
    }
    function currentScale() {
        const m = monitorObj();
        return m ? (m.scale || 1) : 1;
    }
    function currentTransform() {
        const m = monitorObj();
        return m ? (m.transform || 0) : 0;
    }

    // Modos vêm do Hyprland como "1920x1080@144.03Hz". Agrupa por resolução,
    // guardando a maior taxa de cada uma (é a que o clique na resolução aplica).
    function parsedModes(name) {
        let target = null;
        for (let i = 0; i < monitorsData.length; i++) {
            if (monitorsData[i].name === name) { target = monitorsData[i]; break; }
        }
        if (!target) target = monitorsData.length > 0 ? monitorsData[0] : null;
        if (!target) return [];
        const modes = target.availableModes || [];
        const out = [];
        for (let i = 0; i < modes.length; i++) {
            const m = ("" + modes[i]).match(/^(\d+)x(\d+)@([0-9.]+)Hz$/);
            if (!m) continue;
            out.push({ res: m[1] + "x" + m[2], pixels: parseInt(m[1]) * parseInt(m[2]), hz: parseFloat(m[3]), raw: m[3] });
        }
        // Alguns drivers não listam o modo ativo; garante que ele esteja lá.
        if (target.width && target.height && target.refreshRate) {
            const activeRes = target.width + "x" + target.height;
            let found = false;
            for (let i = 0; i < out.length; i++) {
                if (out[i].res === activeRes && Math.abs(out[i].hz - target.refreshRate) < 1) { found = true; break; }
            }
            if (!found)
                out.push({ res: activeRes, pixels: target.width * target.height, hz: target.refreshRate, raw: (Math.round(target.refreshRate * 100) / 100).toFixed(2) });
        }
        return out;
    }

    function resolutionsFor(name) {
        const modes = parsedModes(name);
        const byRes = {};
        for (let i = 0; i < modes.length; i++) {
            const e = modes[i];
            if (!byRes[e.res] || byRes[e.res].hz < e.hz) byRes[e.res] = e;
        }
        const list = Object.keys(byRes).map(r => byRes[r]);
        list.sort((a, b) => b.pixels - a.pixels || b.hz - a.hz);
        const native = list.length > 0 ? list[0].res : "";
        return list.map(e => ({
            res: e.res,
            maxHz: Math.round(e.hz),
            maxHzRaw: e.raw,
            isNative: e.res === native
        }));
    }

    function ratesFor(name, res) {
        const modes = parsedModes(name);
        const seen = {};
        const list = [];
        for (let i = 0; i < modes.length; i++) {
            if (modes[i].res !== res) continue;
            const key = Math.round(modes[i].hz);
            if (seen[key]) continue;
            seen[key] = true;
            list.push(modes[i]);
        }
        list.sort((a, b) => b.hz - a.hz);
        const maxHz = list.length > 0 ? Math.round(list[0].hz) : 0;
        return list.map(e => ({
            hz: e.hz,
            raw: e.raw,
            label: Math.round(e.hz) === maxHz
                ? Theme.t("monitor.hz_max", "Mais fluido")
                : (Math.round(e.hz) <= 60 ? Theme.t("monitor.hz_saver", "Economiza bateria") : Theme.t("monitor.hz_mid", "Intermediário"))
        }));
    }

    // ---------- aplicar (com reversão automática) ----------
    // Trocar resolução, taxa ou rotação pode resultar em tela ilegível (ou preta)
    // num monitor que não aguenta o modo. Seguindo o que o Windows faz, a nova
    // configuração é aplicada e precisa ser confirmada em 15s — senão volta
    // sozinha para a anterior.
    property string revertMonitor: ""
    property string revertMode: ""
    property real revertScale: 1
    property int revertTransform: 0
    property int revertSeconds: 0

    function snapshotForRevert() {
        const m = monitorObj();
        if (!m) return;
        win.revertMonitor = m.name;
        win.revertMode = m.width + "x" + m.height + "@" + (Math.round((m.refreshRate || 60) * 100) / 100).toFixed(2);
        win.revertScale = m.scale || 1;
        win.revertTransform = m.transform || 0;
    }

    function startRevertCountdown() {
        win.revertSeconds = 15;
        revertTimer.restart();
    }

    function applyMonitorMode(res, rateRaw) {
        const m = monitorObj();
        if (!m || !res) return;
        snapshotForRevert();
        Quickshell.execDetached(["rice-hypr-prefs", "monitor", m.name, res + "@" + rateRaw,
                                 String(m.scale || 1), String(m.transform || 0)]);
        monitorReloadTimer.restart();
        startRevertCountdown();
    }

    function applyMonitorScale(val) {
        const m = monitorObj();
        if (!m) return;
        snapshotForRevert();
        const mode = m.width + "x" + m.height + "@" + (Math.round((m.refreshRate || 60) * 100) / 100).toFixed(2);
        Quickshell.execDetached(["rice-hypr-prefs", "monitor", m.name, mode, String(val), String(m.transform || 0)]);
        // A escala global antiga continua sendo gravada pra compatibilidade.
        Quickshell.execDetached(["rice-hypr-prefs", "set", "monitor_scale", String(val)]);
        monitorReloadTimer.restart();
        startRevertCountdown();
    }

    function applyMonitorTransform(val) {
        const m = monitorObj();
        if (!m) return;
        snapshotForRevert();
        const mode = m.width + "x" + m.height + "@" + (Math.round((m.refreshRate || 60) * 100) / 100).toFixed(2);
        Quickshell.execDetached(["rice-hypr-prefs", "monitor", m.name, mode, String(m.scale || 1), String(val)]);
        monitorReloadTimer.restart();
        startRevertCountdown();
    }

    function keepMonitorConfig() {
        revertTimer.stop();
        win.revertSeconds = 0;
        win.showToast(Theme.t("monitor.kept", "Configuração de tela mantida"));
    }

    function revertMonitorConfig() {
        revertTimer.stop();
        win.revertSeconds = 0;
        if (win.revertMonitor === "") return;
        Quickshell.execDetached(["rice-hypr-prefs", "monitor", win.revertMonitor, win.revertMode,
                                 String(win.revertScale), String(win.revertTransform)]);
        monitorReloadTimer.restart();
        win.showToast(Theme.t("monitor.reverted", "Configuração anterior restaurada"));
    }

    Timer {
        id: revertTimer
        interval: 1000
        repeat: true
        onTriggered: {
            win.revertSeconds--;
            if (win.revertSeconds <= 0) win.revertMonitorConfig();
        }
    }

    Timer {
        id: monitorReloadTimer
        interval: 700
        onTriggered: { loadMonitorsProc.running = true; monOrderPanelProc.running = true; }
    }

    // Áudio
    // Volume da saída direto do PipeWire: acompanha a barra, o OSD e o mixer
    // na hora. Enquanto arrasta, vale o valor local (o PipeWire devolve o antigo).
    readonly property PwNode pwSink: Pipewire.defaultAudioSink
    PwObjectTracker { objects: [win.pwSink] }
    property real sinkLocal: -1
    Timer { id: sinkSettle; interval: 800; onTriggered: win.sinkLocal = -1 }
    readonly property real sinkShown: sinkLocal >= 0 ? sinkLocal
        : (pwSink && pwSink.audio ? Math.round(pwSink.audio.volume * 100) : (audioData.sink_volume || 0))
    property var audioData: ({ sinks: [], sources: [], sink_volume: 100, source_volume: 80, sink_muted: false, source_muted: false })

    // Teclado & Mouse
    property string kbLayout: "br"
    property string kbVariant: ""
    property int repeatDelay: 600
    property int repeatRate: 25
    property bool hasTouchpad: false
    property bool touchpadTap: true
    property bool touchpadNatural: false
    property bool touchpadDwt: false
    property real mouseSensitivity: 0.0
    property string mouseAccel: "flat"
    property bool numlock: true
    property string discordClient: "discord"
    property bool discordRunning: false
    property string discordMuteBind: "CTRL + SHIFT + M"
    property string discordDeafenBind: "Num_Lock"

    // Energia & Bateria
    // Tempos de ociosidade (minutos; 0 = nunca), lidos e gravados pelo rice-idle.
    property var idleValues: ({ dim: 0, screen_off: 0, lock: 0, suspend: 0 })
    property var powerData: ({ has_battery: false, percent: 100, status: "AC Conectado", health: 100, cycles: 0, profile: "performance" })

    // Autostart
    property var autostartEntries: []
    property var availableApps: []
    // A lista de "adicionar à inicialização" despejava os 160+ aplicativos
    // instalados de uma vez, deixando a página quilométrica. Agora ela é
    // filtrada por busca e limitada ao que cabe na tela.
    property string bootAppQuery: ""

    // ---------- Atalhos de aplicativos (aba Guia de Atalhos) ----------
    property var appBinds: []
    property string bindAppQuery: ""
    property string bindAppCommand: ""
    property string bindAppName: ""
    property string bindCombo: ""
    property string bindConflict: ""
    property bool bindCapturing: false
    property bool bindsSubPage: false
    // Qual programa está esperando uma tecla. Com isso a gravação já salva
    // sozinha ao capturar, em vez de exigir um terceiro clique.
    property string bindRecordingFor: ""
    property string bindRecordingName: ""
    // Atalhos que o rice define e que podem ser trocados (rice-app-binds system-list).
    property var systemBinds: []
    property string sysRecordingFor: ""

    // O guia mostra "Super + Q"; o script devolve "SUPER + Q". A comparação é
    // pelo texto normalizado, senão nada casaria.
    function normCombo(text) {
        return String(text).split("+").map(p => p.trim().toUpperCase()).filter(p => p !== "").join(" + ");
    }

    function systemBindInfo(key) {
        const want = win.normCombo(key);
        const list = win.systemBinds || [];
        for (let i = 0; i < list.length; i++) {
            if (win.normCombo(list[i].combo) === want) return list[i];
        }
        return null;
    }

    function startSysBindCapture(oldCombo, label) {
        win.sysRecordingFor = oldCombo;
        win.bindRecordingFor = "";
        win.bindRecordingName = label;
        win.bindConflict = "";
        win.bindCapturing = true;
        recordAppBindProc.running = true;
    }
    // Catálogo dos atalhos que o rice define. Fica aqui (e não dentro da aba)
    // porque a lista é distribuída em colunas por bindColumns.
    readonly property var bindCatalog: [
        {
            cat: Theme.t("binds.cat_windows", "Janelas & Navegação"),
            binds: [
                { key: "Super + Q", action: Theme.t("binds.act_kitty", "Abrir Terminal Kitty") },
                { key: "Super + C", action: Theme.t("binds.act_close", "Fechar Janela Ativa") },
                { key: "Alt + F4", action: Theme.t("binds.act_close_alt", "Fechar Janela Ativa (Padrão Windows)") },
                { key: "Super + F", action: Theme.t("binds.act_fullscreen", "Alternar Tela Cheia (Fullscreen)") },
                { key: "Super + Shift + V", action: Theme.t("binds.act_floating", "Alternar Janela Flutuante") },
                { key: "Super + Shift + P", action: Theme.t("binds.act_pseudo", "Alternar Modo Pseudo-Tiling") },
                { key: "Super + P", action: Theme.t("binds.act_display_mode", "Como usar as telas (só 1ª tela, duplicar, estender)") },
                { key: "Super + X", action: Theme.t("binds.act_next_screen", "Levar o mouse para a outra tela") },
                { key: "Super + J", action: Theme.t("binds.act_split", "Alternar Divisão Horizontal / Vertical") },
                { key: "Super + Setas", action: Theme.t("binds.act_focus", "Mudar Foco entre Janelas") },
                { key: "Super + 1..9", action: Theme.t("binds.act_workspace", "Mudar para Área de Trabalho (Workspace)") },
                { key: "Super + Shift + 1..9", action: Theme.t("binds.act_movetoworkspace", "Mover Janela para Área de Trabalho") },
                { key: "Super + Alt + 1..0", action: Theme.t("binds.act_movews_monitor", "Mover Janela Ativa para Outra Tela (1–10)") },
                { key: "Super + Alt + X", action: Theme.t("binds.act_movews_picker", "Escolher Tela e Workspace para a Janela Ativa") },
                { key: "Super + A", action: Theme.t("binds.act_scratchpad", "Abrir Área Especial (Scratchpad)") },
                { key: "Super + D", action: Theme.t("binds.act_desktop", "Área de Trabalho Vazia mais Próxima (Show Desktop)") }
            ]
        },
        {
            cat: Theme.t("binds.cat_rice", "Aplicativos & Ferramentas do Rice"),
            binds: [
                { key: "Ctrl + Alt + Del", action: Theme.t("binds.act_powermenu", "Menu de Energia / Desligar / Suspender") },
                { key: "Super / Super + R", action: Theme.t("binds.act_launcher", "Menu de Aplicativos (Launcher Quickshell)") },
                { key: "Super + E", action: Theme.t("binds.act_dolphin", "Gerenciador de Pastas (Dolphin)") },
                { key: "Super + I", action: Theme.t("binds.act_ricepanel", "Painel de Controle Rice (Esta Central Gráfica)") },
                { key: "Super + S", action: Theme.t("binds.act_wallpaper", "Trocar Papel de Parede (Waywallen Switcher)") },
                { key: "Super + V", action: Theme.t("binds.act_clipboard", "Histórico da Área de Transferência") },
                { key: "Super + Ctrl + V", action: Theme.t("binds.act_clipboard_fav", "Favoritos da Área de Transferência") },
                { key: "Super + B", action: Theme.t("binds.act_blur", "Alternar Desfoque de Janelas (Blur On/Off)") },
                { key: "Super + W", action: Theme.t("binds.act_widgets", "Editar Widgets da Área de Trabalho") },
                { key: "Super + G", action: Theme.t("binds.act_quicknotes", "Bloco de Notas Rápido (QuickNotes)") },
                { key: "Super + N", action: Theme.t("binds.act_notifcenter", "Abrir Central de Notificações") },
                { key: "Super + Shift + N", action: Theme.t("binds.act_dnd", "Alternar Não Perturbe (DND)") },
                { key: "Super + L", action: Theme.t("binds.act_lock", "Bloquear Tela (Hyprlock)") },
                { key: "Alt + Tab", action: Theme.t("binds.act_alttab", "Alternador de Janelas com Miniaturas") },
                { key: "Super + Tab", action: Theme.t("binds.act_overview", "Visão Geral das Áreas de Trabalho (Carrossel)") },
                { key: "Super + Esc", action: Theme.t("binds.act_taskmgr", "Gerenciador de Tarefas (também Ctrl + Shift + Esc)") },
                { key: "Super + Shift + '", action: Theme.t("binds.act_taskmgr_drop", "Gerenciador de Tarefas descendo do topo (de novo fecha)") }
            ]
        },
        {
            cat: Theme.t("binds.cat_capture", "Captura & Gravação de Tela"),
            binds: [
                { key: "Print / Super+Shift+S", action: Theme.t("binds.act_screenshot_region", "Captura de Região (Esc cancela)") },
                { key: "Super + Alt + S", action: Theme.t("binds.act_screenshot_swappy", "Captura com Editor de Anotações (Swappy)") },
                { key: "Shift + Print", action: Theme.t("binds.act_screenshot_full", "Captura da Tela Inteira") },
                { key: "Ctrl + Print", action: Theme.t("binds.act_screenshot_window", "Captura da Janela Ativa") },
                { key: "Super + Shift + R", action: Theme.t("binds.act_record_full", "Gravar Vídeo da Tela Inteira") },
                { key: "Super + Shift + T", action: Theme.t("binds.act_ocr", "Reconhecer e Copiar Texto da Tela (OCR)") }
            ]
        },
        {
            cat: Theme.t("binds.cat_media", "Áudio & Multimídia"),
            binds: [
                { key: "Volume + / -", action: Theme.t("binds.act_vol", "Aumentar / Diminuir Volume") },
                { key: "Mute", action: Theme.t("binds.act_mute", "Silenciar / Reativar Som") },
                { key: "NumLock", action: Theme.t("binds.act_mic_mute", "Silenciar Microfone Instantaneamente") },
                { key: "Brilho + / -", action: Theme.t("binds.act_bright", "Aumentar / Diminuir Brilho do Monitor") },
                { key: "Play / Pause", action: Theme.t("binds.act_playpause", "Reproduzir / Pausar Música") }
            ]
        }
    ]

    // Todos os atalhos em três colunas: cada categoria inteira vai para a
    // coluna mais curta no momento, o que equilibra sem quebrar grupo no meio.
    // Os atalhos criados pela pessoa entram como uma categoria a mais.
    readonly property var bindColumns: {
        const q = win.bindsFilter;
        const matches = b => !q || b.key.toLowerCase().includes(q) || b.action.toLowerCase().includes(q);

        const groups = [];
        for (let i = 0; i < win.bindCatalog.length; i++) {
            const c = win.bindCatalog[i];
            const items = c.binds.filter(matches);
            if (items.length > 0) groups.push({ cat: c.cat, binds: items });
        }

        const mine = (win.appBinds || [])
            .map(b => ({ key: b.combo, action: b.name || b.cmd || "", user: true }))
            .filter(matches);
        if (mine.length > 0)
            groups.push({ cat: Theme.t("binds.cat_mine", "Seus atalhos"), binds: mine });

        const cols = [[], [], []];
        const sizes = [0, 0, 0];
        for (let i = 0; i < groups.length; i++) {
            let m = 0;
            for (let k = 1; k < 3; k++) if (sizes[k] < sizes[m]) m = k;
            cols[m].push(groups[i]);
            sizes[m] += groups[i].binds.length + 1;
        }
        return cols;
    }

    readonly property var bindAppsFiltered: {
        const q = win.bindAppQuery.trim().toLowerCase();
        const all = win.availableApps || [];
        if (q === "") return [];
        const out = [];
        for (let i = 0; i < all.length; i++) {
            const a = all[i];
            if (((a.name || "") + " " + (a.exec || "")).toLowerCase().indexOf(q) !== -1) out.push(a);
            if (out.length >= 12) break;
        }
        return out;
    }
    readonly property var bootAppsFiltered: {
        const q = win.bootAppQuery.trim().toLowerCase();
        const all = win.availableApps || [];
        if (q === "") return all.slice(0, 18);
        const out = [];
        for (let i = 0; i < all.length; i++) {
            const a = all[i];
            const hay = ((a.name || "") + " " + (a.exec || "")).toLowerCase();
            if (hay.indexOf(q) !== -1) out.push(a);
            if (out.length >= 40) break;
        }
        return out;
    }

    // Cores & Wallust
    property var wallustColors: ({})

    // Efeitos / Hyprland
    property bool nightlightActive: false
    property int nightlightTemp: 4500
    property string nightlightSchedule: "off"
    property string nightlightStart: "19:00"
    property string nightlightEnd: "07:00"
    property string nightlightSunrise: ""
    property string nightlightSunset: ""
    property bool dimInactive: false
    property real dimStrength: 0.2
    property string blurQuality: "padrao"
    property bool blurAdvanced: false
    // Wallust avançado (rice-wallust-config): escolhas do usuário e o padrão do rice.
    property bool wallustAdvanced: false
    property var wallustPrefs: ({})
    property var wallustDefaults: ({})
    function wallustValue(key, fallback) {
        if (win.wallustPrefs[key] !== undefined) return win.wallustPrefs[key];
        if (win.wallustDefaults[key] !== undefined) return win.wallustDefaults[key];
        return fallback;
    }
    // Arrastar um slider manda vários valores; grava só o último.
    property var wallustPending: ({})
    function setWallust(key, value) {
        const p = Object.assign({}, win.wallustPrefs);
        p[key] = value;
        win.wallustPrefs = p;
        const q = Object.assign({}, win.wallustPending);
        q[key] = value;
        win.wallustPending = q;
        wallustSaveTimer.restart();
    }
    property int blurSize: 3
    property int blurPasses: 1
    property real blurVibrancy: 0.20
    property bool blurXray: false
    property bool blurIgnoreOpacity: true
    property bool animAdvanced: false
    property int rounding: 8
    property int gapsIn: 6
    property int gapsOut: 9
    property string animPreset: "smooth"
    property string wallTransition: "wipe"
    property int wallTransitionMs: 900
    property var previewStatus: ({})

    // Snapshots Btrfs
    property var snapshotsData: ({ snapshots: [] })

    // Bluetooth
    property var btData: ({ powered: true, discovering: false, devices: [] })

    // Rede & Wi-Fi
    property var netData: ({ wifi_enabled: true, connected_ssid: "", signal: 0, security: "", ip: "", gateway: "", is_5g: false })
    property var netScanData: []
    property var pingMs: null
    property string netPassInput: ""
    property string netSelectedSsid: ""

    // Aplicativos Padrão
    property var defaultAppsData: ({ browser: {}, filemanager: {}, editor: {}, video: {}, image: {}, audio: {} })
    property string pickingDefaultCategory: ""
    property string defaultAppSearchQuery: ""

    // Jogos & GPU
    property var gamingData: ({ gpu: { name: "", temp: 0, vram_used: 0, vram_total: 4096, util: 0, available: false }, gamemode_active: false })

    // Armazenamento
    property var storageData: ({ root_total: "", root_used: "", root_avail: "", root_pct: 0, pacman_cache: "", thumbnails: "", trash: "", user_cache: "" })

    // Guia de Atalhos
    property string bindsFilter: ""

    // Central de Softwares & Atualizações
    property var softwareUpdatesData: ({ count: 0, sys_count: 0, repo_count: 0, aur_count: 0, flatpak_count: 0, packages: [], rice_updates: 0, store: "", checked_at: "" })

    // Atualizador do rice (dotfiles do hollow-wired), consultado direto no
    // rice-update pra ter versão instalada, data e a lista de novidades.
    property var riceInfo: ({ status: "", count: 0, commits: [] })
    readonly property bool riceHasUpdate: (riceInfo.count || 0) > 0
    readonly property bool riceCheckFailed: riceInfo.status === "fetch_failed" || riceInfo.status === "error"
    property string softwareCatFilter: "all"
    property string softwareSearchQuery: ""

    // Toast de notificação interna
    property string toastMsg: ""
    Timer {
        id: toastTimer
        interval: 2200
        onTriggered: win.toastMsg = ""
    }
    function showToast(msg) {
        win.toastMsg = msg;
        toastTimer.restart();
    }
    function appIconSource(iconName) {
        if (!iconName || iconName === "") {
            return Quickshell.iconPath("application-x-executable");
        }
        if (iconName.startsWith("/") || iconName.startsWith("file://")) {
            return iconName.startsWith("file://") ? iconName : "file://" + iconName;
        }
        return Quickshell.iconPath(iconName, "application-x-executable");
    }

    // Processos de Leitura
    // Quantas previews em alta resolução já existem. Alimenta os rótulos dos
    // botões de gerar/fotografar.
    // Origem dos quadros: todos os itens do Waywallen ou uma pasta escolhida
    // (~/.config/hollow-wired/wallpaper-frames.json, via rice-wallpaper-previews).
    property string framesSource: "waywallen"
    property string framesDir: ""
    readonly property var framesArgs: framesSource === "custom" && framesDir !== "" ? [framesDir] : []
    onFramesArgsChanged: previewStatusProc.running = true
    Process {
        id: framesPrefsProc
        command: ["rice-wallpaper-previews", "prefs-get"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    win.framesSource = d.source === "custom" ? "custom" : "waywallen";
                    win.framesDir = d.dir || "";
                } catch (e) {}
            }
        }
    }
    Process {
        id: framesPickProc
        command: ["rice-wallpaper-optimize", "pick-folder"]
        stdout: StdioCollector {
            onStreamFinished: {
                const d = text.trim();
                if (d === "") return;
                win.framesDir = d;
                win.framesSource = "custom";
                Quickshell.execDetached(["rice-wallpaper-previews", "prefs-set", "custom", d]);
            }
        }
    }
    Process {
        id: previewStatusProc
        command: ["rice-wallpaper-previews", "status"].concat(win.framesArgs)
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                try { win.previewStatus = JSON.parse(text); } catch (e) {}
            }
        }
    }

    Process {
        id: loadFFProc
        command: ["rice-fastfetch-apply", "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text);
                    win.ffConfig = data;
                    win.ffCurrentLogo = data.source || "";
                    win.ffWidth = data.width || 32;
                    win.ffHeight = data.height || 14;
                    win.ffActiveModules = data.modules || [];
                } catch (e) {}
            }
        }
    }

    Process {
        id: listImagesProc
        command: ["rice-fastfetch-apply", "list-images"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    win.ffImages = JSON.parse(text) || [];
                } catch (e) {
                    win.ffImages = [];
                }
            }
        }
    }

    Process {
        id: loadKittyProc
        command: ["rice-kitty-apply", "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    win.kittyOpacity = d.opacity !== undefined ? d.opacity : 0.85;
                    win.kittyFontSize = d.font_size !== undefined ? d.font_size : 11.0;
                    win.kittyPadding = d.padding !== undefined ? d.padding : 12;
                    win.kittyBlur = !!d.blur;
                    win.kittyCursor = d.cursor || "beam";
                    win.kittyBell = !!d.bell;
                } catch (e) {}
            }
        }
    }

    Process {
        id: loadSysBindsProc
        command: ["rice-app-binds", "system-list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { win.systemBinds = (JSON.parse(text).binds) || []; } catch (e) {}
            }
        }
    }

    Process {
        id: saveSysBindProc
        command: ["rice-app-binds", "system-list"]
        onExited: (code, status) => loadSysBindsProc.running = true
    }

    Process {
        id: loadAppBindsProc
        command: ["rice-app-binds", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { win.appBinds = (JSON.parse(text).binds) || []; } catch (e) {}
            }
        }
    }

    Process {
        id: saveAppBindProc
        command: ["rice-app-binds", "list"]
        onExited: (code, status) => loadAppBindsProc.running = true
    }

    Process {
        // O gravador lê o /dev/input e devolve a combinação já no formato do
        // Hyprland, avisando quando ela colide com um atalho existente.
        id: recordAppBindProc
        command: ["rice-app-binds", "record", "--timeout", "12"]
        stdout: StdioCollector {
            onStreamFinished: {
                win.bindCapturing = false;
                try {
                    const d = JSON.parse(text);
                    if (d.status === "ok") {
                        win.bindCombo = d.key || "";
                        win.bindConflict = d.conflict || "";
                        if (win.sysRecordingFor !== "" && win.bindCombo !== "") {
                            saveSysBindProc.command = ["rice-app-binds", "override",
                                                       win.sysRecordingFor, win.bindCombo];
                            saveSysBindProc.running = true;
                            win.showToast(win.bindRecordingName + ": " + win.bindCombo);
                            win.sysRecordingFor = "";
                        } else if (win.bindRecordingFor !== "" && win.bindCombo !== "") {
                            saveAppBindProc.command = ["rice-app-binds", "add", win.bindCombo,
                                                       win.bindRecordingFor, "--name", win.bindRecordingName];
                            saveAppBindProc.running = true;
                            win.showToast(win.bindRecordingName + ": " + win.bindCombo);
                            win.bindRecordingFor = "";
                        }
                    } else if (d.status === "timeout") {
                        win.bindRecordingFor = "";
                        win.sysRecordingFor = "";
                        win.showToast(Theme.t("toast.bind_timeout", "Nenhuma tecla detectada"));
                    } else if (d.status === "cancelled") {
                        win.bindRecordingFor = "";
                        win.sysRecordingFor = "";
                        win.showToast(Theme.t("toast.bind_cancelled", "Gravação cancelada"));
                    } else {
                        win.showToast(Theme.t("toast.bind_error", "Não consegui ler o teclado"));
                    }
                } catch (e) { win.bindCapturing = false; }
            }
        }
    }

    Process {
        id: makoResetProc
        command: ["rice-mako-apply", "reset"]
        onExited: (code, status) => loadMakoProc.running = true
    }

    Process {
        // Conserto guiado das notificações. Rodar `execDetached` e recarregar na
        // mesma hora criava uma corrida: o painel relia o arquivo antes do
        // script terminar de escrever, e a tela continuava mostrando o valor
        // velho — foi o que fez o ajuste parecer que "nunca salva".
        id: makoFixProc
        command: ["rice-mako-apply", "doctor", "--fix"]
        onExited: (code, status) => loadMakoProc.running = true
    }

    Process {
        id: loadMakoProc
        command: ["rice-mako-apply", "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    win.makoAnchor = d.anchor || "top-right";
                    // Nada de `|| 5` aqui: timeout 0 é justamente o valor que
                    // prende a notificação na tela, e mascará-lo como 5 fazia
                    // o painel mentir e o ajuste parecer "não salvar".
                    win.makoTimeout = (d.timeout !== undefined && d.timeout !== null) ? d.timeout : 5;
                    win.makoRadius = (d.radius !== undefined) ? d.radius : 14;
                    win.makoBorder = d.border_size !== undefined ? d.border_size : 1;
                    win.makoProblems = d.problems || [];
                } catch (e) {}
            }
        }
    }

    Process {
        id: loadNightlightProc
        command: ["rice-nightlight", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    win.nightlightActive = !!d.active;
                    win.nightlightTemp = d.temp || 4500;
                    if (d.schedule !== undefined) win.nightlightSchedule = d.schedule;
                    if (d.start !== undefined) win.nightlightStart = d.start;
                    if (d.end !== undefined) win.nightlightEnd = d.end;
                    win.nightlightSunrise = d.sunrise || "";
                    win.nightlightSunset = d.sunset || "";
                } catch (e) {}
            }
        }
    }

    // ---- vídeos 4K/6K → 1080p (rice-wallpaper-optimize videos-*) ----
    // Fonte: "workshop" (pasta do Wallpaper Engine) ou "custom" (vidDir,
    // escolhida pelo usuário). Guardado em ~/.config/hollow-wired/wallpaper-optimize.json.
    property string vidSource: "workshop"
    property string vidDir: ""
    property var vidScan: null          // { dir, exists, videos: [...], restorable }
    property string vidState: ""        // "" | scanning | converting | restoring
    property string vidMsg: ""
    readonly property string vidTarget: vidSource === "custom" ? vidDir : "workshop"
    function vidRescan() {
        if (win.vidTarget === "" || vidScanProc.running) return;
        win.vidState = "scanning";
        vidScanProc.command = ["rice-wallpaper-optimize", "videos-scan", win.vidTarget];
        vidScanProc.running = true;
    }
    function vidSavePrefs() {
        Quickshell.execDetached(["rice-wallpaper-optimize", "prefs-set", win.vidSource, win.vidDir]);
    }
    Process {
        id: vidPrefsProc
        command: ["rice-wallpaper-optimize", "prefs-get"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    win.vidSource = d.source === "custom" ? "custom" : "workshop";
                    win.vidDir = d.dir || "";
                } catch (e) {}
                win.vidRescan();
            }
        }
    }
    Process {
        id: vidScanProc
        stdout: StdioCollector {
            onStreamFinished: {
                try { win.vidScan = JSON.parse(text); } catch (e) { win.vidScan = null; }
                if (win.vidState === "scanning") win.vidState = "";
            }
        }
    }
    Process {
        id: vidPickProc
        command: ["rice-wallpaper-optimize", "pick-folder"]
        stdout: StdioCollector {
            onStreamFinished: {
                const d = text.trim();
                if (d === "") return;
                win.vidDir = d;
                win.vidSource = "custom";
                win.vidSavePrefs();
                win.vidMsg = "";
                win.vidRescan();
            }
        }
    }
    Process {
        id: vidOptProc
        stdout: SplitParser {
            onRead: line => {
                let e;
                try { e = JSON.parse(line); } catch (err) { return; }
                if (e.event === "start")
                    win.vidMsg = Theme.t("vid.converting", "Convertendo %1 de %2: ").replace("%1", e.i).replace("%2", e.n) + e.name;
                else if (e.event === "end")
                    win.vidMsg = e.n === 0 ? Theme.t("vid.nothing", "Nada para converter.")
                        : Theme.t("vid.done", "Pronto: %1 de %2 convertidos (%3 MB → %4 MB).")
                            .replace("%1", e.done).replace("%2", e.n).replace("%3", e.before_mb).replace("%4", e.after_mb);
                else if (e.event === "error")
                    win.vidMsg = Theme.t("vid.error", "Falhou: ") + e.name;
            }
        }
        onExited: { win.vidState = ""; win.vidRescan(); }
    }
    Process {
        id: vidRestoreProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    win.vidMsg = Theme.t("vid.restored", "%1 vídeos voltaram ao original.").replace("%1", d.restored);
                } catch (e) {}
            }
        }
        onExited: { win.vidState = ""; win.vidRescan(); }
    }

    // ---- cena → vídeo (rice-scene-to-video) ----
    // O script roda solto e para o Quickshell durante a gravação (o painel some
    // junto); o estado fica num arquivo que este FileView relê ao voltar.
    property var s2v: ({ state: "idle" })
    // Pasta de destino: { dir, in_library, custom } (rice-scene-to-video where).
    property var s2vWhere: ({ dir: "", in_library: true, custom: false })
    Process {
        id: s2vWhereProc
        command: ["rice-scene-to-video", "where"]
        stdout: StdioCollector { onStreamFinished: { try { win.s2vWhere = JSON.parse(text); } catch (e) {} } }
    }
    Process {
        id: s2vPickProc
        command: ["rice-wallpaper-optimize", "pick-folder"]
        stdout: StdioCollector {
            onStreamFinished: {
                const d = text.trim();
                if (d === "") return;
                s2vSetProc.command = ["rice-scene-to-video", "set-dir", d];
                s2vSetProc.running = true;
            }
        }
    }
    Process {
        id: s2vSetProc
        onExited: s2vWhereProc.running = true
    }
    FileView {
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/rice-scene-to-video.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { try { win.s2v = JSON.parse(text()); } catch (e) {} }
    }

    // ---- perfis de desempenho (rice-perf-profile) ----
    // perf = { profile, values: {blur_level, shadows, anim_windows, ...} }.
    // Um pedido por vez: `running = true` num processo rodando é ignorado, então
    // o último pedido fica guardado e roda na saída.
    property var perf: ({ profile: "medio", values: {} })
    property bool perfCustomOpen: false
    property var perfPending: null
    Process {
        id: perfGetProc
        command: ["rice-perf-profile", "get"]
        stdout: StdioCollector {
            onStreamFinished: { try { win.perf = JSON.parse(text); } catch (e) {} }
        }
    }
    Process {
        id: perfSetProc
        stdout: StdioCollector {
            onStreamFinished: { try { win.perf = JSON.parse(text); } catch (e) {} }
        }
        onExited: {
            loadHyprPrefsProc.running = true;
            if (win.perfPending) {
                command = win.perfPending;
                win.perfPending = null;
                running = true;
            }
        }
    }
    function perfRun(args) {
        const cmd = ["rice-perf-profile"].concat(args);
        if (perfSetProc.running) perfPending = cmd;
        else { perfSetProc.command = cmd; perfSetProc.running = true; }
    }
    function perfItem(key, val) {
        // mostra na hora; a resposta do script confirma
        const v = Object.assign({}, win.perf.values || {});
        v[key] = val;
        win.perf = { profile: "custom", values: v, profiles: win.perf.profiles };
        perfRun(["item", key, String(val)]);
    }

    Process {
        id: loadHyprPrefsProc
        command: ["rice-hypr-prefs", "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    if (d.dim_inactive !== undefined) win.dimInactive = !!d.dim_inactive;
                    if (d.dim_strength !== undefined) win.dimStrength = d.dim_strength;
                    if (d.blur_quality !== undefined) win.blurQuality = d.blur_quality;
                    if (d.blur_size !== undefined) win.blurSize = parseInt(d.blur_size);
                    if (d.blur_passes !== undefined) win.blurPasses = parseInt(d.blur_passes);
                    if (d.blur_vibrancy !== undefined) win.blurVibrancy = parseFloat(d.blur_vibrancy);
                    if (d.blur_xray !== undefined) win.blurXray = !!d.blur_xray;
                    if (d.blur_ignore_opacity !== undefined) win.blurIgnoreOpacity = !!d.blur_ignore_opacity;
                    win.blurAdvanced = win.blurQuality === "manual";
                    if (d.rounding !== undefined) win.rounding = d.rounding;
                    if (d.gaps_in !== undefined) win.gapsIn = d.gaps_in;
                    if (d.gaps_out !== undefined) win.gapsOut = d.gaps_out;
                    if (d.anim_preset !== undefined) win.animPreset = d.anim_preset;
                    if (d.wallpaper_transition !== undefined) win.wallTransition = d.wallpaper_transition;
                    if (d.wallpaper_transition_ms !== undefined) win.wallTransitionMs = d.wallpaper_transition_ms;
                    if (d.monitor_hz !== undefined) win.monitorHz = parseInt(d.monitor_hz) || 0;
                    if (d.monitor_scale !== undefined) win.monitorScale = parseFloat(d.monitor_scale) || 1.0;
                    if (d.vrr !== undefined) win.vrrEnabled = (d.vrr === 1 || d.vrr === true);
                    if (d.kb_layout !== undefined) win.kbLayout = d.kb_layout;
                    if (d.kb_variant !== undefined) win.kbVariant = d.kb_variant || "";
                    if (d.repeat_delay !== undefined) win.repeatDelay = parseInt(d.repeat_delay) || 600;
                    if (d.repeat_rate !== undefined) win.repeatRate = parseInt(d.repeat_rate) || 25;
                    if (d.touchpad_tap !== undefined) win.touchpadTap = !!d.touchpad_tap;
                    if (d.touchpad_natural_scroll !== undefined) win.touchpadNatural = !!d.touchpad_natural_scroll;
                    if (d.touchpad_dwt !== undefined) win.touchpadDwt = !!d.touchpad_dwt;
                    if (d.mouse_sensitivity !== undefined) win.mouseSensitivity = d.mouse_sensitivity;
                    if (d.mouse_accel !== undefined) win.mouseAccel = d.mouse_accel;
                    if (d.numlock !== undefined) win.numlock = !!d.numlock;
                } catch (e) {}
            }
        }
    }

    // Várias telas (rice-monitors): principal, posição, workspaces por tela e
    // "metade da tela por janela". Lido junto com a lista de monitores.
    property string primaryMonitor: ""
    property bool perMonitorWs: true
    property var monPrefs: ({})
    function monPos(name) { return (win.monPrefs[name] && win.monPrefs[name].position) || "auto"; }
    function monHalf(name) { return (win.monPrefs[name] && win.monPrefs[name].half_window) || 0; }
    function setMonPref(name, key, val) {
        const all = Object.assign({}, win.monPrefs);
        all[name] = Object.assign({}, all[name] || {});
        all[name][key] = val;
        win.monPrefs = all;
    }
    Process {
        id: monOrderPanelProc
        command: ["rice-monitors", "order"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    win.perMonitorWs = d.per_monitor !== false;
                    const prefs = {};
                    for (const m of (d.monitors || [])) {
                        prefs[m.name] = { position: m.position || "auto", half_window: m.half_window || 0 };
                        if (m.primary) win.primaryMonitor = m.name;
                    }
                    win.monPrefs = prefs;
                } catch (e) {}
            }
        }
    }

    Process {
        id: loadMonitorsProc
        command: ["hyprctl", "monitors", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const arr = JSON.parse(text);
                    if (arr && arr.length > 0) {
                        win.monitorsData = arr;
                        // Mantém a tela escolhida entre recarregamentos; na
                        // primeira vez seleciona a que está em foco.
                        let stillThere = false;
                        for (let i = 0; i < arr.length; i++) {
                            if (arr[i].name === win.selectedMonitor) { stillThere = true; break; }
                        }
                        if (!stillThere) {
                            let focused = arr[0].name;
                            for (let i = 0; i < arr.length; i++) {
                                if (arr[i].focused) { focused = arr[i].name; break; }
                            }
                            win.selectedMonitor = focused;
                        }
                        win.monitorName = arr[0].name || "";
                        win.monitorRes = arr[0].width + "x" + arr[0].height;
                        win.monitorModel = (arr[0].make ? arr[0].make + " " : "") + (arr[0].model || "Display IPS");
                        if (arr[0].refreshRate) win.monitorHz = Math.round(arr[0].refreshRate);
                        if (arr[0].scale) win.monitorScale = parseFloat(arr[0].scale) || 1.0;

                        const modes = arr[0].availableModes || [];
                        const hzSet = {};
                        for (let i = 0; i < modes.length; i++) {
                            const m = modes[i].match(/@([0-9]+(?:\.[0-9]+)?)Hz/);
                            if (m && m[1]) {
                                const rounded = Math.round(parseFloat(m[1]));
                                if (rounded > 0) hzSet[rounded] = true;
                            }
                        }
                        if (win.monitorHz > 0) hzSet[win.monitorHz] = true;
                        let hzList = Object.keys(hzSet).map(Number).sort((a, b) => b - a);
                        if (hzList.length === 0) hzList = [144, 60];
                        win.availableHzList = hzList;
                    }
                } catch (e) {}
            }
        }
    }

    // Desktop sem backlight (monitor externo) não tem controle de brilho por
    // software — a seção inteira fica oculta em vez de mostrar um slider morto.
    // Só mostra a seção de touchpad em máquinas que têm um.
    Process {
        id: loadIdleProc
        command: ["rice-idle", "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { win.idleValues = JSON.parse(text); } catch (e) {}
            }
        }
    }

    Process {
        id: checkTouchpadProc
        command: ["sh", "-c", "hyprctl devices -j 2>/dev/null | grep -ci touchpad || true"]
        stdout: StdioCollector {
            onStreamFinished: win.hasTouchpad = (parseInt(text.trim()) || 0) > 0
        }
    }

    Process {
        id: checkBacklightProc
        command: ["sh", "-c", "ls /sys/class/backlight/ 2>/dev/null | head -1"]
        stdout: StdioCollector {
            onStreamFinished: win.hasBacklight = text.trim().length > 0
        }
    }

    property bool selectedHasBrightness: false
    readonly property bool selectedExternal: win.selectedMonitor !== "" && !/^(eDP|LVDS|DSI)/.test(win.selectedMonitor)
    onSelectedMonitorChanged: loadBrightnessProc.running = true
    Process {
        id: loadBrightnessProc
        // Brilho da tela escolhida no topo da aba (monitor externo por DDC/CI).
        command: ["rice-brightness", "get", win.selectedMonitor]
        stdout: StdioCollector {
            onStreamFinished: {
                const b = parseInt(text.trim());
                win.selectedHasBrightness = !isNaN(b);
                if (!isNaN(b) && b > 0) win.screenBrightness = b;
            }
        }
    }

    Process {
        id: loadWallustColorsProc
        command: ["sh", "-c", "cat ~/.cache/wallust/colors-quickshell.json 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    win.wallustColors = JSON.parse(text);
                } catch (e) {}
            }
        }
    }

    Process {
        id: loadAudioProc
        command: ["rice-audio", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    win.audioData = JSON.parse(text);
                } catch (e) {}
            }
        }
    }

    Process {
        id: loadPowerProc
        command: ["rice-power", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    win.powerData = JSON.parse(text);
                } catch (e) {}
            }
        }
    }

    Process {
        id: loadAutostartProc
        command: ["rice-autostart", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    win.autostartEntries = JSON.parse(text) || [];
                } catch (e) {}
            }
        }
    }

    Process {
        id: loadAvailableAppsProc
        command: ["rice-autostart", "available"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    win.availableApps = JSON.parse(text) || [];
                } catch (e) {}
            }
        }
    }

    Process {
        id: loadSnapshotsProc
        command: ["rice-snapshots", "list", "6"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    win.snapshotsData = JSON.parse(text) || { snapshots: [] };
                } catch (e) {}
            }
        }
    }

    property string btBusyMac: ""
    property int btScanTicks: 0

    function runBtCmd(action, mac, devName) {
        if (btActionProc.running) return;
        win.btBusyMac = mac || "";
        btActionProc.action = action;
        btActionProc.targetName = devName || mac || "";
        const cmd = ["rice-bluetooth", action, "--quiet"];
        if (mac) cmd.push(mac);
        btActionProc.command = cmd;
        btActionProc.running = true;
    }

    Process {
        id: loadBtProc
        command: ["rice-bluetooth", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    win.btData = JSON.parse(text);
                } catch (e) {}
            }
        }
    }

    Process {
        id: btActionProc
        property string action: ""
        property string targetName: ""
        stdout: StdioCollector {
            onStreamFinished: {
                let res = null;
                try { res = JSON.parse(text); } catch (e) {}
                const act = btActionProc.action;
                const label = (res && res.name) ? res.name : btActionProc.targetName;
                win.btBusyMac = "";
                if (act === "connect") {
                    if (res && res.success) showToast(Theme.t("bt.connected_toast", "Conectado a ") + label);
                    else showToast((res && res.error) ? (label + ": " + res.error) : Theme.t("wifi.failed", "Não foi possível conectar"));
                } else if (act === "disconnect") {
                    if (res && res.success) showToast(Theme.t("bt.disconnected_toast", "Desconectado de ") + label);
                    else if (res && res.error) showToast(res.error);
                } else if (act === "remove") {
                    if (res && res.success) showToast(Theme.t("bt.removed_toast", "Dispositivo esquecido: ") + label);
                }
                if (!loadBtProc.running) loadBtProc.running = true;
            }
        }
        onExited: {
            if (win.btBusyMac !== "") win.btBusyMac = "";
            if (!loadBtProc.running) loadBtProc.running = true;
        }
    }

    Timer {
        id: btScanRefreshTimer
        interval: 2500
        repeat: true
        onTriggered: {
            if (!loadBtProc.running) loadBtProc.running = true;
            win.btScanTicks--;
            if (win.btScanTicks <= 0) stop();
        }
    }

    Process {
        id: loadNetProc
        command: ["rice-network", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    win.netData = JSON.parse(text);
                } catch (e) {}
            }
        }
    }

    Process {
        id: loadNetScanProc
        command: ["rice-network", "scan"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    win.netScanData = JSON.parse(text) || [];
                } catch (e) {}
            }
        }
    }

    Process {
        id: loadPingProc
        command: ["rice-network", "ping"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    win.pingMs = d.ping_ms;
                } catch (e) {}
            }
        }
    }

    Process {
        id: loadDefaultAppsProc
        command: ["rice-default-apps", "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    win.defaultAppsData = JSON.parse(text);
                } catch (e) {}
            }
        }
    }

    Process {
        id: loadGamingProc
        command: ["rice-gaming", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    win.gamingData = JSON.parse(text);
                } catch (e) {}
            }
        }
    }

    Process {
        id: loadStorageProc
        command: ["rice-storage", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    win.storageData = JSON.parse(text);
                } catch (e) {}
            }
        }
    }

    // Modo do botão de atualizar (rice-software update-mode): "quick" roda
    // pacman/AUR/Flatpak sem perguntar; senão abre o cachy-update.
    property bool quickUpdate: false
    FileView {
        path: Quickshell.env("HOME") + "/.config/hollow-wired/update.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { try { win.quickUpdate = JSON.parse(text()).mode === "quick"; } catch (e) {} }
    }
    Process {
        id: loadSoftwareUpdatesProc
        command: ["rice-software", "updates"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    win.softwareUpdatesData = JSON.parse(text);
                } catch (e) {}
            }
        }
    }

    Process {
        id: loadRiceUpdateProc
        command: ["rice-update", "check"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { win.riceInfo = JSON.parse(text); } catch (e) {}
            }
        }
    }

    Process {
        id: loadDiscordProc
        command: ["rice-discord-binds", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    if (d) {
                        win.discordClient = d.client || "discord";
                        win.discordRunning = !!d.running;
                        win.discordMuteBind = d.mute_bind || "CTRL + SHIFT + M";
                        win.discordDeafenBind = d.deafen_bind || "Num_Lock";
                    }
                } catch (e) {}
            }
        }
    }

    property bool ocrTranslate: false

    Process {
        id: loadOcrPrefsProc
        command: ["rice-ocr", "--status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    if (d) {
                        win.ocrTranslate = d.translate === true;
                    }
                } catch (e) {}
            }
        }
    }

    property bool polkitNativeEnabled: false
    // Tema claro/escuro (rice-theme-mode; ~/.config/hollow-wired/theme-mode.json).
    property string themeMode: "dark"
    property string themeLightFrom: "07:00"
    property string themeDarkFrom: "18:00"
    FileView {
        path: Quickshell.env("HOME") + "/.config/hollow-wired/theme-mode.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const d = JSON.parse(text()) || {};
                win.themeMode = ["dark", "light", "auto"].includes(d.mode) ? d.mode : "dark";
                win.themeLightFrom = d.light_from || "07:00";
                win.themeDarkFrom = d.dark_from || "18:00";
            } catch (e) {}
        }
    }

    // Cores do wallust nos apps Qt/KDE e GTK (rice-app-colors; ~/.config/hollow-wired/app-colors.json).
    property bool appColorsEnabled: true
    FileView {
        path: Quickshell.env("HOME") + "/.config/hollow-wired/app-colors.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try { win.appColorsEnabled = (JSON.parse(text()) || {}).enabled !== false; } catch (e) {}
        }
    }

    // Fundo do painel. Padrão: cinza escuro neutro (o fundo tirado do tema,
    // misturado com preto, ficava quase preto). "Fundo segue o tema" volta ao
    // antigo. No tema claro sempre segue o tema.
    readonly property bool bgThemed: ShellLayout.get("panel", "themedBg", false)
    readonly property bool lightUi: Theme.background.hslLightness > 0.5
    readonly property color cardBg: bgThemed || lightUi ? Theme.mix(Theme.background, "#0a0a12", lightUi ? 0 : 0.4) : "#202125"
    readonly property color sideBg: bgThemed || lightUi ? Theme.withAlpha(Theme.mix(Theme.background, "#000000", lightUi ? 0.04 : 0.35), 0.75) : "#1a1b1e"

    property string wpPickerStyle: "classic"
    FileView {
        id: wpPickerFile
        path: Quickshell.env("HOME") + "/.config/hollow-wired/wallpaper-picker.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { try { win.wpPickerStyle = (JSON.parse(text()) || {}).style === "skew" ? "skew" : "classic"; } catch (e) {} }
    }

    // Economia de energia do Wi-Fi: null = sem placa Wi-Fi (a opção some).
    property var wifiPowersave: null
    Process {
        id: powersaveGetProc
        command: ["rice-network", "powersave"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { const d = JSON.parse(text); win.wifiPowersave = d.ifaces.length > 0 ? d.enabled === true : null; } catch (e) {}
            }
        }
    }
    Process {
        id: powersaveSetProc
        // Senha recusada: relê e a chave volta para o estado real.
        onExited: powersaveGetProc.running = true
    }
    onCurrentTabChanged: {
        if (currentTab === 11) { powersaveGetProc.running = true; remoteGetProc.running = true; }
        else if (currentTab === 2) { loadTipsProc.running = true; }
        else if (currentTab === 5) { loadCursorProc.running = true; }
        else if (currentTab === 8) { loadDolphinThemeProc.running = true; }
    }

    // Acesso remoto (rice-remote: Sunshine + Moonlight pelo IP da VPN).
    property var remote: null
    Process {
        id: remoteGetProc
        command: ["rice-remote", "status"]
        stdout: StdioCollector {
            onStreamFinished: { try { win.remote = JSON.parse(text); } catch (e) {} }
        }
    }
    Process {
        id: remoteSetProc
        stdout: StdioCollector {
            onStreamFinished: {
                const t = text.trim();
                if (t.startsWith("ERRO:")) showToast(t.slice(5).trim());
                else if (remoteSetProc.pinning) { showToast(Theme.t("remote.paired", "Aparelho pareado")); remotePin.text = ""; }
            }
        }
        property bool pinning: false
        onExited: remoteGetProc.running = true
    }
    function remoteRun(args, pinning) {
        if (remoteSetProc.running) return;
        remoteSetProc.pinning = pinning === true;
        remoteSetProc.command = ["rice-remote"].concat(args);
        remoteSetProc.running = true;
    }

    // Ctrl+Alt+Del: "dialog" (SessionDialog) ou "sidebar" (EnergySidebar).
    property string ctrlAltDelMode: "dialog"
    FileView {
        id: sessionPrefFile
        path: Quickshell.env("HOME") + "/.config/hollow-wired/session.json"
        printErrors: false
        onLoaded: {
            try { win.ctrlAltDelMode = (JSON.parse(text()) || {}).ctrl_alt_del === "sidebar" ? "sidebar" : "dialog"; }
            catch (e) { win.ctrlAltDelMode = "dialog"; }
        }
    }

    Process {
        id: loadPolkitStatusProc
        command: ["rice-polkit-daemon", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    if (d) {
                        win.polkitNativeEnabled = d.quickshell_polkit_enabled === true;
                    }
                } catch (e) {}
            }
        }
    }

    property string recordingDiscordTarget: ""
    property bool editingManualMute: false
    property bool editingManualDeafen: false

    Process {
        id: recordDiscordProc
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: line => {
                try {
                    const d = JSON.parse(line.trim());
                    if (d.status === "ok") {
                        if (d.target === "mute") {
                            win.discordMuteBind = d.key;
                            win.showToast(Theme.t("discord.recorded_mute", "Tecla de Mute gravada: ") + d.key);
                        } else if (d.target === "deafen") {
                            win.discordDeafenBind = d.key;
                            win.showToast(Theme.t("discord.recorded_deafen", "Tecla de Deafen gravada: ") + d.key);
                        }
                    } else if (d.status === "cancelled") {
                        win.showToast(Theme.t("discord.cancel", "Gravação cancelada"));
                    } else if (d.status === "timeout") {
                        win.showToast(Theme.t("toast.timeout_nokey", "Tempo esgotado (nenhuma tecla detectada)"));
                    }
                } catch (e) {}
                win.recordingDiscordTarget = "";
            }
        }
        onExited: {
            win.recordingDiscordTarget = "";
        }
    }

    // Tela de login do rice (greetd): active | installed | off
    property string greeterState: "off"
    Process {
        id: greeterStateProc
        command: ["rice-greeter", "state"]
        stdout: StdioCollector { onStreamFinished: win.greeterState = text.trim() || "off" }
    }
    // O assistente roda num terminal (pede a senha); ao fechar, relê o estado.
    Process {
        id: greeterSetupProc
        onExited: greeterStateProc.running = true
    }
    function runGreeter(mode, title) {
        greeterSetupProc.command = ["kitty", "--title", title, "bash", "-c",
            "rice-greeter " + mode + "; echo; read -n 1 -s -r -p 'Pressione qualquer tecla para fechar...'"];
        greeterSetupProc.running = true;
    }

    function refreshAll() {
        greeterStateProc.running = true;
        loadFFProc.running = true;
        listImagesProc.running = true;
        loadKittyProc.running = true;
        loadMakoProc.running = true;
        loadNightlightProc.running = true;
        loadHyprPrefsProc.running = true;
        perfGetProc.running = true;
        vidPrefsProc.running = true;
        s2vWhereProc.running = true;
        loadMonitorsProc.running = true;
        monOrderPanelProc.running = true;
        checkBacklightProc.running = true;
        checkTouchpadProc.running = true;
        loadIdleProc.running = true;
        loadBrightnessProc.running = true;
        loadWallustColorsProc.running = true;
        loadColorOverridesProc.running = true;
        loadWallustCfgProc.running = true;
        loadAppBindsProc.running = true;
        loadSysBindsProc.running = true;
        loadTipsProc.running = true;
        loadWindowModeProc.running = true;
        loadAudioProc.running = true;
        loadPowerProc.running = true;
        loadAutostartProc.running = true;
        loadAvailableAppsProc.running = true;
        loadSnapshotsProc.running = true;
        loadBtProc.running = true;
        loadNetProc.running = true;
        loadNetScanProc.running = true;
        loadPingProc.running = true;
        loadDefaultAppsProc.running = true;
        loadGamingProc.running = true;
        loadStorageProc.running = true;
        loadSoftwareUpdatesProc.running = true;
        loadRiceUpdateProc.running = true;
        loadDiscordProc.running = true;
        loadOcrPrefsProc.running = true;
    }

    // Debounce genérico para sliders
    Timer {
        id: debounceTimer
        interval: 70
        property var fn: null
        onTriggered: {
            if (fn) fn();
        }
        function exec(action) {
            fn = action;
            restart();
        }
    }

    // ================= COMPONENTES VISUAIS REUTILIZÁVEIS =================
    component CfgSlider: ColumnLayout {
        id: csld
        property string title: ""
        property real minVal: 0
        property real maxVal: 100
        property real value: 0
        property string unit: ""
        property int decimals: 0
        signal changed(real newVal)

        Layout.fillWidth: true
        spacing: 4

        RowLayout {
            Layout.fillWidth: true
            Text {
                text: csld.title
                font.family: Theme.fontFamily
                font.pixelSize: 13
                color: Theme.textColor
            }
            Item { Layout.fillWidth: true }
            Text {
                text: csld.decimals > 0 ? csld.value.toFixed(csld.decimals) + csld.unit : Math.round(csld.value) + csld.unit
                font.family: Theme.monoFamily
                font.pixelSize: 12
                color: Theme.primary
            }
        }

        Item {
            id: ctrack
            Layout.fillWidth: true
            implicitHeight: 22

            readonly property real fraction: Math.max(0, Math.min(1, (csld.value - csld.minVal) / (csld.maxVal - csld.minVal)))

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                height: 6
                radius: 3
                color: Theme.tileHigh

                Rectangle {
                    width: parent.width * ctrack.fraction
                    height: parent.height
                    radius: 3
                    color: Theme.primary
                }
            }

            Rectangle {
                x: (ctrack.width - width) * ctrack.fraction
                anchors.verticalCenter: parent.verticalCenter
                width: csldArea.pressed || csldArea.containsMouse ? 16 : 12
                height: width
                radius: width / 2
                color: Theme.textColor
                Behavior on width { NumberAnimation { duration: Theme.ms(100) } }
            }

            MouseArea {
                id: csldArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                preventStealing: true

                function updateVal(mx) {
                    const frac = Math.max(0, Math.min(1, mx / ctrack.width));
                    const raw = csld.minVal + frac * (csld.maxVal - csld.minVal);
                    const finalVal = csld.decimals > 0 ? parseFloat(raw.toFixed(csld.decimals)) : Math.round(raw);
                    csld.changed(finalVal);
                }

                onPressed: mouse => updateVal(mouse.x)
                onPositionChanged: mouse => { if (pressed) updateVal(mouse.x); }
                // Acumula o delta: touchpad e mouse de rolagem fina mandam
                // vários eventos pequenos por gesto, e cada um andava 5%.
                property real wheelAcc: 0
                onWheel: wheel => {
                    wheelAcc += wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x;
                    const steps = Math.trunc(wheelAcc / 120);
                    if (steps === 0) return;
                    wheelAcc -= steps * 120;
                    const step = (csld.maxVal - csld.minVal) / 20;
                    const raw = Math.max(csld.minVal, Math.min(csld.maxVal, csld.value + steps * step));
                    const finalVal = csld.decimals > 0 ? parseFloat(raw.toFixed(csld.decimals)) : Math.round(raw);
                    csld.changed(finalVal);
                }
            }
        }
    }

    component CfgToggle: RowLayout {
        id: csw
        property string title: ""
        property string subtitle: ""
        property bool checked: false
        signal toggled(bool nextVal)

        Layout.fillWidth: true
        spacing: 10

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 1
            Text {
                Layout.fillWidth: true
                text: csw.title
                font.family: Theme.fontFamily
                font.pixelSize: 13
                color: Theme.textColor
            }
            Text {
                Layout.fillWidth: true
                visible: csw.subtitle !== ""
                text: csw.subtitle
                wrapMode: Text.WordWrap
                font.family: Theme.fontFamily
                font.pixelSize: 11
                color: Theme.subtext
            }
        }

        // Empurra a chavinha para a borda direita: sem isso ela parava logo
        // depois do texto e cada linha do painel ficava com o controle numa
        // posição diferente.
        Item { Layout.fillWidth: true; Layout.preferredHeight: 1 }

        Rectangle {
            implicitWidth: 43
            implicitHeight: 20
            radius: 10
            color: csw.checked ? Theme.primary : Theme.tileHigh

            Rectangle {
                width: 14; height: 14; radius: 7
                anchors.verticalCenter: parent.verticalCenter
                x: csw.checked ? parent.width - width - 3 : 3
                color: Theme.textColor
                Behavior on x { NumberAnimation { duration: Theme.ms(140) } }
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: csw.toggled(!csw.checked)
            }
        }
    }

    component SwitchToggle: Rectangle {
        id: swt
        property bool checked: false
        signal toggled(bool nextVal)

        implicitWidth: 43
        implicitHeight: 20
        radius: 10
        color: swt.checked ? Theme.primary : Theme.tileHigh

        Rectangle {
            width: 14; height: 14; radius: 7
            anchors.verticalCenter: parent.verticalCenter
            x: swt.checked ? parent.width - width - 3 : 3
            color: Theme.textColor
            Behavior on x { NumberAnimation { duration: Theme.ms(140) } }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: swt.toggled(!swt.checked)
        }
    }

    // Cartão de escolha do modo de janelas, com um desenho da tela.
    component ModeCard: Rectangle {
        id: mc
        property string mode: ""
        property string title: ""
        property string desc: ""
        property var points: []
        readonly property bool active: win.windowMode === mc.mode
        Layout.fillWidth: true
        Layout.preferredHeight: mcCol.implicitHeight + 36
        radius: 16
        color: mc.active ? Theme.tileHigh : (mcArea.containsMouse ? Theme.tileHigh : Theme.tile)
        border.width: mc.active ? 2 : 1
        border.color: mc.active ? Theme.primary : Theme.withAlpha(Theme.outline, 0.25)
        Behavior on color { ColorAnimation { duration: Theme.ms(140) } }

        ColumnLayout {
            id: mcCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 18
            spacing: 12

            // Desenho: uma telinha com as janelas no arranjo do modo.
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: width * 0.5
                radius: 10
                color: Theme.withAlpha(Theme.background, 0.8)
                border.width: 1
                border.color: Theme.withAlpha(Theme.outline, 0.3)
                clip: true

                Rectangle {
                    x: 0; y: 0; width: parent.width; height: 8
                    color: Theme.tileHigh
                }
                Repeater {
                    model: mc.mode === "windows"
                        ? [ { x: 0.08, y: 0.22, w: 0.5, h: 0.55 }, { x: 0.3, y: 0.3, w: 0.52, h: 0.58 }, { x: 0.55, y: 0.16, w: 0.36, h: 0.4 } ]
                        : [ { x: 0.03, y: 0.14, w: 0.46, h: 0.8 }, { x: 0.51, y: 0.14, w: 0.46, h: 0.39 }, { x: 0.51, y: 0.55, w: 0.46, h: 0.39 } ]
                    delegate: Rectangle {
                        required property var modelData
                        required property int index
                        x: modelData.x * parent.width
                        y: modelData.y * parent.height
                        width: modelData.w * parent.width
                        height: modelData.h * parent.height
                        radius: 6
                        color: Theme.mix(Theme.background, Theme.textColor, 0.1 + index * 0.04)
                        border.width: 1
                        border.color: index === 1 ? Theme.primary : Theme.withAlpha(Theme.outline, 0.4)
                        // barrinha de título com os três botões no estilo Windows
                        Row {
                            visible: mc.mode === "windows"
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 5
                            spacing: 4
                            Repeater {
                                model: 3
                                Rectangle { width: 7; height: 7; radius: 3.5; color: index === 2 ? "#e06c75" : Theme.withAlpha(Theme.textColor, 0.55) }
                            }
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Text {
                    text: mc.title
                    font.family: Theme.fontFamily
                    font.pixelSize: 17
                    font.weight: Font.Bold
                    color: Theme.textColor
                }
                Item { Layout.fillWidth: true }
                Rectangle {
                    visible: mc.active
                    implicitWidth: activeLbl.implicitWidth + 16
                    implicitHeight: 22
                    radius: 11
                    color: Theme.primary
                    Text {
                        id: activeLbl
                        anchors.centerIn: parent
                        text: Theme.t("mode.active", "Em uso")
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        color: Theme.background
                    }
                }
            }
            Text {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: mc.desc
                font.family: Theme.fontFamily
                font.pixelSize: 13
                color: Theme.subtext
            }
            Repeater {
                model: mc.points
                delegate: RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 8
                    Text {
                        text: Theme.icons.check
                        font.family: Theme.iconFontFamily
                        font.pixelSize: 15
                        color: Theme.primary
                    }
                    Text {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: modelData
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        color: Theme.textColor
                    }
                }
            }
        }

        MouseArea {
            id: mcArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: win.setWindowMode(mc.mode)
        }
    }

    // Barra de rolagem das abas: fina, some quando não precisa.
    component PanelScroll: ScrollBar {
        id: psb
        policy: size < 1 ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
        width: 8
        contentItem: Rectangle {
            implicitWidth: 5
            radius: 3
            color: psb.pressed ? Theme.primary : Theme.withAlpha(Theme.primary, psb.hovered ? 0.6 : 0.35)
            Behavior on color { ColorAnimation { duration: Theme.ms(120) } }
        }
    }

    // ---------------- visual moderno (cards arredondados limpos + feedback tátil) ----------------
    component GroupLabel: Text {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignLeft
        Layout.topMargin: 12
        Layout.leftMargin: 4
        font.family: Theme.fontFamily
        font.pixelSize: 11
        font.weight: Font.DemiBold
        font.letterSpacing: 1.1
        font.capitalization: Font.AllUppercase
        color: Theme.withAlpha(Theme.subtext, 0.82)
    }

    // Bloco de opções em cartão arredondado adaptável ao estilo visual
    component OptionGroup: Rectangle {
        default property alias rows: groupCol.data
        Layout.fillWidth: true
        implicitHeight: groupCol.implicitHeight + 12
        radius: ShellCustomization.cardRadius
        color: Theme.withAlpha(Theme.tile, 0.72)
        border.width: ShellCustomization.cardBorderW
        border.color: ShellCustomization.isPop
            ? Theme.withAlpha(Theme.primary, 0.48)
            : Theme.withAlpha(Theme.outline, 0.24)
        Behavior on radius { NumberAnimation { duration: Theme.ms(140) } }
        ColumnLayout {
            id: groupCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.topMargin: 6
            spacing: 2
        }
    }

    component RowDivider: Rectangle {
        Layout.fillWidth: true
        Layout.leftMargin: 16
        Layout.rightMargin: 16
        Layout.preferredHeight: 1
        color: Theme.withAlpha(Theme.outline, 0.22)
    }

    // Linha de opção alinhada à esquerda com hover suave
    component OptionRow: Rectangle {
        id: orow
        property string title: ""
        property string subtitle: ""
        default property alias control: orowSlot.data
        Layout.fillWidth: true
        Layout.leftMargin: 6
        Layout.rightMargin: 6
        implicitHeight: Math.max(48, orowLayout.implicitHeight + 18)
        radius: ShellCustomization.controlRadius
        color: orowHover.hovered ? Theme.withAlpha(Theme.tileHigh, 0.65) : "transparent"
        Behavior on color { ColorAnimation { duration: Theme.ms(105) } }
        HoverHandler { id: orowHover }

        RowLayout {
            id: orowLayout
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            anchors.topMargin: 9
            anchors.bottomMargin: 9
            spacing: 16
            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: 2
                Text {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignLeft
                    text: orow.title
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    color: Theme.textColor
                }
                Text {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignLeft
                    visible: orow.subtitle !== ""
                    text: orow.subtitle
                    wrapMode: Text.WordWrap
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    color: Theme.withAlpha(Theme.subtext, 0.85)
                }
            }
            Item {
                id: orowSlot
                Layout.alignment: Qt.AlignVCenter | Qt.AlignRight
                implicitWidth: childrenRect.width
                implicitHeight: childrenRect.height
            }
        }
    }

    component OptionRowText: ColumnLayout {
        property string title: ""
        property string subtitle: ""
        Layout.fillWidth: true
        spacing: 2
        Text { Layout.fillWidth: true; Layout.alignment: Qt.AlignLeft; text: parent.title; font.family: Theme.fontFamily; font.pixelSize: 13; font.weight: Font.Medium; color: Theme.textColor }
        Text { Layout.fillWidth: true; Layout.alignment: Qt.AlignLeft; visible: parent.subtitle !== ""; text: parent.subtitle; wrapMode: Text.WordWrap; font.family: Theme.fontFamily; font.pixelSize: 11; color: Theme.withAlpha(Theme.subtext, 0.85) }
    }

    // Toggle dentro de um OptionGroup usando UiToggle tátil (clicar na linha também alterna)
    component OptionToggle: OptionRow {
        id: otg
        property bool checked: false
        signal toggled(bool nextVal)
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: otg.toggled(!otg.checked)
        }
        UiToggle {
            checked: otg.checked
            onToggled: v => otg.toggled(v)
        }
    }

    // Seletor segmentado tátil com borda sutil e hover nítido
    component Segmented: Rectangle {
        id: seg
        property var options: []        // [{ value, label }]
        property var current
        signal picked(var value)
        implicitWidth: segRow.implicitWidth + 8
        implicitHeight: 34
        radius: ShellCustomization.controlRadius
        color: Theme.withAlpha(Theme.background, 0.58)
        border.width: 1
        border.color: Theme.withAlpha(Theme.outline, 0.24)
        Row {
            id: segRow
            anchors.centerIn: parent
            spacing: 3
            Repeater {
                model: seg.options
                delegate: Rectangle {
                    id: segItem
                    required property var modelData
                    readonly property bool active: seg.current === segItem.modelData.value
                    width: segText.implicitWidth + 24
                    height: 26
                    radius: Math.max(4, ShellCustomization.controlRadius - 3)
                    color: segItem.active
                        ? Theme.withAlpha(Theme.primary, 0.22)
                        : (segArea.pressed ? Theme.withAlpha(Theme.primary, 0.14)
                           : (segArea.containsMouse ? Theme.withAlpha(Theme.tileHigh, 0.72) : "transparent"))
                    border.width: segItem.active ? 1 : 0
                    border.color: Theme.withAlpha(Theme.primary, 0.65)
                    scale: segArea.pressed ? ShellCustomization.pressScale : 1
                    Behavior on color { ColorAnimation { duration: Theme.ms(110) } }
                    Behavior on scale { NumberAnimation { duration: Theme.ms(85); easing.type: Easing.OutCubic } }
                    Text {
                        id: segText
                        anchors.centerIn: parent
                        text: segItem.modelData.label
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        font.weight: segItem.active ? Font.DemiBold : Font.Normal
                        color: segItem.active || segArea.containsMouse ? Theme.textColor : Theme.subtext
                        Behavior on color { ColorAnimation { duration: Theme.ms(100) } }
                    }
                    MouseArea {
                        id: segArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: seg.picked(segItem.modelData.value)
                    }
                }
            }
        }
    }

    component SectionHeader: ColumnLayout {
        property string title: ""
        property string subtitle: ""
        property bool quiet: true
        Layout.fillWidth: true
        Layout.topMargin: quiet ? 10 : 0
        spacing: quiet ? 4 : 2

        Text {
            Layout.alignment: Qt.AlignLeft
            text: parent.title
            font.family: Theme.fontFamily
            font.pixelSize: parent.quiet ? 11 : 15
            font.weight: Font.DemiBold
            font.letterSpacing: parent.quiet ? 1.1 : 0
            font.capitalization: parent.quiet ? Font.AllUppercase : Font.MixedCase
            color: parent.quiet ? Theme.withAlpha(Theme.subtext, 0.8) : Theme.secondary
        }
        Text {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignLeft
            visible: parent.subtitle !== ""
            text: parent.subtitle
            wrapMode: Text.WordWrap
            font.family: Theme.fontFamily
            font.pixelSize: parent.quiet ? 11 : 12
            color: parent.quiet ? Theme.withAlpha(Theme.subtext, 0.85) : Theme.subtext
        }
    }

    component ActionBtn: Rectangle {
        id: abtn
        property string icon: ""
        property string text: ""
        property bool primary: false
        signal clicked()

        property real minWidth: 148

        implicitHeight: 38
        implicitWidth: abtn.text === ""
            ? implicitHeight
            : Math.max(abtn.minWidth, btnRow.implicitWidth + 24)
        radius: ShellCustomization.controlRadius
        color: abtn.primary
            ? (abtnArea.pressed ? Theme.mix(Theme.primary, Theme.background, 0.16)
               : (abtnArea.containsMouse ? Theme.mix(Theme.primary, Theme.foreground, 0.1) : Theme.primary))
            : (abtnArea.pressed ? Theme.withAlpha(Theme.primary, 0.2)
               : (abtnArea.containsMouse ? Theme.tileHigh : Theme.tile))
        border.width: ShellCustomization.cardBorderW
        border.color: abtn.primary
            ? Theme.primary
            : (abtnArea.containsMouse ? Theme.withAlpha(Theme.primary, 0.55) : Theme.withAlpha(Theme.outline, 0.26))
        scale: abtnArea.pressed ? ShellCustomization.pressScale : 1
        Behavior on color { ColorAnimation { duration: Theme.ms(110) } }
        Behavior on border.color { ColorAnimation { duration: Theme.ms(110) } }
        Behavior on scale {
            NumberAnimation {
                duration: Theme.ms(90)
                easing.type: ShellCustomization.isPop ? Easing.OutBack : Easing.OutCubic
            }
        }

        RowLayout {
            id: btnRow
            anchors.centerIn: parent
            spacing: 8

            Text {
                visible: abtn.icon !== ""
                text: abtn.icon
                font.family: Theme.iconFontFamily
                font.pixelSize: 16
                color: abtn.primary ? Theme.background : (abtnArea.containsMouse ? Theme.primary : Theme.textColor)
                Behavior on color { ColorAnimation { duration: Theme.ms(100) } }
            }
            Text {
                visible: abtn.text !== ""
                text: abtn.text
                font.family: Theme.fontFamily
                font.pixelSize: 13
                font.weight: abtn.primary ? Font.DemiBold : Font.Medium
                color: abtn.primary ? Theme.background : Theme.textColor
            }
        }

        MouseArea {
            id: abtnArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: abtn.clicked()
        }
    }

    // ================= FUNDO ESCURECIDO =================
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, win.open ? 0.65 : 0)
        Behavior on color { ColorAnimation { duration: Theme.ms(200) } }
        MouseArea {
            anchors.fill: parent
            onClicked: win.open = false
        }
    }

    // ================= CARTÃO PRINCIPAL (SIDEBAR + CONTEÚDO) =================
    Rectangle {
        id: card
        // Tamanho proporcional à tela em vez de 1040x660 fixo: em 1080p o painel
        // ficava apertado demais (listas de 3 itens por vez, textos cortados) e
        // em telas maiores desperdiçava espaço. Mantém um piso pra não quebrar
        // o layout em telas pequenas.
        // Um pouco menor que antes (0,92 → 0,84): ocupava a tela quase toda.
        // Responsivo para telas compactas (ex.: 1366x768) sem cortar barra nem dock
        width: Math.min(1480, Math.min(win.width - 28, Math.max(960, win.width * 0.88)))
        height: Math.min(920, Math.min(win.height - 56, Math.max(580, win.height * 0.88)))
        anchors.centerIn: parent
        radius: 20
        color: win.cardBg
        border.width: 1.5
        border.color: Theme.withAlpha(Theme.primary, 0.4)
        focus: win.open

        // X sempre no mesmo lugar: canto superior direito do painel, acima de
        // tudo (antes ele vinha junto do título de cada aba).
        Rectangle {
            id: closeBtn
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: 14
            anchors.rightMargin: 14
            z: 999
            implicitWidth: 38
            implicitHeight: 38
            radius: 19
            color: closeArea.containsMouse ? Theme.withAlpha(Theme.critical, 0.85) : Theme.withAlpha(Theme.tileHigh, 0.6)
            Behavior on color { ColorAnimation { duration: Theme.ms(140) } }

            Text {
                anchors.centerIn: parent
                text: Theme.icons.close
                font.family: Theme.iconFontFamily
                font.pixelSize: 19
                color: closeArea.containsMouse ? Theme.background : Theme.textColor
            }
            MouseArea {
                id: closeArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: win.open = false
            }
        }
        // Durante a gravação de um atalho o Esc é uma tecla como outra
        // qualquer (Super+Esc, por exemplo): não pode fechar o painel.
        Keys.onEscapePressed: if (!win.bindCapturing) win.open = false

        // Faixa de gravação de atalho, por cima de qualquer aba: aparece tanto
        // no guia (trocar atalho do sistema) quanto na lista dos programas.
        Rectangle {
            z: 60
            visible: win.bindCapturing
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 22
            width: Math.min(parent.width - 60, captureRow.implicitWidth + 36)
            height: 62
            radius: 16
            color: Theme.mix(Theme.background, Theme.primary, 0.12)
            border.width: 1.5
            border.color: Theme.primary

            RowLayout {
                id: captureRow
                anchors.fill: parent
                anchors.leftMargin: 18
                anchors.rightMargin: 12
                spacing: 14
                Text {
                    text: Theme.icons.cursor
                    font.family: Theme.iconFontFamily
                    font.pixelSize: 22
                    color: Theme.primary
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1
                    Text {
                        Layout.fillWidth: true
                        text: Theme.t("binds.sub_capturing", "Aperte a combinação de teclas agora...")
                        font.family: Theme.fontFamily
                        font.pixelSize: 15
                        font.weight: Font.DemiBold
                        color: Theme.textColor
                    }
                    Text {
                        Layout.fillWidth: true
                        text: win.bindRecordingName + " · " + Theme.t("binds.sub_capturing_hint", "qualquer tecla vale, inclusive o Esc")
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        color: Theme.subtext
                    }
                }
                ActionBtn {
                    icon: Theme.icons.close
                    text: Theme.t("binds.cancel", "Cancelar")
                    onClicked: win.cancelBindCapture()
                }
            }
        }

        // Borda com efeito sutil de profundidade
        Rectangle {
            anchors.fill: parent
            anchors.margins: -2
            radius: card.radius + 2
            color: "transparent"
            border.width: 1
            border.color: Theme.withAlpha(Theme.outline, 0.2)
            z: -1
        }

        opacity: win.open ? 1 : 0
        scale: win.open ? 1 : 0.94
        Behavior on opacity { NumberAnimation { duration: Theme.ms(180) } }
        Behavior on scale { NumberAnimation { duration: Theme.ms(220); easing.type: Easing.OutCubic } }

        MouseArea { anchors.fill: parent } // não fechar ao clicar dentro

        // ---------- confirmação de mudança de tela (estilo Windows) ----------
        // Resolução, taxa ou rotação incompatíveis podem deixar a tela ilegível.
        // A configuração nova volta sozinha em 15s se ninguém confirmar.
        Rectangle {
            id: revertBar
            z: 100
            visible: win.revertSeconds > 0
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 22
            implicitWidth: revertRow.implicitWidth + 32
            implicitHeight: 62
            radius: 16
            color: Theme.mix(Theme.background, "#000000", 0.25)
            border.width: 1.5
            border.color: Theme.primary

            opacity: visible ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.ms(180) } }

            RowLayout {
                id: revertRow
                anchors.centerIn: parent
                spacing: 16

                ColumnLayout {
                    spacing: 2
                    Text {
                        text: Theme.t("monitor.confirm_title", "Manter esta configuração de tela?")
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        font.weight: Font.Bold
                        color: Theme.textColor
                    }
                    Text {
                        text: Theme.t("monitor.confirm_sub", "Voltando à configuração anterior em ") + win.revertSeconds + "s"
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        color: Theme.subtext
                    }
                }

                Rectangle {
                    implicitHeight: 34
                    implicitWidth: keepLabel.implicitWidth + 24
                    radius: 15
                    color: keepArea.containsMouse ? Theme.primary : Theme.withAlpha(Theme.primary, 0.85)
                    Text {
                        id: keepLabel
                        anchors.centerIn: parent
                        text: Theme.t("monitor.confirm_keep", "Manter")
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        color: Theme.background
                    }
                    MouseArea {
                        id: keepArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: win.keepMonitorConfig()
                    }
                }

                Rectangle {
                    implicitHeight: 34
                    implicitWidth: undoLabel.implicitWidth + 24
                    radius: 15
                    color: undoArea.containsMouse ? Theme.tileHigh : Theme.tile
                    border.width: 1
                    border.color: Theme.withAlpha(Theme.outline, 0.25)
                    Text {
                        id: undoLabel
                        anchors.centerIn: parent
                        text: Theme.t("monitor.confirm_revert", "Reverter agora")
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        color: Theme.textColor
                    }
                    MouseArea {
                        id: undoArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: win.revertMonitorConfig()
                    }
                }
            }
        }

        RowLayout {
            anchors.fill: parent
            spacing: 0

            // ==================== LADO ESQUERDO: BARRA LATERAL ====================
            Rectangle {
                Layout.preferredWidth: 320
                Layout.fillHeight: true
                topLeftRadius: 20
                bottomLeftRadius: 20
                color: win.sideBg

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 10

                    // Cabeçalho do Painel
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Rectangle {
                            implicitWidth: 40
                            implicitHeight: 40
                            radius: 10
                            color: Theme.tileHigh

                            Text {
                                anchors.centerIn: parent
                                text: Theme.icons.tune
                                font.family: Theme.iconFontFamily
                                font.pixelSize: 20
                                color: Theme.primary
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            Text {
                                Layout.fillWidth: true
                                text: Theme.t("settings.panel_title", "Painel Rice")
                                font.family: Theme.fontFamily
                                font.pixelSize: 17
                                font.weight: Font.Bold
                                color: Theme.textColor
                            }
                            Text {
                                Layout.fillWidth: true
                                text: Theme.t("settings.panel_subtitle", "Central de Controle Gráfica")
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                color: Theme.subtext
                            }
                        }
                    }

                    // Divisor
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 1
                        color: Theme.withAlpha(Theme.outline, 0.15)
                    }

                    // Campo de Busca de Configurações
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 38
                        radius: 8
                        color: Theme.withAlpha(Theme.background, 0.6)
                        border.width: 1
                        border.color: catSearchInput.activeFocus ? Theme.primary : Theme.withAlpha(Theme.outline, 0.2)

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 8
                            spacing: 6

                            Text {
                                text: Theme.icons.magnify
                                font.family: Theme.iconFontFamily
                                font.pixelSize: 15
                                color: catSearchInput.activeFocus ? Theme.primary : Theme.subtext
                            }

                            TextInput {
                                id: catSearchInput
                                Layout.fillWidth: true
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                color: Theme.textColor
                                selectByMouse: true
                                clip: true
                                property string query: text.toLowerCase().trim()

                                Text {
                                    visible: !catSearchInput.text && !catSearchInput.activeFocus
                                    text: Theme.t("settings.search_placeholder", "Buscar configurações...")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    color: Theme.withAlpha(Theme.subtext, 0.6)
                                }

                                onAccepted: {
                                    const hits = SettingsIndex.searchOptions(catSearchInput.text);
                                    if (hits.length > 0) {
                                        win.currentTab = hits[0].tabIndex;
                                        win.highlightedOption = hits[0].title;
                                        highlightClearTimer.restart();
                                        return;
                                    }
                                    for (let i = 0; i < navRepeater.count; i++) {
                                        const it = navRepeater.itemAt(i);
                                        if (it && it.targetTab >= 0) {
                                            win.currentTab = it.targetTab;
                                            break;
                                        }
                                    }
                                }
                            }

                            Text {
                                visible: catSearchInput.text.length > 0
                                text: Theme.icons.close
                                font.family: Theme.iconFontFamily
                                font.pixelSize: 13
                                color: Theme.subtext
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: catSearchInput.text = ""
                                }
                            }
                        }
                    }

                    // Lista enxuta de 7 Seções (ou resultados individuais de busca por palavra-chave)
                    Flickable {
                        id: navFlick
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        contentHeight: navCol.implicitHeight
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        ScrollBar.vertical: ScrollBar {
                            id: navScroll
                            policy: navFlick.contentHeight > navFlick.height ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
                            width: 6
                            contentItem: Rectangle {
                                implicitWidth: 4
                                radius: 2
                                color: navScroll.pressed ? Theme.primary : Theme.withAlpha(Theme.outline, 0.5)
                            }
                        }

                        ColumnLayout {
                            id: navCol
                            width: parent.width
                            spacing: 5

                            readonly property bool searching: catSearchInput.query !== ""
                            readonly property var searchHits: searching ? SettingsIndex.searchOptions(catSearchInput.text) : []
                            readonly property var activeSection: SettingsIndex.sectionForTab(win.currentTab)

                            // Modo normal: apenas 7 seções principais limpas
                            Repeater {
                                id: navRepeater
                                model: navCol.searching ? [] : SettingsIndex.sections
                                delegate: Rectangle {
                                    id: navDelegate
                                    required property var modelData
                                    readonly property int targetTab: navDelegate.modelData.defaultTab
                                    readonly property bool selected: navCol.activeSection && navCol.activeSection.id === navDelegate.modelData.id

                                    Layout.fillWidth: true
                                    implicitHeight: 50
                                    radius: ShellCustomization.controlRadius
                                    color: navDelegate.selected
                                        ? Theme.withAlpha(Theme.primary, navItemArea.containsMouse ? 0.22 : 0.16)
                                        : (navItemArea.pressed ? Theme.withAlpha(Theme.primary, 0.12)
                                           : (navItemArea.containsMouse ? Theme.tileHigh : "transparent"))
                                    border.width: navDelegate.selected || navItemArea.containsMouse ? ShellCustomization.cardBorderW : 0
                                    border.color: navDelegate.selected ? Theme.primary : Theme.withAlpha(Theme.outline, 0.3)
                                    scale: navItemArea.pressed ? ShellCustomization.pressScale : 1

                                    Behavior on color { ColorAnimation { duration: Theme.ms(115) } }
                                    Behavior on scale { NumberAnimation { duration: Theme.ms(85); easing.type: Easing.OutCubic } }

                                    Rectangle {
                                        width: 3
                                        height: 22
                                        radius: 1.5
                                        color: Theme.primary
                                        anchors.left: parent.left
                                        anchors.leftMargin: 2
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: navDelegate.selected
                                    }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 10
                                        spacing: 10

                                        Text {
                                            text: navDelegate.modelData.icon || ""
                                            font.family: Theme.iconFontFamily
                                            font.pixelSize: 18
                                            color: navDelegate.selected || navItemArea.containsMouse ? Theme.primary : Theme.subtext
                                            Behavior on color { ColorAnimation { duration: Theme.ms(110) } }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1

                                            Text {
                                                Layout.fillWidth: true
                                                Layout.alignment: Qt.AlignLeft
                                                text: navDelegate.modelData.name
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 13
                                                font.weight: navDelegate.selected ? Font.DemiBold : Font.Normal
                                                color: Theme.textColor
                                                elide: Text.ElideRight
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                Layout.alignment: Qt.AlignLeft
                                                text: navDelegate.modelData.desc || ""
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 10
                                                color: Theme.subtextSoft
                                                elide: Text.ElideRight
                                            }
                                        }
                                    }

                                    MouseArea {
                                        id: navItemArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            win.currentTab = navDelegate.targetTab;
                                            win.highlightedOption = "";
                                        }
                                    }
                                }
                            }

                            // Modo busca: resultados diretos por opção/palavra-chave
                            Repeater {
                                model: navCol.searchHits
                                delegate: Rectangle {
                                    id: hitItem
                                    required property var modelData
                                    Layout.fillWidth: true
                                    implicitHeight: hitCol.implicitHeight + 14
                                    radius: ShellCustomization.controlRadius
                                    color: hitArea.pressed ? Theme.withAlpha(Theme.primary, 0.24)
                                         : (hitArea.containsMouse ? Theme.tileHigh : Theme.withAlpha(Theme.tile, 0.65))
                                    border.width: 1
                                    border.color: hitArea.containsMouse ? Theme.primary : Theme.withAlpha(Theme.outline, 0.22)
                                    scale: hitArea.pressed ? ShellCustomization.pressScale : 1
                                    Behavior on color { ColorAnimation { duration: Theme.ms(100) } }
                                    Behavior on scale { NumberAnimation { duration: Theme.ms(85) } }

                                    ColumnLayout {
                                        id: hitCol
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 10
                                        anchors.topMargin: 7
                                        anchors.bottomMargin: 7
                                        spacing: 2
                                        Text {
                                            Layout.fillWidth: true
                                            Layout.alignment: Qt.AlignLeft
                                            text: hitItem.modelData.title
                                            wrapMode: Text.WordWrap
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 12
                                            font.weight: Font.Medium
                                            color: Theme.textColor
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            Layout.alignment: Qt.AlignLeft
                                            text: hitItem.modelData.desc
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 10
                                            color: Theme.primary
                                        }
                                    }
                                    MouseArea {
                                        id: hitArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            win.currentTab = hitItem.modelData.tabIndex;
                                            win.highlightedOption = hitItem.modelData.title;
                                            highlightClearTimer.restart();
                                        }
                                    }
                                }
                            }

                            Item {
                                Layout.fillWidth: true
                                implicitHeight: 70
                                visible: navCol.searching && navCol.searchHits.length === 0
                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: 4
                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: Theme.icons.alert
                                        font.family: Theme.iconFontFamily
                                        font.pixelSize: 22
                                        color: Theme.subtext
                                    }
                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: Theme.t("settings.no_categories", "Nenhuma opção encontrada")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        color: Theme.subtext
                                    }
                                }
                            }
                        }
                    }

                    // Rodapé da Sidebar: Seletor de Idioma e Atalho
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 31
                                radius: 6
                                color: Theme.locale === "pt-BR" ? Theme.primary : Theme.tile
                                border.color: Theme.locale === "pt-BR" ? Theme.primary : Theme.withAlpha(Theme.outline, 0.2)
                                border.width: 1

                                Text {
                                    anchors.centerIn: parent
                                    text: "Português"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    font.weight: Theme.locale === "pt-BR" ? Font.Bold : Font.Normal
                                    color: Theme.locale === "pt-BR" ? Theme.background : Theme.textColor
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: Theme.setLocale("pt-BR")
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 31
                                radius: 6
                                color: Theme.locale === "en" ? Theme.primary : Theme.tile
                                border.color: Theme.locale === "en" ? Theme.primary : Theme.withAlpha(Theme.outline, 0.2)
                                border.width: 1

                                Text {
                                    anchors.centerIn: parent
                                    text: "English"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    font.weight: Theme.locale === "en" ? Font.Bold : Font.Normal
                                    color: Theme.locale === "en" ? Theme.background : Theme.textColor
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: Theme.setLocale("en")
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 27
                            radius: 6
                            color: Theme.tile
                            Text {
                                anchors.centerIn: parent
                                text: "Super + I · Quickshell"
                                font.family: Theme.monoFamily
                                font.pixelSize: 11
                                color: Theme.subtext
                            }
                        }
                    }
                }
            }

            // Divisor Vertical
            Rectangle {
                Layout.fillHeight: true
                implicitWidth: 1
                color: Theme.withAlpha(Theme.outline, 0.2)
            }

            // ==================== LADO DIREITO: ÁREA DE CONTEÚDO ====================
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 18
                    spacing: 12

                    // Cabeçalho da Aba Ativa + Botão Fechar
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            Text {
                                Layout.fillWidth: true
                                text: [
                                    Theme.t("header.title_0", "Fastfetch & Terminal Fetch"),
                                    Theme.t("header.title_1", "Kitty Terminal & Tipografia"),
                                    Theme.t("header.title_2", "Mako Notificações"),
                                    Theme.t("header.title_3", "Monitores & Exibição"),
                                    Theme.t("header.title_4", "Áudio, Som & Microfone"),
                                    Theme.t("header.title_5", "Teclado, Mouse & Entradas"),
                                    Theme.t("header.title_6", "Energia & Bateria"),
                                    Theme.t("header.title_7", "Inicialização Automática (Boot)"),
                                    Theme.t("header.title_8", "Cores do Papel de Parede"),
                                    Theme.t("header.title_9", "Efeitos Visuais, Bordas & SDDM"),
                                    Theme.t("header.title_10", "Bluetooth & Periféricos sem Fio"),
                                    Theme.t("header.title_11", "Rede, Conexões & Wi-Fi"),
                                    Theme.t("header.title_12", "Aplicativos Padrão do Sistema"),
                                    Theme.t("header.title_13", "Jogos & Gráficos NVIDIA"),
                                    Theme.t("header.title_14", "Armazenamento & Limpeza de Disco"),
                                    Theme.t("header.title_15", "Todos os Atalhos"),
                                    Theme.t("header.title_16", "Sistema, Snapshots & Reparo"),
                                    Theme.t("header.title_17", "Programas & Atualizações"),
                                    Theme.t("header.title_18", "Customização do Shell"),
                                    Theme.t("header.title_19", "Jeito de Usar"),
                                    Theme.t("header.title_20", "Estilo & Organização da Interface"),
                                    Theme.t("header.title_21", "Atalhos do Discord & Lua"),
                                    Theme.t("header.title_22", "Tela de Bloqueio & Login"),
                                    Theme.t("header.title_23", "Atalhos do Teclado")
                                ][win.currentTab] || Theme.t("settings.panel_title", "Configurações")
                                font.family: Theme.fontFamily
                                font.pixelSize: 18
                                font.weight: Font.Bold
                                color: Theme.textColor
                            }

                            Text {
                                Layout.fillWidth: true
                                text: [
                                    Theme.t("header.sub_0", "Personalize o logo, dimensões e informações mostradas no terminal."),
                                    Theme.t("header.sub_1", "Ajuste opacidade, tamanho de texto, espaçamento interno e cursor."),
                                    Theme.t("header.sub_2", "Escolha a posição na tela, tempo de exibição e bordas das notificações."),
                                    Theme.t("header.sub_3", "Controle taxa de atualização (144Hz/60Hz), FreeSync/VRR e brilho."),
                                    Theme.t("header.sub_4", "Selecione saída de áudio, microfone, volumes e execute teste estéreo."),
                                    Theme.t("header.sub_5", "Seletor de layout ABNT2/US, sensibilidade do mouse e perfil de aceleração."),
                                    Theme.t("header.sub_6", "Monitore saúde da bateria, ciclos de carga e escolha perfis de energia."),
                                    Theme.t("header.sub_7", "Gerencie quais programas iniciam automaticamente ao ligar o computador."),
                                    Theme.t("header.sub_8", "Veja a paleta do wallpaper, troque qualquer cor na roda de cores e trave a paleta se quiser."),
                                    Theme.t("header.sub_9", "Luz noturna, transparência inativa, cantos arredondados, animações e login."),
                                    Theme.t("header.sub_10", "Gerencie controles de videogame, fones de ouvido e conexões Bluetooth."),
                                    Theme.t("header.sub_11", "Monitore a velocidade e latência da internet e conecte-se a novas redes Wi-Fi."),
                                    Theme.t("header.sub_12", "Escolha quais programas abrem páginas da web, pastas, códigos, fotos e vídeos."),
                                    Theme.t("header.sub_13", "Monitore a GPU dedicada RTX 3050, GameMode e parâmetros da Steam."),
                                    Theme.t("header.sub_14", "Monitore o uso do SSD e recupere espaço em disco com limpezas seguras."),
                                    Theme.t("header.sub_15", "Consulte e busque todos os atalhos de teclado do Hyprland com 1 clique."),
                                    Theme.t("header.sub_16", "Crie pontos de restauração Btrfs e resolva problemas comuns com 1 clique."),
                                    Theme.t("header.sub_17", "Atualize o sistema e o hollow-wired, e abra a loja de programas para instalar o que quiser."),
                                    Theme.t("header.sub_18", "Ajuste estilo, escala, blur e cores de destaque dos componentes do shell."),
                                    Theme.t("header.sub_19", "Janelas lado a lado (Hyprland) ou soltas como no Windows. Troca na hora, sem sair da sessão."),
                                    Theme.t("header.sub_20", "Escolha o estilo visual do sistema, modo Windows/KDE e onde fica cada barra."),
                                    Theme.t("header.sub_21", "Atalhos específicos do Discord e edição avançada do user-binds.lua."),
                                    Theme.t("header.sub_22", "Personalize relógio, fundo, blocos e arraste os elementos vendo a prévia ao vivo."),
                                    Theme.t("header.sub_23", "Busque, troque com 1 clique ou crie atalhos próprios de teclado.")
                                ][win.currentTab] || ""
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                color: Theme.subtext
                            }
                        }

                        // Toast de aviso se ativo
                        Rectangle {
                            visible: win.toastMsg !== ""
                            implicitHeight: 31
                            implicitWidth: toastLabel.implicitWidth + 20
                            radius: 14
                            color: Theme.primary

                            Text {
                                id: toastLabel
                                anchors.centerIn: parent
                                text: win.toastMsg
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                color: Theme.background
                            }
                        }

                        // O botão de fechar não fica mais aqui: virou um X
                        // fixo no canto superior direito do painel (ver abaixo),
                        // no mesmo lugar em todas as abas.
                        Item { implicitWidth: 40; implicitHeight: 36 }
                    }

                    // Barra de sub-abas horizontais da seção atual (mantém tudo limpo e fácil de achar)
                    Flow {
                        readonly property var sec: SettingsIndex.sectionForTab(win.currentTab)
                        visible: sec && sec.subTabs && sec.subTabs.length > 1
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: parent.sec ? parent.sec.subTabs : []
                            delegate: UiButton {
                                required property var modelData
                                icon: modelData.icon || ""
                                text: modelData.label
                                active: win.currentTab === modelData.tabIndex || (win.currentTab === 15 && modelData.tabIndex === 23)
                                fontSize: 12
                                iconSize: 14
                                hPad: 12
                                vPad: 6
                                onClicked: {
                                    win.currentTab = modelData.tabIndex;
                                    win.highlightedOption = "";
                                }
                            }
                        }
                    }

                    // Destaque discreto quando o usuário chegou aqui pela busca por palavra-chave
                    Rectangle {
                        visible: win.highlightedOption !== ""
                        Layout.fillWidth: true
                        implicitHeight: 34
                        radius: ShellCustomization.controlRadius
                        color: Theme.withAlpha(Theme.primary, 0.14)
                        border.width: 1
                        border.color: Theme.withAlpha(Theme.primary, 0.45)
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 10
                            spacing: 8
                            Text {
                                text: Theme.icons.magnify
                                font.family: Theme.iconFontFamily
                                font.pixelSize: 14
                                color: Theme.primary
                            }
                            Text {
                                Layout.fillWidth: true
                                text: Theme.t("settings.found_opt", "Opção encontrada: ") + win.highlightedOption
                                elide: Text.ElideRight
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                color: Theme.textColor
                            }
                            Text {
                                text: Theme.icons.close
                                font.family: Theme.iconFontFamily
                                font.pixelSize: 13
                                color: Theme.subtext
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: win.highlightedOption = ""
                                }
                            }
                        }
                    }

                    // Divisor
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 1
                        color: Theme.withAlpha(Theme.outline, 0.15)
                    }

                    // Container dos Conteúdos
                    // Largura máxima de leitura: com o painel maior, deixar os
                    // controles esticarem por 1200px+ deixava sliders enormes e
                    // textos numa linha larguíssima, difícil de acompanhar.
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.maximumWidth: 1240
                        Layout.alignment: Qt.AlignHCenter

                        // ==================== ABA 0: FASTFETCH ====================
                        Flickable {
                            anchors.fill: parent
                            visible: win.currentTab === 0
                            contentHeight: ffContentCol.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: PanelScroll {}

                            ColumnLayout {
                                id: ffContentCol
                                width: parent.width - 18   // faixa da barra de rolagem
                                spacing: 16

                                RowLayout {
                                    Layout.fillWidth: true
                                    SectionHeader {
                                        title: Theme.t("ff.section_logo", "Logo & Imagens do Fastfetch")
                                        subtitle: Theme.t("ff.section_logo_sub", "Imagens detectadas em ~/Imagens/FastFetch")
                                    }
                                    Item { Layout.fillWidth: true }
                                    ActionBtn {
                                        icon: Theme.icons.laptop
                                        text: Theme.t("ff.open_folder", "Abrir Pasta")
                                        onClicked: Quickshell.execDetached(["dolphin", (Quickshell.env("HOME") || "") + "/Imagens/FastFetch"])
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10

                                    Rectangle {
                                        Layout.preferredWidth: 130
                                        Layout.preferredHeight: 110
                                        radius: Theme.tileRadius
                                        color: win.ffCurrentLogo === "" || win.ffCurrentLogo === "arch"
                                            ? Theme.tileHigh
                                            : (archArea.containsMouse ? Theme.tileHigh : Theme.tile)
                                        border.width: win.ffCurrentLogo === "" || win.ffCurrentLogo === "arch" ? 1.5 : 0
                                        border.color: Theme.primary

                                        ColumnLayout {
                                            anchors.centerIn: parent
                                            spacing: 6
                                            Text {
                                                Layout.alignment: Qt.AlignHCenter
                                                text: Theme.icons.arch
                                                font.family: Theme.iconFontFamily
                                                font.pixelSize: 43
                                                color: win.ffCurrentLogo === "" || win.ffCurrentLogo === "arch" ? Theme.primary : Theme.subtext
                                            }
                                            Text {
                                                Layout.alignment: Qt.AlignHCenter
                                                text: Theme.t("ff.default_arch", "Arch Padrão")
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                font.weight: Font.Medium
                                                color: Theme.textColor
                                            }
                                        }

                                        MouseArea {
                                            id: archArea
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                win.ffCurrentLogo = "arch";
                                                Quickshell.execDetached(["rice-fastfetch-apply", "set-logo", "arch"]);
                                            }
                                        }
                                    }

                                    Repeater {
                                        model: win.ffImages
                                        delegate: Rectangle {
                                            required property var modelData
                                            Layout.preferredWidth: 130
                                            Layout.preferredHeight: 110
                                            radius: Theme.tileRadius
                                            color: win.ffCurrentLogo === modelData.path
                                                ? Theme.tileHigh
                                                : (imgArea.containsMouse ? Theme.tileHigh : Theme.tile)
                                            border.width: win.ffCurrentLogo === modelData.path ? 1.5 : 0
                                            border.color: Theme.primary

                                            ColumnLayout {
                                                anchors.fill: parent
                                                anchors.margins: 8
                                                spacing: 4
                                                Item {
                                                    Layout.fillWidth: true
                                                    Layout.fillHeight: true
                                                    Image {
                                                        anchors.fill: parent
                                                        source: "file://" + parent.parent.parent.modelData.path
                                                        fillMode: Image.PreserveAspectFit
                                                        mipmap: true
                                                        asynchronous: true
                                                    }
                                                }
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: parent.parent.modelData.name
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 11
                                                    horizontalAlignment: Text.AlignHCenter
                                                    elide: Text.ElideMiddle
                                                    color: win.ffCurrentLogo === parent.parent.modelData.path ? Theme.primary : Theme.subtext
                                                }
                                            }

                                            MouseArea {
                                                id: imgArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    win.ffCurrentLogo = parent.modelData.path;
                                                    Quickshell.execDetached(["rice-fastfetch-apply", "set-logo", parent.modelData.path]);
                                                }
                                            }
                                        }
                                    }
                                    Item { Layout.fillWidth: true }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 20
                                    CfgSlider {
                                        title: Theme.t("ff.logo_width", "Largura do Logo (Colunas)")
                                        minVal: 15; maxVal: 50; value: win.ffWidth; unit: " col"
                                        onChanged: newVal => {
                                            win.ffWidth = Math.round(newVal);
                                            debounceTimer.exec(() => {
                                                Quickshell.execDetached(["rice-fastfetch-apply", "set-size", String(win.ffWidth), String(win.ffHeight)]);
                                            });
                                        }
                                    }
                                    CfgSlider {
                                        title: Theme.t("ff.logo_height", "Altura do Logo (Linhas)")
                                        minVal: 8; maxVal: 32; value: win.ffHeight; unit: " lin"
                                        onChanged: newVal => {
                                            win.ffHeight = Math.round(newVal);
                                            debounceTimer.exec(() => {
                                                Quickshell.execDetached(["rice-fastfetch-apply", "set-size", String(win.ffWidth), String(win.ffHeight)]);
                                            });
                                        }
                                    }
                                }

                                SectionHeader {
                                    title: Theme.t("ff.section_modules", "Módulos de Sistema Exibidos")
                                    subtitle: Theme.t("ff.section_modules_sub", "Clique para ativar ou ocultar cada informação no Fastfetch")
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Repeater {
                                        model: [
                                            { key: "os", label: Theme.t("ff.mod_os", "Sistema (OS)"), icon: Theme.icons.arch },
                                            { key: "host", label: Theme.t("ff.mod_host", "Máquina"), icon: Theme.icons.laptop },
                                            { key: "kernel", label: Theme.t("ff.mod_kernel", "Kernel"), icon: Theme.icons.chip },
                                            { key: "uptime", label: Theme.t("ff.mod_uptime", "Tempo de Atividade"), icon: Theme.icons.clock },
                                            { key: "packages", label: Theme.t("ff.mod_packages", "Pacotes"), icon: Theme.icons.packages },
                                            { key: "shell", label: Theme.t("ff.mod_shell", "Shell"), icon: Theme.icons.console },
                                            { key: "display", label: Theme.t("ff.mod_display", "Tela & Resolução"), icon: Theme.icons.monitor },
                                            { key: "de", label: Theme.t("ff.mod_de", "Ambiente (DE)"), icon: Theme.icons.dashboard },
                                            { key: "wm", label: Theme.t("ff.mod_wm", "Compositor (WM)"), icon: Theme.icons.workspaces },
                                            { key: "theme", label: Theme.t("ff.mod_theme", "Tema & Cores"), icon: Theme.icons.palette },
                                            { key: "icons", label: Theme.t("ff.mod_icons", "Ícones"), icon: Theme.icons.tune },
                                            { key: "terminal", label: Theme.t("ff.mod_terminal", "Terminal"), icon: Theme.icons.console },
                                            { key: "cpu", label: Theme.t("ff.mod_cpu", "Processador (CPU)"), icon: Theme.icons.cpu },
                                            { key: "gpu", label: Theme.t("ff.mod_gpu", "Placa de Vídeo (GPU)"), icon: Theme.icons.gpu },
                                            { key: "memory", label: Theme.t("ff.mod_memory", "Memória RAM"), icon: Theme.icons.memory },
                                            { key: "swap", label: Theme.t("ff.mod_swap", "Swap / zRAM"), icon: Theme.icons.disk },
                                            { key: "disk", label: Theme.t("ff.mod_disk", "Armazenamento"), icon: Theme.icons.disk }
                                        ]
                                        delegate: Rectangle {
                                            required property var modelData
                                            readonly property bool active: win.ffActiveModules.indexOf(modelData.key) !== -1
                                            implicitHeight: 34
                                            implicitWidth: modRow.implicitWidth + 18
                                            radius: 8
                                            color: active ? Theme.tileHigh : Theme.tile
                                            border.width: active ? 1 : 0
                                            border.color: Theme.primary

                                            RowLayout {
                                                id: modRow
                                                anchors.centerIn: parent
                                                spacing: 6
                                                Text {
                                                    text: parent.parent.modelData.icon
                                                    font.family: Theme.iconFontFamily
                                                    font.pixelSize: 13
                                                    color: parent.parent.active ? Theme.primary : Theme.subtext
                                                }
                                                Text {
                                                    text: parent.parent.modelData.label
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 12
                                                    color: parent.parent.active ? Theme.textColor : Theme.subtext
                                                }
                                            }

                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    Quickshell.execDetached(["rice-fastfetch-apply", "toggle-module", parent.modelData.key]);
                                                    const idx = win.ffActiveModules.indexOf(parent.modelData.key);
                                                    if (idx !== -1) win.ffActiveModules.splice(idx, 1);
                                                    else win.ffActiveModules.push(parent.modelData.key);
                                                    win.ffActiveModules = [].concat(win.ffActiveModules);
                                                }
                                            }
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12
                                    ActionBtn {
                                        icon: Theme.icons.console
                                        text: Theme.t("ff.preview_btn", "Visualizar no Terminal (Kitty)")
                                        primary: true
                                        onClicked: Quickshell.execDetached(["rice-fastfetch-apply", "run"])
                                    }
                                    ActionBtn {
                                        icon: Theme.icons.refresh
                                        text: Theme.t("ff.reset_btn", "Restaurar Padrões")
                                        onClicked: {
                                            Quickshell.execDetached(["rice-fastfetch-apply", "reset"]);
                                            loadFFProc.running = true;
                                        }
                                    }
                                    Item { Layout.fillWidth: true }
                                }
                            }
                        }

                        // ==================== ABA 1: KITTY TERMINAL ====================
                        Flickable {
                            anchors.fill: parent
                            visible: win.currentTab === 1
                            contentHeight: kittyCol.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: PanelScroll {}

                            ColumnLayout {
                                id: kittyCol
                                width: parent.width - 18   // faixa da barra de rolagem
                                spacing: 16

                                SectionHeader {
                                    title: Theme.t("kitty.section_appear", "Aparência & Tipografia")
                                    subtitle: Theme.t("kitty.section_appear_sub", "Ajuste em tempo real da opacidade e legibilidade do terminal Kitty")
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 20
                                    CfgSlider {
                                        title: Theme.t("kitty.opacity", "Opacidade de Fundo")
                                        minVal: 0.3; maxVal: 1.0; value: win.kittyOpacity; decimals: 2
                                        onChanged: newVal => {
                                            win.kittyOpacity = newVal;
                                            debounceTimer.exec(() => {
                                                Quickshell.execDetached(["rice-kitty-apply", "set", "opacity", String(win.kittyOpacity)]);
                                            });
                                        }
                                    }
                                    CfgSlider {
                                        title: Theme.t("kitty.font_size", "Tamanho da Fonte")
                                        minVal: 8; maxVal: 20; value: win.kittyFontSize; decimals: 1; unit: " pt"
                                        onChanged: newVal => {
                                            win.kittyFontSize = newVal;
                                            debounceTimer.exec(() => {
                                                Quickshell.execDetached(["rice-kitty-apply", "set", "font_size", String(win.kittyFontSize)]);
                                            });
                                        }
                                    }
                                }

                                CfgSlider {
                                    title: Theme.t("kitty.padding", "Espaçamento Interno (Margem / Padding)")
                                    minVal: 0; maxVal: 32; value: win.kittyPadding; unit: " px"
                                    onChanged: newVal => {
                                        win.kittyPadding = Math.round(newVal);
                                        debounceTimer.exec(() => {
                                            Quickshell.execDetached(["rice-kitty-apply", "set", "padding", String(win.kittyPadding)]);
                                        });
                                    }
                                }

                                SectionHeader {
                                    title: Theme.t("kitty.section_cursor", "Estilo do Cursor & Efeitos")
                                    subtitle: Theme.t("kitty.section_cursor_sub", "Formato do ponteiro e comportamento de áudio")
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12
                                    Repeater {
                                        model: [
                                            { id: "beam", name: Theme.t("kitty.cursor_beam", "Linha Vertical (Beam)"), icon: Theme.icons.cursor },
                                            { id: "block", name: Theme.t("kitty.cursor_block", "Bloco Sólido (Block)"), icon: Theme.icons.dashboard },
                                            { id: "underline", name: Theme.t("kitty.cursor_underline", "Sublinhado (Underline)"), icon: Theme.icons.timer }
                                        ]
                                        delegate: Rectangle {
                                            required property var modelData
                                            readonly property bool active: win.kittyCursor === modelData.id
                                            Layout.fillWidth: true
                                            implicitHeight: 43
                                            radius: 10
                                            color: active ? Theme.tileHigh : (curArea.containsMouse ? Theme.tileHigh : Theme.tile)
                                            border.width: active ? 1.5 : 0
                                            border.color: Theme.primary

                                            RowLayout {
                                                anchors.centerIn: parent
                                                spacing: 6
                                                Text {
                                                    text: parent.parent.modelData.icon
                                                    font.family: Theme.iconFontFamily
                                                    font.pixelSize: 15
                                                    color: parent.parent.active ? Theme.primary : Theme.subtext
                                                }
                                                Text {
                                                    text: parent.parent.modelData.name
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 12
                                                    font.weight: parent.parent.active ? Font.DemiBold : Font.Normal
                                                    color: parent.parent.active ? Theme.textColor : Theme.subtext
                                                }
                                            }

                                            MouseArea {
                                                id: curArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    win.kittyCursor = parent.modelData.id;
                                                    Quickshell.execDetached(["rice-kitty-apply", "set", "cursor", parent.modelData.id]);
                                                }
                                            }
                                        }
                                    }
                                }

                                CfgToggle {
                                    title: Theme.t("kitty.blur_title", "Desfoque de Fundo (Background Blur)")
                                    subtitle: Theme.t("kitty.blur_desc", "Ativa efeito de vidro fosco atrás do terminal (Hyprland)")
                                    checked: win.kittyBlur
                                    onToggled: nv => {
                                        win.kittyBlur = nv;
                                        Quickshell.execDetached(["rice-kitty-apply", "set", "blur", nv ? "1" : "0"]);
                                    }
                                }

                                CfgToggle {
                                    title: Theme.t("kitty.bell_title", "Sino Sonoro (Audio Bell)")
                                    subtitle: Theme.t("kitty.bell_desc", "Toca bipe do sistema ao atingir o limite ou cometer erro")
                                    checked: win.kittyBell
                                    onToggled: nv => {
                                        win.kittyBell = nv;
                                        Quickshell.execDetached(["rice-kitty-apply", "set", "bell", nv ? "1" : "0"]);
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12
                                    ActionBtn {
                                        icon: Theme.icons.console
                                        text: Theme.t("kitty.open_btn", "Abrir Novo Terminal Kitty")
                                        primary: true
                                        onClicked: Quickshell.execDetached(["kitty"])
                                    }
                                    ActionBtn {
                                        icon: Theme.icons.refresh
                                        text: Theme.t("kitty.reset_btn", "Restaurar Padrões")
                                        onClicked: {
                                            Quickshell.execDetached(["rice-kitty-apply", "reset"]);
                                            loadKittyProc.running = true;
                                        }
                                    }
                                    Item { Layout.fillWidth: true }
                                }
                            }
                        }

                        // ==================== ABA 2: NOTIFICAÇÕES (MAKO) ====================
                        Flickable {
                            anchors.fill: parent
                            visible: win.currentTab === 2
                            contentHeight: makoCol.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: PanelScroll {}

                            ColumnLayout {
                                id: makoCol
                                width: parent.width - 18   // faixa da barra de rolagem
                                spacing: 16

                                SectionHeader {
                                    title: Theme.t("notif.section_provider", "Servidor de Notificações")
                                    subtitle: Theme.t("notif.section_provider_sub", "Escolha entre o servidor nativo com toasts interativos ou o mako clássico")
                                }

                                OptionGroup {
                                    OptionRow {
                                        title: Theme.t("notif.provider_label", "Provedor Ativo")
                                        subtitle: NotifService.currentOwner === "quickshell" ? Theme.t("notif.provider_qs_active", "Quickshell ativo como servidor principal") : Theme.t("notif.provider_mako_active", "Mako ativo como servidor principal")
                                        Segmented {
                                            options: [
                                                { value: "quickshell", label: Theme.t("notif.provider_qs", "Nativo (Quickshell)") },
                                                { value: "mako", label: Theme.t("notif.provider_mako", "Mako (Legado)") }
                                            ]
                                            current: NotifService.provider
                                            onPicked: val => {
                                                Quickshell.execDetached(["rice-notif-daemon", "set-provider", val]);
                                                NotifService.provider = val;
                                            }
                                        }
                                    }

                                    RowDivider {}

                                    OptionToggle {
                                        title: Theme.t("notif.sound_label", "Alerta Sonoro Suave")
                                        subtitle: Theme.t("notif.sound_sub", "Toca um sinal acústico leve ao receber novas notificações")
                                        checked: NotifService.soundEnabled
                                        onToggled: nextVal => {
                                            NotifService.soundEnabled = nextVal;
                                            Quickshell.execDetached(["bash", "-c", "python3 -c \"import json, os; p=os.path.expanduser('~/.config/hollow-wired/notifications.json'); d=json.load(open(p)) if os.path.exists(p) else {}; d['sound']=" + (nextVal ? "True" : "False") + "; json.dump(d, open(p, 'w'), indent=2)\""]);
                                        }
                                    }

                                    RowDivider {}

                                    OptionToggle {
                                        title: Theme.t("notif.lock_content", "Mostrar o texto na tela de bloqueio")
                                        subtitle: Theme.t("notif.lock_content_sub", "Desligado: com a tela bloqueada aparece só o app e quantas notificações chegaram.")
                                        checked: NotifService.lockContent
                                        onToggled: nextVal => {
                                            NotifService.lockContent = nextVal;
                                            Quickshell.execDetached(["bash", "-c", "python3 -c \"import json, os; p=os.path.expanduser('~/.config/hollow-wired/notifications.json'); d=json.load(open(p)) if os.path.exists(p) else {}; d['lock_content']=" + (nextVal ? "True" : "False") + "; json.dump(d, open(p, 'w'), indent=2)\""]);
                                        }
                                    }

                                    RowDivider {}

                                    OptionToggle {
                                        title: Theme.t("notif.job_progress", "Mostrar progresso de cópias e extrações")
                                        subtitle: Theme.t("notif.job_progress_sub", "Ark, Dolphin e outros apps KDE: porcentagem, velocidade, tempo restante e botão de cancelar.")
                                        checked: NotifService.jobProgress
                                        onToggled: nextVal => {
                                            NotifService.jobProgress = nextVal;
                                            Quickshell.execDetached(["bash", "-c", "python3 -c \"import json, os; p=os.path.expanduser('~/.config/hollow-wired/notifications.json'); d=json.load(open(p)) if os.path.exists(p) else {}; d['job_progress']=" + (nextVal ? "True" : "False") + "; json.dump(d, open(p, 'w'), indent=2)\""]);
                                        }
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    visible: win.makoProblems.length > 0
                                    radius: 14
                                    color: Qt.rgba(1, 0.65, 0.2, 0.10)
                                    border.width: 1
                                    border.color: Qt.rgba(1, 0.65, 0.2, 0.35)
                                    implicitHeight: makoWarnRow.implicitHeight + 28

                                    RowLayout {
                                        id: makoWarnRow
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        spacing: 14

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 4
                                            Text {
                                                Layout.fillWidth: true
                                                text: Theme.t("mako.problem_title", "As notificações estão com problema")
                                                color: "#ffb347"
                                                font.pixelSize: 16
                                                font.bold: true
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                wrapMode: Text.WordWrap
                                                color: Theme.subtext
                                                font.pixelSize: 13
                                                text: {
                                                    const p = win.makoProblems;
                                                    let out = [];
                                                    if (p.indexOf("timeout_zero") !== -1 || p.indexOf("timeout_missing") !== -1
                                                        || p.indexOf("timeout_zero_low") !== -1 || p.indexOf("timeout_zero_critical") !== -1)
                                                        out.push(Theme.t("mako.problem_stuck", "os avisos não somem sozinhos da tela"));
                                                    if (p.indexOf("include_missing") !== -1)
                                                        out.push(Theme.t("mako.problem_colors", "o arquivo de cores sumiu e toda a configuração está sendo ignorada"));
                                                    if (p.indexOf("not_running") !== -1)
                                                        out.push(Theme.t("mako.problem_dead", "o serviço de notificações não está rodando"));
                                                    return out.join(" · ");
                                                }
                                            }
                                        }

                                        ActionBtn {
                                            icon: Theme.icons.refresh
                                            text: Theme.t("mako.problem_fix", "Consertar agora")
                                            primary: true
                                            onClicked: makoFixProc.running = true
                                        }
                                    }
                                }

                                SectionHeader {
                                    title: Theme.t("mako.section_pos", "Posição na Tela")
                                    subtitle: Theme.t("mako.section_pos_sub", "Escolha onde os banners de notificação devem surgir")
                                }

                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: 3
                                    rowSpacing: 8
                                    columnSpacing: 8

                                    Repeater {
                                        model: [
                                            { id: "top-left", name: Theme.t("mako.pos_top_left", "Canto Superior Esquerdo") },
                                            { id: "top-center", name: Theme.t("mako.pos_top_center", "Superior Centro") },
                                            { id: "top-right", name: Theme.t("mako.pos_top_right", "Canto Superior Direito (Padrão)") },
                                            { id: "bottom-left", name: Theme.t("mako.pos_bottom_left", "Canto Inferior Esquerdo") },
                                            { id: "bottom-center", name: Theme.t("mako.pos_bottom_center", "Inferior Centro") },
                                            { id: "bottom-right", name: Theme.t("mako.pos_bottom_right", "Canto Inferior Direito") }
                                        ]
                                        delegate: Rectangle {
                                            required property var modelData
                                            readonly property bool active: win.makoAnchor === modelData.id
                                            Layout.fillWidth: true
                                            implicitHeight: 43
                                            radius: 10
                                            color: active ? Theme.tileHigh : (posArea.containsMouse ? Theme.tileHigh : Theme.tile)
                                            border.width: active ? 1.5 : 0
                                            border.color: Theme.primary

                                            RowLayout {
                                                anchors.centerIn: parent
                                                spacing: 6
                                                Text {
                                                    text: Theme.icons.bell
                                                    font.family: Theme.iconFontFamily
                                                    font.pixelSize: 15
                                                    color: parent.parent.active ? Theme.primary : Theme.subtext
                                                }
                                                Text {
                                                    text: parent.parent.modelData.name
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 12
                                                    font.weight: parent.parent.active ? Font.DemiBold : Font.Normal
                                                    color: parent.parent.active ? Theme.textColor : Theme.subtext
                                                }
                                            }

                                            MouseArea {
                                                id: posArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    win.makoAnchor = parent.modelData.id;
                                                    Quickshell.execDetached(["rice-mako-apply", "set", "anchor", parent.modelData.id]);
                                                }
                                            }
                                        }
                                    }
                                }

                                SectionHeader {
                                    title: Theme.t("mako.section_geom", "Comportamento & Geometria")
                                    subtitle: Theme.t("mako.section_geom_sub", "Tempo de exibição, bordas e arredondamento dos banners")
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 20
                                    CfgSlider {
                                        title: Theme.t("mako.timeout", "Tempo em Tela (Timeout)")
                                        minVal: 2; maxVal: 30; value: win.makoTimeout; unit: " s"
                                        onChanged: newVal => {
                                            win.makoTimeout = Math.round(newVal);
                                            debounceTimer.exec(() => {
                                                Quickshell.execDetached(["rice-mako-apply", "set", "timeout", String(win.makoTimeout)]);
                                            });
                                        }
                                    }
                                    CfgSlider {
                                        title: Theme.t("mako.radius", "Arredondamento dos Cantos")
                                        minVal: 0; maxVal: 20; value: win.makoRadius; unit: " px"
                                        onChanged: newVal => {
                                            win.makoRadius = Math.round(newVal);
                                            debounceTimer.exec(() => {
                                                Quickshell.execDetached(["rice-mako-apply", "set", "radius", String(win.makoRadius)]);
                                            });
                                        }
                                    }
                                }

                                CfgSlider {
                                    title: Theme.t("mako.border_size", "Espessura da Borda")
                                    minVal: 0; maxVal: 6; value: win.makoBorder; unit: " px"
                                    onChanged: newVal => {
                                        win.makoBorder = Math.round(newVal);
                                        debounceTimer.exec(() => {
                                            Quickshell.execDetached(["rice-mako-apply", "set", "border_size", String(win.makoBorder)]);
                                        });
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12
                                    ActionBtn {
                                        icon: Theme.icons.bell
                                        text: Theme.t("mako.test_btn", "Enviar Notificação de Teste")
                                        primary: true
                                        onClicked: Quickshell.execDetached(["rice-mako-apply", "test"])
                                    }
                                    ActionBtn {
                                        icon: Theme.icons.refresh
                                        text: Theme.t("mako.reset_btn", "Restaurar Padrões")
                                        onClicked: makoResetProc.running = true
                                    }
                                    Item { Layout.fillWidth: true }
                                }

                                // Dicas de uso em notificação (rice-tips)
                                GroupLabel { text: Theme.t("binds.tips_title", "Dicas de uso em notificação") }
                                OptionGroup {
                                    OptionToggle {
                                        title: Theme.t("binds.tips_title", "Dicas de uso em notificação")
                                        subtitle: win.tipsRemaining > 0
                                            ? Theme.t("binds.tips_sub", "Ensinam um atalho de vez em quando. Cada dica aparece no máximo 2 vezes.")
                                            : Theme.t("binds.tips_done", "Todas as dicas já foram mostradas. Recomeçar faz elas voltarem.")
                                        checked: win.tipsEnabled
                                        onToggled: nextVal => {
                                            win.tipsEnabled = nextVal;
                                            setTipsProc.command = ["rice-tips", nextVal ? "on" : "off"];
                                            setTipsProc.running = true;
                                        }
                                    }
                                    RowDivider {}
                                    OptionRow {
                                        title: Theme.t("binds.tips_reset", "Recomeçar")
                                        subtitle: Theme.t("binds.tips_reset_toast", "As dicas vão aparecer de novo")
                                        ActionBtn {
                                            icon: Theme.icons.restore
                                            text: Theme.t("binds.tips_reset", "Recomeçar")
                                            onClicked: {
                                                setTipsProc.command = ["rice-tips", "reset"];
                                                setTipsProc.running = true;
                                                win.showToast(Theme.t("binds.tips_reset_toast", "As dicas vão aparecer de novo"));
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // ==================== ABA 3: TELA & MONITORES ====================
                        Flickable {
                            id: displayFlickable
                            anchors.fill: parent
                            visible: win.currentTab === 3
                            contentHeight: displayCol.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: PanelScroll {}

                            ColumnLayout {
                                id: displayCol
                                width: parent.width - 18   // faixa da barra de rolagem
                                spacing: 16

                                // -------------------------------------------------- monitores
                                SectionHeader {
                                    title: Theme.t("monitor.list_title", "Monitores conectados")
                                    subtitle: win.monitorsData.length > 1
                                        ? Theme.t("monitor.list_sub_multi", "Escolha qual tela você quer configurar abaixo")
                                        : Theme.t("monitor.list_sub_one", "Informações de hardware da tela ativa")
                                }

                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: Math.max(1, Math.min(win.monitorsData.length, 2))
                                    columnSpacing: 10
                                    rowSpacing: 10

                                    Repeater {
                                        model: win.monitorsData

                                        delegate: Rectangle {
                                            id: monCard
                                            required property var modelData
                                            readonly property bool isSelected: win.selectedMonitor === monCard.modelData.name

                                            Layout.fillWidth: true
                                            implicitHeight: 78
                                            radius: 12
                                            color: monCard.isSelected ? Theme.tileHigh : Theme.tile
                                            border.width: monCard.isSelected ? 1.5 : 1
                                            border.color: monCard.isSelected ? Theme.primary : Theme.withAlpha(Theme.outline, 0.2)

                                            Behavior on color { ColorAnimation { duration: Theme.ms(140) } }

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.margins: 14
                                                spacing: 14

                                                Rectangle {
                                                    implicitWidth: 47
                                                    implicitHeight: 47
                                                    radius: 10
                                                    color: Theme.tileHigh
                                                    Text {
                                                        anchors.centerIn: parent
                                                        text: Theme.icons.monitor
                                                        font.family: Theme.iconFontFamily
                                                        font.pixelSize: 22
                                                        color: Theme.primary
                                                    }
                                                }

                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 2

                                                    RowLayout {
                                                        spacing: 8
                                                        Text {
                                                            text: monCard.modelData.name + " · " + monCard.modelData.width + "x" + monCard.modelData.height
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 15
                                                            font.weight: Font.Bold
                                                            color: Theme.textColor
                                                        }
                                                        Rectangle {
                                                            implicitHeight: 16
                                                            implicitWidth: hzBadge.implicitWidth + 12
                                                            radius: 8
                                                            color: Theme.tileHigh
                                                            Text {
                                                                id: hzBadge
                                                                anchors.centerIn: parent
                                                                text: Math.round(monCard.modelData.refreshRate || 0) + " Hz"
                                                                font.family: Theme.fontFamily
                                                                font.pixelSize: 10
                                                                font.weight: Font.Bold
                                                                color: Theme.primary
                                                            }
                                                        }
                                                    }

                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: ((monCard.modelData.make || "") + " " + (monCard.modelData.model || "")).trim()
                                                            + "   ·   " + Theme.t("monitor.scale_label", "escala") + " " + monCard.modelData.scale
                                                            + (monCard.modelData.transform ? "   ·   " + (monCard.modelData.transform * 90) + "°" : "")
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 11
                                                        color: Theme.subtext
                                                        elide: Text.ElideRight
                                                    }
                                                }
                                            }

                                            MouseArea {
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: win.selectedMonitor = monCard.modelData.name
                                            }
                                        }
                                    }
                                }

                                // -------------------------------------------------- resolução
                                SectionHeader {
                                    title: Theme.t("monitor.res_title", "Resolução")
                                    subtitle: Theme.t("monitor.res_sub", "Tamanho da imagem em pixels. O padrão é sempre a resolução nativa da tela — reduzir deixa tudo maior, porém menos nítido.")
                                }

                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: 4
                                    columnSpacing: 8
                                    rowSpacing: 8

                                    Repeater {
                                        model: win.resolutionsFor(win.selectedMonitor)

                                        delegate: Rectangle {
                                            id: resCard
                                            required property var modelData
                                            readonly property bool isCurrent: win.currentResolution() === resCard.modelData.res

                                            Layout.fillWidth: true
                                            implicitHeight: 65
                                            radius: 10
                                            color: resCard.isCurrent ? Theme.tileHigh : (resArea.containsMouse ? Theme.tileHigh : Theme.tile)
                                            border.width: resCard.isCurrent ? 1.5 : 1
                                            border.color: resCard.isCurrent ? Theme.primary : Theme.withAlpha(Theme.outline, 0.15)

                                            ColumnLayout {
                                                anchors.centerIn: parent
                                                spacing: 2
                                                Text {
                                                    Layout.alignment: Qt.AlignHCenter
                                                    text: resCard.modelData.res
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 15
                                                    font.weight: Font.Bold
                                                    color: resCard.isCurrent ? Theme.primary : Theme.textColor
                                                }
                                                Text {
                                                    Layout.alignment: Qt.AlignHCenter
                                                    text: resCard.modelData.isNative
                                                        ? Theme.t("monitor.res_native", "Nativa (recomendada)")
                                                        : resCard.modelData.maxHz + " Hz " + Theme.t("monitor.res_max", "máx")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 10
                                                    color: Theme.subtext
                                                }
                                            }

                                            MouseArea {
                                                id: resArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: win.applyMonitorMode(resCard.modelData.res, resCard.modelData.maxHzRaw)
                                            }
                                        }
                                    }
                                }

                                // ---------------------------------------------- taxa de atualização
                                SectionHeader {
                                    title: Theme.t("monitor.hz_title", "Taxa de atualização")
                                    subtitle: Theme.t("monitor.hz_sub", "Quantas imagens a tela desenha por segundo. Valores maiores deixam o movimento mais suave; menores economizam bateria.")
                                }

                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: 4
                                    columnSpacing: 8
                                    rowSpacing: 8

                                    Repeater {
                                        model: win.ratesFor(win.selectedMonitor, win.currentResolution())

                                        delegate: Rectangle {
                                            id: hzCard
                                            required property var modelData
                                            readonly property bool isCurrent: Math.abs(win.currentRefresh() - modelData.hz) < 1

                                            Layout.fillWidth: true
                                            implicitHeight: 65
                                            radius: 10
                                            color: hzCard.isCurrent ? Theme.tileHigh : (hzArea.containsMouse ? Theme.tileHigh : Theme.tile)
                                            border.width: hzCard.isCurrent ? 1.5 : 1
                                            border.color: hzCard.isCurrent ? Theme.primary : Theme.withAlpha(Theme.outline, 0.15)

                                            ColumnLayout {
                                                anchors.centerIn: parent
                                                spacing: 2
                                                Text {
                                                    Layout.alignment: Qt.AlignHCenter
                                                    text: Math.round(modelData.hz) + " Hz"
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 15
                                                    font.weight: Font.Bold
                                                    color: hzCard.isCurrent ? Theme.primary : Theme.textColor
                                                }
                                                Text {
                                                    Layout.alignment: Qt.AlignHCenter
                                                    text: modelData.label
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 10
                                                    color: Theme.subtext
                                                }
                                            }

                                            MouseArea {
                                                id: hzArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: win.applyMonitorMode(win.currentResolution(), modelData.raw)
                                            }
                                        }
                                    }
                                }

                                // -------------------------------------------------- escala
                                SectionHeader {
                                    title: Theme.t("monitor.scale_title", "Escala da interface (zoom)")
                                    subtitle: Theme.t("monitor.scale_sub", "Aumenta o tamanho de janelas, ícones e textos sem mudar a resolução. Útil em telas 2K/4K ou para quem tem dificuldade de leitura.")
                                }

                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: 5
                                    columnSpacing: 8
                                    rowSpacing: 8

                                    Repeater {
                                        model: [
                                            { label: "100%", val: 1.0, desc: Theme.t("monitor.scale_100", "Padrão (1080p)") },
                                            { label: "125%", val: 1.25, desc: Theme.t("monitor.scale_125", "Médio (2K)") },
                                            { label: "150%", val: 1.5, desc: Theme.t("monitor.scale_150", "Grande (HiDPI)") },
                                            { label: "175%", val: 1.75, desc: Theme.t("monitor.scale_175", "Ultra") },
                                            { label: "200%", val: 2.0, desc: Theme.t("monitor.scale_200", "4K / TV") }
                                        ]

                                        delegate: Rectangle {
                                            id: scaleCard
                                            required property var modelData
                                            readonly property bool isCurrent: Math.abs(win.currentScale() - scaleCard.modelData.val) < 0.05

                                            Layout.fillWidth: true
                                            implicitHeight: 65
                                            radius: 10
                                            color: scaleCard.isCurrent ? Theme.tileHigh : (scaleArea.containsMouse ? Theme.tileHigh : Theme.tile)
                                            border.width: scaleCard.isCurrent ? 1.5 : 1
                                            border.color: scaleCard.isCurrent ? Theme.primary : Theme.withAlpha(Theme.outline, 0.15)

                                            ColumnLayout {
                                                anchors.centerIn: parent
                                                spacing: 2
                                                Text {
                                                    Layout.alignment: Qt.AlignHCenter
                                                    text: scaleCard.modelData.label
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 15
                                                    font.weight: Font.Bold
                                                    color: scaleCard.isCurrent ? Theme.primary : Theme.textColor
                                                }
                                                Text {
                                                    Layout.alignment: Qt.AlignHCenter
                                                    text: scaleCard.modelData.desc
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 10
                                                    color: Theme.subtext
                                                }
                                            }

                                            MouseArea {
                                                id: scaleArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: win.applyMonitorScale(scaleCard.modelData.val)
                                            }
                                        }
                                    }
                                }

                                // -------------------------------------------------- rotação
                                SectionHeader {
                                    title: Theme.t("monitor.rotation_title", "Rotação da tela")
                                    subtitle: Theme.t("monitor.rotation_sub", "Gira a imagem — para monitores de pé (vertical) ou telas montadas de lado.")
                                }

                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: 4
                                    columnSpacing: 8
                                    rowSpacing: 8

                                    Repeater {
                                        model: [
                                            { label: Theme.t("monitor.rot_0", "Normal"), val: 0, icon: Theme.icons.monitor },
                                            { label: Theme.t("monitor.rot_1", "90° (vertical)"), val: 1, icon: Theme.icons.laptop },
                                            { label: Theme.t("monitor.rot_2", "180° (invertida)"), val: 2, icon: Theme.icons.monitor },
                                            { label: Theme.t("monitor.rot_3", "270° (vertical)"), val: 3, icon: Theme.icons.laptop }
                                        ]

                                        delegate: Rectangle {
                                            id: rotCard
                                            required property var modelData
                                            readonly property bool isCurrent: win.currentTransform() === rotCard.modelData.val

                                            Layout.fillWidth: true
                                            implicitHeight: 58
                                            radius: 10
                                            color: rotCard.isCurrent ? Theme.tileHigh : (rotArea.containsMouse ? Theme.tileHigh : Theme.tile)
                                            border.width: rotCard.isCurrent ? 1.5 : 1
                                            border.color: rotCard.isCurrent ? Theme.primary : Theme.withAlpha(Theme.outline, 0.15)

                                            RowLayout {
                                                anchors.centerIn: parent
                                                spacing: 8
                                                Text {
                                                    text: rotCard.modelData.icon
                                                    font.family: Theme.iconFontFamily
                                                    font.pixelSize: 17
                                                    rotation: rotCard.modelData.val * 90
                                                    color: rotCard.isCurrent ? Theme.primary : Theme.subtext
                                                }
                                                Text {
                                                    text: rotCard.modelData.label
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 12
                                                    font.weight: rotCard.isCurrent ? Font.Bold : Font.Normal
                                                    color: rotCard.isCurrent ? Theme.primary : Theme.textColor
                                                }
                                            }

                                            MouseArea {
                                                id: rotArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: win.applyMonitorTransform(rotCard.modelData.val)
                                            }
                                        }
                                    }
                                }

                                // -------------------------------------------------- várias telas
                                GroupLabel {
                                    visible: win.monitorsData.length > 1
                                    text: Theme.t("monitor.multi_title", "Várias telas")
                                }
                                OptionGroup {
                                    visible: win.monitorsData.length > 1
                                    OptionRow {
                                        title: Theme.t("monitor.multi_mode_title", "Como usar as telas")
                                        subtitle: Theme.t("monitor.multi_mode_sub", "Só a primeira tela, duplicar, estender ou só a segunda tela. Atalho: Super + P.")
                                        ActionBtn {
                                            text: Theme.t("monitor.multi_mode_btn", "Escolher")
                                            minWidth: 0
                                            onClicked: {
                                                win.open = false;
                                                Quickshell.execDetached(["qs", "ipc", "call", "displaymode", "open"]);
                                            }
                                        }
                                    }
                                    RowDivider {}
                                    OptionRow {
                                        title: Theme.t("monitor.multi_primary_title", "Tela principal")
                                        subtitle: Theme.t("monitor.multi_primary_sub", "Onde ficam as notificações e os widgets, e onde os painéis aparecem antes de abrir em outra tela. As workspaces dela são as primeiras.")
                                        Segmented {
                                            options: win.monitorsData.map(m => ({ value: m.name, label: m.name }))
                                            current: win.primaryMonitor
                                            onPicked: v => {
                                                win.primaryMonitor = v;
                                                Quickshell.execDetached(["rice-monitors", "primary", v]);
                                                win.showToast(Theme.t("monitor.multi_primary_toast", "Tela principal: %1").replace("%1", v));
                                            }
                                        }
                                    }
                                    RowDivider {}
                                    OptionRow {
                                        title: Theme.t("monitor.multi_pos_title", "Posição desta tela")
                                        subtitle: Theme.t("monitor.multi_pos_sub", "Em relação às outras telas. Vale para a tela escolhida acima.")
                                        Segmented {
                                            options: [
                                                { value: "auto", label: Theme.t("monitor.multi_pos_auto", "Automática") },
                                                { value: "auto-left", label: Theme.t("monitor.multi_pos_left", "Esquerda") },
                                                { value: "auto-right", label: Theme.t("monitor.multi_pos_right", "Direita") },
                                                { value: "auto-up", label: Theme.t("monitor.multi_pos_up", "Acima") },
                                                { value: "auto-down", label: Theme.t("monitor.multi_pos_down", "Abaixo") }
                                            ]
                                            // "auto-center-x" mostra a mesma direção; o centro é a opção abaixo.
                                            current: win.monPos(win.selectedMonitor).replace("center-", "")
                                            onPicked: v => {
                                                const centered = win.monPos(win.selectedMonitor).indexOf("center-") >= 0;
                                                const pos = centered && v !== "auto" ? v.replace("auto-", "auto-center-") : v;
                                                win.setMonPref(win.selectedMonitor, "position", pos);
                                                Quickshell.execDetached(["rice-monitors", "position", win.selectedMonitor, pos]);
                                                monitorReloadTimer.restart();
                                            }
                                        }
                                    }
                                    RowDivider {}
                                    OptionToggle {
                                        title: Theme.t("monitor.multi_center_title", "Alinhar pelo centro")
                                        subtitle: Theme.t("monitor.multi_center_sub", "O cursor só passa de uma tela para a outra onde as bordas se encostam. Centralizado, essa faixa fica no meio da tela maior em vez de no topo. Super + X leva o mouse para a outra tela de qualquer lugar.")
                                        checked: win.monPos(win.selectedMonitor).indexOf("center-") >= 0
                                        onToggled: nv => {
                                            let dir = win.monPos(win.selectedMonitor).replace("center-", "");
                                            if (dir === "auto") dir = "auto-right";
                                            const pos = nv ? dir.replace("auto-", "auto-center-") : dir;
                                            win.setMonPref(win.selectedMonitor, "position", pos);
                                            Quickshell.execDetached(["rice-monitors", "position", win.selectedMonitor, pos]);
                                            monitorReloadTimer.restart();
                                        }
                                    }
                                    RowDivider {}
                                    OptionToggle {
                                        title: Theme.t("monitor.multi_perws_title", "Workspaces por tela")
                                        subtitle: Theme.t("monitor.multi_perws_sub", "Cada tela com a sua série 1–10; Super + número, setas e roda do mouse agem na tela com foco. Desligado, a numeração é uma só para todas.")
                                        checked: win.perMonitorWs
                                        onToggled: nv => {
                                            win.perMonitorWs = nv;
                                            Quickshell.execDetached(["rice-monitors", "per-monitor", nv ? "true" : "false"]);
                                        }
                                    }
                                    RowDivider {}
                                    OptionToggle {
                                        title: Theme.t("monitor.multi_half_title", "Janela única ocupa só uma parte")
                                        subtitle: Theme.t("monitor.multi_half_sub", "Para telas grandes ou em pé: com uma janela só nesta tela, ela fica na parte de cima e o resto fica livre. Com duas ou mais, a tela é dividida normalmente. Super + F deixa em tela cheia.")
                                        checked: win.monHalf(win.selectedMonitor) > 0
                                        onToggled: nv => {
                                            const f = nv ? 0.5 : 0;
                                            win.setMonPref(win.selectedMonitor, "half_window", f);
                                            Quickshell.execDetached(["rice-monitors", "half", win.selectedMonitor, String(f)]);
                                        }
                                    }
                                    RowDivider { visible: win.monHalf(win.selectedMonitor) > 0 }
                                    OptionRow {
                                        visible: win.monHalf(win.selectedMonitor) > 0
                                        title: Theme.t("monitor.multi_half_size", "Tamanho da janela")
                                        Segmented {
                                            options: [
                                                { value: 0.333, label: Theme.t("monitor.multi_half_third", "Um terço") },
                                                { value: 0.5, label: Theme.t("monitor.multi_half_half", "Metade") },
                                                { value: 0.667, label: Theme.t("monitor.multi_half_two_thirds", "Dois terços") }
                                            ]
                                            current: win.monHalf(win.selectedMonitor)
                                            onPicked: v => {
                                                win.setMonPref(win.selectedMonitor, "half_window", v);
                                                Quickshell.execDetached(["rice-monitors", "half", win.selectedMonitor, String(v)]);
                                            }
                                        }
                                    }
                                }

                                // -------------------------------------------------- VRR
                                SectionHeader {
                                    title: Theme.t("monitor.sync_title", "Sincronização & tearing")
                                    subtitle: Theme.t("monitor.sync_sub", "Elimina cortes visuais (tearing) adaptando os frames à taxa do monitor")
                                }

                                CfgToggle {
                                    title: Theme.t("monitor.vrr_title", "Taxa adaptativa (VRR / FreeSync)")
                                    subtitle: Theme.t("monitor.vrr_desc", "Ajusta a taxa do monitor conforme os FPS do jogo. Em alguns painéis causa piscadas com a tela ociosa.")
                                    checked: win.vrrEnabled
                                    onToggled: nv => {
                                        win.vrrEnabled = nv;
                                        Quickshell.execDetached(["rice-hypr-prefs", "set", "vrr", nv ? "1" : "0"]);
                                        win.showToast(nv ? Theme.t("monitor.vrr_toast_on", "Taxa adaptativa ativada") : Theme.t("monitor.vrr_toast_off", "Taxa adaptativa desativada"));
                                    }
                                }

                                // -------------------------------------------------- brilho
                                SectionHeader {
                                    visible: win.selectedHasBrightness
                                    title: Theme.t("monitor.brightness_section", "Brilho do painel")
                                    subtitle: win.selectedExternal
                                        ? Theme.t("monitor.brightness_section_sub_ext", "Brilho do próprio monitor, ajustado pelo cabo (DDC/CI)")
                                        : Theme.t("monitor.brightness_section_sub", "Ajuste da iluminação da tela interna (backlight)")
                                }

                                CfgSlider {
                                    visible: win.selectedHasBrightness
                                    title: Theme.t("monitor.brightness_slider", "Nível de brilho")
                                    minVal: 5; maxVal: 100; value: win.screenBrightness; unit: "%"
                                    onChanged: newVal => {
                                        win.screenBrightness = Math.round(newVal);
                                        debounceTimer.exec(() => {
                                            Quickshell.execDetached(["rice-brightness", "set", String(win.screenBrightness), win.selectedMonitor]);
                                        });
                                    }
                                }

                                // -------------------------------------------------- reverter
                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.topMargin: 4
                                    spacing: 10

                                    ActionBtn {
                                        icon: Theme.icons.restore
                                        text: Theme.t("monitor.auto_btn", "Voltar à configuração automática desta tela")
                                        onClicked: {
                                            Quickshell.execDetached(["rice-hypr-prefs", "monitor-forget", win.selectedMonitor]);
                                            win.showToast(Theme.t("monitor.auto_toast", "Configuração automática restaurada"));
                                            monitorReloadTimer.restart();
                                        }
                                    }
                                    Item { Layout.fillWidth: true }
                                }
                            }
                        }

                        // ==================== ABA 4: ÁUDIO & SOM ====================
                        Flickable {
                            anchors.fill: parent
                            visible: win.currentTab === 4
                            contentHeight: audioCol.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: PanelScroll {}

                            ColumnLayout {
                                id: audioCol
                                width: parent.width - 18   // faixa da barra de rolagem
                                spacing: 16

                                SectionHeader {
                                    title: Theme.t("audio.section_out", "Dispositivo de Saída de Áudio (Alto-falantes / Fones)")
                                    subtitle: Theme.t("audio.section_out_sub", "Clique para definir onde o som dos programas deve tocar")
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Repeater {
                                        model: win.audioData.sinks || []
                                        delegate: Rectangle {
                                            id: sinkCard
                                            required property var modelData
                                            Layout.fillWidth: true
                                            implicitHeight: 63
                                            radius: 10
                                            color: sinkCard.modelData.is_default ? Theme.tileHigh : (sinkArea.containsMouse ? Theme.tileHigh : Theme.tile)
                                            border.width: sinkCard.modelData.is_default ? 1.5 : 0
                                            border.color: Theme.primary

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.margins: 12
                                                spacing: 12

                                                Text {
                                                    text: sinkCard.modelData.is_default ? Theme.icons.volHigh : Theme.icons.headphones
                                                    font.family: Theme.iconFontFamily
                                                    font.pixelSize: 22
                                                    color: sinkCard.modelData.is_default ? Theme.primary : Theme.subtext
                                                }

                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 1
                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: sinkCard.modelData.description
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 13
                                                        font.weight: sinkCard.modelData.is_default ? Font.DemiBold : Font.Normal
                                                        color: Theme.textColor
                                                    }
                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: sinkCard.modelData.is_default ? Theme.t("audio.default_active", "Dispositivo Padrão Ativo") + " · " + sinkCard.modelData.volume + "%" : Theme.t("audio.click_select", "Clique para selecionar")
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 11
                                                        color: sinkCard.modelData.is_default ? Theme.primary : Theme.subtext
                                                    }
                                                }

                                                Rectangle {
                                                    visible: sinkCard.modelData.is_default
                                                    implicitHeight: 22
                                                    implicitWidth: 70
                                                    radius: 11
                                                    color: Theme.primary
                                                    Text {
                                                        anchors.centerIn: parent
                                                        text: Theme.t("common.active", "Ativo")
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 11
                                                        font.weight: Font.Bold
                                                        color: Theme.background
                                                    }
                                                }
                                            }

                                            MouseArea {
                                                id: sinkArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    Quickshell.execDetached(["rice-audio", "set-sink", sinkCard.modelData.name]);
                                                    win.showToast(Theme.t("toast.output_changed", "Saída alterada: ") + sinkCard.modelData.description);
                                                    audioRefreshTimer.restart();
                                                }
                                            }
                                        }
                                    }
                                }

                                CfgSlider {
                                    title: Theme.t("audio.vol_out", "Volume Geral da Saída Padrão")
                                    minVal: 0; maxVal: Math.round(AudioPrefs.maxVolume * 100); value: win.sinkShown; unit: "%"
                                    onChanged: newVal => {
                                        win.sinkLocal = Math.round(newVal);
                                        sinkSettle.restart();
                                        if (win.pwSink && win.pwSink.audio) win.pwSink.audio.volume = win.sinkLocal / 100;
                                    }
                                }

                                OptionGroup {
                                    OptionToggle {
                                        title: Theme.t("audio.boost", "Permitir volume acima de 100%")
                                        subtitle: Theme.t("audio.boost_sub", "Vai até 150%. Acima de 100% o som é amplificado por software: pode distorcer e, no volume alto, forçar os alto-falantes.")
                                        checked: AudioPrefs.maxVolume > 1
                                        onToggled: nv => {
                                            AudioPrefs.setMax(nv ? 150 : 100);
                                            if (!nv && win.pwSink && win.pwSink.audio && win.pwSink.audio.volume > 1)
                                                win.pwSink.audio.volume = 1;
                                        }
                                    }
                                }

                                SectionHeader {
                                    title: Theme.t("audio.section_in", "Dispositivo de Entrada de Áudio (Microfone)")
                                    subtitle: Theme.t("audio.section_in_sub", "Selecione o microfone ativo para jogos, Discord e gravações")
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Repeater {
                                        model: win.audioData.sources || []
                                        delegate: Rectangle {
                                            id: sourceCard
                                            required property var modelData
                                            Layout.fillWidth: true
                                            implicitHeight: 63
                                            radius: 10
                                            color: sourceCard.modelData.is_default ? Theme.tileHigh : (sourceArea.containsMouse ? Theme.tileHigh : Theme.tile)
                                            border.width: sourceCard.modelData.is_default ? 1.5 : 0
                                            border.color: Theme.primary

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.margins: 12
                                                spacing: 12

                                                Text {
                                                    text: Theme.icons.mic
                                                    font.family: Theme.iconFontFamily
                                                    font.pixelSize: 22
                                                    color: sourceCard.modelData.is_default ? Theme.primary : Theme.subtext
                                                }

                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 1
                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: sourceCard.modelData.description
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 13
                                                        font.weight: sourceCard.modelData.is_default ? Font.DemiBold : Font.Normal
                                                        color: Theme.textColor
                                                    }
                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: sourceCard.modelData.is_default ? Theme.t("audio.default_in_active", "Microfone Padrão Ativo") + " · " + sourceCard.modelData.volume + "%" : Theme.t("audio.click_select", "Clique para selecionar")
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 11
                                                        color: sourceCard.modelData.is_default ? Theme.primary : Theme.subtext
                                                    }
                                                }

                                                Rectangle {
                                                    visible: sourceCard.modelData.is_default
                                                    implicitHeight: 22
                                                    implicitWidth: 70
                                                    radius: 11
                                                    color: Theme.primary
                                                    Text {
                                                        anchors.centerIn: parent
                                                        text: Theme.t("common.active", "Ativo")
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 11
                                                        font.weight: Font.Bold
                                                        color: Theme.background
                                                    }
                                                }
                                            }

                                            MouseArea {
                                                id: sourceArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    Quickshell.execDetached(["rice-audio", "set-source", sourceCard.modelData.name]);
                                                    win.showToast(Theme.t("toast.mic_changed", "Microfone alterado: ") + sourceCard.modelData.description);
                                                    audioRefreshTimer.restart();
                                                }
                                            }
                                        }
                                    }
                                }

                                CfgSlider {
                                    title: Theme.t("audio.vol_in", "Volume / Sensibilidade do Microfone")
                                    minVal: 0; maxVal: 150; value: win.audioData.source_volume || 0; unit: "%"
                                    onChanged: newVal => {
                                        win.audioData = Object.assign({}, win.audioData, { source_volume: Math.round(newVal) });
                                        debounceTimer.exec(() => {
                                            Quickshell.execDetached(["rice-audio", "set-source-volume", String(win.audioData.source_volume)]);
                                        });
                                    }
                                }

                                SectionHeader {
                                    title: Theme.t("audio.diag_title", "Teste & Diagnóstico")
                                    subtitle: Theme.t("audio.diag_sub", "Verifique se os canais de áudio estão funcionando perfeitamente")
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12
                                    ActionBtn {
                                        icon: Theme.icons.speaker
                                        text: Theme.t("audio.test_btn", "Testar Alto-falantes (Esquerdo / Direito)")
                                        primary: true
                                        onClicked: {
                                            Quickshell.execDetached(["rice-audio", "test"]);
                                            win.showToast(Theme.t("toast.stereo_test", "Reproduzindo teste estéreo..."));
                                        }
                                    }
                                    ActionBtn {
                                        icon: Theme.icons.refresh
                                        text: Theme.t("audio.restart_btn", "Reiniciar PipeWire")
                                        onClicked: {
                                            Quickshell.execDetached(["rice-maintenance", "audio"]);
                                            win.showToast(Theme.t("toast.audio_restart", "Reiniciando áudio..."));
                                            audioRefreshTimer.restart();
                                        }
                                    }
                                    Item { Layout.fillWidth: true }
                                }
                                Timer {
                                    id: audioRefreshTimer
                                    interval: 800
                                    onTriggered: loadAudioProc.running = true
                                }
                            }
                        }

                        // ==================== ABA 5: TECLADO & MOUSE ====================
                        Flickable {
                            id: inputFlickable
                            anchors.fill: parent
                            visible: win.currentTab === 5
                            contentHeight: inputCol.implicitHeight + 40
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: PanelScroll {}

                            WheelHandler {
                                onWheel: event => {
                                    inputFlickable.contentY = Math.max(0, Math.min(inputFlickable.contentHeight - inputFlickable.height, inputFlickable.contentY - event.angleDelta.y));
                                }
                            }

                            ColumnLayout {
                                id: inputCol
                                width: parent.width - 18   // faixa da barra de rolagem
                                spacing: 16

                                SectionHeader {
                                    title: Theme.t("input.kb_title", "Disposição do teclado")
                                    subtitle: Theme.t("input.kb_sub", "Muda o mapa de teclas na hora, sem reiniciar a sessão. O padrão vem do idioma escolhido na instalação do sistema.")
                                }

                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: 4
                                    columnSpacing: 8
                                    rowSpacing: 8

                                    Repeater {
                                        // Antes só existiam dois cartões fixos (ABNT2 e US
                                        // Internacional): quem instalasse o rice com teclado
                                        // de outro país não tinha como escolher o seu.
                                        model: [
                                            { flag: "🇧🇷", layout: "br",  variant: "",      name: Theme.t("input.kb_br", "Português (ABNT2)"),      desc: Theme.t("input.kb_br_desc", "Tecla Ç dedicada") },
                                            { flag: "🇺🇸", layout: "us",  variant: "intl",  name: Theme.t("input.kb_us", "Inglês Internacional"),   desc: Theme.t("input.kb_us_desc", "Acentos por tecla morta") },
                                            { flag: "🇺🇸", layout: "us",  variant: "",      name: Theme.t("input.kb_us_plain", "Inglês (US)"),      desc: Theme.t("input.kb_us_plain_desc", "Sem acentuação") },
                                            { flag: "🇵🇹", layout: "pt",  variant: "",      name: Theme.t("input.kb_pt", "Português (Portugal)"),   desc: "" },
                                            { flag: "🇪🇸", layout: "es",  variant: "",      name: Theme.t("input.kb_es", "Espanhol"),               desc: "" },
                                            { flag: "🇫🇷", layout: "fr",  variant: "",      name: Theme.t("input.kb_fr", "Francês (AZERTY)"),       desc: "" },
                                            { flag: "🇩🇪", layout: "de",  variant: "",      name: Theme.t("input.kb_de", "Alemão (QWERTZ)"),        desc: "" },
                                            { flag: "🇮🇹", layout: "it",  variant: "",      name: Theme.t("input.kb_it", "Italiano"),               desc: "" },
                                            { flag: "🇬🇧", layout: "gb",  variant: "",      name: Theme.t("input.kb_gb", "Inglês (Reino Unido)"),   desc: "" },
                                            { flag: "🇱🇦", layout: "latam", variant: "",   name: Theme.t("input.kb_latam", "Espanhol (Latino)"),   desc: "" }
                                        ]

                                        delegate: Rectangle {
                                            id: kbCard
                                            required property var modelData
                                            readonly property bool isCurrent: win.kbLayout === kbCard.modelData.layout
                                                && (win.kbVariant || "") === kbCard.modelData.variant

                                            Layout.fillWidth: true
                                            implicitHeight: 65
                                            radius: 10
                                            color: kbCard.isCurrent ? Theme.tileHigh : (kbArea.containsMouse ? Theme.tileHigh : Theme.tile)
                                            border.width: kbCard.isCurrent ? 1.5 : 1
                                            border.color: kbCard.isCurrent ? Theme.primary : Theme.withAlpha(Theme.outline, 0.15)

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.margins: 10
                                                spacing: 10

                                                Text { text: kbCard.modelData.flag; font.pixelSize: 21 }

                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 1
                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: kbCard.modelData.name
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 12
                                                        font.weight: Font.DemiBold
                                                        color: kbCard.isCurrent ? Theme.primary : Theme.textColor
                                                        elide: Text.ElideRight
                                                    }
                                                    Text {
                                                        Layout.fillWidth: true
                                                        visible: kbCard.modelData.desc !== ""
                                                        text: kbCard.modelData.desc
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 10
                                                        color: Theme.subtext
                                                        elide: Text.ElideRight
                                                    }
                                                }
                                            }

                                            MouseArea {
                                                id: kbArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    win.kbLayout = kbCard.modelData.layout;
                                                    win.kbVariant = kbCard.modelData.variant;
                                                    Quickshell.execDetached(["rice-hypr-prefs", "set", "kb_layout", kbCard.modelData.layout]);
                                                    Quickshell.execDetached(["rice-hypr-prefs", "set", "kb_variant", kbCard.modelData.variant]);
                                                    win.showToast(Theme.t("input.kb_toast", "Teclado alterado para ") + kbCard.modelData.name);
                                                }
                                            }
                                        }
                                    }
                                }

                                // ---------------------------------------- repetição de teclas
                                SectionHeader {
                                    title: Theme.t("input.repeat_title", "Repetição de teclas")
                                    subtitle: Theme.t("input.repeat_sub", "Quanto tempo segurando uma tecla até ela começar a repetir, e com que velocidade repete.")
                                }

                                CfgSlider {
                                    title: Theme.t("input.repeat_delay", "Espera até começar a repetir")
                                    minVal: 200; maxVal: 1000; value: win.repeatDelay; unit: " ms"
                                    onChanged: newVal => {
                                        win.repeatDelay = Math.round(newVal);
                                        debounceTimer.exec(() => {
                                            Quickshell.execDetached(["rice-hypr-prefs", "set", "repeat_delay", String(win.repeatDelay)]);
                                        });
                                    }
                                }

                                CfgSlider {
                                    title: Theme.t("input.repeat_rate", "Velocidade da repetição")
                                    minVal: 10; maxVal: 60; value: win.repeatRate; unit: Theme.t("input.repeat_unit", " por segundo")
                                    onChanged: newVal => {
                                        win.repeatRate = Math.round(newVal);
                                        debounceTimer.exec(() => {
                                            Quickshell.execDetached(["rice-hypr-prefs", "set", "repeat_rate", String(win.repeatRate)]);
                                        });
                                    }
                                }

                                // ---------------------------------------------- touchpad
                                SectionHeader {
                                    visible: win.hasTouchpad
                                    title: Theme.t("input.touchpad_title", "Touchpad")
                                    subtitle: Theme.t("input.touchpad_sub", "Ajustes do painel sensível do notebook")
                                }

                                CfgToggle {
                                    visible: win.hasTouchpad
                                    title: Theme.t("input.touchpad_tap", "Tocar para clicar")
                                    subtitle: Theme.t("input.touchpad_tap_desc", "Um toque leve no touchpad já conta como clique, sem precisar pressionar.")
                                    checked: win.touchpadTap
                                    onToggled: nv => {
                                        win.touchpadTap = nv;
                                        Quickshell.execDetached(["rice-hypr-prefs", "set", "touchpad_tap", nv ? "true" : "false"]);
                                    }
                                }

                                CfgToggle {
                                    visible: win.hasTouchpad
                                    title: Theme.t("input.touchpad_natural", "Rolagem natural")
                                    subtitle: Theme.t("input.touchpad_natural_desc", "A página acompanha o movimento dos dedos, como no celular.")
                                    checked: win.touchpadNatural
                                    onToggled: nv => {
                                        win.touchpadNatural = nv;
                                        Quickshell.execDetached(["rice-hypr-prefs", "set", "touchpad_natural_scroll", nv ? "true" : "false"]);
                                    }
                                }

                                CfgToggle {
                                    visible: win.hasTouchpad
                                    title: Theme.t("input.touchpad_dwt", "Desativar enquanto digita")
                                    subtitle: Theme.t("input.touchpad_dwt_desc", "Evita cliques acidentais com a palma da mão durante a digitação.")
                                    checked: win.touchpadDwt
                                    onToggled: nv => {
                                        win.touchpadDwt = nv;
                                        Quickshell.execDetached(["rice-hypr-prefs", "set", "touchpad_dwt", nv ? "true" : "false"]);
                                    }
                                }

                                SectionHeader {
                                    title: Theme.t("input.mouse_sens_title", "Sensibilidade & Velocidade do Mouse")
                                    subtitle: Theme.t("input.mouse_sens_sub", "Ajuste preciso de -1.0 a +1.0 (0.0 = velocidade nativa do sensor)")
                                }

                                CfgSlider {
                                    title: Theme.t("input.mouse_speed", "Velocidade do Ponteiro")
                                    minVal: -1.0; maxVal: 1.0; value: win.mouseSensitivity; decimals: 2
                                    onChanged: newVal => {
                                        win.mouseSensitivity = newVal;
                                        debounceTimer.exec(() => {
                                            Quickshell.execDetached(["rice-hypr-prefs", "set", "mouse_sensitivity", String(win.mouseSensitivity)]);
                                        });
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    ActionBtn {
                                        icon: Theme.icons.refresh
                                        text: Theme.t("input.mouse_reset", "Redefinir Sensibilidade Neutra (0.0)")
                                        onClicked: {
                                            win.mouseSensitivity = 0.0;
                                            Quickshell.execDetached(["rice-hypr-prefs", "set", "mouse_sensitivity", "0.0"]);
                                            win.showToast(Theme.t("toast.sens_reset", "Sensibilidade redefinida para 0.0"));
                                        }
                                    }
                                    Item { Layout.fillWidth: true }
                                }

                                SectionHeader {
                                    title: Theme.t("input.mouse_accel_title", "Perfil de Aceleração do Mouse")
                                    subtitle: Theme.t("input.mouse_accel_sub", "Flat elimina aceleração (ideal para mira em jogos); Adaptativo acelera com movimentos rápidos")
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 64
                                        radius: 12
                                        color: win.mouseAccel === "flat" ? Theme.tileHigh : (flatArea.containsMouse ? Theme.tileHigh : Theme.tile)
                                        border.width: win.mouseAccel === "flat" ? 1.5 : 0
                                        border.color: Theme.primary

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.margins: 12
                                            spacing: 12
                                            Text {
                                                text: Theme.icons.gamepad
                                                font.family: Theme.iconFontFamily
                                                font.pixelSize: 25
                                                color: win.mouseAccel === "flat" ? Theme.primary : Theme.subtext
                                            }
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 1
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: Theme.t("input.accel_flat", "Flat (Sem Aceleração - 1:1)")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 15
                                                    font.weight: Font.DemiBold
                                                    color: Theme.textColor
                                                }
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: Theme.t("input.accel_flat_desc", "Movimento previsível e consistente. Essencial para jogos (FPS).")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 11
                                                    color: Theme.subtext
                                                }
                                            }
                                        }

                                        MouseArea {
                                            id: flatArea
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                win.mouseAccel = "flat";
                                                Quickshell.execDetached(["rice-hypr-prefs", "set", "mouse_accel", "flat"]);
                                                win.showToast(Theme.t("toast.mouse_flat", "Perfil de mouse: Flat (Sem aceleração)"));
                                            }
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 64
                                        radius: 12
                                        color: win.mouseAccel === "adaptive" ? Theme.tileHigh : (adaptArea.containsMouse ? Theme.tileHigh : Theme.tile)
                                        border.width: win.mouseAccel === "adaptive" ? 1.5 : 0
                                        border.color: Theme.primary

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.margins: 12
                                            spacing: 12
                                            Text {
                                                text: Theme.icons.cursor
                                                font.family: Theme.iconFontFamily
                                                font.pixelSize: 25
                                                color: win.mouseAccel === "adaptive" ? Theme.primary : Theme.subtext
                                            }
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 1
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: Theme.t("input.accel_adapt", "Adaptativo (Com Aceleração)")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 15
                                                    font.weight: Font.DemiBold
                                                    color: Theme.textColor
                                                }
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: Theme.t("input.accel_adapt_desc", "Aumenta a velocidade em gestos rápidos. Padrão confortável.")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 11
                                                    color: Theme.subtext
                                                }
                                            }
                                        }

                                        MouseArea {
                                            id: adaptArea
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                win.mouseAccel = "adaptive";
                                                Quickshell.execDetached(["rice-hypr-prefs", "set", "mouse_accel", "adaptive"]);
                                                win.showToast(Theme.t("toast.mouse_adaptive", "Perfil de mouse: Adaptativo"));
                                            }
                                        }
                                    }
                                }

                                SectionHeader {
                                    title: Theme.t("input.boot_title", "Comportamento de Inicialização")
                                    subtitle: Theme.t("input.boot_sub", "Opções de inicialização automática de hardware")
                                }

                                CfgToggle {
                                    title: Theme.t("input.numlock_title", "NumLock Ativado no Boot")
                                    subtitle: Theme.t("input.numlock_desc", "Habilita o teclado numérico automaticamente assim que a sessão do Hyprland inicia.")
                                    checked: win.numlock
                                    onToggled: nv => {
                                        win.numlock = nv;
                                        Quickshell.execDetached(["rice-hypr-prefs", "set", "numlock", String(nv)]);
                                        win.showToast(nv ? Theme.t("kb.numlock_on", "NumLock ativado por padrão") : Theme.t("kb.numlock_off", "NumLock desativado por padrão"));
                                    }
                                }

                                // Cursor do mouse (rice-cursor): tema + tamanho com aplicação ao vivo
                                GroupLabel { text: Theme.t("cursor.group", "Cursor do mouse") }
                                OptionGroup {
                                    OptionRow {
                                        title: Theme.t("cursor.size_title", "Tamanho do cursor")
                                        subtitle: Theme.t("cursor.size_sub", "Aplica na hora no Hyprland e nos apps KDE/GTK.")
                                        Segmented {
                                            options: [16, 20, 24, 28, 32, 36, 48].map(sz => ({ value: sz, label: String(sz) }))
                                            current: win.cursorSize
                                            onPicked: v => win.applyCursor(win.cursorTheme, v)
                                        }
                                    }
                                    RowDivider {}
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.margins: 12
                                        spacing: 8
                                        RowLayout {
                                            Layout.fillWidth: true
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                Text {
                                                    Layout.alignment: Qt.AlignLeft
                                                    text: Theme.t("cursor.theme_title", "Tema do cursor")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 13
                                                    font.weight: Font.Medium
                                                    color: Theme.textColor
                                                }
                                                Text {
                                                    Layout.alignment: Qt.AlignLeft
                                                    text: Theme.t("cursor.theme_sub", "Temas instalados em ~/.icons e /usr/share/icons. O padrão do rice é Bibata-Modern-Ice.")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 11
                                                    color: Theme.subtext
                                                    wrapMode: Text.WordWrap
                                                    Layout.fillWidth: true
                                                }
                                            }
                                            ActionBtn {
                                                visible: win.cursorHasBibata && win.cursorTheme !== "Bibata-Modern-Ice"
                                                text: Theme.t("cursor.use_bibata", "Usar Bibata-Modern-Ice")
                                                onClicked: win.applyCursor("Bibata-Modern-Ice", win.cursorSize)
                                            }
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            Repeater {
                                                model: win.cursorThemes
                                                delegate: UiButton {
                                                    id: curBtn
                                                    required property string modelData
                                                    text: curBtn.modelData
                                                    active: win.cursorTheme === curBtn.modelData
                                                    onClicked: win.applyCursor(curBtn.modelData, win.cursorSize)
                                                }
                                            }
                                        }
                                    }
                                }

                            }
                        }

                        // ==================== ABA 6: ENERGIA & BATERIA ====================
                        Flickable {
                            anchors.fill: parent
                            visible: win.currentTab === 6
                            contentHeight: powerCol.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: PanelScroll {}

                            ColumnLayout {
                                id: powerCol
                                width: parent.width - 18   // faixa da barra de rolagem
                                spacing: 16

                                // Modo PC Fraco / Economia em 1 clique
                                UiCard {
                                    Layout.fillWidth: true
                                    padding: 14

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 12

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Text {
                                                Layout.fillWidth: true
                                                Layout.alignment: Qt.AlignLeft
                                                text: Theme.t("power.lowend_title", "Modo PC Fraco / Máxima Fluidez")
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 13
                                                font.weight: Font.DemiBold
                                                color: Theme.textColor
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                Layout.alignment: Qt.AlignLeft
                                                text: Theme.t("power.lowend_desc", "Desliga desfoque (blur) e pausa vídeo de fundo para máxima responsividade em GPU integrada ou bateria.")
                                                wrapMode: Text.WordWrap
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 11
                                                color: Theme.subtext
                                            }
                                        }

                                        UiButton {
                                            icon: Theme.icons.speed
                                            text: Theme.t("power.lowend_on", "Modo leve")
                                            variant: "primary"
                                            onClicked: {
                                                Quickshell.execDetached(["sh", "-c", "rice-blur-toggle off; busctl --user call org.waywallen.waywallen.Daemon /org/waywallen/waywallen/Daemon org.waywallen.waywallen.Daemon1 Pause 2>/dev/null || true"]);
                                                win.showToast(Theme.t("power.lowend_on_toast", "Modo leve ativado (blur desligado e vídeo pausado)"));
                                            }
                                        }
                                        UiButton {
                                            icon: Theme.icons.restore
                                            text: Theme.t("power.lowend_off", "Visual normal")
                                            onClicked: {
                                                Quickshell.execDetached(["sh", "-c", "rice-blur-toggle on; busctl --user call org.waywallen.waywallen.Daemon /org/waywallen/waywallen/Daemon org.waywallen.waywallen.Daemon1 Resume 2>/dev/null || true"]);
                                                win.showToast(Theme.t("power.lowend_off_toast", "Visual completo restaurado"));
                                            }
                                        }
                                    }
                                }

                                SectionHeader {
                                    title: Theme.t("power.section_profile", "Perfil de Desempenho & Energia")
                                    subtitle: Theme.t("power.section_profile_sub", "Ajusta o escalonamento do processador e limites térmicos do sistema")
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    Repeater {
                                        model: [
                                            { id: "performance", name: "Desempenho", icon: Theme.icons.perf, desc: Theme.t("power.prof_perf_desc", "Clocks máximos para jogos e tarefas pesadas") },
                                            { id: "balanced", name: "Equilibrado", icon: Theme.icons.balanced, desc: Theme.t("power.prof_bal_desc", "Balanço inteligente entre fluidez e consumo") },
                                            { id: "power-saver", name: "Economia", icon: Theme.icons.saver, desc: Theme.t("power.prof_saver_desc", "Prioriza autonomia da bateria e silêncio") }
                                        ]
                                        delegate: Rectangle {
                                            id: pCard
                                            required property var modelData
                                            readonly property bool active: win.powerData.profile === pCard.modelData.id
                                            Layout.fillWidth: true
                                            implicitHeight: 74
                                            radius: 12
                                            color: active ? Theme.tileHigh : (pCardArea.containsMouse ? Theme.tileHigh : Theme.tile)
                                            border.width: active ? 1.5 : 0
                                            border.color: Theme.primary

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.margins: 12
                                                spacing: 12

                                                Text {
                                                    text: pCard.modelData.icon
                                                    font.family: Theme.iconFontFamily
                                                    font.pixelSize: 25
                                                    color: pCard.active ? Theme.primary : Theme.subtext
                                                }

                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 2
                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: pCard.modelData.name
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 15
                                                        font.weight: pCard.active ? Font.DemiBold : Font.Normal
                                                        color: Theme.textColor
                                                    }
                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: pCard.modelData.desc
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 11
                                                        color: pCard.active ? Theme.primary : Theme.subtext
                                                    }
                                                }
                                            }

                                            MouseArea {
                                                id: pCardArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    win.powerData.profile = pCard.modelData.id;
                                                    Quickshell.execDetached(["rice-power", "set-profile", pCard.modelData.id]);
                                                    win.showToast(Theme.t("toast.power_profile", "Perfil de energia: ") + pCard.modelData.name);
                                                    powerRefreshTimer.restart();
                                                }
                                            }
                                        }
                                    }
                                }

                                SectionHeader {
                                    visible: win.powerData.has_battery === true
                                    title: Theme.t("power.section_battery", "Saúde & Estatísticas da Bateria")
                                    subtitle: Theme.t("power.section_battery_sub", "Dados de integridade física e ciclos de carga da bateria")
                                }

                                RowLayout {
                                    visible: win.powerData.has_battery === true
                                    Layout.fillWidth: true
                                    spacing: 12

                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 80
                                        radius: 12
                                        color: Theme.tile
                                        border.width: 1
                                        border.color: Theme.withAlpha(Theme.outline, 0.2)

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.margins: 14
                                            spacing: 12
                                            Text { text: Theme.icons.batHealth; font.family: Theme.iconFontFamily; font.pixelSize: 27; color: Theme.primary }
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                Text { text: Theme.t("power.battery_health", "Saúde da Bateria"); font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.subtext }
                                                Text { text: win.powerData.health + "% " + Theme.t("power.capacity", "Capacidade"); font.family: Theme.fontFamily; font.pixelSize: 17; font.weight: Font.Bold; color: Theme.textColor }
                                            }
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 80
                                        radius: 12
                                        color: Theme.tile
                                        border.width: 1
                                        border.color: Theme.withAlpha(Theme.outline, 0.2)

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.margins: 14
                                            spacing: 12
                                            Text { text: Theme.icons.history; font.family: Theme.iconFontFamily; font.pixelSize: 27; color: Theme.secondary }
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                Text { text: Theme.t("power.charge_cycles", "Ciclos de Carga"); font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.subtext }
                                                Text { text: win.powerData.cycles + " " + Theme.t("power.cycles_completed", "Ciclos Completos"); font.family: Theme.fontFamily; font.pixelSize: 17; font.weight: Font.Bold; color: Theme.textColor }
                                            }
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 80
                                        radius: 12
                                        color: Theme.tile
                                        border.width: 1
                                        border.color: Theme.withAlpha(Theme.outline, 0.2)

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.margins: 14
                                            spacing: 12
                                            Text { text: Theme.icons.lightning; font.family: Theme.iconFontFamily; font.pixelSize: 27; color: Theme.primary }
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                Text { text: Theme.t("power.power_status", "Status de Alimentação"); font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.subtext }
                                                Text { text: win.powerData.status + " (" + win.powerData.percent + "%)"; font.family: Theme.fontFamily; font.pixelSize: 16; font.weight: Font.Bold; color: Theme.textColor }
                                            }
                                        }
                                    }
                                }
                                // ------------------------------------------- ociosidade
                                SectionHeader {
                                    title: Theme.t("power.idle_title", "Quando o computador fica parado")
                                    subtitle: Theme.t("power.idle_sub", "Tempo sem mexer no mouse ou no teclado até cada ação acontecer. Escolha \"Nunca\" para desligar a ação.")
                                }

                                Repeater {
                                    model: [
                                        { key: "dim",        title: Theme.t("power.idle_dim", "Escurecer a tela"),      desc: Theme.t("power.idle_dim_desc", "Reduz o brilho pela metade; volta ao normal ao mexer.") },
                                        { key: "screen_off", title: Theme.t("power.idle_screen", "Desligar a tela"),     desc: Theme.t("power.idle_screen_desc", "A tela apaga, o computador continua ligado.") },
                                        { key: "lock",       title: Theme.t("power.idle_lock", "Bloquear a sessão"),     desc: Theme.t("power.idle_lock_desc", "Pede a senha para voltar a usar.") },
                                        { key: "suspend",    title: Theme.t("power.idle_suspend", "Suspender (dormir)"), desc: Theme.t("power.idle_suspend_desc", "Coloca o PC para dormir, gastando quase nada de bateria.") }
                                    ]

                                    delegate: ColumnLayout {
                                        id: idleRow
                                        required property var modelData
                                        Layout.fillWidth: true
                                        Layout.topMargin: 4
                                        spacing: 6

                                        Text {
                                            text: idleRow.modelData.title
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            color: Theme.textColor
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            text: idleRow.modelData.desc
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            color: Theme.subtext
                                            wrapMode: Text.WordWrap
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 6

                                            Repeater {
                                                model: [0, 1, 5, 10, 15, 30, 60]

                                                delegate: Rectangle {
                                                    id: idleChip
                                                    required property var modelData
                                                    readonly property int minutes: idleChip.modelData
                                                    readonly property bool isCurrent: (win.idleValues[idleRow.modelData.key] || 0) === idleChip.minutes

                                                    Layout.fillWidth: true
                                                    implicitHeight: 36
                                                    radius: 8
                                                    color: idleChip.isCurrent ? Theme.tileHigh : (idleChipArea.containsMouse ? Theme.tileHigh : Theme.tile)
                                                    border.width: idleChip.isCurrent ? 1.5 : 1
                                                    border.color: idleChip.isCurrent ? Theme.primary : Theme.withAlpha(Theme.outline, 0.15)

                                                    Text {
                                                        anchors.centerIn: parent
                                                        text: idleChip.minutes === 0
                                                            ? Theme.t("power.idle_never", "Nunca")
                                                            : idleChip.minutes + " min"
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 12
                                                        font.weight: idleChip.isCurrent ? Font.Bold : Font.Normal
                                                        color: idleChip.isCurrent ? Theme.primary : Theme.textColor
                                                    }

                                                    MouseArea {
                                                        id: idleChipArea
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: {
                                                            const next = Object.assign({}, win.idleValues);
                                                            next[idleRow.modelData.key] = idleChip.minutes;
                                                            win.idleValues = next;
                                                            Quickshell.execDetached(["rice-idle", "set", idleRow.modelData.key, String(idleChip.minutes)]);
                                                            win.showToast(idleRow.modelData.title + ": " + (idleChip.minutes === 0
                                                                ? Theme.t("power.idle_never", "Nunca")
                                                                : idleChip.minutes + " min"));
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                Timer {
                                    id: powerRefreshTimer
                                    interval: 800
                                    onTriggered: loadPowerProc.running = true
                                }
                            }
                        }

                        // ==================== ABA 7: INICIALIZAÇÃO / AUTOSTART ====================
                        Flickable {
                            anchors.fill: parent
                            visible: win.currentTab === 7
                            contentHeight: autoCol.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: PanelScroll {}

                            ColumnLayout {
                                id: autoCol
                                width: parent.width - 18   // faixa da barra de rolagem
                                spacing: 16

                                SectionHeader {
                                    title: Theme.t("boot.section_autostart", "Aplicativos na Inicialização do Sistema")
                                    subtitle: Theme.t("boot.section_autostart_sub", "Ative ou desative quais programas abrem sozinhos quando você liga o computador")
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Text {
                                        Layout.fillWidth: true
                                        visible: win.autostartEntries.length === 0
                                        text: Theme.t("boot.empty_autostart", "Nenhum aplicativo configurado para iniciar automaticamente.")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 13
                                        color: Theme.subtext
                                    }

                                    Repeater {
                                        model: win.autostartEntries
                                        delegate: Rectangle {
                                            id: autoCard
                                            required property var modelData
                                            Layout.fillWidth: true
                                            implicitHeight: 63
                                            radius: 10
                                            color: Theme.tile
                                            border.width: 1
                                            border.color: Theme.withAlpha(Theme.outline, 0.2)

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.margins: 12
                                                spacing: 12

                                                Rectangle {
                                                    implicitWidth: 36
                                                    implicitHeight: 36
                                                    radius: 8
                                                    color: Theme.tileHigh
                                                    Text {
                                                        anchors.centerIn: parent
                                                        text: Theme.icons.speed
                                                        font.family: Theme.iconFontFamily
                                                        font.pixelSize: 18
                                                        color: Theme.primary
                                                    }
                                                }

                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 1
                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: autoCard.modelData.name
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 13
                                                        font.weight: Font.DemiBold
                                                        color: Theme.textColor
                                                    }
                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: autoCard.modelData.exec || autoCard.modelData.filename
                                                        font.family: Theme.monoFamily
                                                        font.pixelSize: 11
                                                        color: Theme.subtext
                                                        elide: Text.ElideMiddle
                                                    }
                                                }

                                                // Botão Lixeira
                                                Rectangle {
                                                    implicitWidth: 31
                                                    implicitHeight: 31
                                                    radius: 14
                                                    color: delArea.containsMouse ? Theme.withAlpha(Theme.critical, 0.2) : "transparent"
                                                    Text {
                                                        anchors.centerIn: parent
                                                        text: Theme.icons.trash
                                                        font.family: Theme.iconFontFamily
                                                        font.pixelSize: 15
                                                        color: Theme.critical
                                                    }
                                                    MouseArea {
                                                        id: delArea
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: {
                                                            Quickshell.execDetached(["rice-autostart", "remove", autoCard.modelData.filename]);
                                                            win.showToast(Theme.t("toast.autostart_removed", "Removido do autostart: ") + autoCard.modelData.name);
                                                            autostartRefreshTimer.restart();
                                                        }
                                                    }
                                                }

                                                // Toggle Ativado
                                                Rectangle {
                                                    implicitWidth: 40
                                                    implicitHeight: 20
                                                    radius: 10
                                                    color: autoCard.modelData.enabled ? Theme.primary : Theme.tileHigh

                                                    Rectangle {
                                                        width: 14; height: 14; radius: 7
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        x: autoCard.modelData.enabled ? parent.width - width - 3 : 3
                                                        color: Theme.textColor
                                                        Behavior on x { NumberAnimation { duration: Theme.ms(120) } }
                                                    }

                                                    MouseArea {
                                                        anchors.fill: parent
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: {
                                                            Quickshell.execDetached(["rice-autostart", "toggle", autoCard.modelData.filename]);
                                                            autoCard.modelData.enabled = !autoCard.modelData.enabled;
                                                            win.showToast((autoCard.modelData.enabled ? Theme.t("autostart.enabled_toast", "Ativado: ") : Theme.t("autostart.disabled_toast", "Desativado: ")) + autoCard.modelData.name);
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    SectionHeader {
                                        title: Theme.t("boot.section_quick_add", "Adicionar Aplicativo à Inicialização")
                                        subtitle: Theme.t("boot.section_quick_add_sub", "Procure o programa pelo nome e clique para que ele abra junto com o sistema")
                                    }
                                    Item { Layout.fillWidth: true }

                                    Rectangle {
                                        implicitWidth: 240
                                        implicitHeight: 36
                                        radius: 8
                                        color: Theme.background
                                        border.width: 1
                                        border.color: bootSearchInput.activeFocus ? Theme.primary : Theme.withAlpha(Theme.outline, 0.2)

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.margins: 6
                                            spacing: 6
                                            Text {
                                                text: Theme.icons.magnify
                                                font.family: Theme.iconFontFamily
                                                font.pixelSize: 15
                                                color: Theme.subtext
                                            }
                                            TextInput {
                                                id: bootSearchInput
                                                Layout.fillWidth: true
                                                verticalAlignment: TextInput.AlignVCenter
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 13
                                                color: Theme.textColor
                                                selectByMouse: true
                                                onTextChanged: win.bootAppQuery = text
                                                Text {
                                                    anchors.fill: parent
                                                    verticalAlignment: Text.AlignVCenter
                                                    visible: bootSearchInput.text === ""
                                                    text: Theme.t("boot.search_ph", "Procurar aplicativo...")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 13
                                                    color: Theme.subtext
                                                }
                                            }
                                        }
                                    }
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: win.bootAppQuery.trim() === ""
                                        ? Theme.t("boot.search_hint", "Mostrando alguns dos ") + (win.availableApps || []).length + Theme.t("boot.search_hint_end", " aplicativos instalados. Use a busca para achar o que você quer.")
                                        : (win.bootAppsFiltered.length === 0
                                            ? Theme.t("boot.search_none", "Nenhum aplicativo encontrado com esse nome.")
                                            : win.bootAppsFiltered.length + Theme.t("boot.search_found", " aplicativo(s) encontrado(s)."))
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    color: Theme.subtext
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Repeater {
                                        model: win.bootAppsFiltered
                                        delegate: Rectangle {
                                            id: appChip
                                            required property var modelData
                                            implicitHeight: 36
                                            implicitWidth: appChipRow.implicitWidth + 20
                                            radius: 8
                                            color: appChip.modelData.already_added ? Theme.tileHigh : (appChipArea.containsMouse ? Theme.tileHigh : Theme.tile)
                                            border.width: appChip.modelData.already_added ? 1 : 0
                                            border.color: Theme.primary

                                            RowLayout {
                                                id: appChipRow
                                                anchors.centerIn: parent
                                                spacing: 6
                                                Text {
                                                    text: appChip.modelData.already_added ? Theme.icons.verified : Theme.icons.plus
                                                    font.family: Theme.iconFontFamily
                                                    font.pixelSize: 13
                                                    color: appChip.modelData.already_added ? Theme.primary : Theme.textColor
                                                }
                                                Text {
                                                    text: appChip.modelData.name
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 12
                                                    color: Theme.textColor
                                                }
                                            }

                                            MouseArea {
                                                id: appChipArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    if (!appChip.modelData.already_added) {
                                                        Quickshell.execDetached(["rice-autostart", "add", appChip.modelData.filename]);
                                                        win.showToast(Theme.t("toast.autostart_added", "Adicionado ao autostart: ") + appChip.modelData.name);
                                                        autostartRefreshTimer.restart();
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                                Timer {
                                    id: autostartRefreshTimer
                                    interval: 600
                                    onTriggered: {
                                        loadAutostartProc.running = true;
                                        loadAvailableAppsProc.running = true;
                                    }
                                }
                            }
                        }

                        // ==================== ABA 8: CORES & WALLUST ====================
                        Flickable {
                            anchors.fill: parent
                            visible: win.currentTab === 8
                            contentHeight: colorsCol.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: PanelScroll {}

                            ColumnLayout {
                                id: colorsCol
                                width: parent.width - 18   // faixa da barra de rolagem
                                spacing: 16

                                SectionHeader {
                                    title: Theme.t("wallust.section_palette", "Paleta Dinâmica Extraída do Wallpaper")
                                    subtitle: Theme.t("wallust.section_palette_sub", "Todas as cores da interface e terminal são geradas pelo Wallust a partir do papel de parede ativo")
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    Repeater {
                                        model: [
                                            { key: "background", label: Theme.t("wallust.bg", "Fundo"), hex: win.wallustColors.background || "#170D0C" },
                                            { key: "foreground", label: Theme.t("wallust.fg", "Texto"), hex: win.wallustColors.foreground || "#C2A6A5" },
                                            // As duas que a interface está realmente usando como
                                            // destaque (o tema escolhe as mais vivas da paleta).
                                            // Chaves "accent1/2" são livres: qualquer cor, sem
                                            // depender de qual cor da paleta o tema escolheu.
                                            { key: "accent1", label: Theme.accentOverride1 !== ""
                                                    ? Theme.t("wallust.accent1_manual", "Destaque 1 (escolhido)")
                                                    : Theme.t("wallust.accent1", "Destaque 1 (em uso)"), hex: String(Theme.primary) },
                                            { key: "accent2", label: Theme.accentOverride2 !== ""
                                                    ? Theme.t("wallust.accent2_manual", "Destaque 2 (escolhido)")
                                                    : Theme.secondaryKey === ""
                                                    ? Theme.t("wallust.accent2_auto", "Destaque 2 (criado pelo tema)")
                                                    : Theme.t("wallust.accent2", "Destaque 2 (em uso)"), hex: String(Theme.secondary) }
                                        ]
                                        delegate: Rectangle {
                                            id: colorCard
                                            required property var modelData
                                            Layout.fillWidth: true
                                            implicitHeight: 60
                                            radius: 10
                                            color: Theme.tile
                                            border.width: 1
                                            border.color: Theme.withAlpha(Theme.outline, 0.2)

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.margins: 10
                                                spacing: 10
                                                Rectangle {
                                                    implicitWidth: 40
                                                    implicitHeight: 40
                                                    radius: 18
                                                    color: colorCard.modelData.hex
                                                    border.width: 1
                                                    border.color: Theme.withAlpha(Theme.outline, 0.3)
                                                }
                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 1
                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: colorCard.modelData.label
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 12
                                                        color: Theme.subtext
                                                    }
                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: colorCard.modelData.hex
                                                        font.family: Theme.monoFamily
                                                        font.pixelSize: 13
                                                        font.weight: Font.DemiBold
                                                        color: Theme.textColor
                                                    }
                                                }
                                            }

                                            // Bolinha que marca a cor trocada à mão.
                                            Rectangle {
                                                visible: win.colorOverrides[colorCard.modelData.key] !== undefined
                                                anchors.top: parent.top
                                                anchors.right: parent.right
                                                anchors.margins: 6
                                                width: 8; height: 8; radius: 4
                                                color: Theme.primary
                                            }

                                            MouseArea {
                                                anchors.fill: parent
                                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: mouse => {
                                                    if (mouse.button === Qt.RightButton) {
                                                        Quickshell.execDetached(["wl-copy", colorCard.modelData.hex]);
                                                        win.showToast(Theme.t("toast.copied", "Copiado: ") + colorCard.modelData.hex);
                                                    } else {
                                                        win.openColorPicker(colorCard.modelData.key, colorCard.modelData.label, colorCard.modelData.hex);
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                SectionHeader {
                                    title: Theme.t("wallust.section_ansi", "Paleta Completa de 16 Cores ANSI")
                                    subtitle: Theme.t("wallust.section_ansi_sub", "Clique numa cor para escolher outra na roda de cores. Clique com o botão direito para copiar o código HEX.")
                                }

                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: 8
                                    rowSpacing: 10
                                    columnSpacing: 10

                                    Repeater {
                                        model: 16
                                        delegate: Rectangle {
                                            required property int modelData
                                            readonly property string hex: win.wallustColors["color" + modelData] || "#333333"
                                            Layout.fillWidth: true
                                            implicitHeight: 58
                                            radius: 8
                                            color: colorChipArea.containsMouse ? Theme.tileHigh : Theme.tile
                                            border.width: 1
                                            border.color: colorChipArea.containsMouse ? Theme.primary : Theme.withAlpha(Theme.outline, 0.15)

                                            ColumnLayout {
                                                anchors.centerIn: parent
                                                spacing: 4

                                                Rectangle {
                                                    Layout.alignment: Qt.AlignHCenter
                                                    implicitWidth: 22
                                                    implicitHeight: 22
                                                    radius: 11
                                                    color: parent.parent.hex
                                                    border.width: 1
                                                    border.color: Theme.withAlpha(Theme.outline, 0.3)
                                                }

                                                Text {
                                                    Layout.alignment: Qt.AlignHCenter
                                                    text: "c" + parent.parent.modelData
                                                    font.family: Theme.monoFamily
                                                    font.pixelSize: 11
                                                    color: Theme.subtext
                                                }
                                            }

                                            Rectangle {
                                                visible: win.colorOverrides["color" + parent.modelData] !== undefined
                                                anchors.top: parent.top
                                                anchors.right: parent.right
                                                anchors.margins: 5
                                                width: 7; height: 7; radius: 3.5
                                                color: Theme.primary
                                            }

                                            MouseArea {
                                                id: colorChipArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: mouse => {
                                                    if (mouse.button === Qt.RightButton) {
                                                        Quickshell.execDetached(["wl-copy", parent.hex]);
                                                        win.showToast(Theme.t("toast.copied_c", "Copiado c") + parent.modelData + ": " + parent.hex);
                                                    } else {
                                                        win.openColorPicker("color" + parent.modelData, "c" + parent.modelData, parent.hex);
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Tema claro/escuro do rice inteiro (rice-theme-mode).
                                OptionGroup {
                                    OptionRow {
                                        title: Theme.t("theme.mode_title", "Tema")
                                        subtitle: Theme.t("theme.mode_sub", "A mesma paleta do wallpaper, com fundo claro ou escuro. Vale para barra, painéis, terminal e apps GTK.")
                                        Segmented {
                                            options: [
                                                { value: "dark", label: Theme.t("theme.dark", "Escuro") },
                                                { value: "light", label: Theme.t("theme.light", "Claro") },
                                                { value: "auto", label: Theme.t("theme.auto", "Automático") }
                                            ]
                                            current: win.themeMode
                                            onPicked: v => {
                                                win.themeMode = v;
                                                Quickshell.execDetached(["rice-theme-mode", "set", v]);
                                            }
                                        }
                                    }
                                    RowDivider {}
                                    OptionToggle {
                                        title: Theme.t("theme.panel_bg", "Fundo das configurações segue o tema")
                                        subtitle: Theme.t("theme.panel_bg_sub", "Desligado, o painel usa um cinza escuro neutro.")
                                        checked: win.bgThemed
                                        onToggled: v => ShellLayout.set("panel", "themedBg", v)
                                    }
                                    RowDivider {}
                                    OptionToggle {
                                        title: Theme.t("theme.apps_title", "Cores do wallpaper nos apps")
                                        subtitle: Theme.t("theme.apps_sub", "Apps KDE e GTK (Dolphin, Filelight, janelas de senha) usam a mesma paleta. Desligado, volta o esquema de cores que estava antes.")
                                        checked: win.appColorsEnabled
                                        onToggled: v => {
                                            win.appColorsEnabled = v;
                                            Quickshell.execDetached(["rice-app-colors", v ? "on" : "off"]);
                                            loadDolphinThemeProc.running = true;
                                        }
                                    }
                                    RowDivider {}
                                    OptionRow {
                                        title: Theme.t("theme.dolphin_title", "Tema do Dolphin (KDE)")
                                        subtitle: win.dolphinThemeApplied
                                            ? Theme.t("theme.dolphin_sub_on", "Aplicado: esquema HollowWired, ícones Papirus-Dark e contraste do rice.")
                                            : Theme.t("theme.dolphin_sub_off", "Aplica no Dolphin e apps KDE a paleta HollowWired, ícones Papirus-Dark, fonte e contraste do rice.")
                                        Row {
                                            spacing: 6
                                            ActionBtn {
                                                text: win.dolphinThemeApplied
                                                    ? Theme.t("theme.dolphin_reapply", "Reaplicar no Dolphin")
                                                    : Theme.t("theme.dolphin_apply", "Aplicar tema do Dolphin")
                                                primary: !win.dolphinThemeApplied
                                                onClicked: {
                                                    applyDolphinThemeProc.command = ["rice-app-colors", "apply-dolphin"];
                                                    applyDolphinThemeProc.running = true;
                                                }
                                            }
                                        }
                                    }
                                    RowDivider { visible: win.themeMode === "auto" }
                                    OptionRow {
                                        visible: win.themeMode === "auto"
                                        title: Theme.t("theme.light_from", "Claro a partir de")
                                        Segmented {
                                            options: ["06:00", "07:00", "08:00", "09:00"].map(h => ({ value: h, label: h }))
                                            current: win.themeLightFrom
                                            onPicked: v => {
                                                win.themeLightFrom = v;
                                                Quickshell.execDetached(["rice-theme-mode", "hours", v, win.themeDarkFrom]);
                                            }
                                        }
                                    }
                                    RowDivider { visible: win.themeMode === "auto" }
                                    OptionRow {
                                        visible: win.themeMode === "auto"
                                        title: Theme.t("theme.dark_from", "Escuro a partir de")
                                        Segmented {
                                            options: ["17:00", "18:00", "19:00", "20:00"].map(h => ({ value: h, label: h }))
                                            current: win.themeDarkFrom
                                            onPicked: v => {
                                                win.themeDarkFrom = v;
                                                Quickshell.execDetached(["rice-theme-mode", "hours", win.themeLightFrom, v]);
                                            }
                                        }
                                    }
                                }

                                CfgToggle {
                                    title: Theme.t("wallust.auto_title", "Cores seguem o wallpaper")
                                    subtitle: Theme.t("wallust.auto_sub", "Ligado: trocar o papel de parede gera uma paleta nova. Desligado: as cores ficam como estão agora.")
                                    checked: win.colorsFollowWallpaper
                                    onToggled: next => {
                                        win.colorsFollowWallpaper = next;
                                        setColorProc.command = ["rice-colors", "auto", next ? "1" : "0"];
                                        setColorProc.running = true;
                                        win.showToast(next ? Theme.t("toast.colors_auto_on", "As cores vão acompanhar o wallpaper")
                                                           : Theme.t("toast.colors_auto_off", "Paleta travada: trocar o wallpaper não muda mais as cores"));
                                    }
                                }

                                CfgToggle {
                                    title: Theme.t("wallust.adv_title", "Wallust avançado")
                                    subtitle: Theme.t("wallust.adv_sub", "Como a paleta é extraída do papel de parede: algoritmo, leitura da imagem, saturação e contraste.")
                                    checked: win.wallustAdvanced
                                    onToggled: nv => win.wallustAdvanced = nv
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 12
                                    visible: win.wallustAdvanced

                                    Repeater {
                                        model: [
                                            { key: "palette", title: Theme.t("wallust.adv_palette", "Algoritmo da paleta"), opts: [
                                                { v: "kmeans", n: Theme.t("wallust.pal_kmeans", "Fiel à imagem"), d: "kmeans" },
                                                { v: "salience", n: Theme.t("wallust.pal_salience", "Cores marcantes"), d: "salience" },
                                                { v: "ansi", n: Theme.t("wallust.pal_ansi", "Estilo terminal"), d: "ansi" } ] },
                                            { key: "backend", title: Theme.t("wallust.adv_backend", "Leitura da imagem"), opts: [
                                                { v: "full", n: Theme.t("wallust.be_full", "Completa"), d: "full" },
                                                { v: "resized", n: Theme.t("wallust.be_resized", "Reduzida"), d: "resized" },
                                                { v: "fastresize", n: Theme.t("wallust.be_fast", "Rápida"), d: "fastresize" },
                                                { v: "thumb", n: Theme.t("wallust.be_thumb", "Miniatura"), d: "thumb" },
                                                { v: "wal", n: "pywal", d: "wal" } ] },
                                            { key: "style", title: Theme.t("wallust.adv_style", "Tom geral"), opts: [
                                                { v: "dark", n: Theme.t("wallust.style_dark", "Escuro"), d: "dark" },
                                                { v: "light", n: Theme.t("wallust.style_light", "Claro"), d: "light" } ] }
                                        ]
                                        delegate: ColumnLayout {
                                            id: wGroup
                                            required property var modelData
                                            Layout.fillWidth: true
                                            spacing: 6
                                            Text {
                                                Layout.fillWidth: true
                                                text: wGroup.modelData.title
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 13
                                                color: Theme.textColor
                                            }
                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                Repeater {
                                                    model: wGroup.modelData.opts
                                                    delegate: Rectangle {
                                                        id: wChip
                                                        required property var modelData
                                                        readonly property bool active: win.wallustValue(wGroup.modelData.key, "") === wChip.modelData.v
                                                        width: wChipCol.implicitWidth + 28
                                                        height: 46
                                                        radius: 10
                                                        color: active ? Theme.tileHigh : (wChipArea.containsMouse ? Theme.tileHigh : Theme.tile)
                                                        border.width: active ? 1.5 : 1
                                                        border.color: active ? Theme.primary : Theme.withAlpha(Theme.outline, 0.15)
                                                        ColumnLayout {
                                                            id: wChipCol
                                                            anchors.centerIn: parent
                                                            spacing: 0
                                                            Text {
                                                                Layout.alignment: Qt.AlignHCenter
                                                                text: wChip.modelData.n
                                                                font.family: Theme.fontFamily
                                                                font.pixelSize: 12
                                                                font.weight: wChip.active ? Font.DemiBold : Font.Normal
                                                                color: Theme.textColor
                                                            }
                                                            Text {
                                                                Layout.alignment: Qt.AlignHCenter
                                                                text: wChip.modelData.d
                                                                font.family: Theme.monoFamily
                                                                font.pixelSize: 10
                                                                color: Theme.subtext
                                                            }
                                                        }
                                                        MouseArea {
                                                            id: wChipArea
                                                            anchors.fill: parent
                                                            hoverEnabled: true
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: win.setWallust(wGroup.modelData.key, wChip.modelData.v)
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    CfgSlider {
                                        title: Theme.t("wallust.adv_saturation", "Saturação extra (0 = não mexe)")
                                        minVal: 0
                                        maxVal: 100
                                        unit: "%"
                                        value: win.wallustValue("saturation", 0)
                                        onChanged: v => win.setWallust("saturation", Math.round(v))
                                    }
                                    CfgSlider {
                                        title: Theme.t("wallust.adv_threshold", "Separação entre cores (0 = padrão)")
                                        minVal: 0
                                        maxVal: 100
                                        value: win.wallustValue("threshold", 0)
                                        onChanged: v => win.setWallust("threshold", Math.round(v))
                                    }
                                    CfgToggle {
                                        title: Theme.t("wallust.adv_contrast", "Garantir contraste")
                                        subtitle: Theme.t("wallust.adv_contrast_sub", "Ajusta as cores para continuarem legíveis sobre o fundo.")
                                        checked: win.wallustValue("check_contrast", true)
                                        onToggled: nv => win.setWallust("check_contrast", nv)
                                    }
                                    CfgToggle {
                                        title: Theme.t("wallust.adv_16cols", "Metade de baixo mais escura")
                                        subtitle: Theme.t("wallust.adv_16cols_sub", "As cores 0–7 saem apagadas e as 8–15 vivas, como num terminal clássico.")
                                        checked: win.wallustValue("use16cols", true)
                                        onToggled: nv => win.setWallust("use16cols", nv)
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 12
                                        ActionBtn {
                                            icon: Theme.icons.palette
                                            primary: true
                                            text: Theme.t("wallust.adv_apply", "Aplicar e regenerar cores")
                                            onClicked: {
                                                wallustSaveTimer.stop();
                                                wallustSaveTimer.triggered();
                                                Quickshell.execDetached(["sh", "-c", "sleep 0.4; exec rice-wallust-refresh --force"]);
                                                refreshColorsTimer.restart();
                                                win.showToast(Theme.t("toast.wallust_refresh", "Regenerando cores do Wallust..."));
                                            }
                                        }
                                        ActionBtn {
                                            icon: Theme.icons.restore
                                            visible: Object.keys(win.wallustPrefs).length > 0
                                            text: Theme.t("wallust.adv_reset", "Voltar ao padrão do rice")
                                            onClicked: {
                                                wallustSaveTimer.stop();
                                                win.wallustPending = ({});
                                                win.wallustPrefs = ({});
                                                Quickshell.execDetached(["rice-wallust-config", "reset"]);
                                            }
                                        }
                                        Item { Layout.fillWidth: true }
                                    }
                                }

                                SectionHeader {
                                    title: Theme.t("wallust.section_transition", "Transição ao trocar o wallpaper")
                                    subtitle: Theme.t("wallust.section_transition_sub", "Como o papel de parede novo entra na tela. Enquanto a troca acontece por trás, o antigo continua em movimento.")
                                }

                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: 4
                                    columnSpacing: 12
                                    rowSpacing: 12

                                    Repeater {
                                        model: [
                                            { id: "fade", name: Theme.t("wallust.tr_fade", "Dissolver"), desc: Theme.t("wallust.tr_fade_desc", "Um aparece sobre o outro") },
                                            { id: "wipe", name: Theme.t("wallust.tr_wipe", "Varredura"), desc: Theme.t("wallust.tr_wipe_desc", "Entra pela lateral") },
                                            { id: "wave", name: Theme.t("wallust.tr_wave", "Onda"), desc: Theme.t("wallust.tr_wave_desc3", "Suave, vindo da direita") },
                                            { id: "grow", name: Theme.t("wallust.tr_grow", "Círculo"), desc: Theme.t("wallust.tr_grow_desc", "Abre do centro") }
                                        ]
                                        delegate: Rectangle {
                                            required property var modelData
                                            readonly property bool active: win.wallTransition === modelData.id
                                            Layout.fillWidth: true
                                            implicitHeight: 58
                                            radius: 10
                                            color: active ? Theme.tileHigh : (trArea.containsMouse ? Theme.tileHigh : Theme.tile)
                                            border.width: active ? 1.5 : 0
                                            border.color: Theme.primary

                                            ColumnLayout {
                                                anchors.centerIn: parent
                                                spacing: 2
                                                Text {
                                                    Layout.alignment: Qt.AlignHCenter
                                                    text: parent.parent.modelData.name
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 13
                                                    font.weight: parent.parent.active ? Font.DemiBold : Font.Normal
                                                    color: Theme.textColor
                                                }
                                                Text {
                                                    Layout.alignment: Qt.AlignHCenter
                                                    text: parent.parent.modelData.desc
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 11
                                                    color: parent.parent.active ? Theme.primary : Theme.subtext
                                                }
                                            }

                                            MouseArea {
                                                id: trArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    win.wallTransition = parent.modelData.id;
                                                    Quickshell.execDetached(["rice-wallpaper-fade", "--style", parent.modelData.id]);
                                                    // duração casada com a subida do renderer (ver texto abaixo)
                                                    if (win.wallTransitionMs !== 800) {
                                                        win.wallTransitionMs = 800;
                                                        Quickshell.execDetached(["rice-hypr-prefs", "set", "wallpaper_transition_ms", "800"]);
                                                    }
                                                    win.showToast(Theme.t("toast.wall_transition", "Transição: ") + parent.modelData.name);
                                                }
                                            }
                                        }
                                    }
                                }

                                // Duração fixa: a onda termina quando o wallpaper novo já está
                                // tocando (o renderer leva ~850 ms para entregar o 1º quadro).
                                // Medido pelo usuário: acima de 800 ms a onda é cortada no
                                // meio (o vídeo aparece antes); abaixo, a tela pisca esperando
                                // o renderer. Por isso não há mais slider.
                                Text {
                                    Layout.fillWidth: true
                                    text: Theme.t("wallust.tr_fixed", "Duração fixa em 800 ms: é o tempo que o wallpaper novo leva para começar a tocar. Mais que isso a onda é cortada no meio; menos, a tela pisca.")
                                    wrapMode: Text.WordWrap
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    color: Theme.withAlpha(Theme.subtext, 0.8)
                                }

                                SectionHeader {
                                    title: Theme.t("vid.title", "Vídeos em 4K/6K para 1080p")
                                    subtitle: Theme.t("vid.sub", "Vídeo acima de 1080p pesa na placa integrada sem ficar mais nítido numa tela 1080p. A conversão guarda o original ao lado (.original) e pode ser desfeita.")
                                }
                                OptionGroup {
                                    OptionRow {
                                        title: Theme.t("vid.where", "Onde procurar")
                                        Segmented {
                                            options: [
                                                { value: "workshop", label: Theme.t("vid.src_we", "Wallpaper Engine") },
                                                { value: "custom", label: Theme.t("vid.src_custom", "Pasta escolhida") }
                                            ]
                                            current: win.vidSource
                                            onPicked: v => {
                                                win.vidSource = v;
                                                win.vidSavePrefs();
                                                win.vidMsg = "";
                                                win.vidScan = null;
                                                if (v === "custom" && win.vidDir === "") vidPickProc.running = true;
                                                else win.vidRescan();
                                            }
                                        }
                                    }
                                    RowDivider { visible: win.vidSource === "custom" }
                                    OptionRow {
                                        visible: win.vidSource === "custom"
                                        title: win.vidDir !== "" ? win.vidDir : Theme.t("vid.no_dir", "Nenhuma pasta escolhida")
                                        subtitle: Theme.t("vid.subfolders", "Procura também nas subpastas.")
                                        ActionBtn {
                                            icon: Theme.icons.folder
                                            text: Theme.t("vid.pick", "Escolher pasta")
                                            onClicked: if (!vidPickProc.running) vidPickProc.running = true
                                        }
                                    }
                                    RowDivider {}
                                    OptionRow {
                                        title: win.vidState === "scanning" ? Theme.t("vid.scanning", "Procurando…")
                                            : !win.vidScan ? Theme.t("vid.not_scanned", "Ainda não procurado")
                                            : !win.vidScan.exists ? Theme.t("vid.missing", "Pasta não encontrada")
                                            : win.vidScan.videos.length === 0 ? Theme.t("vid.none", "Nenhum vídeo acima de 1080p")
                                            : Theme.t("vid.found", "%1 vídeos acima de 1080p").replace("%1", win.vidScan.videos.length)
                                        subtitle: win.vidMsg
                                        Row {
                                            spacing: 8
                                            ActionBtn {
                                                minWidth: 0
                                                icon: Theme.icons.refresh
                                                onClicked: win.vidRescan()
                                            }
                                            ActionBtn {
                                                visible: win.vidScan && win.vidScan.restorable > 0
                                                minWidth: 0
                                                text: Theme.t("vid.restore", "Restaurar originais")
                                                opacity: win.vidState === "" ? 1 : 0.45
                                                onClicked: {
                                                    if (win.vidState !== "") return;
                                                    win.vidState = "restoring";
                                                    vidRestoreProc.command = ["rice-wallpaper-optimize", "videos-restore", win.vidTarget];
                                                    vidRestoreProc.running = true;
                                                }
                                            }
                                            ActionBtn {
                                                visible: win.vidScan && win.vidScan.videos.length > 0
                                                minWidth: 0
                                                primary: true
                                                text: win.vidState === "converting" ? Theme.t("vid.working", "Convertendo…") : Theme.t("vid.convert", "Converter para 1080p")
                                                opacity: win.vidState === "" ? 1 : 0.6
                                                onClicked: {
                                                    if (win.vidState !== "") return;
                                                    win.vidState = "converting";
                                                    win.vidMsg = "";
                                                    vidOptProc.command = ["rice-wallpaper-optimize", "videos-optimize", win.vidTarget];
                                                    vidOptProc.running = true;
                                                }
                                            }
                                        }
                                    }
                                    Repeater {
                                        model: win.vidScan ? win.vidScan.videos.slice(0, 8) : []
                                        delegate: Text {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            Layout.leftMargin: 16
                                            Layout.rightMargin: 16
                                            Layout.bottomMargin: 6
                                            text: modelData.w + "×" + modelData.h + "  ·  " + modelData.mb + " MB  ·  " + modelData.name
                                            elide: Text.ElideMiddle
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            color: Theme.subtext
                                        }
                                    }
                                    Item { implicitHeight: 4; visible: win.vidScan && win.vidScan.videos.length > 0 }
                                }

                                SectionHeader {
                                    title: Theme.t("s2v.title", "Cena em vídeo")
                                    subtitle: Theme.t("s2v.sub", "Grava a cena ativa por 30 s e salva como vídeo em loop, 1080p, na sua biblioteca de vídeos do Waywallen. Vídeo pesa bem menos que cena na placa integrada. A cena original continua lá.")
                                }
                                OptionGroup {
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.leftMargin: 16
                                        Layout.rightMargin: 16
                                        Layout.topMargin: 10
                                        spacing: 4
                                        Repeater {
                                            model: [
                                                Theme.t("s2v.warn1", "Perde a interatividade da cena: reação ao som, ao mouse e ao relógio."),
                                                Theme.t("s2v.warn2", "A tela fica ocupada por uns 40 s: vai para uma área de trabalho vazia, sem barra nem dock. Trocar de área ou abrir/focar um app cancela a gravação."),
                                                Theme.t("s2v.warn3", "O loop é emendado no quadro mais parecido com o começo. Cena que nunca se repete fica com uma emenda suave, mas perceptível.")
                                            ]
                                            delegate: Text {
                                                required property string modelData
                                                Layout.fillWidth: true
                                                text: "•  " + modelData
                                                wrapMode: Text.WordWrap
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 11
                                                color: Theme.withAlpha(Theme.subtext, 0.85)
                                            }
                                        }
                                    }
                                    RowDivider {}
                                    OptionRow {
                                        title: Theme.t("s2v.quality", "Qualidade")
                                        subtitle: (win.s2vWhere.quality === "full"
                                            ? Theme.t("s2v.q_full_desc", "Cor completa (HEVC em 4K): cada pixel da gravação vira 2×2, então a cor fica inteira e o Waywallen reduz para 1080p sem perda. Arquivo maior; decodificado pela placa (Intel de 7ª geração em diante).")
                                            : Theme.t("s2v.q_compat_desc", "Compatível (H.264): qualquer placa decodifica, mas a cor fica em metade da resolução e cena vermelha ou escura perde nitidez."))
                                            + (win.s2vWhere.quality_setting === "auto" ? Theme.t("s2v.q_auto_note", " Escolhido automaticamente para este PC.") : "")
                                        Segmented {
                                            options: [
                                                { value: "auto", label: Theme.t("s2v.q_auto", "Automática") },
                                                { value: "full", label: Theme.t("s2v.q_full", "Cor completa") },
                                                { value: "compat", label: Theme.t("s2v.q_compat", "Compatível") }
                                            ]
                                            current: win.s2vWhere.quality_setting || "auto"
                                            onPicked: v => {
                                                s2vSetProc.command = ["rice-scene-to-video", "set-quality", v];
                                                s2vSetProc.running = true;
                                            }
                                        }
                                    }
                                    RowDivider {}
                                    OptionRow {
                                        title: Theme.t("s2v.save_in", "Salvar em: ") + String(win.s2vWhere.dir || "").replace(Quickshell.env("HOME"), "~")
                                        subtitle: win.s2vWhere.in_library
                                            ? Theme.t("s2v.in_lib", "Biblioteca de vídeos do Waywallen: o vídeo aparece no seletor.")
                                            : Theme.t("s2v.not_lib", "Esta pasta não é uma biblioteca do Waywallen: adicione-a lá para o vídeo aparecer no seletor.")
                                        Row {
                                            spacing: 8
                                            ActionBtn {
                                                visible: win.s2vWhere.custom === true
                                                minWidth: 0
                                                text: Theme.t("s2v.default", "Padrão")
                                                onClicked: {
                                                    s2vSetProc.command = ["rice-scene-to-video", "set-dir", "default"];
                                                    s2vSetProc.running = true;
                                                }
                                            }
                                            ActionBtn {
                                                minWidth: 0
                                                icon: Theme.icons.folder
                                                text: Theme.t("vid.pick", "Escolher pasta")
                                                onClicked: if (!s2vPickProc.running) s2vPickProc.running = true
                                            }
                                        }
                                    }
                                    RowDivider {}
                                    OptionRow {
                                        title: win.s2v.state === "prepare" ? Theme.t("s2v.st_prepare", "Preparando…")
                                            : win.s2v.state === "recording" ? Theme.t("s2v.st_recording", "Gravando…")
                                            : win.s2v.state === "processing" ? Theme.t("s2v.st_processing", "Montando o loop…")
                                            : win.s2v.state === "done" ? Theme.t("s2v.st_done", "Pronto: loop de %1 s").replace("%1", win.s2v.loop)
                                                + (win.s2v.seam === "clean" ? "" : Theme.t("s2v.st_soft", " (emenda suave)"))
                                            : win.s2v.state === "error" ? Theme.t("s2v.st_error", "Não deu certo")
                                            : Theme.t("s2v.st_idle", "Converter a cena ativa")
                                        subtitle: win.s2v.state === "error" ? (win.s2v.msg || "")
                                            : win.s2v.state === "done" ? (win.s2v.path || "").split("/").pop() : ""
                                        ActionBtn {
                                            primary: true
                                            minWidth: 0
                                            readonly property bool busy: ["prepare", "recording", "processing"].includes(win.s2v.state)
                                                && (Date.now() / 1000 - (win.s2v.time || 0)) < 180
                                            text: busy ? Theme.t("s2v.busy", "Em andamento…") : Theme.t("s2v.go", "Gravar cena em vídeo")
                                            opacity: busy ? 0.6 : 1
                                            onClicked: {
                                                if (busy) return;
                                                win.s2v = { state: "prepare", time: Date.now() / 1000 };
                                                Quickshell.execDetached(["rice-scene-to-video"]);
                                            }
                                        }
                                    }
                                }

                                SectionHeader {
                                    title: Theme.t("wallust.section_previews", "Imagens dos wallpapers em alta resolução")
                                    subtitle: Theme.t("wallust.section_previews_sub", "O Wallpaper Engine guarda só um ícone quadrado de cada papel de parede. Estas imagens são usadas na transição e para gerar as cores.")
                                }

                                OptionGroup {
                                    OptionRow {
                                        title: Theme.t("frames.where", "Quais wallpapers")
                                        Segmented {
                                            options: [
                                                { value: "waywallen", label: Theme.t("frames.src_all", "Todos do Waywallen") },
                                                { value: "custom", label: Theme.t("vid.src_custom", "Pasta escolhida") }
                                            ]
                                            current: win.framesSource
                                            onPicked: v => {
                                                win.framesSource = v;
                                                Quickshell.execDetached(["rice-wallpaper-previews", "prefs-set", v, win.framesDir]);
                                                if (v === "custom" && win.framesDir === "" && !framesPickProc.running)
                                                    framesPickProc.running = true;
                                            }
                                        }
                                    }
                                    RowDivider { visible: win.framesSource === "custom" }
                                    OptionRow {
                                        visible: win.framesSource === "custom"
                                        title: win.framesDir !== "" ? String(win.framesDir).replace(Quickshell.env("HOME"), "~") : Theme.t("vid.no_dir", "Nenhuma pasta escolhida")
                                        subtitle: Theme.t("vid.subfolders", "Procura também nas subpastas.")
                                        ActionBtn {
                                            icon: Theme.icons.folder
                                            text: Theme.t("vid.pick", "Escolher pasta")
                                            onClicked: if (!framesPickProc.running) framesPickProc.running = true
                                        }
                                    }
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: {
                                        const st = win.previewStatus;
                                        if (!st || st.total === undefined)
                                            return Theme.t("wallust.previews_loading", "Verificando...");
                                        return Theme.t("wallust.previews_count", "Vídeos: ")
                                             + st.videos_prontos + "/" + st.videos
                                             + (st.dir ? "" : "   " + Theme.t("wallust.previews_scenes", "Cenas: ")
                                                + st.cenas_prontas + "/" + st.cenas);
                                    }
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    color: Theme.subtext
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    ActionBtn {
                                        icon: Theme.icons.packages
                                        text: Theme.t("wallust.previews_videos_btn", "Extrair Quadro dos Wallpapers de Vídeo")
                                        onClicked: {
                                            Quickshell.execDetached(["rice-wallpaper-previews", "videos"].concat(win.framesArgs));
                                            win.showToast(Theme.t("toast.previews_videos", "Extraindo os quadros em segundo plano..."));
                                            previewRecheck.restart();
                                        }
                                    }

                                    ActionBtn {
                                        // Cenas só existem nos itens do Waywallen (Wallpaper Engine).
                                        visible: win.framesSource !== "custom"
                                        icon: Theme.icons.monitor
                                        text: Theme.t("wallust.previews_scenes_btn", "Fotografar os Wallpapers Animados")
                                        onClicked: {
                                            Quickshell.execDetached(["rice-wallpaper-previews", "scenes"]);
                                            win.showToast(Theme.t("toast.previews_scenes", "Fotografando: a tela vai piscar entre os wallpapers e voltar ao normal no fim."));
                                            previewRecheck.restart();
                                        }
                                    }
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: Theme.t("wallust.previews_warn", "Os animados (cenas) não têm vídeo de onde tirar um quadro: a única forma é deixar cada um rodar e fotografar a tela. Por isso esse botão troca os wallpapers por alguns segundos, esconde a interface e depois devolve tudo como estava. Uma cena é pulada se sobrar alguma janela na tela.")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    color: Theme.subtext
                                    wrapMode: Text.WordWrap
                                }

                                Timer {
                                    id: previewRecheck
                                    interval: 8000
                                    repeat: true
                                    triggeredOnStart: false
                                    property int ticks: 0
                                    onTriggered: {
                                        previewStatusProc.running = true;
                                        ticks += 1;
                                        if (ticks > 12) { ticks = 0; stop(); }
                                    }
                                }

                                SectionHeader {
                                    title: Theme.t("wallust.section_actions", "Ações de Wallpaper & Sincronização")
                                    subtitle: Theme.t("wallust.section_actions_sub", "Alterne papéis de parede animados ou regenere a paleta do sistema")
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    ActionBtn {
                                        icon: Theme.icons.palette
                                        text: Theme.t("wallust.refresh_btn", "Regenerar Cores do Wallpaper Atual")
                                        primary: true
                                        onClicked: {
                                            Quickshell.execDetached(["rice-wallust-refresh", "--force"]);
                                            refreshColorsTimer.restart();
                                            win.showToast(Theme.t("toast.wallust_refresh", "Regenerando cores do Wallust..."));
                                        }
                                    }

                                    ActionBtn {
                                        icon: Theme.icons.restore
                                        visible: Object.keys(win.colorOverrides).length > 0
                                        text: Theme.t("wallust.reset_colors_btn", "Desfazer Cores Trocadas à Mão")
                                        onClicked: {
                                            setColorProc.command = ["rice-colors", "reset"];
                                            setColorProc.running = true;
                                            win.showToast(Theme.t("toast.colors_reset", "Voltando à paleta do wallpaper..."));
                                        }
                                    }

                                    ActionBtn {
                                        icon: Theme.icons.dashboard
                                        text: Theme.t("wallust.switcher_btn", "Abrir Seletor de Wallpapers (Super + S)")
                                        onClicked: {
                                            win.open = false;
                                            // Usa o Waywallen (Wallpaper Engine) quando instalado; senão
                                            // abre o seletor de imagem estática do rice.
                                            Quickshell.execDetached(["sh", "-c",
                                                "if flatpak info org.waywallen.waywallen >/dev/null 2>&1; then exec waywallen-switcher; else exec rice-wallpaper-set; fi"]);
                                        }
                                    }

                                    Item { Layout.fillWidth: true }
                                }

                                // Estilo do seletor do Super + S (waywallen-switcher lê
                                // ~/.config/hollow-wired/wallpaper-picker.json).
                                OptionGroup {
                                    OptionRow {
                                        title: Theme.t("wp.style_title", "Estilo do seletor de papel de parede")
                                        subtitle: Theme.t("wp.style_sub", "Clássico: carrossel embaixo. Inclinado: cartões grandes no meio da tela, com busca.")
                                        Segmented {
                                            options: [
                                                { value: "classic", label: Theme.t("wp.style_classic", "Clássico") },
                                                { value: "skew", label: Theme.t("wp.style_skew", "Inclinado") }
                                            ]
                                            current: win.wpPickerStyle
                                            onPicked: v => {
                                                win.wpPickerStyle = v;
                                                wpPickerFile.setText(JSON.stringify({ style: v }) + "\n");
                                            }
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    ActionBtn {
                                        icon: Theme.icons.palette
                                        text: Theme.t("wallust.static_btn", "Escolher Imagem de Fundo (sem Wallpaper Engine)")
                                        onClicked: {
                                            win.open = false;
                                            Quickshell.execDetached(["rice-wallpaper-set"]);
                                        }
                                    }

                                    ActionBtn {
                                        icon: Theme.icons.lock
                                        text: Theme.t("wallust.sddm_btn", "Atualizar Fundo da Tela de Login")
                                        onClicked: {
                                            Quickshell.execDetached(["rice-sddm-sync-wallpaper"]);
                                            win.showToast(Theme.t("wallust.sddm_toast", "Gerando o fundo da tela de login..."));
                                        }
                                    }

                                    Item { Layout.fillWidth: true }
                                }
                                Timer {
                                    id: refreshColorsTimer
                                    interval: 1200
                                    onTriggered: loadWallustColorsProc.running = true
                                }
                            }
                        }

                        // ==================== ABA 9: EFEITOS VISUAIS & JANELAS ====================
                        Flickable {
                            anchors.fill: parent
                            visible: win.currentTab === 9
                            contentHeight: effCol.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: PanelScroll {}

                            ColumnLayout {
                                id: effCol
                                width: parent.width - 18   // faixa da barra de rolagem
                                spacing: 10

                                GroupLabel { Layout.topMargin: 0; text: Theme.t("perf.group", "Desempenho") }
                                Text {
                                    Layout.fillWidth: true
                                    text: Theme.t("perf.desc", "Junta desfoque, sombras, animações e outros gastos fixos num nível só. Leve é o melhor para placa integrada e bateria; Mínimo é para processador de 2 núcleos.")
                                    wrapMode: Text.WordWrap
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    color: Theme.withAlpha(Theme.subtext, 0.8)
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Repeater {
                                        model: [
                                            { k: "minimo", name: Theme.t("perf.minimo", "Mínimo"), sub: Theme.t("perf.minimo_sub", "Processador fraco: sem efeitos, papel de parede parado") },
                                            { k: "leve", name: Theme.t("perf.leve", "Leve"), sub: Theme.t("perf.leve_sub", "Sem desfoque, animações curtas") },
                                            { k: "medio", name: Theme.t("perf.medio", "Médio"), sub: Theme.t("perf.medio_sub", "O visual padrão") },
                                            { k: "pesado", name: Theme.t("perf.pesado", "Pesado"), sub: Theme.t("perf.pesado_sub", "Desfoque forte e sombras") },
                                            { k: "custom", name: Theme.t("perf.custom", "Personalizado"), sub: Theme.t("perf.custom_sub", "Escolha item por item") }
                                        ]
                                        delegate: Rectangle {
                                            id: pcard
                                            required property var modelData
                                            readonly property bool active: win.perf.profile === pcard.modelData.k
                                            Layout.fillWidth: true
                                            Layout.preferredWidth: 1
                                            implicitHeight: pcardCol.implicitHeight + 20
                                            radius: 12
                                            color: pcard.active ? Theme.tileHigh : (pcardArea.containsMouse ? Theme.withAlpha(Theme.tileHigh, 0.6) : Theme.withAlpha(Theme.tile, 0.55))
                                            border.width: pcard.active ? 1 : 0
                                            border.color: Theme.withAlpha(Theme.primary, 0.8)
                                            ColumnLayout {
                                                id: pcardCol
                                                anchors.left: parent.left
                                                anchors.right: parent.right
                                                anchors.top: parent.top
                                                anchors.margins: 10
                                                spacing: 2
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: pcard.modelData.name
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 13
                                                    font.weight: Font.DemiBold
                                                    color: Theme.textColor
                                                }
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: pcard.modelData.sub
                                                    wrapMode: Text.WordWrap
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 10
                                                    color: Theme.subtext
                                                }
                                            }
                                            MouseArea {
                                                id: pcardArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    if (pcard.modelData.k === "custom") {
                                                        win.perfCustomOpen = !win.perfCustomOpen;
                                                        return;
                                                    }
                                                    win.perf = { profile: pcard.modelData.k, values: win.perf.values, profiles: win.perf.profiles };
                                                    win.perfRun(["set", pcard.modelData.k]);
                                                }
                                            }
                                        }
                                    }
                                }

                                // Direção das áreas de trabalho (rice-workspace-layout)
                                GroupLabel { text: Theme.t("ws.group", "Áreas de trabalho") }
                                OptionGroup {
                                    OptionRow {
                                        title: Theme.t("ws.dir_title", "Direção das áreas de trabalho")
                                        subtitle: win.wsVertical
                                            ? Theme.t("ws.dir_sub_vert", "Vertical: Super + ↑ / ↓ troca de área e Super + ← / → troca o foco.")
                                            : Theme.t("ws.dir_sub_horiz", "Horizontal: Super + ← / → troca de área e Super + ↑ / ↓ troca o foco.")
                                        Segmented {
                                            options: [
                                                { value: "horizontal", label: Theme.t("ws.horizontal", "Horizontal") },
                                                { value: "vertical", label: Theme.t("ws.vertical", "Vertical") }
                                            ]
                                            current: win.wsVertical ? "vertical" : "horizontal"
                                            onPicked: v => {
                                                const vert = v === "vertical";
                                                if (vert === win.wsVertical) return;
                                                win.wsVertical = vert;
                                                Quickshell.execDetached(["rice-workspace-layout", v]);
                                                win.showToast(vert
                                                    ? Theme.t("ws.toast_vert", "Áreas de trabalho na vertical (Super + ↑ / ↓)")
                                                    : Theme.t("ws.toast_horiz", "Áreas de trabalho na horizontal (Super + ← / →)"));
                                            }
                                        }
                                    }
                                }

                                OptionGroup {
                                    visible: win.perfCustomOpen || win.perf.profile === "custom"
                                    OptionRow {
                                        title: Theme.t("perf.blur", "Desfoque")
                                        Segmented {
                                            options: [
                                                { value: "off", label: Theme.t("perf.off", "Desligado") },
                                                { value: "leve", label: Theme.t("perf.light", "Leve") },
                                                { value: "padrao", label: Theme.t("perf.normal", "Padrão") },
                                                { value: "forte", label: Theme.t("perf.strong", "Forte") }
                                            ]
                                            current: (win.perf.values || {}).blur_level
                                            onPicked: v => win.perfItem("blur_level", v)
                                        }
                                    }
                                    RowDivider {}
                                    Repeater {
                                        model: [
                                            { key: "anim_windows", title: Theme.t("perf.windows", "Janelas"), sub: Theme.t("perf.windows_sub", "Abrir, fechar e mover") },
                                            { key: "anim_workspaces", title: Theme.t("perf.workspaces", "Áreas de trabalho"), sub: Theme.t("perf.workspaces_sub", "Trocar de área") },
                                            { key: "shell_anim", title: Theme.t("perf.shell", "Painéis do shell"), sub: Theme.t("perf.shell_sub", "Barra, dock, central, launcher e popups") }
                                        ]
                                        delegate: ColumnLayout {
                                            id: lvRow
                                            required property var modelData
                                            required property int index
                                            Layout.fillWidth: true
                                            spacing: 0
                                            OptionRow {
                                                title: lvRow.modelData.title
                                                subtitle: lvRow.modelData.sub
                                                Segmented {
                                                    options: [
                                                        { value: "off", label: Theme.t("perf.anim_off", "Sem animação") },
                                                        { value: "rapido", label: Theme.t("perf.anim_fast", "Rápida") },
                                                        { value: "completo", label: Theme.t("perf.anim_full", "Completa") }
                                                    ]
                                                    current: (win.perf.values || {})[lvRow.modelData.key]
                                                    onPicked: v => win.perfItem(lvRow.modelData.key, v)
                                                }
                                            }
                                            RowDivider {}
                                        }
                                    }
                                    OptionToggle {
                                        title: Theme.t("perf.shadows", "Sombras das janelas")
                                        checked: (win.perf.values || {}).shadows === true
                                        onToggled: nv => win.perfItem("shadows", nv)
                                    }
                                    RowDivider {}
                                    OptionToggle {
                                        title: Theme.t("perf.live", "Prévia ao vivo no Super + Tab")
                                        subtitle: Theme.t("perf.live_sub", "Desligada, as janelas aparecem como foto parada.")
                                        checked: (win.perf.values || {}).overview_live !== false
                                        onToggled: nv => win.perfItem("overview_live", nv)
                                    }
                                    RowDivider {}
                                    OptionToggle {
                                        title: Theme.t("perf.viz", "Visualizador de áudio")
                                        subtitle: Theme.t("perf.viz_sub", "O anel e o disco da mídia que dançam com o som. Desligado, o cava não roda.")
                                        checked: (win.perf.values || {}).audio_viz !== false
                                        onToggled: nv => win.perfItem("audio_viz", nv)
                                    }
                                    RowDivider {}
                                    OptionToggle {
                                        title: Theme.t("perf.frozen", "Congelar o papel de parede animado")
                                        subtitle: Theme.t("perf.frozen_sub", "O Waywallen fica em pausa e o último quadro continua na tela: some o custo de CPU e GPU do vídeo ou da cena.")
                                        checked: (win.perf.values || {}).wallpaper_frozen === true
                                        onToggled: nv => win.perfItem("wallpaper_frozen", nv)
                                    }
                                }

                                GroupLabel { text: Theme.t("effects.g_nightlight", "Luz noturna") }

                                OptionGroup {
                                    OptionToggle {
                                        title: Theme.t("effects.nightlight_toggle2", "Luz noturna")
                                        subtitle: Theme.t("effects.nightlight_toggle2_desc", "Tela mais quente, menos luz azul.")
                                        checked: win.nightlightActive
                                        onToggled: nv => {
                                            win.nightlightActive = nv;
                                            Quickshell.execDetached(["rice-nightlight", "toggle"]);
                                        }
                                    }
                                    RowDivider {}
                                    CfgSlider {
                                        Layout.leftMargin: 16; Layout.rightMargin: 16; Layout.topMargin: 10; Layout.bottomMargin: 12
                                        title: Theme.t("effects.nightlight_temp", "Temperatura de Cor")
                                        minVal: 2500; maxVal: 6500; value: win.nightlightTemp; unit: " K"
                                        onChanged: newVal => {
                                            win.nightlightTemp = Math.round(newVal);
                                            debounceTimer.exec(() => {
                                                Quickshell.execDetached(["rice-nightlight", "set", String(win.nightlightTemp)]);
                                            });
                                        }
                                    }
                                    RowDivider {}
                                    OptionRow {
                                        title: Theme.t("effects.nightlight_sched", "Ligar sozinha")
                                        subtitle: win.nightlightSchedule === "sun" && win.nightlightSunset !== ""
                                            ? Theme.t("effects.nl_today", "Hoje aqui: o sol se põe às ") + win.nightlightSunset
                                              + Theme.t("effects.nl_today2", " e nasce às ") + win.nightlightSunrise + "."
                                            : ""
                                        Segmented {
                                            options: [
                                                { value: "off", label: Theme.t("effects.nl_off", "Só no botão") },
                                                { value: "sun", label: Theme.t("effects.nl_sun", "Pelo sol") },
                                                { value: "fixed", label: Theme.t("effects.nl_fixed", "Horário fixo") }
                                            ]
                                            current: win.nightlightSchedule
                                            onPicked: v => {
                                                win.nightlightSchedule = v;
                                                Quickshell.execDetached(["rice-nightlight", "schedule", v]);
                                                nlRecheck.restart();
                                            }
                                        }
                                    }
                                    RowLayout {
                                        visible: win.nightlightSchedule === "fixed"
                                        Layout.fillWidth: true
                                        Layout.leftMargin: 16; Layout.rightMargin: 16; Layout.topMargin: 10; Layout.bottomMargin: 12
                                        spacing: 24
                                        CfgSlider {
                                            Layout.fillWidth: true
                                            title: Theme.t("effects.nl_start", "Liga às")
                                            minVal: 0; maxVal: 23
                                            value: parseInt(win.nightlightStart.split(":")[0]) || 19
                                            unit: "h"
                                            onChanged: newVal => {
                                                win.nightlightStart = ("0" + Math.round(newVal)).slice(-2) + ":00";
                                                debounceTimer.exec(() => {
                                                    Quickshell.execDetached(["rice-nightlight", "times", win.nightlightStart, win.nightlightEnd]);
                                                });
                                            }
                                        }
                                        CfgSlider {
                                            Layout.fillWidth: true
                                            title: Theme.t("effects.nl_end", "Desliga às")
                                            minVal: 0; maxVal: 23
                                            value: parseInt(win.nightlightEnd.split(":")[0]) || 7
                                            unit: "h"
                                            onChanged: newVal => {
                                                win.nightlightEnd = ("0" + Math.round(newVal)).slice(-2) + ":00";
                                                debounceTimer.exec(() => {
                                                    Quickshell.execDetached(["rice-nightlight", "times", win.nightlightStart, win.nightlightEnd]);
                                                });
                                            }
                                        }
                                    }
                                }

                                Timer {
                                    id: nlRecheck
                                    interval: 1200
                                    onTriggered: loadNightlightProc.running = true
                                }

                                GroupLabel { text: Theme.t("effects.g_blur", "Desfoque") }

                                OptionGroup {
                                    OptionRow {
                                        title: Theme.t("effects.blur_quality", "Qualidade")
                                        subtitle: Theme.t("effects.blur_quality_desc", "Em placa integrada, prefira Leve. Super + B liga e desliga.")
                                        Segmented {
                                            options: [
                                                { value: "leve", label: Theme.t("effects.blur_light", "Leve") },
                                                { value: "padrao", label: Theme.t("effects.blur_normal", "Padrão") },
                                                { value: "forte", label: Theme.t("effects.blur_strong", "Forte") },
                                                { value: "manual", label: Theme.t("effects.blur_custom", "Personalizado") }
                                            ]
                                            current: win.blurQuality
                                            onPicked: v => {
                                                win.blurQuality = v;
                                                // "Personalizado" já abre os controles finos.
                                                if (v === "manual") win.blurAdvanced = true;
                                                Quickshell.execDetached(["rice-hypr-prefs", "set", "blur_quality", v]);
                                            }
                                        }
                                    }
                                    RowDivider {}
                                    OptionToggle {
                                        title: Theme.t("effects.blur_advanced", "Desfoque avançado")
                                        checked: win.blurAdvanced
                                        onToggled: nv => win.blurAdvanced = nv
                                    }
                                    ColumnLayout {
                                        id: blurAdvCol
                                        Layout.fillWidth: true
                                        spacing: 0
                                        visible: win.blurAdvanced

                                        function saveManual() {
                                            win.blurQuality = "manual";
                                            Quickshell.execDetached(["rice-hypr-prefs", "set", "blur_quality", "manual"]);
                                        }

                                        RowDivider {}
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Layout.leftMargin: 16; Layout.rightMargin: 16; Layout.topMargin: 10; Layout.bottomMargin: 12
                                            spacing: 24
                                            CfgSlider {
                                                title: Theme.t("effects.blur_size", "Tamanho do borrão")
                                                minVal: 1; maxVal: 12; value: win.blurSize
                                                onChanged: newVal => {
                                                    win.blurSize = Math.round(newVal);
                                                    debounceTimer.exec(() => {
                                                        Quickshell.execDetached(["rice-hypr-prefs", "set", "blur_size", String(win.blurSize)]);
                                                        blurAdvCol.saveManual();
                                                    });
                                                }
                                            }
                                            CfgSlider {
                                                title: Theme.t("effects.blur_passes", "Passagens (cada uma custa GPU)")
                                                minVal: 1; maxVal: 4; value: win.blurPasses
                                                onChanged: newVal => {
                                                    win.blurPasses = Math.round(newVal);
                                                    debounceTimer.exec(() => {
                                                        Quickshell.execDetached(["rice-hypr-prefs", "set", "blur_passes", String(win.blurPasses)]);
                                                        blurAdvCol.saveManual();
                                                    });
                                                }
                                            }
                                            CfgSlider {
                                                title: Theme.t("effects.blur_vibrancy", "Vivacidade das cores no borrão")
                                                minVal: 0; maxVal: 1; value: win.blurVibrancy; decimals: 2
                                                onChanged: newVal => {
                                                    win.blurVibrancy = newVal;
                                                    debounceTimer.exec(() => {
                                                        Quickshell.execDetached(["rice-hypr-prefs", "set", "blur_vibrancy", String(win.blurVibrancy)]);
                                                        blurAdvCol.saveManual();
                                                    });
                                                }
                                            }
                                        }
                                        RowDivider {}
                                        OptionToggle {
                                            title: Theme.t("effects.blur_xray", "Desfocar só o papel de parede (xray)")
                                            subtitle: Theme.t("effects.blur_xray_desc", "Bem mais leve: as janelas de trás não entram no borrão.")
                                            checked: win.blurXray
                                            onToggled: nv => {
                                                win.blurXray = nv;
                                                Quickshell.execDetached(["rice-hypr-prefs", "set", "blur_xray", nv ? "true" : "false"]);
                                                blurAdvCol.saveManual();
                                            }
                                        }
                                        RowDivider {}
                                        OptionToggle {
                                            title: Theme.t("effects.blur_ignore_opacity", "Desfocar atrás de janelas opacas")
                                            subtitle: Theme.t("effects.blur_ignore_opacity_desc", "Desligado economiza GPU: não borra o que ninguém vê.")
                                            checked: win.blurIgnoreOpacity
                                            onToggled: nv => {
                                                win.blurIgnoreOpacity = nv;
                                                Quickshell.execDetached(["rice-hypr-prefs", "set", "blur_ignore_opacity", nv ? "true" : "false"]);
                                                blurAdvCol.saveManual();
                                            }
                                        }
                                    }
                                }

                                GroupLabel { text: Theme.t("effects.g_windows", "Janelas") }

                                OptionGroup {
                                    OptionToggle {
                                        title: Theme.t("effects.dim_toggle2", "Escurecer as janelas de fundo")
                                        subtitle: Theme.t("effects.dim_toggle2_desc", "A janela em uso fica em evidência.")
                                        checked: win.dimInactive
                                        onToggled: nv => {
                                            win.dimInactive = nv;
                                            Quickshell.execDetached(["rice-hypr-prefs", "set", "dim_inactive", nv ? "true" : "false"]);
                                        }
                                    }
                                    CfgSlider {
                                        visible: win.dimInactive
                                        Layout.leftMargin: 16; Layout.rightMargin: 16; Layout.topMargin: 10; Layout.bottomMargin: 12
                                        title: Theme.t("effects.dim_strength2", "Quanto escurece")
                                        minVal: 0.05; maxVal: 0.50; value: win.dimStrength; decimals: 2
                                        onChanged: newVal => {
                                            win.dimStrength = newVal;
                                            debounceTimer.exec(() => {
                                                Quickshell.execDetached(["rice-hypr-prefs", "set", "dim_strength", String(win.dimStrength)]);
                                            });
                                        }
                                    }
                                    RowDivider {}
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.leftMargin: 16; Layout.rightMargin: 16; Layout.topMargin: 10; Layout.bottomMargin: 12
                                        spacing: 24
                                        CfgSlider {
                                            title: Theme.t("effects.rounding2", "Cantos arredondados")
                                            minVal: 0; maxVal: 20; value: win.rounding; unit: " px"
                                            onChanged: newVal => {
                                                win.rounding = Math.round(newVal);
                                                debounceTimer.exec(() => {
                                                    Quickshell.execDetached(["rice-hypr-prefs", "set", "rounding", String(win.rounding)]);
                                                });
                                            }
                                        }
                                        CfgSlider {
                                            title: Theme.t("effects.gaps_in2", "Espaço entre janelas")
                                            minVal: 0; maxVal: 18; value: win.gapsIn; unit: " px"
                                            onChanged: newVal => {
                                                win.gapsIn = Math.round(newVal);
                                                debounceTimer.exec(() => {
                                                    Quickshell.execDetached(["rice-hypr-prefs", "set", "gaps_in", String(win.gapsIn)]);
                                                });
                                            }
                                        }
                                        CfgSlider {
                                            title: Theme.t("effects.gaps_out", "Espaço até a borda da tela")
                                            minVal: 0; maxVal: 30; value: win.gapsOut; unit: " px"
                                            onChanged: newVal => {
                                                win.gapsOut = Math.round(newVal);
                                                debounceTimer.exec(() => {
                                                    Quickshell.execDetached(["rice-hypr-prefs", "set", "gaps_out", String(win.gapsOut)]);
                                                });
                                            }
                                        }
                                    }
                                }

                                GroupLabel { text: Theme.t("effects.g_anim", "Animações") }

                                OptionGroup {
                                    OptionToggle {
                                        title: Theme.t("effects.anim_advanced", "Animações avançadas")
                                        subtitle: Theme.t("effects.anim_advanced_desc", "Curva, velocidade e estilo de cada tipo de animação.")
                                        checked: win.animAdvanced
                                        onToggled: nv => win.animAdvanced = nv
                                    }
                                }

                                // Presets, curva de Bézier por grupo, duração e estilo (rice-anim).
                                AnimCurveEditor {
                                    Layout.fillWidth: true
                                    visible: win.animAdvanced
                                    onToast: msg => win.showToast(msg)
                                }

                                SectionHeader {
                                    quiet: true
                                    title: Theme.t("greeter.panel_title", "Tela de login do rice")
                                    subtitle: {
                                        if (win.greeterState === "active")
                                            return Theme.t("greeter.panel_active", "Ativa: o computador já abre nessa tela. Cores, foto e wallpaper se atualizam sozinhos.");
                                        if (win.greeterState === "installed")
                                            return Theme.t("greeter.panel_installed", "Instalada mas ainda não usada no boot. Abra o assistente para testar e ativar.");
                                        return Theme.t("greeter.panel_off", "Troca o SDDM por uma tela de login igual à tela de bloqueio, com a lista de sessões (Hyprland, KDE, Gamescope...).");
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    ActionBtn {
                                        icon: Theme.icons.verified
                                        text: win.greeterState === "active" ? Theme.t("greeter.panel_reconfigure", "Reconfigurar")
                                                                            : Theme.t("greeter.panel_setup", "Configurar tela de login")
                                        primary: win.greeterState !== "active"
                                        onClicked: win.runGreeter("setup", Theme.t("greeter.panel_title", "Tela de login do rice"))
                                    }
                                    ActionBtn {
                                        icon: Theme.icons.laptop
                                        text: Theme.t("greeter.panel_preview", "Ver como fica")
                                        onClicked: Quickshell.execDetached(["rice-greeter", "test"])
                                    }
                                    ActionBtn {
                                        visible: win.greeterState !== "off"
                                        icon: Theme.icons.refresh
                                        text: Theme.t("greeter.panel_sync", "Atualizar aparência")
                                        onClicked: {
                                            Quickshell.execDetached(["rice-greeter", "sync"]);
                                            win.showToast(Theme.t("greeter.panel_synced", "Cores, foto e wallpaper enviados para a tela de login"));
                                        }
                                    }
                                    ActionBtn {
                                        visible: win.greeterState === "active"
                                        icon: Theme.icons.restore
                                        text: Theme.t("greeter.panel_remove", "Voltar ao SDDM")
                                        onClicked: win.runGreeter("remove", Theme.t("greeter.panel_remove", "Voltar ao SDDM"))
                                    }
                                    Item { Layout.fillWidth: true }
                                }

                                SectionHeader {
                                    quiet: true
                                    title: Theme.t("effects.boot_login_title", "Inicialização & Tela de Login (SDDM & Limine)")
                                    subtitle: Theme.t("effects.boot_login_sub", "Aplica o tema SilentSDDM e wallpaper suavizado no bootloader do sistema")
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    ActionBtn {
                                        icon: Theme.icons.verified
                                        text: Theme.t("effects.apply_boot_login", "Aplicar SDDM e Bootloader Limine")
                                        primary: true
                                        onClicked: {
                                            Quickshell.execDetached([
                                                "kitty", "--title", "Configuração de Login & Bootloader",
                                                "bash", "-c", "echo '==> Digite sua senha para configurar o SDDM e Limine:'; sudo rice-apply-boot-login; echo; read -n 1 -s -r -p '✔ Concluído! Pressione qualquer tecla para fechar...'"
                                            ]);
                                        }
                                    }

                                    ActionBtn {
                                        icon: Theme.icons.laptop
                                        text: Theme.t("effects.test_sddm", "Testar Tela do SDDM em Janela")
                                        onClicked: {
                                            // rice-sddm-preview roda de dentro da pasta do tema e com o
                                            // QML2_IMPORT_PATH certo (sem isso o teclado virtual do tema
                                            // não carrega). Mantém o comando cru como reserva.
                                            Quickshell.execDetached(["bash", "-c",
                                                "command -v rice-sddm-preview >/dev/null 2>&1 && exec rice-sddm-preview; "
                                                + "cd /usr/share/sddm/themes/SilentSDDM && QML2_IMPORT_PATH=./components/ "
                                                + "{ sddm-greeter-qt6 --test-mode --theme . 2>/dev/null || sddm-greeter --test-mode --theme .; }"]);
                                        }
                                    }

                                    Item { Layout.fillWidth: true }
                                }
                            }
                        }

                        // ==================== ABA 10: BLUETOOTH ====================
                        Flickable {
                            anchors.fill: parent
                            visible: win.currentTab === 10
                            contentHeight: btCol.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: PanelScroll {}

                            ColumnLayout {
                                id: btCol
                                width: parent.width - 18   // faixa da barra de rolagem
                                spacing: 16

                                RowLayout {
                                    Layout.fillWidth: true
                                    SectionHeader {
                                        title: Theme.t("bt.section_title", "Bluetooth & Dispositivos sem Fio")
                                        subtitle: Theme.t("bt.section_sub", "Conecte controles Xbox/PS, fones de ouvido e periféricos sem fio")
                                    }
                                    Item { Layout.fillWidth: true }
                                    ActionBtn {
                                        icon: Theme.icons.refresh
                                        text: Theme.t("bt.scan_btn", "Escanear")
                                        onClicked: {
                                            Quickshell.execDetached(["rice-bluetooth", "scan", "--quiet"]);
                                            showToast(Theme.t("toast.scanning_bt", "Buscando dispositivos próximos..."));
                                            win.btScanTicks = 5;
                                            btScanRefreshTimer.restart();
                                        }
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 60
                                    radius: 12
                                    color: Theme.tile
                                    border.width: 1
                                    border.color: Theme.withAlpha(Theme.outline, 0.2)

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        spacing: 12

                                        Text {
                                            text: win.btData && win.btData.powered ? Theme.icons.bt : Theme.icons.btOff
                                            font.family: Theme.iconFontFamily
                                            font.pixelSize: 25
                                            color: win.btData && win.btData.powered ? Theme.primary : Theme.subtext
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Text {
                                                Layout.fillWidth: true
                                                text: win.btData && win.btData.powered ? "Bluetooth Ativado" : Theme.t("bt.status_off", "Bluetooth Desativado")
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 15
                                                font.weight: Font.DemiBold
                                                color: Theme.textColor
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                text: win.btData && win.btData.powered ? Theme.t("bt.status_on_desc", "Pronto para conexões e pareamento automático") : "Ligue o adaptador para conectar periféricos"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                color: Theme.subtext
                                            }
                                        }

                                        SwitchToggle {
                                            checked: win.btData && win.btData.powered
                                            onToggled: win.runBtCmd("toggle-power", "", "")
                                        }
                                    }
                                }

                                SectionHeader {
                                    title: Theme.t("bt.devices_title", "Dispositivos Pareados & Conhecidos")
                                    subtitle: Theme.t("bt.devices_sub", "Clique em Conectar para vincular o controle ou fone instantaneamente")
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Repeater {
                                        model: (win.btData && win.btData.devices) ? win.btData.devices : []
                                        delegate: Rectangle {
                                            id: btDevCard
                                            required property var modelData
                                            readonly property bool isBusy: win.btBusyMac === btDevCard.modelData.mac
                                            Layout.fillWidth: true
                                            implicitHeight: 64
                                            radius: 12
                                            color: (btDevCard.modelData.connected || btDevCard.isBusy || btCardArea.containsMouse) ? Theme.tileHigh : Theme.tile
                                            border.width: (btDevCard.modelData.connected || btDevCard.isBusy) ? 1.5 : 1
                                            border.color: (btDevCard.modelData.connected || btDevCard.isBusy) ? Theme.primary : Theme.withAlpha(Theme.outline, 0.2)

                                            MouseArea {
                                                id: btCardArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: win.runBtCmd(btDevCard.modelData.connected ? "disconnect" : "connect", btDevCard.modelData.mac, btDevCard.modelData.name)
                                            }

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.margins: 12
                                                spacing: 12

                                                Rectangle {
                                                    implicitWidth: 43
                                                    implicitHeight: 43
                                                    radius: 10
                                                    color: btDevCard.modelData.connected ? Theme.tileHigh : Theme.tileHigh

                                                    Text {
                                                        anchors.centerIn: parent
                                                        text: btDevCard.modelData.icon === "gamepad" ? Theme.icons.gamepad
                                                            : (btDevCard.modelData.icon === "headset" ? Theme.icons.headphones
                                                            : (btDevCard.modelData.icon === "mouse" ? Theme.icons.cursor
                                                            : (btDevCard.modelData.icon === "keyboard" ? Theme.icons.tune
                                                            : Theme.icons.bt)))
                                                        font.family: Theme.iconFontFamily
                                                        font.pixelSize: 20
                                                        color: btDevCard.modelData.connected ? Theme.primary : Theme.textColor
                                                    }
                                                }

                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 2
                                                    RowLayout {
                                                        spacing: 8
                                                        Text {
                                                            text: btDevCard.modelData.name
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 13
                                                            font.weight: Font.DemiBold
                                                            color: Theme.textColor
                                                        }
                                                        Rectangle {
                                                            visible: btDevCard.modelData.connected
                                                            implicitWidth: 70
                                                            implicitHeight: 18
                                                            radius: 9
                                                            color: Theme.tileHigh
                                                            border.width: 1
                                                            border.color: Theme.primary
                                                            Text {
                                                                anchors.centerIn: parent
                                                                text: Theme.t("bt.connected", "● Conectado")
                                                                font.family: Theme.fontFamily
                                                                font.pixelSize: 10
                                                                font.weight: Font.Bold
                                                                color: Theme.primary
                                                            }
                                                        }
                                                        Rectangle {
                                                            visible: btDevCard.modelData.battery !== null
                                                            implicitWidth: 52
                                                            implicitHeight: 18
                                                            radius: 9
                                                            color: Theme.withAlpha(Theme.foreground, 0.1)
                                                            Text {
                                                                anchors.centerIn: parent
                                                                text: "🔋 " + (btDevCard.modelData.battery || 0) + "%"
                                                                font.family: Theme.fontFamily
                                                                font.pixelSize: 10
                                                                color: Theme.textColor
                                                            }
                                                        }
                                                    }
                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: btDevCard.modelData.mac
                                                        font.family: Theme.monoFamily
                                                        font.pixelSize: 11
                                                        color: Theme.subtext
                                                    }
                                                }

                                                ActionBtn {
                                                    icon: btDevCard.modelData.connected ? Theme.icons.close : Theme.icons.btConnected
                                                    text: btDevCard.isBusy
                                                        ? (btDevCard.modelData.connected ? Theme.t("bt.disconnecting", "Desconectando…") : Theme.t("wifi.connecting", "Conectando…"))
                                                        : (btDevCard.modelData.connected ? Theme.t("bt.disconnect", "Desconectar") : Theme.t("bt.connect", "Conectar"))
                                                    primary: btDevCard.isBusy
                                                    onClicked: win.runBtCmd(btDevCard.modelData.connected ? "disconnect" : "connect", btDevCard.modelData.mac, btDevCard.modelData.name)
                                                }

                                                Rectangle {
                                                    implicitWidth: 36
                                                    implicitHeight: 36
                                                    radius: 8
                                                    color: rmBtArea.containsMouse ? Theme.withAlpha("#ff5555", 0.2) : "transparent"
                                                    Text {
                                                        anchors.centerIn: parent
                                                        text: Theme.icons.trash
                                                        font.family: Theme.iconFontFamily
                                                        font.pixelSize: 15
                                                        color: rmBtArea.containsMouse ? "#ff5555" : Theme.subtext
                                                    }
                                                    MouseArea {
                                                        id: rmBtArea
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: win.runBtCmd("remove", btDevCard.modelData.mac, btDevCard.modelData.name)
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        visible: !win.btData || !win.btData.devices || win.btData.devices.length === 0
                                        text: Theme.t("bt.empty", "Nenhum dispositivo encontrado. Coloque seu controle ou fone em modo de pareamento e clique em 'Escanear'.")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 12
                                        color: Theme.subtext
                                    }
                                }
                            }
                        }

                        // ==================== ABA 11: REDE & WI-FI ====================
                        Flickable {
                            anchors.fill: parent
                            visible: win.currentTab === 11
                            contentHeight: netCol.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: PanelScroll {}

                            ColumnLayout {
                                id: netCol
                                width: parent.width - 18   // faixa da barra de rolagem
                                spacing: 16

                                RowLayout {
                                    Layout.fillWidth: true
                                    SectionHeader {
                                        title: Theme.t("net.section_title", "Rede & Wi-Fi")
                                        subtitle: Theme.t("net.section_sub", "Monitore a conexão de internet e conecte-se a novas redes")
                                    }
                                    Item { Layout.fillWidth: true }
                                    ActionBtn {
                                        icon: Theme.icons.refresh
                                        text: Theme.t("net.scan_btn", "Atualizar Redes")
                                        onClicked: {
                                            Quickshell.execDetached(["rice-network", "scan"]);
                                            loadNetScanProc.running = true;
                                            showToast(Theme.t("toast.scanning_wifi", "Buscando redes Wi-Fi..."));
                                        }
                                    }
                                }

                                // Economia de energia do Wi-Fi (rice-network powersave): ligada,
                                // a placa cochila entre pacotes e a velocidade cai e oscila.
                                OptionGroup {
                                    visible: win.wifiPowersave !== null
                                    OptionToggle {
                                        title: Theme.t("net.powersave", "Economia de energia do Wi-Fi")
                                        subtitle: Theme.t("net.powersave_sub", "Ligada gasta menos bateria, mas deixa o Wi-Fi mais lento e instável. Pede a senha.")
                                        checked: win.wifiPowersave === true
                                        onToggled: nv => {
                                            win.wifiPowersave = nv;
                                            powersaveSetProc.command = ["rice-network", "powersave", nv ? "on" : "off"];
                                            powersaveSetProc.running = true;
                                        }
                                    }
                                }

                                // Acesso remoto: o amigo abre o Moonlight, adiciona o endereço
                                // abaixo e digita aqui o PIN que aparece para ele.
                                GroupLabel {
                                    visible: win.remote !== null && win.remote.installed
                                    text: Theme.t("remote.title", "Acesso remoto")
                                }
                                OptionGroup {
                                    visible: win.remote !== null && win.remote.installed
                                    OptionToggle {
                                        title: Theme.t("remote.on", "Permitir acesso a este PC")
                                        subtitle: Theme.t("remote.on_sub", "Quem estiver pareado vê a tela e controla o mouse e o teclado pelo Moonlight.")
                                        checked: win.remote !== null && win.remote.running
                                        onToggled: nv => win.remoteRun([nv ? "on" : "off"])
                                    }
                                    RowDivider {}
                                    OptionToggle {
                                        title: Theme.t("remote.boot", "Ligar ao entrar na sessão")
                                        checked: win.remote !== null && win.remote.boot
                                        onToggled: nv => win.remoteRun(["boot", nv ? "on" : "off"])
                                    }
                                    RowDivider { visible: win.remote !== null && win.remote.running }
                                    OptionRow {
                                        visible: win.remote !== null && win.remote.running
                                        title: Theme.t("remote.address", "Endereço para o Moonlight")
                                        subtitle: {
                                            if (!win.remote) return "";
                                            const v = (win.remote.vpn || []).map(x => x.ip + " (" + x.name + ")");
                                            if (win.remote.lan) v.push(win.remote.lan + " (" + Theme.t("remote.lan", "mesma rede") + ")");
                                            return v.join("  ·  ");
                                        }
                                    }
                                    RowDivider { visible: win.remote !== null && win.remote.running }
                                    OptionRow {
                                        visible: win.remote !== null && win.remote.running
                                        title: Theme.t("remote.pin", "Parear um aparelho")
                                        subtitle: Theme.t("remote.pin_sub", "Digite o PIN de 4 números que o Moonlight mostrou.")
                                        RowLayout {
                                            spacing: 8
                                            Rectangle {
                                                implicitWidth: 84
                                                implicitHeight: 34
                                                radius: 8
                                                color: Theme.tile
                                                border.width: 1
                                                border.color: remotePin.activeFocus ? Theme.primary : Theme.withAlpha(Theme.outline, 0.2)
                                                TextInput {
                                                    id: remotePin
                                                    anchors.fill: parent
                                                    anchors.margins: 6
                                                    horizontalAlignment: TextInput.AlignHCenter
                                                    verticalAlignment: TextInput.AlignVCenter
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 15
                                                    font.letterSpacing: 3
                                                    color: Theme.textColor
                                                    maximumLength: 4
                                                    inputMethodHints: Qt.ImhDigitsOnly
                                                    validator: RegularExpressionValidator { regularExpression: /[0-9]{0,4}/ }
                                                    onAccepted: if (text.length === 4) win.remoteRun(["pin", text], true)
                                                }
                                            }
                                            ActionBtn {
                                                minWidth: 0
                                                text: Theme.t("remote.pair_btn", "Parear")
                                                primary: remotePin.text.length === 4
                                                onClicked: if (remotePin.text.length === 4) win.remoteRun(["pin", remotePin.text], true)
                                            }
                                        }
                                    }
                                    RowDivider { visible: win.remote !== null && win.remote.running && win.remote.clients.length > 0 }
                                    OptionRow {
                                        visible: win.remote !== null && win.remote.running && win.remote.clients.length > 0
                                        title: Theme.t("remote.clients", "Aparelhos pareados")
                                        subtitle: win.remote ? win.remote.clients.join(", ") : ""
                                        ActionBtn {
                                            minWidth: 0
                                            text: Theme.t("remote.unpair", "Esquecer todos")
                                            onClicked: win.remoteRun(["unpair-all"])
                                        }
                                    }
                                    RowDivider {}
                                    OptionRow {
                                        title: Theme.t("remote.client", "Acessar outro PC")
                                        subtitle: win.remote && win.remote.moonlight
                                            ? Theme.t("remote.client_sub", "Abre o Moonlight. O outro PC precisa do Sunshine ligado.")
                                            : Theme.t("remote.client_missing", "Instale o Moonlight: flatpak install flathub com.moonlight_stream.Moonlight")
                                        ActionBtn {
                                            visible: win.remote !== null && win.remote.moonlight
                                            minWidth: 0
                                            text: Theme.t("remote.client_btn", "Abrir Moonlight")
                                            onClicked: Quickshell.execDetached(["rice-remote", "client"])
                                        }
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 100
                                    radius: 12
                                    color: win.netData && win.netData.connected_ssid ? Theme.tileHigh : Theme.tile
                                    border.width: 1.5
                                    border.color: win.netData && win.netData.connected_ssid ? Theme.primary : Theme.withAlpha(Theme.outline, 0.2)

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        spacing: 16

                                        Rectangle {
                                            implicitWidth: 52
                                            implicitHeight: 52
                                            radius: 12
                                            color: Theme.tileHigh
                                            Text {
                                                anchors.centerIn: parent
                                                text: win.netData && win.netData.wifi_enabled ? Theme.icons.wifi4 : Theme.icons.wifiOff
                                                font.family: Theme.iconFontFamily
                                                font.pixelSize: 27
                                                color: Theme.primary
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 4

                                            RowLayout {
                                                spacing: 8
                                                Text {
                                                    text: win.netData && win.netData.connected_ssid ? win.netData.connected_ssid : Theme.t("net.no_conn", "Nenhuma rede conectada")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 17
                                                    font.weight: Font.Bold
                                                    color: Theme.textColor
                                                }
                                                Rectangle {
                                                    visible: win.netData && win.netData.is_5g
                                                    implicitWidth: 47
                                                    implicitHeight: 18
                                                    radius: 9
                                                    color: Theme.withAlpha(Theme.primary, 0.3)
                                                    Text {
                                                        anchors.centerIn: parent
                                                        text: "5 GHz"
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 10
                                                        font.weight: Font.Bold
                                                        color: Theme.primary
                                                    }
                                                }
                                                Rectangle {
                                                    visible: win.netData && win.netData.signal > 0
                                                    implicitWidth: 49
                                                    implicitHeight: 18
                                                    radius: 9
                                                    color: Theme.withAlpha(Theme.foreground, 0.1)
                                                    Text {
                                                        anchors.centerIn: parent
                                                        text: (win.netData ? win.netData.signal : 0) + "%"
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 10
                                                        color: Theme.textColor
                                                    }
                                                }
                                            }

                                            RowLayout {
                                                spacing: 12
                                                Text {
                                                    text: Theme.t("net.ip_label", "IP: ") + (win.netData && win.netData.ip ? win.netData.ip : "---")
                                                    font.family: Theme.monoFamily
                                                    font.pixelSize: 12
                                                    color: Theme.subtext
                                                }
                                                Text {
                                                    text: Theme.t("net.gateway_label", "Roteador: ") + (win.netData && win.netData.gateway ? win.netData.gateway : "---")
                                                    font.family: Theme.monoFamily
                                                    font.pixelSize: 12
                                                    color: Theme.subtext
                                                }
                                                Text {
                                                    text: win.pingMs !== null ? ("Ping: " + win.pingMs + " ms") : ""
                                                    font.family: Theme.monoFamily
                                                    font.pixelSize: 12
                                                    font.weight: Font.Bold
                                                    color: Theme.primary
                                                }
                                            }
                                        }

                                        ColumnLayout {
                                            spacing: 6
                                            ActionBtn {
                                                icon: Theme.icons.speed
                                                text: Theme.t("net.test_ping", "Testar Ping")
                                                onClicked: loadPingProc.running = true
                                            }
                                            ActionBtn {
                                                visible: win.netData && !!win.netData.connected_ssid
                                                icon: Theme.icons.close
                                                text: Theme.t("net.disconnect", "Desconectar")
                                                onClicked: {
                                                    Quickshell.execDetached(["rice-network", "disconnect"]);
                                                    loadNetProc.running = true;
                                                }
                                            }
                                        }
                                    }
                                }

                                SectionHeader {
                                    title: Theme.t("net.available_title", "Redes Wi-Fi Disponíveis")
                                    subtitle: Theme.t("net.available_sub", "Selecione uma rede para conectar")
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Repeater {
                                        model: win.netScanData || []
                                        delegate: Rectangle {
                                            id: wifiCard
                                            required property var modelData
                                            Layout.fillWidth: true
                                            implicitHeight: isConnecting ? 96 : 50
                                            radius: 10
                                            color: wifiCard.modelData.active ? Theme.tileHigh : Theme.tile
                                            border.width: 1
                                            border.color: wifiCard.modelData.active ? Theme.primary : Theme.withAlpha(Theme.outline, 0.2)

                                            property bool isConnecting: win.netSelectedSsid === wifiCard.modelData.ssid

                                            ColumnLayout {
                                                anchors.fill: parent
                                                anchors.margins: 10
                                                spacing: 8

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 10

                                                    Text {
                                                        text: wifiCard.modelData.signal > 70 ? Theme.icons.wifi4
                                                            : (wifiCard.modelData.signal > 40 ? Theme.icons.wifi3 : Theme.icons.wifi2)
                                                        font.family: Theme.iconFontFamily
                                                        font.pixelSize: 18
                                                        color: wifiCard.modelData.active ? Theme.primary : Theme.subtext
                                                    }

                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: wifiCard.modelData.ssid
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 13
                                                        font.weight: wifiCard.modelData.active ? Font.Bold : Font.Normal
                                                        color: Theme.textColor
                                                    }

                                                    Text {
                                                        visible: wifiCard.modelData.protected
                                                        text: Theme.icons.lock
                                                        font.family: Theme.iconFontFamily
                                                        font.pixelSize: 13
                                                        color: Theme.subtext
                                                    }

                                                    Rectangle {
                                                        visible: wifiCard.modelData.is_5g
                                                        implicitWidth: 38
                                                        implicitHeight: 18
                                                        radius: 9
                                                        color: Theme.withAlpha(Theme.foreground, 0.08)
                                                        Text {
                                                            anchors.centerIn: parent
                                                            text: "5G"
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 10
                                                            color: Theme.subtext
                                                        }
                                                    }

                                                    Text {
                                                        text: wifiCard.modelData.signal + "%"
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 12
                                                        color: Theme.subtext
                                                    }

                                                    ActionBtn {
                                                        visible: !wifiCard.modelData.active && !wifiCard.isConnecting
                                                        icon: Theme.icons.confirm
                                                        text: Theme.t("net.connect_btn", "Conectar")
                                                        primary: true
                                                        onClicked: {
                                                            if (wifiCard.modelData.protected) {
                                                                win.netSelectedSsid = wifiCard.modelData.ssid;
                                                                win.netPassInput = "";
                                                            } else {
                                                                Quickshell.execDetached(["rice-network", "connect", wifiCard.modelData.ssid]);
                                                                loadNetProc.running = true;
                                                            }
                                                        }
                                                    }

                                                    Rectangle {
                                                        visible: wifiCard.modelData.active
                                                        implicitWidth: 64
                                                        implicitHeight: 27
                                                        radius: 12
                                                        color: Theme.tileHigh
                                                        Text {
                                                            anchors.centerIn: parent
                                                            text: Theme.t("net.active_badge", "Ativa")
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 11
                                                            font.weight: Font.Bold
                                                            color: Theme.primary
                                                        }
                                                    }
                                                }

                                                RowLayout {
                                                    visible: wifiCard.isConnecting
                                                    Layout.fillWidth: true
                                                    spacing: 8

                                                    Rectangle {
                                                        Layout.fillWidth: true
                                                        implicitHeight: 36
                                                        radius: 8
                                                        color: Theme.background
                                                        border.width: 1
                                                        border.color: Theme.primary

                                                        TextInput {
                                                            id: passInput
                                                            anchors.fill: parent
                                                            anchors.margins: 6
                                                            echoMode: TextInput.Password
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 13
                                                            color: Theme.textColor
                                                            clip: true
                                                            onTextChanged: win.netPassInput = text
                                                            Text {
                                                                visible: !passInput.text
                                                                text: Theme.t("net.password_placeholder", "Digite a senha do Wi-Fi...")
                                                                font.family: Theme.fontFamily
                                                                font.pixelSize: 12
                                                                color: Theme.subtext
                                                            }
                                                        }
                                                    }

                                                    ActionBtn {
                                                        icon: Theme.icons.confirm
                                                        text: Theme.t("net.confirm", "Confirmar")
                                                        primary: true
                                                        onClicked: {
                                                            Quickshell.execDetached(["rice-network", "connect", wifiCard.modelData.ssid, win.netPassInput]);
                                                            win.netSelectedSsid = "";
                                                            loadNetProc.running = true;
                                                        }
                                                    }

                                                    ActionBtn {
                                                        icon: Theme.icons.close
                                                        text: Theme.t("common.cancel", "Cancelar")
                                                        onClicked: win.netSelectedSsid = ""
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // ==================== ABA 12: APLICATIVOS PADRÃO ====================
                        Flickable {
                            anchors.fill: parent
                            visible: win.currentTab === 12
                            contentHeight: defCol.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: PanelScroll {}

                            ColumnLayout {
                                id: defCol
                                width: parent.width - 18   // faixa da barra de rolagem
                                spacing: 16

                                SectionHeader {
                                    title: Theme.t("defaults.section_title", "Aplicativos Padrão do Sistema")
                                    subtitle: Theme.t("defaults.section_sub", "Selecione quais programas abrem páginas da web, pastas, códigos, fotos e vídeos")
                                }

                                Repeater {
                                    model: [
                                        { id: "browser", title: "Navegador Web", icon: Theme.icons.dashboard, desc: Theme.t("defaults.cat_browser_desc", "Abre links HTTP/HTTPS e arquivos HTML") },
                                        { id: "filemanager", title: "Gerenciador de Pastas", icon: Theme.icons.laptop, desc: Theme.t("defaults.cat_filemanager_desc", "Abre diretórios e dispositivos") },
                                        { id: "editor", title: "Editor de Código & Texto", icon: Theme.icons.console, desc: Theme.t("defaults.cat_editor_desc", "Abre scripts, código-fonte e notas de texto") },
                                        { id: "video", title: "Player de Vídeo", icon: Theme.icons.media, desc: Theme.t("defaults.cat_video_desc", "Reproduz filmes, gravações e clipes MP4/MKV") },
                                        { id: "image", title: "Visualizador de Imagens", icon: Theme.icons.camera, desc: Theme.t("defaults.cat_image_desc", "Abre capturas de tela e fotos PNG/JPG") },
                                        { id: "audio", title: "Player de Música & Áudio", icon: Theme.icons.music, desc: Theme.t("defaults.cat_audio_desc", "Reproduz faixas MP3, FLAC, OGG, WAV e AAC") }
                                    ]
                                    delegate: Rectangle {
                                        id: defCatCard
                                        required property var modelData
                                        Layout.fillWidth: true
                                        implicitHeight: catCol.implicitHeight + 28
                                        radius: 12
                                        color: Theme.tile
                                        border.width: 1
                                        border.color: defCatCard.isPicking ? Theme.primary : Theme.withAlpha(Theme.outline, 0.2)

                                        property var catInfo: (win.defaultAppsData && win.defaultAppsData[defCatCard.modelData.id]) ? win.defaultAppsData[defCatCard.modelData.id] : null
                                        property bool isPicking: win.pickingDefaultCategory === defCatCard.modelData.id

                                        ColumnLayout {
                                            id: catCol
                                            anchors.fill: parent
                                            anchors.margins: 14
                                            spacing: 12

                                            // Cabeçalho da Categoria
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                Text {
                                                    text: defCatCard.modelData.icon
                                                    font.family: Theme.iconFontFamily
                                                    font.pixelSize: 20
                                                    color: Theme.primary
                                                }
                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 1
                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: defCatCard.modelData.title
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 15
                                                        font.weight: Font.DemiBold
                                                        color: Theme.textColor
                                                    }
                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: defCatCard.modelData.desc
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 11
                                                        color: Theme.subtext
                                                    }
                                                }
                                            }

                                            // Banner do App Padrão Atual
                                            Rectangle {
                                                Layout.fillWidth: true
                                                implicitHeight: 52
                                                radius: 8
                                                color: Theme.withAlpha(Theme.background, 0.6)
                                                border.width: 1
                                                border.color: Theme.withAlpha(Theme.outline, 0.2)

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 12
                                                    anchors.rightMargin: 12
                                                    spacing: 10

                                                    Image {
                                                        Layout.preferredWidth: 26
                                                        Layout.preferredHeight: 26
                                                        source: (defCatCard.catInfo && defCatCard.catInfo.current_icon) ? win.appIconSource(defCatCard.catInfo.current_icon) : win.appIconSource("")
                                                        fillMode: Image.PreserveAspectFit
                                                    }

                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 0
                                                        Text {
                                                            Layout.fillWidth: true
                                                            text: (defCatCard.catInfo && defCatCard.catInfo.current_name) ? defCatCard.catInfo.current_name : Theme.t("defaults.not_set", "Não definido")
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 13
                                                            font.weight: Font.DemiBold
                                                            color: Theme.textColor
                                                            elide: Text.ElideRight
                                                        }
                                                        Text {
                                                            Layout.fillWidth: true
                                                            text: (defCatCard.catInfo && defCatCard.catInfo.current_desktop) ? defCatCard.catInfo.current_desktop : Theme.t("defaults.no_app_assoc", "Nenhum aplicativo associado")
                                                            font.family: Theme.monoFamily
                                                            font.pixelSize: 10
                                                            color: Theme.subtext
                                                            elide: Text.ElideRight
                                                        }
                                                    }

                                                    Rectangle {
                                                        implicitHeight: 22
                                                        implicitWidth: currentBadgeRow.implicitWidth + 14
                                                        radius: 6
                                                        color: (defCatCard.catInfo && defCatCard.catInfo.is_set) ? Theme.tileHigh : Theme.withAlpha(Theme.warning, 0.2)
                                                        border.width: 1
                                                        border.color: (defCatCard.catInfo && defCatCard.catInfo.is_set) ? Theme.primary : Theme.warning

                                                        RowLayout {
                                                            id: currentBadgeRow
                                                            anchors.centerIn: parent
                                                            spacing: 4
                                                            Text {
                                                                text: (defCatCard.catInfo && defCatCard.catInfo.is_set) ? Theme.icons.confirm : Theme.icons.alert
                                                                font.family: Theme.iconFontFamily
                                                                font.pixelSize: 12
                                                                color: (defCatCard.catInfo && defCatCard.catInfo.is_set) ? Theme.primary : Theme.warning
                                                            }
                                                            Text {
                                                                text: (defCatCard.catInfo && defCatCard.catInfo.is_set) ? Theme.t("defaults.active_default", "Padrão Ativo") : "Não Definido"
                                                                font.family: Theme.fontFamily
                                                                font.pixelSize: 11
                                                                font.weight: Font.Bold
                                                                color: (defCatCard.catInfo && defCatCard.catInfo.is_set) ? Theme.textColor : Theme.warning
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            // Linha de Ação: Entrada Manual Direta + Botões
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 8

                                                Rectangle {
                                                    Layout.fillWidth: true
                                                    implicitHeight: 38
                                                    radius: 8
                                                    color: Theme.background
                                                    border.width: 1
                                                    border.color: customInput.activeFocus ? Theme.primary : Theme.withAlpha(Theme.outline, 0.3)

                                                    RowLayout {
                                                        anchors.fill: parent
                                                        anchors.leftMargin: 10
                                                        anchors.rightMargin: 10
                                                        spacing: 8

                                                        Text {
                                                            text: Theme.icons.pencil
                                                            font.family: Theme.iconFontFamily
                                                            font.pixelSize: 13
                                                            color: Theme.subtext
                                                        }

                                                        TextInput {
                                                            id: customInput
                                                            Layout.fillWidth: true
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 12
                                                            color: Theme.textColor
                                                            selectByMouse: true
                                                            clip: true
                                                            text: ""

                                                            Text {
                                                                visible: !customInput.text && !customInput.activeFocus
                                                                text: Theme.t("defaults.input_placeholder", "Digitar app específico (ex: zen, firefox, code, dolphin, mpv)...")
                                                                font.family: Theme.fontFamily
                                                                font.pixelSize: 12
                                                                color: Theme.withAlpha(Theme.subtext, 0.6)
                                                            }

                                                            onAccepted: applyBtnArea.clicked(null)
                                                        }

                                                        Text {
                                                            visible: customInput.text.length > 0
                                                            text: Theme.icons.close
                                                            font.family: Theme.iconFontFamily
                                                            font.pixelSize: 13
                                                            color: Theme.subtext
                                                            MouseArea {
                                                                anchors.fill: parent
                                                                cursorShape: Qt.PointingHandCursor
                                                                onClicked: customInput.text = ""
                                                            }
                                                        }
                                                    }
                                                }

                                                // Botão Salvar App Digitado
                                                Rectangle {
                                                    implicitHeight: 38
                                                    implicitWidth: applyRow.implicitWidth + 20
                                                    radius: 8
                                                    color: applyBtnArea.containsMouse ? Theme.mix(Theme.primary, Theme.background, 0.2) : Theme.primary

                                                    RowLayout {
                                                        id: applyRow
                                                        anchors.centerIn: parent
                                                        spacing: 6
                                                        Text {
                                                            text: Theme.icons.confirm
                                                            font.family: Theme.iconFontFamily
                                                            font.pixelSize: 13
                                                            color: Theme.background
                                                        }
                                                        Text {
                                                            text: Theme.t("defaults.save_btn", "Salvar")
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 12
                                                            font.weight: Font.Bold
                                                            color: Theme.background
                                                        }
                                                    }

                                                    MouseArea {
                                                        id: applyBtnArea
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: {
                                                            const val = customInput.text.trim();
                                                            if (!val) {
                                                                win.showToast(Theme.t("toast.type_app_name", "Digite o nome de um app ou escolha na lista"));
                                                                return;
                                                            }
                                                            Quickshell.execDetached(["rice-default-apps", "set", defCatCard.modelData.id, val]);
                                                            win.showToast(Theme.t("toast.setting", "Definindo ") + val + " como padrão...");
                                                            customInput.text = "";
                                                            defaultAppsRefreshTimer.restart();
                                                        }
                                                    }
                                                }

                                                // Botão Escolher dos Apps Instalados
                                                Rectangle {
                                                    implicitHeight: 38
                                                    implicitWidth: pickBtnRow.implicitWidth + 20
                                                    radius: 8
                                                    color: defCatCard.isPicking ? Theme.tileHigh : (pickBtnArea.containsMouse ? Theme.tileHigh : Theme.background)
                                                    border.width: 1
                                                    border.color: defCatCard.isPicking ? Theme.primary : Theme.withAlpha(Theme.outline, 0.3)

                                                    RowLayout {
                                                        id: pickBtnRow
                                                        anchors.centerIn: parent
                                                        spacing: 6
                                                        Text {
                                                            text: defCatCard.isPicking ? Theme.icons.close : Theme.icons.magnify
                                                            font.family: Theme.iconFontFamily
                                                            font.pixelSize: 13
                                                            color: defCatCard.isPicking ? Theme.primary : Theme.textColor
                                                        }
                                                        Text {
                                                            text: defCatCard.isPicking ? "Fechar Lista" : Theme.t("defaults.choose_app", "Escolher App...")
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 12
                                                            font.weight: Font.Medium
                                                            color: defCatCard.isPicking ? Theme.primary : Theme.textColor
                                                        }
                                                    }

                                                    MouseArea {
                                                        id: pickBtnArea
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: {
                                                            if (defCatCard.isPicking) {
                                                                win.pickingDefaultCategory = "";
                                                            } else {
                                                                win.pickingDefaultCategory = defCatCard.modelData.id;
                                                                win.defaultAppSearchQuery = "";
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            // Gaveta Expansível com Todos os Aplicativos do Sistema
                                            Rectangle {
                                                Layout.fillWidth: true
                                                implicitHeight: pickerCol.implicitHeight + 20
                                                visible: defCatCard.isPicking
                                                radius: 10
                                                color: Theme.withAlpha(Theme.background, 0.85)
                                                border.width: 1
                                                border.color: Theme.withAlpha(Theme.primary, 0.3)

                                                ColumnLayout {
                                                    id: pickerCol
                                                    anchors.fill: parent
                                                    anchors.margins: 10
                                                    spacing: 8

                                                    // Campo de busca com filtro dinâmico
                                                    Rectangle {
                                                        Layout.fillWidth: true
                                                        implicitHeight: 36
                                                        radius: 6
                                                        color: Theme.background
                                                        border.width: 1
                                                        border.color: searchAppInput.activeFocus ? Theme.primary : Theme.withAlpha(Theme.outline, 0.25)

                                                        RowLayout {
                                                            anchors.fill: parent
                                                            anchors.leftMargin: 8
                                                            anchors.rightMargin: 8
                                                            spacing: 6

                                                            Text {
                                                                text: Theme.icons.magnify
                                                                font.family: Theme.iconFontFamily
                                                                font.pixelSize: 13
                                                                color: Theme.subtext
                                                            }

                                                            TextInput {
                                                                id: searchAppInput
                                                                Layout.fillWidth: true
                                                                font.family: Theme.fontFamily
                                                                font.pixelSize: 12
                                                                color: Theme.textColor
                                                                selectByMouse: true
                                                                clip: true
                                                                text: win.defaultAppSearchQuery
                                                                onTextChanged: win.defaultAppSearchQuery = text

                                                                Text {
                                                                    visible: !searchAppInput.text
                                                                    text: Theme.t("defaults.search_placeholder", "Pesquisar entre todos os aplicativos do sistema...")
                                                                    font.family: Theme.fontFamily
                                                                    font.pixelSize: 12
                                                                    color: Theme.withAlpha(Theme.subtext, 0.6)
                                                                }
                                                            }
                                                        }
                                                    }

                                                    // Lista rolável de aplicativos instalados
                                                    Flickable {
                                                        Layout.fillWidth: true
                                                        implicitHeight: Math.min(appListCol.implicitHeight, 210)
                                                        contentHeight: appListCol.implicitHeight
                                                        clip: true
                                                        boundsBehavior: Flickable.StopAtBounds
                                                        ScrollBar.vertical: PanelScroll {}

                                                        ColumnLayout {
                                                            id: appListCol
                                                            width: parent.width - 18   // faixa da barra de rolagem
                                                            spacing: 4

                                                            Repeater {
                                                                model: {
                                                                    const q = (win.defaultAppSearchQuery || "").toLowerCase().trim();
                                                                    const list = win.availableApps || [];
                                                                    if (!q) return list;
                                                                    return list.filter(a => {
                                                                        const name = (a.name || "").toLowerCase();
                                                                        const file = (a.filename || "").toLowerCase();
                                                                        const comment = (a.comment || "").toLowerCase();
                                                                        return name.includes(q) || file.includes(q) || comment.includes(q);
                                                                    });
                                                                }
                                                                delegate: Rectangle {
                                                                    id: appItemRow
                                                                    required property var modelData
                                                                    Layout.fillWidth: true
                                                                    implicitHeight: 43
                                                                    radius: 6
                                                                    color: appItemArea.containsMouse ? Theme.tileHigh : Theme.withAlpha(Theme.tile, 0.5)
                                                                    border.width: (defCatCard.catInfo && defCatCard.catInfo.current_desktop === appItemRow.modelData.filename) ? 1 : 0
                                                                    border.color: Theme.primary

                                                                    RowLayout {
                                                                        anchors.fill: parent
                                                                        anchors.leftMargin: 8
                                                                        anchors.rightMargin: 8
                                                                        spacing: 10

                                                                        Image {
                                                                            Layout.preferredWidth: 24
                                                                            Layout.preferredHeight: 24
                                                                            source: (win.open && win.currentTab === 12) ? win.appIconSource(appItemRow.modelData.icon) : ""
                                                                            asynchronous: true
                                                                            fillMode: Image.PreserveAspectFit
                                                                        }

                                                                        ColumnLayout {
                                                                            Layout.fillWidth: true
                                                                            spacing: 0
                                                                            Text {
                                                                                Layout.fillWidth: true
                                                                                text: appItemRow.modelData.name
                                                                                font.family: Theme.fontFamily
                                                                                font.pixelSize: 12
                                                                                font.weight: Font.DemiBold
                                                                                color: Theme.textColor
                                                                                elide: Text.ElideRight
                                                                            }
                                                                            Text {
                                                                                Layout.fillWidth: true
                                                                                text: appItemRow.modelData.filename
                                                                                font.family: Theme.monoFamily
                                                                                font.pixelSize: 10
                                                                                color: Theme.subtext
                                                                                elide: Text.ElideRight
                                                                            }
                                                                        }

                                                                        Text {
                                                                            visible: defCatCard.catInfo && defCatCard.catInfo.current_desktop === appItemRow.modelData.filename
                                                                            text: Theme.icons.confirm + Theme.t("defaults.current_tag", " Atual")
                                                                            font.family: Theme.fontFamily
                                                                            font.pixelSize: 11
                                                                            font.weight: Font.Bold
                                                                            color: Theme.primary
                                                                        }
                                                                    }

                                                                    MouseArea {
                                                                        id: appItemArea
                                                                        anchors.fill: parent
                                                                        hoverEnabled: true
                                                                        cursorShape: Qt.PointingHandCursor
                                                                        onClicked: {
                                                                            Quickshell.execDetached(["rice-default-apps", "set", defCatCard.modelData.id, appItemRow.modelData.filename]);
                                                                            win.showToast(Theme.t("toast.set_default", "Definido como padrão: ") + appItemRow.modelData.name);
                                                                            win.pickingDefaultCategory = "";
                                                                            defaultAppsRefreshTimer.restart();
                                                                        }
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                Timer {
                                    id: defaultAppsRefreshTimer
                                    interval: 600
                                    onTriggered: {
                                        loadDefaultAppsProc.running = true;
                                    }
                                }
                            }
                        }

                        // ==================== ABA 13: JOGOS & GPU ====================
                        Flickable {
                            anchors.fill: parent
                            visible: win.currentTab === 13
                            contentHeight: gamingCol.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: PanelScroll {}

                            ColumnLayout {
                                id: gamingCol
                                width: parent.width - 18   // faixa da barra de rolagem
                                spacing: 16

                                SectionHeader {
                                    title: Theme.t("gaming.section_title", "Jogos & Placa Gráfica Dedicada")
                                    subtitle: Theme.t("gaming.section_sub", "Monitore a NVIDIA GeForce RTX 3050, GameMode e parâmetros da Steam")
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 74
                                        radius: 12
                                        color: Theme.tile
                                        border.width: 1
                                        border.color: Theme.withAlpha(Theme.outline, 0.2)

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.margins: 12
                                            spacing: 10
                                            Rectangle {
                                                implicitWidth: 43; implicitHeight: 43; radius: 10
                                                color: Theme.withAlpha("#ff7733", 0.2)
                                                Text {
                                                    anchors.centerIn: parent
                                                    text: "🌡️"
                                                    font.pixelSize: 18
                                                }
                                            }
                                            ColumnLayout {
                                                spacing: 2
                                                Text {
                                                    text: Theme.t("gaming.gpu_temp", "Temperatura GPU")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 11
                                                    color: Theme.subtext
                                                }
                                                Text {
                                                    text: (win.gamingData && win.gamingData.gpu && win.gamingData.gpu.temp ? win.gamingData.gpu.temp : "--") + " °C"
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 18
                                                    font.weight: Font.Bold
                                                    color: Theme.textColor
                                                }
                                            }
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 74
                                        radius: 12
                                        color: Theme.tile
                                        border.width: 1
                                        border.color: Theme.withAlpha(Theme.outline, 0.2)

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.margins: 12
                                            spacing: 10
                                            Rectangle {
                                                implicitWidth: 43; implicitHeight: 43; radius: 10
                                                color: Theme.tileHigh
                                                Text {
                                                    anchors.centerIn: parent
                                                    text: Theme.icons.memory
                                                    font.family: Theme.iconFontFamily
                                                    font.pixelSize: 18
                                                    color: Theme.primary
                                                }
                                            }
                                            ColumnLayout {
                                                spacing: 2
                                                Text {
                                                    text: Theme.t("gaming.vram_used", "VRAM Utilizada")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 11
                                                    color: Theme.subtext
                                                }
                                                Text {
                                                    text: (win.gamingData && win.gamingData.gpu && win.gamingData.gpu.vram_used ? win.gamingData.gpu.vram_used : 0) + " / " + (win.gamingData && win.gamingData.gpu && win.gamingData.gpu.vram_total ? win.gamingData.gpu.vram_total : 4096) + " MB"
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 15
                                                    font.weight: Font.Bold
                                                    color: Theme.textColor
                                                }
                                            }
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 74
                                        radius: 12
                                        color: Theme.tile
                                        border.width: 1
                                        border.color: Theme.withAlpha(Theme.outline, 0.2)

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.margins: 12
                                            spacing: 10
                                            Rectangle {
                                                implicitWidth: 43; implicitHeight: 43; radius: 10
                                                color: Theme.tileHigh
                                                Text {
                                                    anchors.centerIn: parent
                                                    text: Theme.icons.gpu
                                                    font.family: Theme.iconFontFamily
                                                    font.pixelSize: 18
                                                    color: Theme.primary
                                                }
                                            }
                                            ColumnLayout {
                                                spacing: 2
                                                Text {
                                                    text: Theme.t("gaming.nvidia_driver", "Driver NVIDIA")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 11
                                                    color: Theme.subtext
                                                }
                                                Text {
                                                    text: win.gamingData && win.gamingData.gpu && win.gamingData.gpu.driver ? win.gamingData.gpu.driver : Theme.t("common.active", "Ativo")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 15
                                                    font.weight: Font.Bold
                                                    color: Theme.textColor
                                                }
                                            }
                                        }
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 64
                                    radius: 12
                                    color: Theme.tile
                                    border.width: 1
                                    border.color: Theme.withAlpha(Theme.outline, 0.2)

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        spacing: 12

                                        Text {
                                            text: Theme.icons.speed
                                            font.family: Theme.iconFontFamily
                                            font.pixelSize: 25
                                            color: win.gamingData && win.gamingData.gamemode_active ? Theme.primary : Theme.subtext
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Text {
                                                Layout.fillWidth: true
                                                text: Theme.t("gaming.gamemode_title", "Feral GameMode")
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 15
                                                font.weight: Font.DemiBold
                                                color: Theme.textColor
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                text: Theme.t("gaming.gamemode_desc", "Otimiza a CPU para priorizar taxas de quadros (FPS) e reduz a latência nos jogos")
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                color: Theme.subtext
                                            }
                                        }

                                        SwitchToggle {
                                            checked: win.gamingData && win.gamingData.gamemode_active
                                            onToggled: {
                                                Quickshell.execDetached(["rice-gaming", "toggle-gamemode"]);
                                                loadGamingProc.running = true;
                                            }
                                        }
                                    }
                                }

                                SectionHeader {
                                    title: Theme.t("gaming.steam_params", "Parâmetros para Jogos da Steam")
                                    subtitle: Theme.t("gaming.steam_params_sub", "Clique em Copiar e cole nas Propriedades do Jogo -> Opções de Inicialização")
                                }

                                Repeater {
                                    model: [
                                        { id: "nvidia", title: "NVIDIA Dedicada (prime-run)", param: "prime-run %command%", desc: Theme.t("gaming.param_nvidia_desc", "Garante que o jogo rode diretamente na GPU dedicada NVIDIA RTX 3050.") },
                                        { id: "gamemode", title: "NVIDIA + Feral GameMode", param: "gamemoderun prime-run %command%", desc: Theme.t("gaming.param_gamemode_desc", "Combina aceleração máxima da GPU com prioridade de processador.") },
                                        { id: "compat", title: "Compatibilidade (Desativa NVAPI)", param: "PROTON_DISABLE_NVAPI=1 prime-run %command%", desc: Theme.t("gaming.param_compat_desc", "Use apenas se algum jogo der tela preta ou erro com DLSS.") }
                                    ]
                                    delegate: Rectangle {
                                        id: steamCard
                                        required property var modelData
                                        Layout.fillWidth: true
                                        implicitHeight: 70
                                        radius: 10
                                        color: Theme.tile
                                        border.width: 1
                                        border.color: Theme.withAlpha(Theme.outline, 0.2)

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.margins: 12
                                            spacing: 12

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: steamCard.modelData.title
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 13
                                                    font.weight: Font.DemiBold
                                                    color: Theme.textColor
                                                }
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: steamCard.modelData.desc
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 11
                                                    color: Theme.subtext
                                                }
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: steamCard.modelData.param
                                                    font.family: Theme.monoFamily
                                                    font.pixelSize: 11
                                                    font.weight: Font.Bold
                                                    color: Theme.primary
                                                }
                                            }

                                            ActionBtn {
                                                icon: Theme.icons.confirm
                                                text: Theme.t("gaming.copy", "Copiar")
                                                primary: false
                                                onClicked: {
                                                    Quickshell.execDetached(["rice-gaming", "copy-param", steamCard.modelData.id]);
                                                    showToast(Theme.t("toast.param_copied", "Parâmetro copiado para a área de transferência!"));
                                                }
                                            }
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12
                                    ActionBtn {
                                        icon: Theme.icons.gamepad
                                        text: Theme.t("gaming.open_steam", "Abrir Steam")
                                        onClicked: Quickshell.execDetached(["steam"])
                                    }
                                    ActionBtn {
                                        icon: Theme.icons.speed
                                        text: Theme.t("gaming.open_heroic", "Abrir Heroic Games")
                                        onClicked: Quickshell.execDetached(["heroic"])
                                    }
                                    Item { Layout.fillWidth: true }
                                }
                            }
                        }

                        // ==================== ABA 14: ARMAZENAMENTO ====================
                        Flickable {
                            anchors.fill: parent
                            visible: win.currentTab === 14
                            contentHeight: storCol.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: PanelScroll {}

                            ColumnLayout {
                                id: storCol
                                width: parent.width - 18   // faixa da barra de rolagem
                                spacing: 16

                                SectionHeader {
                                    title: Theme.t("storage.section_title", "Armazenamento & Limpeza Segura")
                                    subtitle: Theme.t("storage.section_sub", "Monitore o SSD e libere gigabytes de caches temporários sem risco")
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 96
                                    radius: 12
                                    color: Theme.tile
                                    border.width: 1
                                    border.color: Theme.withAlpha(Theme.outline, 0.2)

                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        spacing: 8

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text {
                                                text: Theme.t("storage.ssd_root", "SSD Principal (Partição Btrfs /)")
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 15
                                                font.weight: Font.DemiBold
                                                color: Theme.textColor
                                            }
                                            Item { Layout.fillWidth: true }
                                            Text {
                                                text: (win.storageData ? win.storageData.root_used : "") + " " + Theme.t("storage.used_of", "usado de") + " " + (win.storageData ? win.storageData.root_total : "") + " (" + (win.storageData ? win.storageData.root_avail : "") + " " + Theme.t("storage.free", "livres") + ")"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                color: Theme.subtext
                                            }
                                        }

                                        Rectangle {
                                            Layout.fillWidth: true
                                            implicitHeight: 12
                                            radius: 6
                                            color: Theme.background

                                            Rectangle {
                                                height: parent.height
                                                width: parent.width * ((win.storageData && win.storageData.root_pct ? win.storageData.root_pct : 0) / 100.0)
                                                radius: 6
                                                color: (win.storageData && win.storageData.root_pct > 85) ? "#ff5555" : Theme.primary
                                            }
                                        }

                                        Text {
                                            text: (win.storageData ? win.storageData.root_pct : 0) + "% " + Theme.t("storage.space_occupied", "do espaço ocupado")
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            color: Theme.subtext
                                        }
                                    }
                                }

                                SectionHeader {
                                    title: Theme.t("storage.section_recover", "Caches & Espaço Recuperável")
                                    subtitle: Theme.t("storage.section_recover_sub", "Arquivos que podem ser apagados com segurança para recuperar espaço")
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10

                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 80
                                        radius: 10
                                        color: Theme.tile
                                        border.width: 1
                                        border.color: Theme.withAlpha(Theme.outline, 0.2)
                                        ColumnLayout {
                                            anchors.centerIn: parent
                                            spacing: 2
                                            Text {
                                                Layout.alignment: Qt.AlignHCenter
                                                text: Theme.t("storage.pacman_cache", "Cache Pacman")
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                color: Theme.subtext
                                            }
                                            Text {
                                                Layout.alignment: Qt.AlignHCenter
                                                text: win.storageData ? win.storageData.pacman_cache : "0 B"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 17
                                                font.weight: Font.Bold
                                                color: Theme.primary
                                            }
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 80
                                        radius: 10
                                        color: Theme.tile
                                        border.width: 1
                                        border.color: Theme.withAlpha(Theme.outline, 0.2)
                                        ColumnLayout {
                                            anchors.centerIn: parent
                                            spacing: 2
                                            Text {
                                                Layout.alignment: Qt.AlignHCenter
                                                text: Theme.t("storage.thumbnails", "Miniaturas")
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                color: Theme.subtext
                                            }
                                            Text {
                                                Layout.alignment: Qt.AlignHCenter
                                                text: win.storageData ? win.storageData.thumbnails : "0 B"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 17
                                                font.weight: Font.Bold
                                                color: Theme.primary
                                            }
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 80
                                        radius: 10
                                        color: Theme.tile
                                        border.width: 1
                                        border.color: Theme.withAlpha(Theme.outline, 0.2)
                                        ColumnLayout {
                                            anchors.centerIn: parent
                                            spacing: 2
                                            Text {
                                                Layout.alignment: Qt.AlignHCenter
                                                text: Theme.t("storage.trash", "Lixeira")
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                color: Theme.subtext
                                            }
                                            Text {
                                                Layout.alignment: Qt.AlignHCenter
                                                text: win.storageData ? win.storageData.trash : "0 B"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 17
                                                font.weight: Font.Bold
                                                color: Theme.primary
                                            }
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 80
                                        radius: 10
                                        color: Theme.tile
                                        border.width: 1
                                        border.color: Theme.withAlpha(Theme.outline, 0.2)
                                        ColumnLayout {
                                            anchors.centerIn: parent
                                            spacing: 2
                                            Text {
                                                Layout.alignment: Qt.AlignHCenter
                                                text: Theme.t("storage.app_cache", "Caches de Apps")
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                color: Theme.subtext
                                            }
                                            Text {
                                                Layout.alignment: Qt.AlignHCenter
                                                text: win.storageData ? win.storageData.user_cache : "0 B"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 17
                                                font.weight: Font.Bold
                                                color: Theme.primary
                                            }
                                        }
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 63
                                        radius: 10
                                        color: Theme.tile
                                        border.width: 1
                                        border.color: Theme.withAlpha(Theme.outline, 0.2)
                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.margins: 12
                                            spacing: 12
                                            Text {
                                                text: Theme.icons.packages
                                                font.family: Theme.iconFontFamily
                                                font.pixelSize: 20
                                                color: Theme.primary
                                            }
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 1
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: Theme.t("storage.clean_pacman_title", "Limpar Pacotes Antigos do Pacman")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 13
                                                    font.weight: Font.DemiBold
                                                    color: Theme.textColor
                                                }
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: Theme.t("storage.clean_pacman_desc", "Mantém as 2 últimas versões instaladas para rollback seguro e remove o restante.")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 11
                                                    color: Theme.subtext
                                                }
                                            }
                                            ActionBtn {
                                                icon: Theme.icons.broom
                                                text: Theme.t("storage.clean_btn", "Limpar")
                                                onClicked: {
                                                    Quickshell.execDetached(["rice-storage", "clean-pacman"]);
                                                    loadStorageProc.running = true;
                                                }
                                            }
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 63
                                        radius: 10
                                        color: Theme.tile
                                        border.width: 1
                                        border.color: Theme.withAlpha(Theme.outline, 0.2)
                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.margins: 12
                                            spacing: 12
                                            Text {
                                                text: Theme.icons.camera
                                                font.family: Theme.iconFontFamily
                                                font.pixelSize: 20
                                                color: Theme.primary
                                            }
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 1
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: Theme.t("storage.clean_thumbs_title", "Limpar Miniaturas em Cache")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 13
                                                    font.weight: Font.DemiBold
                                                    color: Theme.textColor
                                                }
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: Theme.t("storage.clean_thumbs_desc", "Remove thumbnails geradas para arquivos e vídeos. Elas serão recriadas se necessário.")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 11
                                                    color: Theme.subtext
                                                }
                                            }
                                            ActionBtn {
                                                icon: Theme.icons.broom
                                                text: Theme.t("storage.clean_btn", "Limpar")
                                                onClicked: {
                                                    Quickshell.execDetached(["rice-storage", "clean-thumbnails"]);
                                                    loadStorageProc.running = true;
                                                }
                                            }
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 63
                                        radius: 10
                                        color: Theme.tile
                                        border.width: 1
                                        border.color: Theme.withAlpha(Theme.outline, 0.2)
                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.margins: 12
                                            spacing: 12
                                            Text {
                                                text: Theme.icons.trash
                                                font.family: Theme.iconFontFamily
                                                font.pixelSize: 20
                                                color: Theme.primary
                                            }
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 1
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: Theme.t("storage.empty_trash_title", "Esvaziar Lixeira do Usuário")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 13
                                                    font.weight: Font.DemiBold
                                                    color: Theme.textColor
                                                }
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: Theme.t("storage.empty_trash_desc", "Apaga permanentemente os arquivos descartados em ~/.local/share/Trash.")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 11
                                                    color: Theme.subtext
                                                }
                                            }
                                            ActionBtn {
                                                icon: Theme.icons.trash
                                                text: Theme.t("storage.empty_btn", "Esvaziar")
                                                onClicked: {
                                                    Quickshell.execDetached(["rice-storage", "clean-trash"]);
                                                    loadStorageProc.running = true;
                                                }
                                            }
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 12
                                        ActionBtn {
                                            icon: Theme.icons.broom
                                            text: Theme.t("storage.deep_clean_btn", "Executar Limpeza Profunda Completa")
                                            primary: true
                                            onClicked: {
                                                Quickshell.execDetached(["rice-storage", "clean-all"]);
                                                loadStorageProc.running = true;
                                                showToast(Theme.t("toast.deep_clean_done", "Limpeza profunda concluída!"));
                                            }
                                        }
                                        Item { Layout.fillWidth: true }
                                    }
                                }
                            }
                        }

                        // ==================== ABA 15: GUIA DE ATALHOS ====================
                        Flickable {
                            anchors.fill: parent
                            visible: win.currentTab === 15 && !win.bindsSubPage
                            contentHeight: bindsCol.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: PanelScroll {}

                            ColumnLayout {
                                id: bindsCol
                                width: parent.width - 18   // faixa da barra de rolagem
                                spacing: 14

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    ActionBtn {
                                        icon: Theme.icons.info
                                        text: Theme.t("binds.welcome_btn", "Abrir Guia de Boas-vindas")
                                        primary: true
                                        onClicked: {
                                            win.open = false;
                                            Quickshell.execDetached(["quickshell", "ipc", "call", "welcome", "open"]);
                                        }
                                    }
                                    Item { Layout.fillWidth: true }
                                }

                                // Áreas de trabalho na vertical (rice-workspace-layout):
                                // troca as setas e o visual do Super + Tab.
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: wsLayoutRow.implicitHeight + 24
                                    radius: 12
                                    color: Theme.tile
                                    border.width: 1
                                    border.color: Theme.withAlpha(Theme.outline, 0.2)

                                    RowLayout {
                                        id: wsLayoutRow
                                        anchors.fill: parent
                                        anchors.margins: 12
                                        spacing: 10

                                        CfgToggle {
                                            title: Theme.t("binds.ws_vertical_title", "Áreas de trabalho na vertical")
                                            subtitle: win.wsVertical
                                                ? Theme.t("binds.ws_vertical_on", "Super + ↑/↓ troca de área (Shift leva a janela junto), Super + ←/→ troca de janela. O Super + Tab empilha de cima para baixo.")
                                                : Theme.t("binds.ws_vertical_off", "Hoje: Super + ←/→ troca de área e Super + ↑/↓ troca de janela. Ligado, as áreas ficam uma embaixo da outra.")
                                            checked: win.wsVertical
                                            onToggled: nextVal => {
                                                win.wsVertical = nextVal;
                                                Quickshell.execDetached(["rice-workspace-layout", nextVal ? "vertical" : "horizontal"]);
                                            }
                                        }
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: tipsRow.implicitHeight + 24
                                    radius: 12
                                    color: Theme.tile
                                    border.width: 1
                                    border.color: Theme.withAlpha(Theme.outline, 0.2)

                                    RowLayout {
                                        id: tipsRow
                                        anchors.fill: parent
                                        anchors.margins: 12
                                        spacing: 10

                                        CfgToggle {
                                            title: Theme.t("binds.tips_title", "Dicas de uso em notificação")
                                            subtitle: win.tipsRemaining > 0
                                                ? Theme.t("binds.tips_sub", "Ensinam um atalho de vez em quando. Cada dica aparece no máximo 2 vezes.")
                                                : Theme.t("binds.tips_done", "Todas as dicas já foram mostradas. Recomeçar faz elas voltarem.")
                                            checked: win.tipsEnabled
                                            onToggled: nextVal => {
                                                win.tipsEnabled = nextVal;
                                                setTipsProc.command = ["rice-tips", nextVal ? "on" : "off"];
                                                setTipsProc.running = true;
                                            }
                                        }
                                        ActionBtn {
                                            icon: Theme.icons.restore
                                            text: Theme.t("binds.tips_reset", "Recomeçar")
                                            onClicked: {
                                                setTipsProc.command = ["rice-tips", "reset"];
                                                setTipsProc.running = true;
                                                win.showToast(Theme.t("binds.tips_reset_toast", "As dicas vão aparecer de novo"));
                                            }
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    SectionHeader {
                                        title: Theme.t("binds.section_title", "Todos os atalhos")
                                        subtitle: Theme.t("binds.section_sub", "Clique num atalho para trocar a combinação de teclas. Botão direito devolve a original.")
                                    }
                                    Item { Layout.fillWidth: true }

                                    Rectangle {
                                        implicitWidth: 200
                                        implicitHeight: 36
                                        radius: 8
                                        color: Theme.background
                                        border.width: 1
                                        border.color: searchInput.activeFocus ? Theme.primary : Theme.withAlpha(Theme.outline, 0.2)

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.margins: 6
                                            spacing: 6
                                            Text {
                                                text: Theme.icons.magnify
                                                font.family: Theme.iconFontFamily
                                                font.pixelSize: 15
                                                color: Theme.subtext
                                            }
                                            TextInput {
                                                id: searchInput
                                                Layout.fillWidth: true
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                color: Theme.textColor
                                                clip: true
                                                onTextChanged: win.bindsFilter = text.toLowerCase()
                                                Text {
                                                    visible: !searchInput.text
                                                    text: Theme.t("binds.search_placeholder", "Buscar atalho...")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 12
                                                    color: Theme.subtext
                                                }
                                            }
                                        }
                                    }
                                }

                                // Banner de Personalização de Atalhos do Usuário
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: customBindsCol.implicitHeight + 24
                                    radius: 12
                                    color: Theme.tile
                                    border.width: 1
                                    border.color: Theme.withAlpha(Theme.primary, 0.4)

                                    ColumnLayout {
                                        id: customBindsCol
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        spacing: 10

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 10

                                            Rectangle {
                                                implicitWidth: 40
                                                implicitHeight: 40
                                                radius: 10
                                                color: Theme.tileHigh
                                                Text {
                                                    anchors.centerIn: parent
                                                    text: Theme.icons.tune
                                                    font.family: Theme.iconFontFamily
                                                    font.pixelSize: 20
                                                    color: Theme.primary
                                                }
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: Theme.t("binds.custom_title", "Personalizar Atalhos Próprios (~/.config/hypr/user-binds.lua)")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 15
                                                    font.weight: Font.Bold
                                                    color: Theme.textColor
                                                }
                                                Text {
                                                    text: Theme.t("binds.custom_desc", "Adicione ou altere qualquer atalho do Hyprland sem perder suas customizações em atualizações futuras.")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 11
                                                    color: Theme.subtext
                                                    wrapMode: Text.WordWrap
                                                    Layout.fillWidth: true
                                                }
                                            }

                                            ActionBtn {
                                                icon: Theme.icons.pencil
                                                text: Theme.t("binds.custom_btn", "Gerenciar Atalhos dos Programas")
                                                primary: true
                                                onClicked: {
                                                    loadAppBindsProc.running = true;
                                                    win.bindsSubPage = true;
                                                }
                                            }
                                        }
                                    }
                                }

                                // Todos os atalhos em três colunas, categorias
                                // inteiras distribuídas na coluna mais curta —
                                // antes era um Flow por categoria, e cada chip
                                // tinha uma largura, o que embaralhava a leitura.
                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.topMargin: 4
                                    spacing: 14

                                    Repeater {
                                        model: 3
                                        delegate: ColumnLayout {
                                            id: bindCol
                                            required property int index
                                            Layout.fillWidth: true
                                            Layout.alignment: Qt.AlignTop
                                            spacing: 10

                                            Repeater {
                                                model: win.bindColumns[bindCol.index] || []
                                                delegate: ColumnLayout {
                                                    id: catBlock
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    spacing: 5

                                                    Text {
                                                        Layout.fillWidth: true
                                                        Layout.topMargin: 2
                                                        text: catBlock.modelData.cat
                                                        wrapMode: Text.WordWrap
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 12
                                                        font.weight: Font.Bold
                                                        color: Theme.secondary
                                                    }

                                                    Repeater {
                                                        model: catBlock.modelData.binds
                                                        delegate: Rectangle {
                                                            id: guideBind
                                                            required property var modelData
                                                            // Cada atalho que o rice define numa linha
                                                            // sozinha pode ser trocado daqui: o
                                                            // rice-app-binds desfaz o original e religa
                                                            // a mesma ação na tecla nova.
                                                            readonly property var info: guideBind.modelData.user
                                                                ? null : win.systemBindInfo(guideBind.modelData.key)
                                                            readonly property bool editable: guideBind.info !== null && guideBind.info.customizable
                                                            readonly property bool changed: guideBind.info !== null && guideBind.info.overridden

                                                            Layout.fillWidth: true
                                                            implicitHeight: Math.max(34, bindCol2.implicitHeight + 12)
                                                            radius: 8
                                                            color: guideArea.containsMouse && guideBind.editable ? Theme.tileHigh : Theme.tile
                                                            border.width: 1
                                                            border.color: guideBind.changed ? Theme.primary
                                                                                            : Theme.withAlpha(Theme.outline, 0.2)

                                                            ColumnLayout {
                                                                id: bindCol2
                                                                anchors.left: parent.left
                                                                anchors.right: parent.right
                                                                anchors.verticalCenter: parent.verticalCenter
                                                                anchors.leftMargin: 10
                                                                anchors.rightMargin: 10
                                                                spacing: 2

                                                                RowLayout {
                                                                    Layout.fillWidth: true
                                                                    spacing: 6

                                                                    // Teclas desenhadas (KeyCombo). Só troca o
                                                                    // texto quando a combinação foi realmente
                                                                    // alterada: senão perderia a grafia amigável.
                                                                    KeyCombo {
                                                                        combo: guideBind.changed ? guideBind.info.current
                                                                                                 : guideBind.modelData.key
                                                                        accent: guideBind.changed
                                                                    }

                                                                    Item { Layout.fillWidth: true }

                                                                    Text {
                                                                        visible: guideBind.editable
                                                                        text: guideBind.changed ? Theme.icons.restore : Theme.icons.pencil
                                                                        font.family: Theme.iconFontFamily
                                                                        font.pixelSize: 12
                                                                        color: guideArea.containsMouse ? Theme.primary : Theme.subtext
                                                                    }
                                                                }

                                                                Text {
                                                                    Layout.fillWidth: true
                                                                    text: guideBind.modelData.action
                                                                    wrapMode: Text.WordWrap
                                                                    font.family: Theme.fontFamily
                                                                    font.pixelSize: 11
                                                                    color: Theme.textColor
                                                                }
                                                            }

                                                            MouseArea {
                                                                id: guideArea
                                                                anchors.fill: parent
                                                                hoverEnabled: true
                                                                enabled: guideBind.editable
                                                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                                                cursorShape: Qt.PointingHandCursor
                                                                onClicked: mouse => {
                                                                    if (mouse.button === Qt.RightButton || guideBind.changed) {
                                                                        // botão direito (ou um já trocado) devolve o original
                                                                        saveSysBindProc.command = ["rice-app-binds", "override-reset",
                                                                                                   guideBind.modelData.key];
                                                                        saveSysBindProc.running = true;
                                                                        win.showToast(Theme.t("toast.bind_restored", "Atalho original restaurado"));
                                                                    } else {
                                                                        win.startSysBindCapture(guideBind.modelData.key, guideBind.modelData.action);
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // ============ ABA 15b: GERENCIAR ATALHOS DOS PROGRAMAS ============
                        // Sub-aba aberta pelo botão do guia. Aqui a lista é por
                        // programa: cada linha mostra o atalho que ele tem (ou
                        // que não tem) e deixa gravar, trocar ou apagar na hora.
                        Flickable {
                            anchors.fill: parent
                            // Mesma página em dois lugares: pelo botão do guia
                            // (aba 15) e como categoria própria em Personalização.
                            visible: (win.currentTab === 15 && win.bindsSubPage) || win.currentTab === 21
                            contentHeight: subBindsCol.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: PanelScroll {}

                            ColumnLayout {
                                id: subBindsCol
                                width: parent.width - 18   // faixa da barra de rolagem
                                spacing: 14

                                RowLayout {
                                    Layout.fillWidth: true
                                    // Sem essa folga o botão da direita passava
                                    // por baixo do X do painel.
                                    Layout.rightMargin: 44
                                    spacing: 12

                                    ActionBtn {
                                        visible: win.currentTab === 15
                                        icon: Theme.icons.chevronRight
                                        text: Theme.t("binds.sub_back", "Voltar ao guia")
                                        onClicked: {
                                            win.bindsSubPage = false;
                                            win.bindRecordingFor = "";
                                            win.bindCapturing = false;
                                        }
                                    }
                                    Item { Layout.fillWidth: true }
                                    ActionBtn {
                                        icon: Theme.icons.console
                                        text: Theme.t("binds.sub_advanced", "Editar o arquivo (avançado)")
                                        onClicked: {
                                            Quickshell.execDetached(["rice-edit-user-binds"]);
                                            win.showToast(Theme.t("binds.opened_toast", "Abrindo user-binds.lua..."));
                                        }
                                    }
                                }

                                SectionHeader {
                                    title: Theme.t("binds.sub_title", "Atalhos dos Programas")
                                    subtitle: Theme.t("binds.sub_desc", "Clique em Definir atalho, aperte a combinação de teclas e pronto.")
                                }

                                Text {
                                    Layout.fillWidth: true
                                    visible: win.bindConflict !== ""
                                    wrapMode: Text.WordWrap
                                    text: Theme.t("binds.app_conflict", "Atenção: essa combinação já era usada por outro atalho do sistema.")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    color: "#ffb347"
                                }

                                // ---- programas que já têm atalho ----
                                Text {
                                    Layout.fillWidth: true
                                    visible: win.appBinds.length > 0
                                    text: Theme.t("binds.sub_with", "Programas com atalho")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    color: Theme.subtext
                                }

                                Repeater {
                                    model: win.appBinds
                                    delegate: Rectangle {
                                        id: boundRow
                                        required property var modelData
                                        // "managed" = criado por aqui, então dá para trocar e
                                        // apagar. Os outros vêm do hyprland.lua do rice ou de
                                        // linhas que a pessoa escreveu à mão: aparecem para ela
                                        // saber que existem, mas não são mexidos daqui.
                                        readonly property bool managed: (boundRow.modelData.source || "managed") === "managed"
                                        Layout.fillWidth: true
                                        implicitHeight: 58
                                        radius: 10
                                        color: Theme.tile
                                        border.width: 1
                                        border.color: boundRow.managed ? Theme.withAlpha(Theme.primary, 0.35)
                                                                       : Theme.withAlpha(Theme.outline, 0.2)

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.margins: 10
                                            spacing: 12

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 1
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: boundRow.modelData.name
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 13
                                                    font.weight: Font.DemiBold
                                                    color: Theme.textColor
                                                }
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: boundRow.modelData.command
                                                    font.family: Theme.monoFamily
                                                    font.pixelSize: 11
                                                    color: Theme.subtext
                                                    elide: Text.ElideMiddle
                                                }
                                            }

                                            Rectangle {
                                                implicitWidth: Math.max(100, boundCombo.implicitWidth + 20)
                                                implicitHeight: 31
                                                radius: 7
                                                color: Theme.tileHigh
                                                Text {
                                                    id: boundCombo
                                                    anchors.centerIn: parent
                                                    text: boundRow.modelData.combo
                                                    font.family: Theme.monoFamily
                                                    font.pixelSize: 12
                                                    font.weight: Font.DemiBold
                                                    color: Theme.primary
                                                }
                                            }

                                            Text {
                                                visible: !boundRow.managed
                                                text: (boundRow.modelData.source === "system")
                                                    ? Theme.t("binds.sub_from_rice", "atalho do rice")
                                                    : Theme.t("binds.sub_from_file", "escrito à mão")
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 11
                                                color: Theme.subtext
                                            }

                                            ActionBtn {
                                                visible: boundRow.managed
                                                icon: Theme.icons.pencil
                                                text: Theme.t("binds.sub_change", "Trocar")
                                                onClicked: win.startBindCapture(boundRow.modelData.command, boundRow.modelData.name)
                                            }

                                            Rectangle {
                                                visible: boundRow.managed
                                                implicitWidth: 31
                                                implicitHeight: 31
                                                radius: 8
                                                color: rmRowArea.containsMouse ? Theme.critical : "transparent"
                                                Text {
                                                    anchors.centerIn: parent
                                                    text: Theme.icons.trash
                                                    font.family: Theme.iconFontFamily
                                                    font.pixelSize: 16
                                                    color: rmRowArea.containsMouse ? "#ffffff" : Theme.subtext
                                                }
                                                MouseArea {
                                                    id: rmRowArea
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: {
                                                        saveAppBindProc.command = ["rice-app-binds", "remove", boundRow.modelData.combo];
                                                        saveAppBindProc.running = true;
                                                        win.showToast(Theme.t("toast.bind_removed", "Atalho removido"));
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // ---- procurar um programa para dar atalho ----
                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.topMargin: 6
                                    spacing: 12

                                    Text {
                                        text: Theme.t("binds.sub_add", "Dar atalho a outro programa")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 12
                                        font.weight: Font.DemiBold
                                        color: Theme.subtext
                                    }
                                    Item { Layout.fillWidth: true }

                                    Rectangle {
                                        implicitWidth: 260
                                        implicitHeight: 36
                                        radius: 8
                                        color: Theme.background
                                        border.width: 1
                                        border.color: subBindSearch.activeFocus ? Theme.primary : Theme.withAlpha(Theme.outline, 0.2)

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.margins: 6
                                            spacing: 6
                                            Text {
                                                text: Theme.icons.magnify
                                                font.family: Theme.iconFontFamily
                                                font.pixelSize: 15
                                                color: Theme.subtext
                                            }
                                            TextInput {
                                                id: subBindSearch
                                                Layout.fillWidth: true
                                                verticalAlignment: TextInput.AlignVCenter
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 13
                                                color: Theme.textColor
                                                selectByMouse: true
                                                onTextChanged: win.bindAppQuery = text
                                                Text {
                                                    anchors.fill: parent
                                                    verticalAlignment: Text.AlignVCenter
                                                    visible: subBindSearch.text === ""
                                                    text: Theme.t("binds.app_ph2", "Procurar programa...")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 13
                                                    color: Theme.subtext
                                                }
                                            }
                                        }
                                    }
                                }

                                Text {
                                    Layout.fillWidth: true
                                    visible: win.bindAppQuery.trim() === ""
                                    text: Theme.t("binds.sub_search_hint", "Digite o nome de um programa acima para dar um atalho a ele.")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    color: Theme.subtext
                                }

                                Repeater {
                                    model: win.bindAppsFiltered
                                    delegate: Rectangle {
                                        id: freeRow
                                        required property var modelData
                                        readonly property string cmd: freeRow.modelData.exec || freeRow.modelData.name
                                        Layout.fillWidth: true
                                        implicitHeight: 54
                                        radius: 10
                                        color: Theme.tile
                                        border.width: 1
                                        border.color: Theme.withAlpha(Theme.outline, 0.2)

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.margins: 10
                                            spacing: 12

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 1
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: freeRow.modelData.name
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 13
                                                    font.weight: Font.DemiBold
                                                    color: Theme.textColor
                                                }
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: freeRow.cmd
                                                    font.family: Theme.monoFamily
                                                    font.pixelSize: 11
                                                    color: Theme.subtext
                                                    elide: Text.ElideMiddle
                                                }
                                            }

                                            Text {
                                                text: Theme.t("binds.sub_none", "sem atalho")
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                color: Theme.subtext
                                            }

                                            ActionBtn {
                                                icon: Theme.icons.plus
                                                primary: true
                                                text: Theme.t("binds.sub_set", "Definir atalho")
                                                onClicked: win.startBindCapture(freeRow.cmd, freeRow.modelData.name)
                                            }
                                        }
                                    }
                                }

                                SectionHeader {
                                    title: Theme.t("settings.discord_binds", "Atalhos Globais do Discord")
                                    subtitle: Theme.t("input.discord_sub", "Mute e Deafen globais que funcionam mesmo com Discord ou Vesktop minimizado em segundo plano")
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: discordCol.implicitHeight + 28
                                    radius: 12
                                    color: Theme.tile
                                    border.width: 1
                                    border.color: Theme.withAlpha(Theme.outline, 0.2)

                                    ColumnLayout {
                                        id: discordCol
                                        anchors.fill: parent
                                        anchors.margins: 16
                                        spacing: 14

                                        // Status do cliente Discord / Vesktop
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 12

                                            Rectangle {
                                                width: 36; height: 36; radius: 18
                                                color: Theme.tileHigh
                                                Text {
                                                    anchors.centerIn: parent
                                                    text: "󰙯"
                                                    font.family: Theme.iconFontFamily
                                                    font.pixelSize: 20
                                                    color: Theme.primary
                                                }
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                RowLayout {
                                                    spacing: 6
                                                    Text {
                                                        text: win.discordClient === "vesktop" ? "Vesktop (Discord Client)" : "Discord Oficial"
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 13
                                                        font.weight: Font.Bold
                                                        color: Theme.textColor
                                                    }
                                                    Rectangle {
                                                        width: 8; height: 8; radius: 4
                                                        color: win.discordRunning ? "#10b981" : Theme.withAlpha(Theme.subtext, 0.75)
                                                    }
                                                    Text {
                                                        text: win.discordRunning ? Theme.t("discord.running", "Em execução") : Theme.t("discord.not_running", "Não detectado no momento")
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 11
                                                        color: win.discordRunning ? "#10b981" : Theme.subtext
                                                    }
                                                }
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: Theme.t("discord.bind_note", "Os atalhos gravam diretamente em ~/.config/hypr/hyprland.lua usando hl.bind")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 11
                                                    color: Theme.subtext
                                                }
                                            }

                                            Rectangle {
                                                implicitWidth: 80; implicitHeight: 31; radius: 14
                                                color: checkMouse.pressed ? Theme.tileHigh : Theme.surface
                                                border.width: 1; border.color: Theme.withAlpha(Theme.outline, 0.25)
                                                RowLayout {
                                                    anchors.centerIn: parent
                                                    spacing: 4
                                                    Text {
                                                        text: Theme.icons.refresh
                                                        font.family: Theme.iconFontFamily
                                                        font.pixelSize: 12
                                                        color: Theme.textColor
                                                    }
                                                    Text {
                                                        text: Theme.t("discord.verify_btn", "Verificar")
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 11
                                                        color: Theme.textColor
                                                    }
                                                }
                                                MouseArea {
                                                    id: checkMouse
                                                    anchors.fill: parent
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: loadDiscordProc.running = true
                                                }
                                            }
                                        }

                                        Rectangle { Layout.fillWidth: true; height: 1; color: Theme.withAlpha(Theme.outline, 0.15) }

                                        // Nota explicativa da simulação
                                        Rectangle {
                                            Layout.fillWidth: true
                                            implicitHeight: simNoteRow.implicitHeight + 16
                                            radius: 8
                                            color: Theme.withAlpha(Theme.primary, 0.08)
                                            border.width: 1
                                            border.color: Theme.withAlpha(Theme.outline, 0.2)
                                            RowLayout {
                                                id: simNoteRow
                                                anchors.fill: parent
                                                anchors.margins: 10
                                                spacing: 8
                                                Text {
                                                    text: Theme.icons.info
                                                    font.family: Theme.iconFontFamily
                                                    font.pixelSize: 16
                                                    color: Theme.primary
                                                }
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: Theme.t("discord.sim_note", "O atalho gravado intercepta a tecla no Hyprland e simula o atalho nativo do Discord em segundo plano, liberando as teclas modificadoras automaticamente para não travar em jogos.")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 11
                                                    wrapMode: Text.Wrap
                                                    color: Theme.subtext
                                                }
                                            }
                                        }

                                        // 1. Mute Bind Card
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 8

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 12

                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 2
                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: Theme.t("discord.mute_title", "Mutar / Desmutar Microfone (Mute)")
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 12
                                                        font.weight: Font.Bold
                                                        color: Theme.textColor
                                                    }
                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: Theme.t("discord.mute_desc", "Simula o envio de Ctrl + Shift + M para o Discord/Vesktop")
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 11
                                                        color: Theme.subtext
                                                    }
                                                }

                                                // Badge de Atalho Ativo
                                                Rectangle {
                                                    implicitWidth: mbBadgeRow.implicitWidth + 16
                                                    implicitHeight: 31; radius: 14
                                                    color: Theme.tileHigh
                                                    border.width: 1; border.color: Theme.primary
                                                    RowLayout {
                                                        id: mbBadgeRow
                                                        anchors.centerIn: parent
                                                        spacing: 6
                                                        Text {
                                                            text: Theme.icons.microphone || ""
                                                            font.family: Theme.iconFontFamily
                                                            font.pixelSize: 12
                                                            color: Theme.primary
                                                        }
                                                        Text {
                                                            text: win.discordMuteBind
                                                            font.family: Theme.monoFamily
                                                            font.pixelSize: 12
                                                            font.weight: Font.Bold
                                                            color: Theme.primary
                                                        }
                                                    }
                                                }

                                                // Botão Gravar Tecla
                                                Rectangle {
                                                    readonly property bool isRec: win.recordingDiscordTarget === "mute"
                                                    implicitWidth: recMuteRow.implicitWidth + 20
                                                    implicitHeight: 34; radius: 15
                                                    color: isRec ? Theme.critical : (recMuteMouse.containsMouse ? Theme.primary : Theme.surface)
                                                    border.width: 1
                                                    border.color: isRec ? Theme.critical : (recMuteMouse.containsMouse ? Theme.primary : Theme.withAlpha(Theme.outline, 0.3))
                                                    Behavior on color { ColorAnimation { duration: Theme.ms(150) } }

                                                    RowLayout {
                                                        id: recMuteRow
                                                        anchors.centerIn: parent
                                                        spacing: 6
                                                        Text {
                                                            text: parent.isRec ? "⏹" : "⏺"
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 12
                                                            color: parent.isRec || recMuteMouse.containsMouse ? Theme.background : Theme.critical
                                                        }
                                                        Text {
                                                            text: parent.isRec ? Theme.t("discord.recording", "Aperte uma tecla no teclado...") : Theme.t("discord.record_key", "Gravar Tecla")
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 11
                                                            font.weight: Font.DemiBold
                                                            color: parent.isRec || recMuteMouse.containsMouse ? Theme.background : Theme.textColor
                                                        }
                                                    }
                                                    MouseArea {
                                                        id: recMuteMouse
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: {
                                                            if (parent.isRec) {
                                                                recordDiscordProc.running = false;
                                                                win.recordingDiscordTarget = "";
                                                            } else {
                                                                win.recordingDiscordTarget = "mute";
                                                                win.editingManualMute = false;
                                                                recordDiscordProc.command = ["rice-discord-binds", "record", "--target", "mute", "--timeout", "15"];
                                                                recordDiscordProc.running = true;
                                                            }
                                                        }
                                                    }
                                                }

                                                // Botão Digitar Tecla
                                                Rectangle {
                                                    implicitWidth: editMuteRow.implicitWidth + 16
                                                    implicitHeight: 34; radius: 15
                                                    color: win.editingManualMute ? Theme.tileHigh : (editMuteMouse.containsMouse ? Theme.surface : "transparent")
                                                    border.width: 1; border.color: win.editingManualMute ? Theme.primary : Theme.withAlpha(Theme.outline, 0.25)
                                                    RowLayout {
                                                        id: editMuteRow
                                                        anchors.centerIn: parent
                                                        spacing: 4
                                                        Text {
                                                            text: Theme.icons.pencil
                                                            font.family: Theme.iconFontFamily
                                                            font.pixelSize: 11
                                                            color: Theme.textColor
                                                        }
                                                        Text {
                                                            text: Theme.t("discord.edit_manual", "Digitar")
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 11
                                                            color: Theme.textColor
                                                        }
                                                    }
                                                    MouseArea {
                                                        id: editMuteMouse
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: win.editingManualMute = !win.editingManualMute
                                                    }
                                                }
                                            }

                                            // Campo de Digitação Manual (se aberto)
                                            RowLayout {
                                                Layout.fillWidth: true
                                                visible: win.editingManualMute
                                                spacing: 8

                                                Rectangle {
                                                    Layout.fillWidth: true
                                                    height: 32; radius: 8
                                                    color: Theme.surface
                                                    border.width: 1; border.color: Theme.withAlpha(Theme.outline, 0.3)
                                                    TextInput {
                                                        id: manualMuteInput
                                                        anchors.fill: parent
                                                        anchors.leftMargin: 10
                                                        anchors.rightMargin: 10
                                                        verticalAlignment: TextInput.AlignVCenter
                                                        text: win.discordMuteBind
                                                        font.family: Theme.monoFamily
                                                        font.pixelSize: 12
                                                        color: Theme.textColor
                                                        selectByMouse: true
                                                    }
                                                }

                                                Rectangle {
                                                    implicitWidth: 70; height: 32; radius: 8
                                                    color: Theme.primary
                                                    Text {
                                                        anchors.centerIn: parent
                                                        text: Theme.t("discord.save", "Salvar")
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 11
                                                        font.weight: Font.Bold
                                                        color: Theme.background
                                                    }
                                                    MouseArea {
                                                        anchors.fill: parent
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: {
                                                            const keyVal = manualMuteInput.text.trim();
                                                            if (keyVal.length > 0) {
                                                                win.discordMuteBind = keyVal;
                                                                Quickshell.execDetached(["rice-discord-binds", "set", "--mute", keyVal]);
                                                                win.showToast(Theme.t("discord.recorded_mute", "Tecla de Mute salva: ") + keyVal);
                                                                win.editingManualMute = false;
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            // Presets rápidos de teclas de Mute
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 6
                                                Text {
                                                    text: Theme.t("discord.quick_suggestions", "Sugestões rápidas:")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 10
                                                    color: Theme.subtext
                                                }
                                                Repeater {
                                                    model: ["Num_Lock", "F8", "Pause", "Scroll_Lock", "CTRL + SHIFT + M"]
                                                    delegate: Rectangle {
                                                        required property string modelData
                                                        implicitWidth: mbTxt.implicitWidth + 14
                                                        implicitHeight: 27; radius: 12
                                                        readonly property bool isCur: win.discordMuteBind === modelData
                                                        color: isCur ? Theme.primary : Theme.surface
                                                        border.width: 1; border.color: isCur ? Theme.primary : Theme.withAlpha(Theme.outline, 0.2)
                                                        Text {
                                                            id: mbTxt
                                                            anchors.centerIn: parent
                                                            text: parent.modelData
                                                            font.family: Theme.monoFamily
                                                            font.pixelSize: 10
                                                            font.weight: Font.Medium
                                                            color: parent.isCur ? Theme.background : Theme.textColor
                                                        }
                                                        MouseArea {
                                                            anchors.fill: parent
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: {
                                                                win.discordMuteBind = parent.modelData;
                                                                Quickshell.execDetached(["rice-discord-binds", "set", "--mute", parent.modelData]);
                                                                win.showToast(Theme.t("discord.recorded_mute", "Tecla de Mute configurada: ") + parent.modelData);
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        Rectangle { Layout.fillWidth: true; height: 1; color: Theme.withAlpha(Theme.outline, 0.15) }

                                        // 2. Deafen Bind Card
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 8

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 12

                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 2
                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: Theme.t("discord.deafen_title", "Desativar / Ativar Áudio (Deafen)")
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 12
                                                        font.weight: Font.Bold
                                                        color: Theme.textColor
                                                    }
                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: Theme.t("discord.deafen_desc", "Simula o envio de Ctrl + Shift + D para o Discord/Vesktop")
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 11
                                                        color: Theme.subtext
                                                    }
                                                }

                                                // Badge de Atalho Ativo
                                                Rectangle {
                                                    implicitWidth: dbBadgeRow.implicitWidth + 16
                                                    implicitHeight: 31; radius: 14
                                                    color: Theme.tileHigh
                                                    border.width: 1; border.color: Theme.primary
                                                    RowLayout {
                                                        id: dbBadgeRow
                                                        anchors.centerIn: parent
                                                        spacing: 6
                                                        Text {
                                                            text: Theme.icons.headphones || "🎧"
                                                            font.family: Theme.iconFontFamily
                                                            font.pixelSize: 12
                                                            color: Theme.primary
                                                        }
                                                        Text {
                                                            text: win.discordDeafenBind
                                                            font.family: Theme.monoFamily
                                                            font.pixelSize: 12
                                                            font.weight: Font.Bold
                                                            color: Theme.primary
                                                        }
                                                    }
                                                }

                                                // Botão Gravar Tecla
                                                Rectangle {
                                                    readonly property bool isRec: win.recordingDiscordTarget === "deafen"
                                                    implicitWidth: recDeafenRow.implicitWidth + 20
                                                    implicitHeight: 34; radius: 15
                                                    color: isRec ? Theme.critical : (recDeafenMouse.containsMouse ? Theme.primary : Theme.surface)
                                                    border.width: 1
                                                    border.color: isRec ? Theme.critical : (recDeafenMouse.containsMouse ? Theme.primary : Theme.withAlpha(Theme.outline, 0.3))
                                                    Behavior on color { ColorAnimation { duration: Theme.ms(150) } }

                                                    RowLayout {
                                                        id: recDeafenRow
                                                        anchors.centerIn: parent
                                                        spacing: 6
                                                        Text {
                                                            text: parent.isRec ? "⏹" : "⏺"
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 12
                                                            color: parent.isRec || recDeafenMouse.containsMouse ? Theme.background : Theme.critical
                                                        }
                                                        Text {
                                                            text: parent.isRec ? Theme.t("discord.recording", "Aperte uma tecla no teclado...") : Theme.t("discord.record_key", "Gravar Tecla")
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 11
                                                            font.weight: Font.DemiBold
                                                            color: parent.isRec || recDeafenMouse.containsMouse ? Theme.background : Theme.textColor
                                                        }
                                                    }
                                                    MouseArea {
                                                        id: recDeafenMouse
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: {
                                                            if (parent.isRec) {
                                                                recordDiscordProc.running = false;
                                                                win.recordingDiscordTarget = "";
                                                            } else {
                                                                win.recordingDiscordTarget = "deafen";
                                                                win.editingManualDeafen = false;
                                                                recordDiscordProc.command = ["rice-discord-binds", "record", "--target", "deafen", "--timeout", "15"];
                                                                recordDiscordProc.running = true;
                                                            }
                                                        }
                                                    }
                                                }

                                                // Botão Digitar Tecla
                                                Rectangle {
                                                    implicitWidth: editDeafenRow.implicitWidth + 16
                                                    implicitHeight: 34; radius: 15
                                                    color: win.editingManualDeafen ? Theme.tileHigh : (editDeafenMouse.containsMouse ? Theme.surface : "transparent")
                                                    border.width: 1; border.color: win.editingManualDeafen ? Theme.primary : Theme.withAlpha(Theme.outline, 0.25)
                                                    RowLayout {
                                                        id: editDeafenRow
                                                        anchors.centerIn: parent
                                                        spacing: 4
                                                        Text {
                                                            text: Theme.icons.pencil
                                                            font.family: Theme.iconFontFamily
                                                            font.pixelSize: 11
                                                            color: Theme.textColor
                                                        }
                                                        Text {
                                                            text: Theme.t("discord.edit_manual", "Digitar")
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 11
                                                            color: Theme.textColor
                                                        }
                                                    }
                                                    MouseArea {
                                                        id: editDeafenMouse
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: win.editingManualDeafen = !win.editingManualDeafen
                                                    }
                                                }
                                            }

                                            // Campo de Digitação Manual (se aberto)
                                            RowLayout {
                                                Layout.fillWidth: true
                                                visible: win.editingManualDeafen
                                                spacing: 8

                                                Rectangle {
                                                    Layout.fillWidth: true
                                                    height: 32; radius: 8
                                                    color: Theme.surface
                                                    border.width: 1; border.color: Theme.withAlpha(Theme.outline, 0.3)
                                                    TextInput {
                                                        id: manualDeafenInput
                                                        anchors.fill: parent
                                                        anchors.leftMargin: 10
                                                        anchors.rightMargin: 10
                                                        verticalAlignment: TextInput.AlignVCenter
                                                        text: win.discordDeafenBind
                                                        font.family: Theme.monoFamily
                                                        font.pixelSize: 12
                                                        color: Theme.textColor
                                                        selectByMouse: true
                                                    }
                                                }

                                                Rectangle {
                                                    implicitWidth: 70; height: 32; radius: 8
                                                    color: Theme.primary
                                                    Text {
                                                        anchors.centerIn: parent
                                                        text: Theme.t("discord.save", "Salvar")
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 11
                                                        font.weight: Font.Bold
                                                        color: Theme.background
                                                    }
                                                    MouseArea {
                                                        anchors.fill: parent
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: {
                                                            const keyVal = manualDeafenInput.text.trim();
                                                            if (keyVal.length > 0) {
                                                                win.discordDeafenBind = keyVal;
                                                                Quickshell.execDetached(["rice-discord-binds", "set", "--deafen", keyVal]);
                                                                win.showToast(Theme.t("discord.recorded_deafen", "Tecla de Deafen salva: ") + keyVal);
                                                                win.editingManualDeafen = false;
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            // Presets rápidos de teclas de Deafen
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 6
                                                Text {
                                                    text: Theme.t("discord.quick_suggestions", "Sugestões rápidas:")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 10
                                                    color: Theme.subtext
                                                }
                                                Repeater {
                                                    model: ["Num_Lock", "F9", "Pause", "Scroll_Lock", "CTRL + SHIFT + D"]
                                                    delegate: Rectangle {
                                                        required property string modelData
                                                        implicitWidth: dbTxt.implicitWidth + 14
                                                        implicitHeight: 27; radius: 12
                                                        readonly property bool isCur: win.discordDeafenBind === modelData
                                                        color: isCur ? Theme.primary : Theme.surface
                                                        border.width: 1; border.color: isCur ? Theme.primary : Theme.withAlpha(Theme.outline, 0.2)
                                                        Text {
                                                            id: dbTxt
                                                            anchors.centerIn: parent
                                                            text: parent.modelData
                                                            font.family: Theme.monoFamily
                                                            font.pixelSize: 10
                                                            font.weight: Font.Medium
                                                            color: parent.isCur ? Theme.background : Theme.textColor
                                                        }
                                                        MouseArea {
                                                            anchors.fill: parent
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: {
                                                                win.discordDeafenBind = parent.modelData;
                                                                Quickshell.execDetached(["rice-discord-binds", "set", "--deafen", parent.modelData]);
                                                                win.showToast(Theme.t("discord.recorded_deafen", "Tecla de Deafen configurada: ") + parent.modelData);
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // ==================== RECONHECIMENTO DE TEXTO & TRADUÇÃO (OCR) ====================
                                SectionHeader {
                                    title: Theme.t("ocr.section_title", "Reconhecimento de Texto da Tela (OCR)")
                                    subtitle: Theme.t("ocr.section_sub", "Atalho Super + Shift + T para extrair texto de qualquer área da tela")
                                }

                                OptionGroup {
                                    OptionToggle {
                                        title: Theme.t("ocr.toggle_title", "Tradução Automática de Texto")
                                        subtitle: Theme.t("ocr.toggle_sub", "Ao capturar, traduz textos em outros idiomas automaticamente para Português.")
                                        checked: win.ocrTranslate
                                        onToggled: nextVal => {
                                            win.ocrTranslate = nextVal;
                                            if (nextVal) {
                                                Quickshell.execDetached(["rice-ocr", "--enable-translate"]);
                                                win.showToast(Theme.t("ocr.enabled_toast", "Tradução automática ativada no OCR"));
                                            } else {
                                                Quickshell.execDetached(["rice-ocr", "--disable-translate"]);
                                                win.showToast(Theme.t("ocr.disabled_toast", "Tradução automática desativada no OCR"));
                                            }
                                        }
                                    }
                                    RowDivider {}
                                    OptionRow {
                                        title: Theme.t("ocr.privacy_title", "Aviso de Privacidade")
                                        subtitle: Theme.t("ocr.privacy_sub", "Quando ativado, o texto selecionado na tela é enviado à API pública MyMemory para detecção e tradução. Desativado por padrão.")
                                    }
                                }
                            }
                        }

                        // ==================== ABA 16: SISTEMA, SNAPSHOTS & REPARO ====================
                        Flickable {
                            anchors.fill: parent
                            visible: win.currentTab === 16
                            contentHeight: sysCol.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: PanelScroll {}

                            ColumnLayout {
                                id: sysCol
                                width: parent.width - 18   // faixa da barra de rolagem
                                spacing: 16

                                SectionHeader {
                                    title: Theme.t("sys.section_snap", "Pontos de Restauração Btrfs (Snapshots de Segurança)")
                                    subtitle: Theme.t("sys.section_snap_sub", "Crie pontos de restauração antes de atualizar o sistema para desfazer qualquer problema pelo Limine")
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12
                                    ActionBtn {
                                        icon: Theme.icons.plus
                                        text: Theme.t("sys.create_snap_btn", "Criar Ponto de Restauração Agora")
                                        primary: true
                                        onClicked: {
                                            Quickshell.execDetached(["rice-snapshots", "create", "Snapshot Manual do Usuário"]);
                                            win.showToast(Theme.t("toast.snapshot_creating", "Criando snapshot Btrfs..."));
                                            snapRefreshTimer.restart();
                                        }
                                    }
                                    Item { Layout.fillWidth: true }
                                }

                                // Lista de Snapshots Recentes
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Repeater {
                                        model: win.snapshotsData.snapshots || []
                                        delegate: Rectangle {
                                            id: snapCard
                                            required property var modelData
                                            Layout.fillWidth: true
                                            implicitHeight: 52
                                            radius: 8
                                            color: Theme.tile
                                            border.width: 1
                                            border.color: Theme.withAlpha(Theme.outline, 0.15)

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.margins: 10
                                                spacing: 10

                                                Rectangle {
                                                    implicitWidth: 29
                                                    implicitHeight: 29
                                                    radius: 6
                                                    color: Theme.tileHigh
                                                    Text {
                                                        anchors.centerIn: parent
                                                        text: Theme.icons.disk
                                                        font.family: Theme.iconFontFamily
                                                        font.pixelSize: 15
                                                        color: Theme.primary
                                                    }
                                                }

                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 1
                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: "#" + snapCard.modelData.id + " · " + snapCard.modelData.description
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 12
                                                        font.weight: Font.DemiBold
                                                        color: Theme.textColor
                                                        elide: Text.ElideRight
                                                    }
                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: snapCard.modelData.date + " · " + Theme.t("snap.type", "Tipo: %1").replace("%1", snapCard.modelData.type)
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 10
                                                        color: Theme.subtext
                                                    }
                                                }

                                                Rectangle {
                                                    implicitWidth: 27
                                                    implicitHeight: 27
                                                    radius: 12
                                                    color: snapDelArea.containsMouse ? Theme.withAlpha(Theme.critical, 0.2) : "transparent"
                                                    Text {
                                                        anchors.centerIn: parent
                                                        text: Theme.icons.trash
                                                        font.family: Theme.iconFontFamily
                                                        font.pixelSize: 13
                                                        color: Theme.critical
                                                    }
                                                    MouseArea {
                                                        id: snapDelArea
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: {
                                                            Quickshell.execDetached(["rice-snapshots", "delete", String(snapCard.modelData.id)]);
                                                            win.showToast(Theme.t("toast.snapshot_deleting", "Excluindo snapshot #") + snapCard.modelData.id);
                                                            snapRefreshTimer.restart();
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                                Timer {
                                    id: snapRefreshTimer
                                    interval: 800
                                    onTriggered: loadSnapshotsProc.running = true
                                }

                                SectionHeader {
                                    title: Theme.t("sys.section_autorepair", "Auto-Reparo & Soluções Rápidas de Um Clique")
                                    subtitle: Theme.t("sys.section_autorepair_sub", "Ferramentas práticas para resolver problemas comuns sem abrir o terminal ou digitar comandos")
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    // Card 1: Áudio PipeWire
                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 64
                                        radius: 12
                                        color: Theme.tile
                                        border.width: 1
                                        border.color: Theme.withAlpha(Theme.outline, 0.2)

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.margins: 12
                                            spacing: 12

                                            Rectangle {
                                                implicitWidth: 43
                                                implicitHeight: 43
                                                radius: 10
                                                color: Theme.tileHigh
                                                Text {
                                                    anchors.centerIn: parent
                                                    text: Theme.icons.volHigh
                                                    font.family: Theme.iconFontFamily
                                                    font.pixelSize: 20
                                                    color: Theme.primary
                                                }
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: Theme.t("sys.audio_repair_title", "Reiniciar Sistema de Áudio (PipeWire)")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 13
                                                    font.weight: Font.DemiBold
                                                    color: Theme.textColor
                                                }
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: Theme.t("sys.audio_repair_desc", "Se o som parou ou o microfone não responde após conectar um fone/headset.")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 11
                                                    color: Theme.subtext
                                                }
                                            }

                                            ActionBtn {
                                                icon: Theme.icons.refresh
                                                text: Theme.t("sys.audio_repair_btn", "Reiniciar Áudio")
                                                primary: false
                                                onClicked: {
                                                    Quickshell.execDetached(["rice-maintenance", "audio"]);
                                                    win.showToast(Theme.t("toast.pipewire_restart", "Reiniciando PipeWire e WirePlumber..."));
                                                }
                                            }
                                        }
                                    }

                                    // Card 2: Destravar Pacman (db.lck)
                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 64
                                        radius: 12
                                        color: Theme.tile
                                        border.width: 1
                                        border.color: Theme.withAlpha(Theme.outline, 0.2)

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.margins: 12
                                            spacing: 12

                                            Rectangle {
                                                implicitWidth: 43
                                                implicitHeight: 43
                                                radius: 10
                                                color: Theme.tileHigh
                                                Text {
                                                    anchors.centerIn: parent
                                                    text: Theme.icons.lock
                                                    font.family: Theme.iconFontFamily
                                                    font.pixelSize: 20
                                                    color: Theme.primary
                                                }
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: Theme.t("sys.pacman_unlock_title", "Destravar Pacman (Remover db.lck)")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 13
                                                    font.weight: Font.DemiBold
                                                    color: Theme.textColor
                                                }
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: Theme.t("sys.pacman_unlock_desc", "Resolve o erro 'banco de dados está bloqueado' se o terminal fechou durante um update.")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 11
                                                    color: Theme.subtext
                                                }
                                            }

                                            ActionBtn {
                                                icon: Theme.icons.verified
                                                text: Theme.t("sys.pacman_unlock_btn", "Destravar Pacman")
                                                onClicked: {
                                                    Quickshell.execDetached(["rice-maintenance", "unlockpacman"]);
                                                }
                                            }
                                        }
                                    }

                                    // Card 3: Limpeza de Cache & Disco
                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 64
                                        radius: 12
                                        color: Theme.tile
                                        border.width: 1
                                        border.color: Theme.withAlpha(Theme.outline, 0.2)

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.margins: 12
                                            spacing: 12

                                            Rectangle {
                                                implicitWidth: 43
                                                implicitHeight: 43
                                                radius: 10
                                                color: Theme.tileHigh
                                                Text {
                                                    anchors.centerIn: parent
                                                    text: Theme.icons.broom
                                                    font.family: Theme.iconFontFamily
                                                    font.pixelSize: 20
                                                    color: Theme.primary
                                                }
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: Theme.t("sys.clean_disk_title", "Limpeza de Disco & Caches Antigos")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 13
                                                    font.weight: Font.DemiBold
                                                    color: Theme.textColor
                                                }
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: Theme.t("sys.clean_disk_desc", "Remove versões antigas de pacotes do pacman e miniaturas expiradas com segurança.")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 11
                                                    color: Theme.subtext
                                                }
                                            }

                                            ActionBtn {
                                                icon: Theme.icons.disk
                                                text: Theme.t("sys.clean_disk_btn", "Limpar Caches")
                                                onClicked: {
                                                    Quickshell.execDetached(["rice-maintenance", "cleancache"]);
                                                    win.showToast(Theme.t("toast.cleaning_cache", "Limpando caches do sistema..."));
                                                }
                                            }
                                        }
                                    }

                                    // Card 4: Rice Doctor
                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 64
                                        radius: 12
                                        color: Theme.tile
                                        border.width: 1
                                        border.color: Theme.withAlpha(Theme.outline, 0.2)

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.margins: 12
                                            spacing: 12

                                            Rectangle {
                                                implicitWidth: 43
                                                implicitHeight: 43
                                                radius: 10
                                                color: Theme.tileHigh
                                                Text {
                                                    anchors.centerIn: parent
                                                    text: Theme.icons.health
                                                    font.family: Theme.iconFontFamily
                                                    font.pixelSize: 20
                                                    color: Theme.primary
                                                }
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: Theme.t("sys.doctor_title", "Assistente de Diagnóstico (Rice Doctor)")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 13
                                                    font.weight: Font.DemiBold
                                                    color: Theme.textColor
                                                }
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: Theme.t("sys.doctor_desc", "Varredura completa de integridade de áudio, GPU, Waywallen, SDDM e zRAM.")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 11
                                                    color: Theme.subtext
                                                }
                                            }

                                            ActionBtn {
                                                icon: Theme.icons.console
                                                text: Theme.t("sys.doctor_btn", "Executar Rice Doctor")
                                                primary: false
                                                onClicked: {
                                                    Quickshell.execDetached(["rice-maintenance", "doctor"]);
                                                }
                                            }
                                        }
                                    }
                                }

                                // ==================== AUTENTICAÇÃO ADMINISTRATIVA (POLKIT) ====================
                                SectionHeader {
                                    title: Theme.t("polkit.section_title", "Autenticação Administrativa (Polkit)")
                                    subtitle: Theme.t("polkit.section_sub", "Gerenciamento da janela de solicitação de senha de superusuário (root)")
                                }

                                OptionGroup {
                                    OptionToggle {
                                        title: Theme.t("polkit.toggle_native", "Agente Polkit Nativo do Quickshell")
                                        subtitle: Theme.t("polkit.toggle_native_sub", "Substitui a janela padrão do KDE pela janela integrada ao tema do rice. Desligado por padrão por segurança.")
                                        checked: win.polkitNativeEnabled
                                        onToggled: nextVal => {
                                            win.polkitNativeEnabled = nextVal;
                                            if (nextVal) {
                                                Quickshell.execDetached(["rice-polkit-daemon", "enable"]);
                                                win.showToast(Theme.t("polkit.enabled_toast", "Agente Polkit do Quickshell ativado"));
                                            } else {
                                                Quickshell.execDetached(["rice-polkit-daemon", "disable"]);
                                                win.showToast(Theme.t("polkit.disabled_toast", "Polkit-KDE restaurado"));
                                            }
                                        }
                                    }

                                    RowDivider {}

                                    OptionRow {
                                        title: Theme.t("polkit.status_label", "Status do Agente")
                                        subtitle: win.polkitNativeEnabled ? Theme.t("polkit.status_native", "Agente Quickshell ativo") : Theme.t("polkit.status_kde", "polkit-kde-authentication-agent-1 ativo (Padrão seguro)")
                                    }
                                }

                                // ==================== CTRL + ALT + DEL ====================
                                GroupLabel { text: Theme.t("session.group", "Ctrl + Alt + Del") }
                                OptionGroup {
                                    OptionRow {
                                        title: Theme.t("session.cad_title", "O que o atalho abre")
                                        subtitle: Theme.t("session.cad_sub", "Tela central com suspender, reiniciar, desligar e sair, ou a barra lateral de energia")
                                        Segmented {
                                            options: [
                                                { value: "dialog", label: Theme.t("session.cad_dialog", "Tela central") },
                                                { value: "sidebar", label: Theme.t("session.cad_sidebar", "Barra lateral") }
                                            ]
                                            current: win.ctrlAltDelMode
                                            onPicked: value => {
                                                win.ctrlAltDelMode = value;
                                                sessionPrefFile.setText(JSON.stringify({ ctrl_alt_del: value }) + "\n");
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // ==========================================
                        // ABA 17: PROGRAMAS & ATUALIZAÇÕES
                        // ==========================================
                        // Esta aba deixou de ser um "catálogo de aplicativos": o Shelly
                        // (ou o gerenciador gráfico que o usuário tiver) faz isso muito
                        // melhor. Aqui ficou só o que ele não faz — contagem unificada
                        // de atualizações, atualização das dotfiles do rice e kits de
                        // primeira instalação para quem está chegando do Windows.
                        Flickable {
                            anchors.fill: parent
                            visible: win.currentTab === 17
                            contentHeight: appStoreCol.implicitHeight + 24
                            contentWidth: width
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: PanelScroll {}

                            ColumnLayout {
                                id: appStoreCol
                                width: parent.width - 18   // faixa da barra de rolagem
                                spacing: 16

                                // ------------------------------------------ atualizações
                                SectionHeader {
                                    title: Theme.t("store.updates_title", "Atualizações do sistema")
                                    subtitle: Theme.t("store.updates_sub", "Programas, drivers e correções de segurança pendentes")
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 96
                                    radius: 14
                                    color: Theme.tile
                                    border.width: 1
                                    border.color: win.softwareUpdatesData.sys_count > 0
                                        ? Theme.withAlpha("#f59e0b", 0.5)
                                        : Theme.withAlpha("#10b981", 0.4)

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.margins: 16
                                        spacing: 16

                                        Rectangle {
                                            implicitWidth: 56
                                            implicitHeight: 63
                                            radius: 14
                                            color: win.softwareUpdatesData.sys_count > 0
                                                ? Theme.withAlpha("#f59e0b", 0.18)
                                                : Theme.withAlpha("#10b981", 0.18)
                                            Text {
                                                anchors.centerIn: parent
                                                text: win.softwareUpdatesData.sys_count > 0 ? Theme.icons.update : Theme.icons.confirm
                                                font.family: Theme.iconFontFamily
                                                font.pixelSize: 29
                                                color: win.softwareUpdatesData.sys_count > 0 ? "#f59e0b" : "#10b981"
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 3

                                            Text {
                                                Layout.fillWidth: true
                                                text: win.softwareUpdatesData.sys_count > 0
                                                    ? win.softwareUpdatesData.sys_count + " " + Theme.t("store.updates_pending", "atualizações pendentes")
                                                    : Theme.t("store.up_to_date", "Sistema em dia")
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 18
                                                font.weight: Font.Bold
                                                color: Theme.textColor
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                // Detalhe por origem: o contador antigo só via os
                                                // repositórios oficiais e dizia "tudo em dia" com
                                                // dezenas de pacotes do AUR pendentes.
                                                text: {
                                                    const d = win.softwareUpdatesData;
                                                    if ((d.sys_count || 0) === 0)
                                                        return Theme.t("store.checked_at", "Verificado às ") + (d.checked_at || "--");
                                                    const parts = [];
                                                    if (d.repo_count > 0) parts.push(d.repo_count + " " + Theme.t("store.from_repo", "oficiais"));
                                                    if (d.aur_count > 0) parts.push(d.aur_count + " " + Theme.t("store.from_aur", "do AUR"));
                                                    if (d.flatpak_count > 0) parts.push(d.flatpak_count + " Flatpak");
                                                    return parts.join("  ·  ");
                                                }
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                color: Theme.subtext
                                                elide: Text.ElideRight
                                            }
                                        }

                                        ActionBtn {
                                            visible: win.softwareUpdatesData.sys_count > 0
                                            icon: Theme.icons.update
                                            text: Theme.t("store.update_all", "Atualizar tudo")
                                            primary: true
                                            onClicked: {
                                                Quickshell.execDetached(["rice-software", "update-system"].concat(win.quickUpdate ? ["--no-confirm"] : []));
                                                win.showToast(Theme.t("toast.update_window", "Janela de atualização aberta no terminal!"));
                                            }
                                        }

                                        ActionBtn {
                                            icon: Theme.icons.refresh
                                            text: Theme.t("store.check_again", "Verificar")
                                            onClicked: {
                                                loadSoftwareUpdatesProc.running = true;
                                                win.showToast(Theme.t("toast.checking_updates", "Verificando atualizações..."));
                                            }
                                        }
                                    }
                                }

                                OptionGroup {
                                    OptionToggle {
                                        title: Theme.t("store.quick_update", "Atualizar sem perguntar")
                                        subtitle: Theme.t("store.quick_update_sub", "Só pede a senha. Limpar órfãos, cache e arquivos .pacnew continua no cachy-update.")
                                        checked: win.quickUpdate
                                        onToggled: nextVal => {
                                            win.quickUpdate = nextVal;
                                            Quickshell.execDetached(["rice-software", "update-mode", nextVal ? "quick" : "full"]);
                                        }
                                    }
                                }

                                // -------------------------------------------- loja real
                                SectionHeader {
                                    title: Theme.t("store.browse_title", "Procurar e instalar programas")
                                    subtitle: Theme.t("store.browse_sub", "A loja do sistema tem busca, avaliações, AUR e Flatpak — é lá que dá para instalar qualquer programa.")
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 70
                                    radius: 14
                                    color: storeArea.containsMouse ? Theme.tileHigh : Theme.tile
                                    border.width: 1
                                    border.color: Theme.withAlpha(Theme.primary, 0.35)

                                    Behavior on color { ColorAnimation { duration: Theme.ms(140) } }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.margins: 16
                                        spacing: 14

                                        Rectangle {
                                            implicitWidth: 45
                                            implicitHeight: 45
                                            radius: 10
                                            color: Theme.tileHigh
                                            Text {
                                                anchors.centerIn: parent
                                                text: Theme.icons.packages
                                                font.family: Theme.iconFontFamily
                                                font.pixelSize: 22
                                                color: Theme.primary
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Text {
                                                Layout.fillWidth: true
                                                text: Theme.t("store.open_store", "Abrir a loja de programas")
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 16
                                                font.weight: Font.Bold
                                                color: Theme.textColor
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                text: win.softwareUpdatesData.store && win.softwareUpdatesData.store !== ""
                                                    ? win.softwareUpdatesData.store
                                                    : Theme.t("store.no_store", "Nenhuma instalada — clique para instalar o Shelly")
                                                font.family: Theme.monoFamily
                                                font.pixelSize: 11
                                                color: Theme.subtext
                                            }
                                        }

                                        Text {
                                            text: Theme.icons.chevronRight
                                            font.family: Theme.iconFontFamily
                                            font.pixelSize: 20
                                            color: Theme.primary
                                        }
                                    }

                                    MouseArea {
                                        id: storeArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            win.open = false;
                                            Quickshell.execDetached(["rice-software", "open-store"]);
                                        }
                                    }
                                }

                                // ------------------------------------ atualizador do rice
                                SectionHeader {
                                    title: Theme.t("store.rice_section", "Atualizador do hollow-wired")
                                    subtitle: Theme.t("store.rice_section_sub", "As melhorias e correções do próprio desktop chegam por aqui — nenhum gerenciador de pacotes cuida disso.")
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: riceCol.implicitHeight + 32
                                    radius: 14
                                    color: Theme.tile
                                    border.width: 1
                                    border.color: win.riceHasUpdate
                                        ? Theme.withAlpha(Theme.primary, 0.55)
                                        : (win.riceCheckFailed ? Theme.withAlpha("#f59e0b", 0.45) : Theme.withAlpha("#10b981", 0.4))

                                    ColumnLayout {
                                        id: riceCol
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.margins: 16
                                        spacing: 12

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 16

                                            Rectangle {
                                                implicitWidth: 56
                                                implicitHeight: 63
                                                radius: 14
                                                color: win.riceHasUpdate
                                                    ? Theme.tileHigh
                                                    : (win.riceCheckFailed ? Theme.withAlpha("#f59e0b", 0.18) : Theme.withAlpha("#10b981", 0.18))
                                                Text {
                                                    anchors.centerIn: parent
                                                    text: win.riceHasUpdate ? Theme.icons.update
                                                        : (win.riceCheckFailed ? Theme.icons.alert : Theme.icons.confirm)
                                                    font.family: Theme.iconFontFamily
                                                    font.pixelSize: 29
                                                    color: win.riceHasUpdate ? Theme.primary
                                                        : (win.riceCheckFailed ? "#f59e0b" : "#10b981")
                                                }
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 3

                                                Text {
                                                    Layout.fillWidth: true
                                                    text: win.riceHasUpdate
                                                        ? (win.riceInfo.count || 0) + " " + Theme.t("store.rice_available", "atualizações do rice disponíveis")
                                                        : (win.riceCheckFailed
                                                            ? Theme.t("store.rice_offline", "Não deu para verificar agora")
                                                            : Theme.t("store.rice_latest", "Você está na versão mais recente"))
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 18
                                                    font.weight: Font.Bold
                                                    color: Theme.textColor
                                                }

                                                Text {
                                                    Layout.fillWidth: true
                                                    text: {
                                                        const info = win.riceInfo || ({});
                                                        if (win.riceCheckFailed)
                                                            return info.message || Theme.t("store.rice_offline_sub", "Verifique a conexão com a internet e tente de novo.");
                                                        let line = Theme.t("store.rice_version", "Versão instalada ") + (info.local || info.hash || "?");
                                                        if (info.local_date) line += "  ·  " + Theme.t("store.rice_from", "de ") + info.local_date;
                                                        if (win.riceHasUpdate && info.remote)
                                                            line += "  →  " + info.remote + (info.remote_date ? " (" + info.remote_date + ")" : "");
                                                        return line;
                                                    }
                                                    font.family: Theme.monoFamily
                                                    font.pixelSize: 11
                                                    color: Theme.subtext
                                                    elide: Text.ElideRight
                                                }
                                            }

                                            ActionBtn {
                                                icon: Theme.icons.refresh
                                                text: Theme.t("store.rice_check", "Verificar")
                                                onClicked: {
                                                    loadRiceUpdateProc.running = true;
                                                    win.showToast(Theme.t("toast.checking_updates", "Verificando atualizações..."));
                                                }
                                            }

                                            ActionBtn {
                                                visible: win.riceHasUpdate
                                                icon: Theme.icons.update
                                                text: Theme.t("store.rice_update_btn", "Atualizar o rice")
                                                primary: true
                                                onClicked: {
                                                    Quickshell.execDetached(["rice-software", "update-rice"]);
                                                    win.showToast(Theme.t("toast.dotfiles_updater", "Atualizador de Dotfiles aberto!"));
                                                }
                                            }

                                            // O rice-update também é um "conserta problemas":
                                            // notificações presas, serviços caídos, arquivos de
                                            // estado corrompidos e atualizações que ficaram
                                            // pela metade.
                                            ActionBtn {
                                                icon: Theme.icons.health
                                                text: Theme.t("store.rice_fix_btn", "Procurar e consertar problemas")
                                                onClicked: {
                                                    Quickshell.execDetached(["rice-update", "fix-gui"]);
                                                    win.showToast(Theme.t("toast.rice_fix", "Procurando problemas no rice..."));
                                                }
                                            }

                                            // Volta para o backup feito antes da última atualização
                                            // (rice-update rollback); as preferências atuais ficam.
                                            ActionBtn {
                                                icon: Theme.icons.backupRestore
                                                text: Theme.t("store.rice_rollback_btn", "Voltar à versão anterior")
                                                onClicked: Quickshell.execDetached(["rice-update", "rollback-gui"])
                                            }
                                        }

                                        // Lista do que vem na atualização (até 5 novidades).
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            visible: win.riceHasUpdate && (win.riceInfo.commits || []).length > 0
                                            spacing: 4

                                            Rectangle {
                                                Layout.fillWidth: true
                                                implicitHeight: 1
                                                color: Theme.withAlpha(Theme.outline, 0.2)
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                text: Theme.t("store.rice_changes", "O que vem nesta atualização:")
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                font.weight: Font.DemiBold
                                                color: Theme.subtext
                                            }

                                            Repeater {
                                                model: win.riceInfo.commits || []
                                                delegate: RowLayout {
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    Text {
                                                        text: "•"
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 12
                                                        color: Theme.primary
                                                    }
                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: modelData
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 12
                                                        color: Theme.textColor
                                                        elide: Text.ElideRight
                                                    }
                                                }
                                            }
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            text: Theme.t("store.rice_note", "A atualização faz uma cópia de segurança das suas configurações antes de aplicar, e mantém dock, widgets, atalhos e cores personalizados.")
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            color: Theme.withAlpha(Theme.subtext, 0.8)
                                            wrapMode: Text.WordWrap
                                        }
                                    }
                                }
                            }
                        }

                        // ==========================================
                        // ABA 18: CUSTOMIZAÇÃO DO SHELL (HUB, SIDEBAR, DOCK)
                        // ==========================================
                        // ============ ABA 20: ORGANIZAÇÃO DA INTERFACE ============
                        // Onde cada peça do shell fica e quando ela aparece.
                        // A aparência (estilo, cor, escala) continua na aba de
                        // Customização do Shell — aqui é só o arranjo.
                        Flickable {
                            anchors.fill: parent
                            visible: win.currentTab === 20
                            contentHeight: layoutCol.implicitHeight + 30
                            contentWidth: width
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: PanelScroll {}

                            ColumnLayout {
                                id: layoutCol
                                width: parent.width - 18   // faixa da barra de rolagem
                                spacing: 12

                                GroupLabel { Layout.topMargin: 0; text: Theme.t("layout.presets_title", "Arranjos prontos (Modo de Desktop)") }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10

                                    Repeater {
                                        model: [
                                            {
                                                key: "topbar",
                                                name: Theme.t("layout.preset_topbar", "Clássico"),
                                                desc: Theme.t("layout.preset_topbar_desc", "Barra em cima, dock que aparece no mouse"),
                                                bar: true, dock: false, dockFull: false, side: false
                                            },
                                            {
                                                key: "taskbar",
                                                name: Theme.t("layout.preset_taskbar", "Windows 11"),
                                                desc: Theme.t("layout.preset_taskbar_desc", "Barra de tarefas inferior fixa de ponta a ponta + área de notificação"),
                                                bar: true, dock: true, dockFull: true, side: true
                                            },
                                            {
                                                key: "kde",
                                                name: Theme.t("layout.preset_kde", "KDE Plasma"),
                                                desc: Theme.t("layout.preset_kde_desc", "Painel inferior flutuante sempre visível + topo discreto"),
                                                bar: true, dock: true, dockFull: false, side: false
                                            },
                                            {
                                                key: "sidebar",
                                                name: Theme.t("layout.preset_sidebar", "Barra lateral"),
                                                desc: Theme.t("layout.preset_sidebar_desc", "Barra vertical na lateral, estilo compacto"),
                                                bar: true, dock: false, dockFull: false, side: false, vertical: true
                                            },
                                            {
                                                key: "clean",
                                                name: Theme.t("layout.preset_clean", "Tela limpa"),
                                                desc: Theme.t("layout.preset_clean_desc", "Tudo só aparece ao encostar o mouse na borda"),
                                                bar: false, dock: false, dockFull: false, side: false
                                            }
                                        ]
                                        delegate: Rectangle {
                                            id: lpCard
                                            required property var modelData
                                            readonly property bool active: ShellLayout.preset === lpCard.modelData.key
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: lpCol.implicitHeight + 28
                                            radius: 12
                                            color: lpArea.containsMouse ? Theme.tileHigh : Theme.withAlpha(Theme.tile, 0.55)
                                            border.width: lpCard.active ? 2 : 0
                                            border.color: Theme.primary
                                            Behavior on color { ColorAnimation { duration: Theme.ms(140) } }

                                            ColumnLayout {
                                                id: lpCol
                                                anchors.left: parent.left
                                                anchors.right: parent.right
                                                anchors.top: parent.top
                                                anchors.margins: 14
                                                spacing: 10

                                                // Miniatura da tela com as peças no lugar
                                                LayoutPreview {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: width * 0.52
                                                    bar: lpCard.modelData.bar
                                                    dock: lpCard.modelData.dock
                                                    dockFull: lpCard.modelData.dockFull
                                                    side: lpCard.modelData.side
                                                    vertical: lpCard.modelData.vertical === true
                                                }

                                                Text {
                                                    text: lpCard.modelData.name
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 13
                                                    font.weight: Font.DemiBold
                                                    color: Theme.textColor
                                                }
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: lpCard.modelData.desc
                                                    wrapMode: Text.WordWrap
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 11
                                                    color: Theme.subtext
                                                }
                                            }

                                            MouseArea {
                                                id: lpArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: ShellLayout.applyPreset(lpCard.modelData.key)
                                            }
                                        }
                                    }
                                }

                                GroupLabel { text: Theme.t("layout.bar_title", "Barra principal") }

                                OptionGroup {
                                    OptionRow {
                                        title: Theme.t("layout.bar_pos", "Onde fica a barra")
                                        Segmented {
                                            options: [
                                                { value: "top", label: Theme.t("layout.pos_top", "Em cima") },
                                                { value: "left", label: Theme.t("layout.pos_left", "À esquerda") },
                                                { value: "right", label: Theme.t("layout.pos_right", "À direita") }
                                            ]
                                            current: ShellLayout.barPosition
                                            onPicked: v => ShellLayout.set("bar", "position", v)
                                        }
                                    }
                                    RowDivider {}
                                    OptionToggle {
                                        title: Theme.t("layout.bar_autohide", "Aparecer só com o mouse")
                                        checked: ShellLayout.barAutohide
                                        onToggled: nv => ShellLayout.set("bar", "autohide", nv)
                                    }
                                    RowDivider { visible: !ShellLayout.barVertical }
                                    OptionToggle {
                                        visible: !ShellLayout.barVertical
                                        title: Theme.t("layout.bar_title_win", "Mostrar o nome da janela aberta")
                                        checked: ShellLayout.barShowTitle
                                        onToggled: nv => ShellLayout.set("bar", "showTitle", nv)
                                    }
                                    RowDivider {}
                                    OptionToggle {
                                        title: Theme.t("layout.bar_privacy", "Avisar quando microfone, câmera ou tela estão em uso")
                                        subtitle: Theme.t("layout.bar_privacy_sub", "Um ponto na barra enquanto algum app usa; o mouse em cima mostra qual.")
                                        checked: ShellLayout.barPrivacy
                                        onToggled: nv => ShellLayout.set("bar", "privacy", nv)
                                    }
                                    RowDivider {}
                                    OptionToggle {
                                        title: Theme.t("layout.ws_icons", "Ícone do app nas áreas de trabalho")
                                        subtitle: Theme.t("layout.ws_icons_sub", "Desligado, as áreas ocupadas aparecem como bolinhas.")
                                        checked: ShellLayout.get("bar", "wsIcons", true)
                                        onToggled: nv => ShellLayout.set("bar", "wsIcons", nv)
                                    }                                    RowDivider {}
                                    OptionRow {
                                        title: Theme.t("layout.ws_count", "Botões de área de trabalho")
                                        subtitle: Theme.t("layout.ws_count_short", "Fixos, aparecem mesmo sem janela aberta.")
                                        Segmented {
                                            options: [
                                                { value: 0, label: Theme.t("layout.ws_dynamic", "Só as usadas") },
                                                { value: 4, label: "4" },
                                                { value: 6, label: "6" },
                                                { value: 9, label: "9" },
                                                { value: 10, label: "10" }
                                            ]
                                            current: ShellLayout.workspaceCount
                                            onPicked: v => ShellLayout.set("bar", "workspaceCount", v)
                                        }
                                    }
                                    RowDivider {}
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.margins: 16
                                        Layout.topMargin: 11
                                        spacing: 10
                                        Text {
                                            Layout.fillWidth: true
                                            text: Theme.t("layout.bar_modules", "O que a barra mostra")
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 13
                                            color: Theme.textColor
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            Repeater {
                                                model: [
                                                    { key: "clock", icon: Theme.icons.clock, label: Theme.t("layout.mod_clock", "Relógio") },
                                                    { key: "weather", icon: Theme.icons.sunny, label: Theme.t("layout.mod_weather", "Clima") },
                                                    { key: "notifications", icon: Theme.icons.bell, label: Theme.t("layout.mod_notif", "Notificações") },
                                                    { key: "audio", icon: Theme.icons.volHigh, label: Theme.t("layout.mod_audio", "Volume") },
                                                    { key: "brightness", icon: Theme.icons.brightness, label: Theme.t("layout.mod_bright", "Brilho") },
                                                    { key: "network", icon: Theme.icons.wifi4, label: Theme.t("layout.mod_net", "Wi-Fi") },
                                                    { key: "bluetooth", icon: Theme.icons.bt, label: "Bluetooth" },
                                                    { key: "battery", icon: Theme.icons.bat, label: Theme.t("layout.mod_bat", "Bateria") },
                                                    { key: "settings", icon: Theme.icons.tune, label: Theme.t("layout.mod_settings", "Configurações") }
                                                ]
                                                delegate: Rectangle {
                                                    id: modChip
                                                    required property var modelData
                                                    readonly property bool on: ShellLayout.barModule(modChip.modelData.key)
                                                    width: modChipRow.implicitWidth + 22
                                                    height: 30
                                                    radius: 8
                                                    color: modChip.on ? Theme.tileHigh : (modChipArea.containsMouse ? Theme.withAlpha(Theme.tileHigh, 0.45) : "transparent")
                                                    border.width: modChip.on ? 0 : 1
                                                    border.color: Theme.withAlpha(Theme.outline, 0.2)
                                                    Behavior on color { ColorAnimation { duration: Theme.ms(120) } }

                                                    Row {
                                                        id: modChipRow
                                                        anchors.centerIn: parent
                                                        spacing: 6
                                                        Text {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            text: modChip.modelData.icon
                                                            font.family: Theme.iconFontFamily
                                                            font.pixelSize: 13
                                                            color: modChip.on ? Theme.textColor : Theme.withAlpha(Theme.subtext, 0.6)
                                                        }
                                                        Text {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            text: modChip.modelData.label
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 12
                                                            font.strikeout: !modChip.on
                                                            color: modChip.on ? Theme.textColor : Theme.withAlpha(Theme.subtext, 0.6)
                                                        }
                                                    }

                                                    MouseArea {
                                                        id: modChipArea
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: ShellLayout.setBarModule(modChip.modelData.key, !modChip.on)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                GroupLabel { text: Theme.t("shellcustom.weather_title", "Previsão do Tempo & Clima") }

                                OptionGroup {
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Text {
                                            Layout.fillWidth: true
                                            text: Theme.t("shellcustom.weather_city_label", "Cidade para o clima (vazio = automático por IP)")
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 13
                                            color: Theme.textColor
                                        }
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8

                                            Rectangle {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: 34
                                                radius: 8
                                                color: Theme.tileHigh
                                                border.width: 1
                                                border.color: Theme.withAlpha(Theme.outline, 0.25)

                                                TextInput {
                                                    id: weatherCityInput
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 10
                                                    anchors.rightMargin: 10
                                                    verticalAlignment: TextInput.AlignVCenter
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 12
                                                    color: Theme.textColor
                                                    text: WeatherService.city
                                                    onAccepted: WeatherService.setCity(text)
                                                }
                                            }

                                            Rectangle {
                                                Layout.preferredWidth: 90
                                                Layout.preferredHeight: 34
                                                radius: 8
                                                color: Theme.withAlpha(Theme.primary, 0.25)
                                                border.width: 1
                                                border.color: Theme.primary

                                                Text {
                                                    anchors.centerIn: parent
                                                    text: Theme.t("shellcustom.weather_refresh", "Atualizar")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 11
                                                    font.weight: Font.DemiBold
                                                    color: Theme.textColor
                                                }

                                                MouseArea {
                                                    anchors.fill: parent
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: {
                                                        WeatherService.setCity(weatherCityInput.text);
                                                        win.showToast(Theme.t("shellcustom.weather_saved", "Clima atualizado!"));
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                GroupLabel { text: Theme.t("layout.dock_title", "Dock") }

                                OptionGroup {
                                    OptionToggle {
                                        title: Theme.t("layout.dock_on", "Usar a dock")
                                        checked: ShellLayout.dockEnabled
                                        onToggled: nv => ShellLayout.set("dock", "enabled", nv)
                                    }
                                    RowDivider {}
                                    OptionToggle {
                                        title: Theme.t("layout.dock_autohide", "Aparecer só com o mouse")
                                        subtitle: Theme.t("layout.dock_autohide_desc", "Desligado, ela fica fixa e as janelas param acima dela.")
                                        checked: ShellLayout.dockAutohide
                                        onToggled: nv => ShellLayout.set("dock", "autohide", nv)
                                    }
                                    RowDivider {}
                                    OptionToggle {
                                        title: Theme.t("layout.dock_full", "Ocupar a largura toda")
                                        checked: ShellLayout.dockFullWidth
                                        onToggled: nv => ShellLayout.set("dock", "fullWidth", nv)
                                    }
                                    RowDivider {}
                                    // Apps fixados na dock: antes só dava para mexer com o botão
                                    // direito na própria dock, e ninguém achava.
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.margins: 16
                                        Layout.topMargin: 11
                                        spacing: 10
                                        OptionRowText {
                                            title: Theme.t("layout.dock_pins", "Apps fixados")
                                            subtitle: Theme.t("layout.dock_pins_desc", "Setas mudam a ordem, × tira da dock. Para fixar, clique com o botão direito num app aberto na dock ou no launcher.")
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            Repeater {
                                                model: DockConfig.pins
                                                delegate: Rectangle {
                                                    id: pinChip
                                                    required property var modelData
                                                    required property int index
                                                    readonly property var entry: DesktopEntries.byId(pinChip.modelData) || DesktopEntries.heuristicLookup(pinChip.modelData)
                                                    width: pinRow.implicitWidth + 16
                                                    height: 34
                                                    radius: 8
                                                    color: Theme.tileHigh
                                                    Row {
                                                        id: pinRow
                                                        anchors.centerIn: parent
                                                        spacing: 6
                                                        Text {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            visible: pinChip.index > 0
                                                            text: "‹"
                                                            font.pixelSize: 16
                                                            color: pinLeft.containsMouse ? Theme.textColor : Theme.subtext
                                                            MouseArea { id: pinLeft; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: DockConfig.movePin(pinChip.index, pinChip.index - 1) }
                                                        }
                                                        Image {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            width: 18; height: 18
                                                            sourceSize: Qt.size(36, 36)
                                                            source: Quickshell.iconPath(pinChip.entry ? pinChip.entry.icon : pinChip.modelData, "application-x-executable")
                                                        }
                                                        Text {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            text: pinChip.entry ? pinChip.entry.name : pinChip.modelData
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 12
                                                            color: Theme.textColor
                                                        }
                                                        Text {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            visible: pinChip.index < DockConfig.pins.length - 1
                                                            text: "›"
                                                            font.pixelSize: 16
                                                            color: pinRight.containsMouse ? Theme.textColor : Theme.subtext
                                                            MouseArea { id: pinRight; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: DockConfig.movePin(pinChip.index, pinChip.index + 1) }
                                                        }
                                                        Text {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            text: "×"
                                                            font.pixelSize: 15
                                                            color: pinX.containsMouse ? Theme.critical : Theme.subtext
                                                            MouseArea { id: pinX; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: DockConfig.togglePin(pinChip.modelData) }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                GroupLabel { text: Theme.t("layout.side_title", "Central de ações") }

                                OptionGroup {
                                    OptionToggle {
                                        title: Theme.t("layout.side_on", "Usar a central de ações")
                                        subtitle: Theme.t("layout.side_sub_short", "Avatar, bandeja, luz noturna e energia (Ctrl + Alt + Del).")
                                        checked: ShellLayout.sidebarEnabled
                                        onToggled: nv => ShellLayout.set("sidebar", "enabled", nv)
                                    }
                                    RowDivider {}
                                    OptionToggle {
                                        title: Theme.t("layout.side_autohide", "Aparecer só com o mouse")
                                        checked: ShellLayout.sidebarAutohide
                                        onToggled: nv => ShellLayout.set("sidebar", "autohide", nv)
                                    }
                                }
                            }
                        }

                        // ============ ABA 19: JEITO DE USAR (modo de janelas) ============
                        Flickable {
                            anchors.fill: parent
                            visible: win.currentTab === 19
                            contentHeight: modeCol.implicitHeight + 30
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: PanelScroll {}

                            ColumnLayout {
                                id: modeCol
                                width: parent.width - 18   // faixa da barra de rolagem
                                spacing: 16

                                SectionHeader {
                                    title: Theme.t("mode.section_title", "Como as janelas se comportam")
                                    subtitle: Theme.t("mode.section_sub", "Clique num dos dois. A troca vale na hora para as janelas abertas e as próximas, e dá para voltar quando quiser.")
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 16

                                    ModeCard {
                                        Layout.alignment: Qt.AlignTop
                                        mode: "windows"
                                        title: Theme.t("mode.windows_title", "Estilo Windows (experimental)")
                                        desc: Theme.t("mode.windows_desc", "Cada programa abre numa janela solta no meio da tela, por cima das outras, como você já conhece.")
                                        points: [
                                            Theme.t("mode.windows_p1", "Arraste a janela pela barra de cima do próprio programa ou segurando Super"),
                                            Theme.t("mode.windows_p2", "Redimensione puxando a borda da janela"),
                                            Theme.t("mode.windows_p3", "Experimental: minimizar e maximizar ainda falham em alguns programas")
                                        ]
                                    }
                                    ModeCard {
                                        Layout.alignment: Qt.AlignTop
                                        mode: "hyprland"
                                        title: Theme.t("mode.hyprland_title", "Estilo Hyprland")
                                        desc: Theme.t("mode.hyprland_desc", "As janelas dividem a tela sozinhas, lado a lado, sem se sobrepor. Nada de ficar arrumando janela.")
                                        points: [
                                            Theme.t("mode.hyprland_p1", "Cada janela nova ganha um pedaço da tela"),
                                            Theme.t("mode.hyprland_p2", "Super + J troca a divisão entre horizontal e vertical"),
                                            Theme.t("mode.hyprland_p3", "Aproveita a tela inteira, ótimo para monitores grandes")
                                        ]
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: modeNote.implicitHeight + 24
                                    radius: 12
                                    color: Theme.tile
                                    RowLayout {
                                        id: modeNote
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.margins: 14
                                        spacing: 12
                                        Text {
                                            text: Theme.icons.info
                                            font.family: Theme.iconFontFamily
                                            font.pixelSize: 20
                                            color: Theme.primary
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            wrapMode: Text.WordWrap
                                            text: Theme.t("mode.note", "Os atalhos são os mesmos nos dois estilos. Em qualquer um, Super + Shift + V solta ou prende só a janela atual.")
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 12
                                            color: Theme.textColor
                                        }
                                    }
                                }
                            }
                        }

                        Flickable {
                            id: shellCustomTab
                            anchors.fill: parent
                            visible: win.currentTab === 18
                            contentHeight: shellCustomCol.implicitHeight + 40
                            contentWidth: width
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: PanelScroll {}

                            property string targetComp: "dock"

                            ColumnLayout {
                                id: shellCustomCol
                                width: parent.width - 18   // faixa da barra de rolagem
                                spacing: 18

                                // 1. Cabeçalho e Seletor do Componente
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text {
                                            text: Theme.t("settings.cat_shell_custom", "CUSTOMIZAÇÃO DO SHELL").toUpperCase()
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 13
                                            font.weight: Font.Bold
                                            color: Theme.primary
                                        }
                                        Item { Layout.fillWidth: true }
                                        Text {
                                            text: Theme.t("shell_custom.preview_desc", "Configurações sincronizadas em tempo real via ShellCustomization.")
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            color: Theme.subtext
                                        }
                                    }

                                    // Seletor de Componentes: Hub, Sidebar, Dock
                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 54
                                        radius: 12
                                        color: Theme.tile
                                        border.width: 1
                                        border.color: Theme.withAlpha(Theme.outline, 0.2)

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.margins: 6
                                            spacing: 8

                                            Repeater {
                                                model: [
                                                    { id: "hub", name: Theme.t("shell_custom.hub", "Hub Central"), icon: Theme.icons.dashboard },
                                                    { id: "sidebar", name: Theme.t("shell_custom.sidebar", "Barra Lateral"), icon: Theme.icons.tune },
                                                    { id: "dock", name: Theme.t("shell_custom.dock", "Dock Inferior"), icon: Theme.icons.gamepad }
                                                ]
                                                delegate: Rectangle {
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    Layout.fillHeight: true
                                                    radius: 8
                                                    readonly property bool isSelected: shellCustomTab.targetComp === modelData.id
                                                    color: isSelected ? Theme.primary : (compArea.containsMouse ? Theme.tileHigh : "transparent")
                                                    border.width: isSelected ? 0 : 1
                                                    border.color: Theme.withAlpha(Theme.outline, 0.15)

                                                    Behavior on color { ColorAnimation { duration: Theme.ms(100) } }

                                                    RowLayout {
                                                        anchors.centerIn: parent
                                                        spacing: 8
                                                        Text {
                                                            text: modelData.icon
                                                            font.family: Theme.iconFontFamily
                                                            font.pixelSize: 16
                                                            color: isSelected ? Theme.background : Theme.textColor
                                                        }
                                                        Text {
                                                            text: modelData.name
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 12
                                                            font.weight: isSelected ? Font.Bold : Font.Normal
                                                            color: isSelected ? Theme.background : Theme.textColor
                                                        }
                                                    }

                                                    MouseArea {
                                                        id: compArea
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: shellCustomTab.targetComp = modelData.id
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // 2. Live Preview Card
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 140
                                    radius: 12
                                    color: Theme.withAlpha(Theme.background, 0.6)
                                    border.width: 1
                                    border.color: Theme.withAlpha(Theme.outline, 0.25)
                                    clip: true

                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        spacing: 10

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text {
                                                text: Theme.t("shell_custom.preview_title", "Prévia Visual Dinâmica")
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                font.weight: Font.Bold
                                                color: Theme.primary
                                            }
                                            Item { Layout.fillWidth: true }
                                            // Badges de Status Atual
                                            Row {
                                                spacing: 6
                                                Rectangle {
                                                    implicitWidth: b1.implicitWidth + 10; implicitHeight: 18; radius: 4
                                                    color: Theme.tile
                                                    Text { id: b1; anchors.centerIn: parent; text: ShellCustomization.getStyle(shellCustomTab.targetComp).toUpperCase(); font.pixelSize: 10; font.weight: Font.Bold; color: Theme.textColor }
                                                }
                                                Rectangle {
                                                    implicitWidth: b2.implicitWidth + 10; implicitHeight: 18; radius: 4
                                                    color: Theme.tile
                                                    Text { id: b2; anchors.centerIn: parent; text: Math.round(ShellCustomization.getScale(shellCustomTab.targetComp) * 100) + "%"; font.pixelSize: 10; font.weight: Font.Bold; color: Theme.textColor }
                                                }
                                                Rectangle {
                                                    implicitWidth: b3.implicitWidth + 10; implicitHeight: 18; radius: 4
                                                    color: Theme.tile
                                                    Text { id: b3; anchors.centerIn: parent; text: Math.round(ShellCustomization.getOpacity(shellCustomTab.targetComp) * 100) + "%"; font.pixelSize: 10; font.weight: Font.Bold; color: Theme.textColor }
                                                }
                                            }
                                        }

                                        // Mockup visual do componente
                                        Item {
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true

                                            Rectangle {
                                                anchors.centerIn: parent
                                                width: Math.min(parent.width - 20, 360 * ShellCustomization.getScale(shellCustomTab.targetComp))
                                                height: 56 * ShellCustomization.getScale(shellCustomTab.targetComp)
                                                radius: 12
                                                color: ShellCustomization.getBgColor(shellCustomTab.targetComp)
                                                border.width: ShellCustomization.getBorderWidth(shellCustomTab.targetComp)
                                                border.color: ShellCustomization.getBorderColor(shellCustomTab.targetComp)

                                                // Glow ring se o estilo for glow
                                                Rectangle {
                                                    anchors.fill: parent
                                                    anchors.margins: -4
                                                    radius: 16
                                                    color: "transparent"
                                                    border.color: ShellCustomization.getAccent(shellCustomTab.targetComp)
                                                    border.width: 1
                                                    opacity: ShellCustomization.getStyle(shellCustomTab.targetComp) === "glow" ? 0.4 : 0
                                                    visible: opacity > 0
                                                    z: -1
                                                }

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 16
                                                    anchors.rightMargin: 16
                                                    spacing: 12

                                                    Rectangle {
                                                        width: 28; height: 28; radius: 14
                                                        color: Theme.withAlpha(ShellCustomization.getAccent(shellCustomTab.targetComp), 0.25)
                                                        Text {
                                                            anchors.centerIn: parent
                                                            text: shellCustomTab.targetComp === "hub" ? Theme.icons.dashboard : (shellCustomTab.targetComp === "sidebar" ? Theme.icons.tune : Theme.icons.gamepad)
                                                            font.family: Theme.iconFontFamily
                                                            font.pixelSize: 16
                                                            color: ShellCustomization.getAccent(shellCustomTab.targetComp)
                                                        }
                                                    }

                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 2
                                                        Text {
                                                            Layout.fillWidth: true
                                                            text: (shellCustomTab.targetComp === "hub" ? "Rice Central Hub" : (shellCustomTab.targetComp === "sidebar" ? "Energy & Quick Sidebar" : "Hollow-Wired Dock"))
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 12
                                                            font.weight: Font.Bold
                                                            color: Theme.textColor
                                                        }
                                                        Text {
                                                            Layout.fillWidth: true
                                                            text: Theme.t("shell_custom.style_label", "Estilo: ") + ShellCustomization.getStyle(shellCustomTab.targetComp)
                                                                + "  ·  " + Theme.t("shell_custom.scale_label", "escala ") + Math.round(ShellCustomization.getScale(shellCustomTab.targetComp) * 100) + "%"
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 10
                                                            color: Theme.subtext
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // 3. Painel Inspector com 4 Seções (Card unificado)
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: controlsCol.implicitHeight + 28
                                    radius: 12
                                    color: Theme.tile
                                    border.width: 1
                                    border.color: Theme.withAlpha(Theme.outline, 0.2)

                                    ColumnLayout {
                                        id: controlsCol
                                        anchors.fill: parent
                                        anchors.margins: 16
                                        spacing: 16

                                        // Seção 1: Estilo Visual
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            Text {
                                                Layout.fillWidth: true
                                                text: Theme.t("shell_custom.style", "Estilo Visual")
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                font.weight: Font.Bold
                                                color: Theme.subtext
                                            }
                                            Row {
                                                spacing: 8
                                                readonly property var styles: [
                                                    { label: Theme.t("shell_custom.style_glass", "Vidro (Glass)"), val: "glass" },
                                                    { label: Theme.t("shell_custom.style_solid", "Sólido"), val: "solid" },
                                                    { label: Theme.t("shell_custom.style_glow", "Glow"), val: "glow" },
                                                    { label: Theme.t("shell_custom.style_borderless", "Livre"), val: "borderless" }
                                                ]
                                                Repeater {
                                                    model: parent.styles
                                                    delegate: Rectangle {
                                                        required property var modelData
                                                        implicitWidth: stText.implicitWidth + 16
                                                        implicitHeight: 31
                                                        radius: 14
                                                        readonly property bool isCurrent: ShellCustomization.getStyle(shellCustomTab.targetComp) === modelData.val
                                                        color: isCurrent ? Theme.primary : (stMouse.containsMouse ? Theme.tileHigh : Theme.surface)
                                                        border.width: 1
                                                        border.color: isCurrent ? Theme.primary : Theme.withAlpha(Theme.outline, 0.2)

                                                        Text {
                                                            id: stText
                                                            anchors.centerIn: parent
                                                            text: parent.modelData.label
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 11
                                                            font.weight: Font.Medium
                                                            color: parent.isCurrent ? Theme.background : Theme.textColor
                                                        }
                                                        MouseArea {
                                                            id: stMouse
                                                            anchors.fill: parent
                                                            hoverEnabled: true
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: ShellCustomization.setComponentProp(shellCustomTab.targetComp, "style", parent.modelData.val)
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        Rectangle { Layout.fillWidth: true; height: 1; color: Theme.withAlpha(Theme.outline, 0.15) }

                                        // Seção 2: Escala
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            Text {
                                                Layout.fillWidth: true
                                                text: Theme.t("shell_custom.scale", "Escala de Tamanho")
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                font.weight: Font.Bold
                                                color: Theme.subtext
                                            }
                                            Row {
                                                spacing: 8
                                                readonly property var scales: [
                                                    { label: "80%", val: 0.8 },
                                                    { label: "100%", val: 1.0 },
                                                    { label: "120%", val: 1.2 }
                                                ]
                                                Repeater {
                                                    model: parent.scales
                                                    delegate: Rectangle {
                                                        required property var modelData
                                                        implicitWidth: scText.implicitWidth + 18
                                                        implicitHeight: 31
                                                        radius: 14
                                                        readonly property bool isCurrent: Math.abs(ShellCustomization.getScale(shellCustomTab.targetComp) - modelData.val) < 0.05
                                                        color: isCurrent ? Theme.primary : (scMouse.containsMouse ? Theme.tileHigh : Theme.surface)
                                                        border.width: 1
                                                        border.color: isCurrent ? Theme.primary : Theme.withAlpha(Theme.outline, 0.2)

                                                        Text {
                                                            id: scText
                                                            anchors.centerIn: parent
                                                            text: parent.modelData.label
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 11
                                                            font.weight: Font.Medium
                                                            color: parent.isCurrent ? Theme.background : Theme.textColor
                                                        }
                                                        MouseArea {
                                                            id: scMouse
                                                            anchors.fill: parent
                                                            hoverEnabled: true
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: ShellCustomization.setComponentProp(shellCustomTab.targetComp, "scale", parent.modelData.val)
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        Rectangle { Layout.fillWidth: true; height: 1; color: Theme.withAlpha(Theme.outline, 0.15) }

                                        // Seção 3: Opacidade do Fundo
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            Text {
                                                Layout.fillWidth: true
                                                text: Theme.t("shell_custom.opacity", "Opacidade do Fundo")
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                font.weight: Font.Bold
                                                color: Theme.subtext
                                            }
                                            Row {
                                                spacing: 8
                                                readonly property var opacities: [
                                                    { label: "40%", val: 0.40 },
                                                    { label: "70%", val: 0.70 },
                                                    { label: "85%", val: 0.85 },
                                                    { label: "100%", val: 1.0 }
                                                ]
                                                Repeater {
                                                    model: parent.opacities
                                                    delegate: Rectangle {
                                                        required property var modelData
                                                        implicitWidth: opText.implicitWidth + 16
                                                        implicitHeight: 31
                                                        radius: 14
                                                        readonly property bool isCurrent: Math.abs(ShellCustomization.getOpacity(shellCustomTab.targetComp) - modelData.val) < 0.03
                                                        color: isCurrent ? Theme.primary : (opMouse.containsMouse ? Theme.tileHigh : Theme.surface)
                                                        border.width: 1
                                                        border.color: isCurrent ? Theme.primary : Theme.withAlpha(Theme.outline, 0.2)

                                                        Text {
                                                            id: opText
                                                            anchors.centerIn: parent
                                                            text: parent.modelData.label
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 11
                                                            font.weight: Font.Medium
                                                            color: parent.isCurrent ? Theme.background : Theme.textColor
                                                        }
                                                        MouseArea {
                                                            id: opMouse
                                                            anchors.fill: parent
                                                            hoverEnabled: true
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: ShellCustomization.setComponentProp(shellCustomTab.targetComp, "opacity", parent.modelData.val)
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        Rectangle { Layout.fillWidth: true; height: 1; color: Theme.withAlpha(Theme.outline, 0.15) }

                                        // Seção 4: Cor de Destaque
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            Text {
                                                Layout.fillWidth: true
                                                text: Theme.t("shell_custom.accent", "Cor de Destaque")
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                font.weight: Font.Bold
                                                color: Theme.subtext
                                            }
                                            Row {
                                                spacing: 12
                                                readonly property var colors: [
                                                    { name: Theme.t("shell_custom.accent_default", "Padrão"), hex: "" },
                                                    { name: Theme.t("shell_custom.accent_cyan", "Ciano"), hex: "#00f0ff" },
                                                    { name: Theme.t("shell_custom.accent_pink", "Rosa"), hex: "#ff007f" },
                                                    { name: Theme.t("shell_custom.accent_emerald", "Esmeralda"), hex: "#10b981" },
                                                    { name: Theme.t("shell_custom.accent_violet", "Violeta"), hex: "#a855f7" },
                                                    { name: Theme.t("shell_custom.accent_amber", "Âmbar"), hex: "#f59e0b" }
                                                ]
                                                Repeater {
                                                    model: parent.colors
                                                    delegate: Rectangle {
                                                        required property var modelData
                                                        width: 28; height: 28; radius: 14
                                                        readonly property string curHex: (ShellCustomization.config[shellCustomTab.targetComp] && ShellCustomization.config[shellCustomTab.targetComp].accent) || ""
                                                        readonly property bool isCurrent: curHex === modelData.hex
                                                        color: modelData.hex !== "" ? modelData.hex : Theme.primary
                                                        border.color: isCurrent ? "#ffffff" : Theme.withAlpha(Theme.outline, 0.3)
                                                        border.width: isCurrent ? 2 : 1

                                                        Text {
                                                            anchors.centerIn: parent
                                                            visible: parent.isCurrent
                                                            text: "✓"
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 12
                                                            font.weight: Font.Bold
                                                            color: "#000000"
                                                        }

                                                        MouseArea {
                                                            anchors.fill: parent
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: ShellCustomization.setComponentProp(shellCustomTab.targetComp, "accent", parent.modelData.hex)
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Seção Específica da Dock: Ícone do Launcher
                                Rectangle {
                                    visible: shellCustomTab.targetComp === "dock"
                                    Layout.fillWidth: true
                                    implicitHeight: dockIconCol.implicitHeight + 28
                                    radius: 12
                                    color: Theme.tile
                                    border.width: 1
                                    border.color: Theme.withAlpha(Theme.outline, 0.2)

                                    ColumnLayout {
                                        id: dockIconCol
                                        anchors.fill: parent
                                        anchors.margins: 16
                                        spacing: 14

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text {
                                                text: Theme.t("dock.launcher_icon_title", "Ícone do Launcher da Dock").toUpperCase()
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                font.weight: Font.Bold
                                                color: Theme.primary
                                            }
                                            Item { Layout.fillWidth: true }
                                            Text {
                                                text: Theme.t("shell_custom.formats_desc", "PNG, JPG, SVG, WebP ou GIF")
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 11
                                                color: Theme.subtext
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 14

                                            // Mini preview do ícone atual
                                            Rectangle {
                                                width: 52; height: 52; radius: 12
                                                color: Theme.surface
                                                border.width: 1
                                                border.color: Theme.withAlpha(Theme.outline, 0.3)

                                                AnimatedImage {
                                                    anchors.centerIn: parent
                                                    width: 36; height: 36
                                                    source: {
                                                        const p = DockConfig.launcherIcon;
                                                        if (!p) return "file:///usr/share/pixmaps/archlinux-logo.png";
                                                        return p.startsWith("/") ? "file://" + p : p;
                                                    }
                                                    fillMode: Image.PreserveAspectFit
                                                    mipmap: true
                                                    asynchronous: true
                                                }
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 8

                                                Text {
                                                    Layout.fillWidth: true
                                                    text: Theme.t("dock.launcher_icon_desc", "Ícone fixo à esquerda da Dock para abrir o Launcher.")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 12
                                                    color: Theme.textColor
                                                    wrapMode: Text.WordWrap
                                                }

                                                RowLayout {
                                                    spacing: 10

                                                    Rectangle {
                                                        implicitWidth: chooseTxt.implicitWidth + 24
                                                        implicitHeight: 34
                                                        radius: 15
                                                        color: chooseArea.pressed ? Theme.withAlpha(Theme.primary, 0.7) : Theme.primary

                                                        RowLayout {
                                                            anchors.centerIn: parent
                                                            spacing: 6
                                                            Text {
                                                                text: Theme.icons.palette
                                                                font.family: Theme.iconFontFamily
                                                                font.pixelSize: 13
                                                                color: Theme.background
                                                            }
                                                            Text {
                                                                id: chooseTxt
                                                                text: Theme.t("dock.choose_icon", "Escolher Imagem / GIF...")
                                                                font.family: Theme.fontFamily
                                                                font.pixelSize: 11
                                                                font.weight: Font.Bold
                                                                color: Theme.background
                                                            }
                                                        }

                                                        MouseArea {
                                                            id: chooseArea
                                                            anchors.fill: parent
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: {
                                                                Quickshell.execDetached(["rice-set-dock-icon"]);
                                                            }
                                                        }
                                                    }

                                                    Rectangle {
                                                        implicitWidth: rstTxt.implicitWidth + 20
                                                        implicitHeight: 34
                                                        radius: 15
                                                        color: rstArea.pressed ? Theme.tileHigh : Theme.surface
                                                        border.width: 1
                                                        border.color: Theme.withAlpha(Theme.outline, 0.25)

                                                        Text {
                                                            id: rstTxt
                                                            anchors.centerIn: parent
                                                            text: Theme.t("dock.reset_icon", "Restaurar Padrão Arch")
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 11
                                                            font.weight: Font.Medium
                                                            color: Theme.textColor
                                                        }

                                                        MouseArea {
                                                            id: rstArea
                                                            anchors.fill: parent
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: {
                                                                Quickshell.execDetached(["rice-set-dock-icon", "--reset"]);
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // 4. Ações Globais: Aplicar a Todos e Restaurar Padrões
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 43
                                        radius: 10
                                        color: applyMouse.pressed ? Theme.withAlpha(Theme.primary, 0.8) : Theme.primary
                                        border.width: 1
                                        border.color: Theme.primary

                                        RowLayout {
                                            anchors.centerIn: parent
                                            spacing: 8
                                            Text {
                                                text: Theme.icons.refresh
                                                font.family: Theme.iconFontFamily
                                                font.pixelSize: 16
                                                color: Theme.background
                                            }
                                            Text {
                                                text: Theme.t("shell_custom.apply_all", "Aplicar Estilo a Todos")
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                font.weight: Font.Bold
                                                color: Theme.background
                                            }
                                        }

                                        MouseArea {
                                            id: applyMouse
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                ShellCustomization.applyToAll(shellCustomTab.targetComp);
                                            }
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 43
                                        radius: 10
                                        color: resetMouse.pressed ? Theme.tileHigh : Theme.tile
                                        border.width: 1
                                        border.color: Theme.withAlpha(Theme.outline, 0.3)

                                        RowLayout {
                                            anchors.centerIn: parent
                                            spacing: 8
                                            Text {
                                                text: Theme.icons.backupRestore
                                                font.family: Theme.iconFontFamily
                                                font.pixelSize: 16
                                                color: Theme.textColor
                                            }
                                            Text {
                                                text: Theme.t("shell_custom.reset", "Restaurar Padrão")
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                font.weight: Font.Medium
                                                color: Theme.textColor
                                            }
                                        }

                                        MouseArea {
                                            id: resetMouse
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                ShellCustomization.reset(shellCustomTab.targetComp);
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // ============ ABA 22: BLOQUEIO & LOGIN (PREVIEW AO VIVO + ARRASTE) ============
                        Loader {
                            anchors.fill: parent
                            visible: win.currentTab === 22
                            active: win.open && win.currentTab === 22
                            sourceComponent: Component {
                                SettingsLockPreviewTab {}
                            }
                        }

                        // ============ ABA 23: ATALHOS DO TECLADO (UNIFICADA E SIMPLES) ============
                        SettingsShortcutsTab {
                            anchors.fill: parent
                            visible: win.currentTab === 23
                            catalog: win.bindCatalog
                            onOpenDiscordTab: win.currentTab = 21
                            onToast: msg => win.showToast(msg)
                        }
                    }
                }
            }
        }
    }

    // ================= SELETOR DE CORES (RODA HSV) =================
    // O painel só mostrava a paleta extraída do wallpaper e deixava copiar o
    // HEX. Agora dá para trocar qualquer cor à mão: as escolhas ficam num
    // arquivo separado (color-overrides.json) e são reaplicadas por cima de
    // cada nova paleta, então trocar o wallpaper não apaga o que foi ajustado.
    property var colorOverrides: ({})
    property bool colorsFollowWallpaper: true
    property string pickerKey: ""
    property string pickerLabel: ""
    property string pickerBaseHex: "#000000"
    property real pickerHue: 0
    property real pickerSat: 0
    property real pickerVal: 1

    readonly property color pickerColor: Qt.hsva(win.pickerHue, win.pickerSat, win.pickerVal, 1)
    readonly property string pickerHex: {
        const c = win.pickerColor;
        const h = n => ("0" + Math.round(n * 255).toString(16)).slice(-2).toUpperCase();
        return "#" + h(c.r) + h(c.g) + h(c.b);
    }

    // O gravador lê o teclado direto do /dev/input e aceita qualquer tecla,
    // então desistir é pelo botão: matar o processo encerra a leitura.
    function cancelBindCapture() {
        win.bindRecordingFor = "";
        win.sysRecordingFor = "";
        win.bindCapturing = false;
        recordAppBindProc.running = false;
        win.showToast(Theme.t("toast.bind_cancelled", "Gravação cancelada"));
    }

    // Dicas de uso em notificação (rice-tips).
    property bool tipsEnabled: true
    property int tipsRemaining: 0
    property bool wsVertical: false
    FileView {
        path: Quickshell.env("HOME") + "/.config/hypr/workspace-layout"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: win.wsVertical = text().trim() === "vertical"
        onLoadFailed: win.wsVertical = false
    }
    Process {
        id: loadTipsProc
        command: ["rice-tips", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    win.tipsEnabled = d.enabled !== false;
                    win.tipsRemaining = d.remaining || 0;
                } catch (e) {}
            }
        }
    }
    Process {
        id: setTipsProc
        onExited: (code, status) => loadTipsProc.running = true
    }

    // Modo de janelas (rice-window-mode): "hyprland" ou "windows".
    property string windowMode: "hyprland"
    Process {
        id: loadWindowModeProc
        command: ["rice-window-mode", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { win.windowMode = JSON.parse(text).mode || "hyprland"; } catch (e) {}
            }
        }
    }
    Process {
        id: setWindowModeProc
        onExited: (code, status) => loadWindowModeProc.running = true
    }
    function setWindowMode(mode) {
        if (mode === win.windowMode) return;
        win.windowMode = mode;
        setWindowModeProc.command = ["rice-window-mode", mode];
        setWindowModeProc.running = true;
        win.showToast(mode === "windows"
            ? Theme.t("mode.toast_windows", "Estilo Windows ativado")
            : Theme.t("mode.toast_hyprland", "Estilo Hyprland ativado"));
    }

    // Cursor do mouse (rice-cursor)
    property string cursorTheme: "Bibata-Modern-Ice"
    property int cursorSize: 24
    property var cursorThemes: []
    property bool cursorHasBibata: false
    Process {
        id: loadCursorProc
        command: ["rice-cursor", "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    if (d.theme) win.cursorTheme = d.theme;
                    if (d.size) win.cursorSize = parseInt(d.size) || 24;
                    if (Array.isArray(d.themes)) win.cursorThemes = d.themes;
                    win.cursorHasBibata = d.hasBibata === true;
                } catch (e) {}
            }
        }
    }
    Process {
        id: setCursorProc
        onExited: (code, status) => loadCursorProc.running = true
    }
    function applyCursor(theme, size) {
        const t = String(theme || win.cursorTheme || "default");
        const sz = parseInt(size) || win.cursorSize || 24;
        win.cursorTheme = t;
        win.cursorSize = sz;
        setCursorProc.command = ["rice-cursor", "set", t, String(sz)];
        setCursorProc.running = true;
        win.showToast(Theme.t("cursor.toast_applied", "Cursor aplicado: ") + t + " (" + sz + "px)");
    }

    // Tema do Dolphin / apps KDE (rice-app-colors apply-dolphin)
    property bool dolphinThemeApplied: false
    Process {
        id: loadDolphinThemeProc
        command: ["rice-app-colors", "dolphin-status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    win.dolphinThemeApplied = d.applied === true;
                    win.appColorsEnabled = d.enabled !== false;
                } catch (e) {}
            }
        }
    }
    Process {
        id: applyDolphinThemeProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    win.dolphinThemeApplied = d.applied === true;
                    win.appColorsEnabled = d.enabled !== false;
                } catch (e) {}
                win.showToast(Theme.t("theme.dolphin_toast", "Tema do Dolphin aplicado (reabra o Dolphin se já estiver aberto)"));
            }
        }
    }

    function startBindCapture(command, name) {
        win.bindRecordingFor = command;
        win.bindRecordingName = name;
        win.bindConflict = "";
        win.bindCapturing = true;
        recordAppBindProc.running = true;
    }

    function openColorPicker(key, label, hex) {
        win.pickerKey = key;
        win.pickerLabel = label;
        win.pickerBaseHex = hex || "#000000";
        win.setPickerFromHex(hex);
    }

    function setPickerFromHex(hex) {
        const c = Qt.color(hex || "#000000");
        win.pickerHue = c.hsvHue >= 0 ? c.hsvHue : 0;
        win.pickerSat = c.hsvSaturation;
        win.pickerVal = c.hsvValue;
    }

    Process {
        id: loadColorOverridesProc
        command: ["rice-colors", "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    win.colorOverrides = d.overrides || ({});
                    win.colorsFollowWallpaper = (d.auto !== undefined) ? d.auto : true;
                } catch (e) {}
            }
        }
    }

    Process {
        id: loadWallustCfgProc
        command: ["rice-wallust-config", "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    win.wallustPrefs = d.prefs || ({});
                    win.wallustDefaults = d.defaults || ({});
                } catch (e) {}
            }
        }
    }

    Timer {
        id: wallustSaveTimer
        interval: 350
        onTriggered: {
            const q = win.wallustPending;
            win.wallustPending = ({});
            for (const k in q) {
                const v = q[k];
                Quickshell.execDetached(["rice-wallust-config", "set", k,
                    typeof v === "boolean" ? (v ? "1" : "0") : String(v)]);
            }
        }
    }

    Process {
        id: setColorProc
        command: ["rice-colors", "get"]
        onExited: (code, status) => {
            loadColorOverridesProc.running = true;
            loadWallustColorsProc.running = true;
        }
    }

    Rectangle {
        id: colorPickerOverlay
        anchors.fill: parent
        z: 9000
        visible: win.pickerKey !== ""
        color: Qt.rgba(0, 0, 0, 0.55)

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            onClicked: win.pickerKey = ""
        }

        Rectangle {
            anchors.centerIn: parent
            width: 380
            height: pickerCol.implicitHeight + 40
            radius: 20
            color: Theme.background
            border.width: 1
            border.color: Theme.withAlpha(Theme.outline, 0.35)

            MouseArea { anchors.fill: parent }

            ColumnLayout {
                id: pickerCol
                anchors.centerIn: parent
                width: parent.width - 40
                spacing: 14

                Text {
                    text: Theme.t("colors.picker_title", "Escolher cor") + ": " + win.pickerLabel
                    font.family: Theme.fontFamily
                    font.pixelSize: 17
                    font.weight: Font.DemiBold
                    color: Theme.textColor
                }

                // Roda de matiz + saturação. Desenhada em fatias (matiz) com um
                // gradiente radial branco por cima (saturação) — o mesmo truque
                // usado por seletores nativos, sem depender de módulo extra.
                Item {
                    Layout.alignment: Qt.AlignHCenter
                    implicitWidth: 220
                    implicitHeight: 220

                    Canvas {
                        id: wheel
                        anchors.fill: parent
                        onPaint: {
                            const ctx = getContext("2d");
                            const w = width, h = height;
                            const cx = w / 2, cy = h / 2, r = Math.min(cx, cy) - 2;
                            ctx.reset();
                            ctx.clearRect(0, 0, w, h);
                            for (let a = 0; a < 360; a++) {
                                const start = (a - 0.7) * Math.PI / 180;
                                const end = (a + 1.2) * Math.PI / 180;
                                ctx.beginPath();
                                ctx.moveTo(cx, cy);
                                ctx.arc(cx, cy, r, start, end);
                                ctx.closePath();
                                ctx.fillStyle = Qt.hsva(a / 360, 1, 1, 1);
                                ctx.fill();
                            }
                            const g = ctx.createRadialGradient(cx, cy, 0, cx, cy, r);
                            g.addColorStop(0, "#ffffff");
                            g.addColorStop(1, "#00ffffff");
                            ctx.beginPath();
                            ctx.arc(cx, cy, r, 0, Math.PI * 2);
                            ctx.fillStyle = g;
                            ctx.fill();
                        }
                    }

                    // Escurecimento conforme o brilho escolhido.
                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: Qt.rgba(0, 0, 0, 1 - win.pickerVal)
                    }

                    Rectangle {
                        readonly property real radius_: (parent.width / 2 - 2) * win.pickerSat
                        width: 16
                        height: 16
                        radius: 8
                        color: "transparent"
                        border.width: 3
                        border.color: "#ffffff"
                        x: parent.width / 2 + radius_ * Math.cos(win.pickerHue * 2 * Math.PI) - 8
                        y: parent.height / 2 + radius_ * Math.sin(win.pickerHue * 2 * Math.PI) - 8
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 3
                            radius: width / 2
                            color: "transparent"
                            border.width: 1
                            border.color: "#000000"
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton
                        function pick(mx, my) {
                            const cx = width / 2, cy = height / 2;
                            const r = Math.min(cx, cy) - 2;
                            const dx = mx - cx, dy = my - cy;
                            const dist = Math.sqrt(dx * dx + dy * dy);
                            let ang = Math.atan2(dy, dx);
                            if (ang < 0) ang += 2 * Math.PI;
                            win.pickerHue = ang / (2 * Math.PI);
                            win.pickerSat = Math.max(0, Math.min(1, dist / r));
                        }
                        onPressed: mouse => pick(mouse.x, mouse.y)
                        onPositionChanged: mouse => { if (pressed) pick(mouse.x, mouse.y); }
                    }
                }

                // Brilho
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    Text {
                        text: Theme.t("colors.brightness", "Brilho")
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        color: Theme.subtext
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 16
                        radius: 8
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: "#000000" }
                            GradientStop { position: 1; color: Qt.hsva(win.pickerHue, win.pickerSat, 1, 1) }
                        }
                        Rectangle {
                            width: 14
                            height: 22
                            radius: 7
                            y: -3
                            x: Math.max(0, Math.min(parent.width - 14, win.pickerVal * parent.width - 7))
                            color: "#ffffff"
                            border.width: 1
                            border.color: Theme.withAlpha(Theme.outline, 0.5)
                        }
                        MouseArea {
                            anchors.fill: parent
                            function pick(mx) { win.pickerVal = Math.max(0, Math.min(1, mx / width)); }
                            onPressed: mouse => pick(mouse.x)
                            onPositionChanged: mouse => { if (pressed) pick(mouse.x); }
                        }
                    }
                }

                // Prévia + HEX digitável
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    Rectangle {
                        implicitWidth: 56
                        implicitHeight: 45
                        radius: 10
                        color: win.pickerColor
                        border.width: 1
                        border.color: Theme.withAlpha(Theme.outline, 0.4)
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 45
                        radius: 10
                        color: Theme.tile
                        border.width: 1
                        border.color: hexInput.activeFocus ? Theme.primary : Theme.withAlpha(Theme.outline, 0.2)

                        TextInput {
                            id: hexInput
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            verticalAlignment: TextInput.AlignVCenter
                            font.family: Theme.monoFamily
                            font.pixelSize: 16
                            color: Theme.textColor
                            selectByMouse: true
                            maximumLength: 7
                            text: win.pickerHex
                            onTextEdited: {
                                if (/^#?[0-9a-fA-F]{6}$/.test(text)) {
                                    win.setPickerFromHex(text.charAt(0) === "#" ? text : "#" + text);
                                }
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    ActionBtn {
                        icon: Theme.icons.check
                        text: Theme.t("colors.apply", "Aplicar")
                        primary: true
                        onClicked: {
                            setColorProc.command = ["rice-colors", "set", win.pickerKey, win.pickerHex];
                            setColorProc.running = true;
                            win.showToast(Theme.t("toast.color_set", "Cor aplicada: ") + win.pickerHex);
                            win.pickerKey = "";
                        }
                    }

                    ActionBtn {
                        icon: Theme.icons.refresh
                        text: Theme.t("colors.use_wallpaper", "Cor do wallpaper")
                        onClicked: {
                            setColorProc.command = ["rice-colors", "unset", win.pickerKey];
                            setColorProc.running = true;
                            win.showToast(Theme.t("toast.color_unset", "Voltando à cor do wallpaper..."));
                            win.pickerKey = "";
                        }
                    }

                    Item { Layout.fillWidth: true }

                    ActionBtn {
                        icon: Theme.icons.close
                        text: Theme.t("colors.cancel", "Cancelar")
                        onClicked: win.pickerKey = ""
                    }
                }
            }
        }
    }

    // ================= API pública (IPC gerenciado por shell.qml via LazyLoader) =================
    function openTab(index) {
        win.currentTab = parseInt(index) || 0;
        if (!win.open) {
            win.open = true;
        } else {
            win.refreshAll();
        }
    }
    function scrollDisplay(y) {
        displayFlickable.contentY = Math.max(0, Math.min(displayFlickable.contentHeight - displayFlickable.height, parseFloat(y) || 0));
    }
    function scrollInput(y) {
        inputFlickable.contentY = Math.max(0, Math.min(inputFlickable.contentHeight - inputFlickable.height, parseFloat(y) || 0));
    }
    function refreshPanel() {
        loadStorageProc.running = true;
        loadSoftwareUpdatesProc.running = true;
        loadRiceUpdateProc.running = true;
    }
}
