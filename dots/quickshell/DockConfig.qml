pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Widgets

// Estado compartilhado entre Dock e Launcher: apps fixados, jogos e
// contagem de uso (pra ordenar o launcher). Persistido em
// ~/.config/quickshell/dock.json — dá pra editar à mão.
QtObject {
    id: root

    property string launcherIcon: "/usr/share/pixmaps/archlinux-logo.png"
    // Padrão com o que o instalador garante (kitty e dolphin) + os apps comuns;
    // pins de programas não instalados são simplesmente ignorados pela dock.
    // Antes o padrão era só zen/discord/steam, e num PC recém-instalado a dock
    // nascia vazia.
    property var pins: ["kitty", "dolphin", "zen", "discord", "steam"]
    property var games: ["steam", "heroic"]
    property var usage: ({})

    // Fica false até o dock.json terminar de carregar do disco (leitura é assíncrona).
    // Sem isso, um clique num app logo após o Quickshell (re)iniciar dispara save()
    // com os valores padrão acima ainda em memória, sobrescrevendo o dock.json real
    // (ícone customizado, pins e jogos) antes mesmo dele ser lido.
    property bool ready: false

    property FileView file: FileView {
        path: Quickshell.env("HOME") + "/.config/quickshell/dock.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const t = text().trim();
                if (!t) {
                    root.ready = true;
                    return;
                }
                const d = JSON.parse(t);
                if (typeof d.launcherIcon === "string" && d.launcherIcon.length > 0) {
                    root.launcherIcon = d.launcherIcon;
                } else {
                    root.launcherIcon = "/usr/share/pixmaps/archlinux-logo.png";
                }
                if (Array.isArray(d.pins)) root.pins = d.pins;
                if (Array.isArray(d.games)) root.games = d.games;
                if (d.usage && typeof d.usage === "object") {
                    delete d.usage["undefined"];
                    root.usage = d.usage;
                }
            } catch (e) {
                console.log("DockConfig: dock.json inválido:", e);
            } finally {
                root.ready = true;
            }
        }
        onLoadFailed: error => {
            console.log("DockConfig: erro ao carregar dock.json:", error);
            // Arquivo pode simplesmente não existir ainda (primeira execução) — libera
            // o save() pra criar um novo, em vez de travar "ready" pra sempre.
            root.ready = true;
        }
    }

    function save() {
        if (!root.ready) return;
        const u = Object.assign({}, usage);
        delete u["undefined"];
        file.setText(JSON.stringify({ launcherIcon: launcherIcon, pins: pins, games: games, usage: u }, null, 2) + "\n");
    }

    function setLauncherIcon(iconPath) {
        launcherIcon = iconPath || "/usr/share/pixmaps/archlinux-logo.png";
        save();
    }

    function canonicalId(id) {
        if (!id) return "";
        const clean = id.endsWith(".desktop") ? id.slice(0, -8) : id;
        try {
            if (typeof DesktopEntries !== "undefined") {
                const e = DesktopEntries.byId(clean)
                    || DesktopEntries.byId(id)
                    || DesktopEntries.heuristicLookup(clean)
                    || DesktopEntries.heuristicLookup(id);
                if (e && e.id) return e.id;
            }
        } catch (err) {}
        return clean;
    }

    // ---------- ícone de uma janela (dock, Alt+Tab, Super+Tab, barra) ----------
    // Cada tela resolvia do seu jeito e caía na engrenagem (o
    // application-x-executable do Papirus) em três casos:
    //  - jogo do Steam pelo Proton: a janela é "steam_app_<id>" e nenhum
    //    .desktop tem esse nome — o atalho do jogo tem "rungameid/<id>" no Exec;
    //  - AppImage/emulador com ícone em caminho absoluto: Quickshell.iconPath
    //    não abre caminho de arquivo;
    //  - app sem .desktop com o mesmo nome da classe (StartupWMClass resolve).
    function entryForWindow(appId, title) {
        if (!appId) return null;
        if (root.rpcs3Serial(title)) return null;
        if (appId === "AppRun" && (/^rpcs3/i.test(title || "") || !title)) {
            const r = DesktopEntries.byId("rpcs3");
            if (r) return r;
        }
        const clean = appId.endsWith(".desktop") ? appId.slice(0, -8) : appId;
        let e = DesktopEntries.byId(clean) || DesktopEntries.byId(appId);
        if (e) return e;
        // Atalhos sem ícone não servem: o Discord cria "discord-<id>.desktop"
        // ocultos, sem Icon, apontando para o rpcs3/eden, e a heurística caía
        // neles — era a engrenagem nos jogos de emulador.
        const apps = DesktopEntries.applications.values.filter(a => a.icon);
        const steam = clean.match(/^steam_app_(\d+)$/);
        if (steam) {
            const tag = "rungameid/" + steam[1];
            // Atalhos gerados por terceiros (SLSsteam) vêm com Icon=steam: o
            // logo do Steam em todo jogo. Esses ficam de fora e o ícone sai do
            // cache do Steam (o nome cai no título da janela).
            const hit = apps.find(a => (a.execString || "").indexOf(tag) !== -1 && !/^steam$/i.test(a.icon));
            if (hit) return hit;
        }
        // Classe e StartupWMClass nem sempre batem na grafia: o Concord abre
        // como "concord-premium" e o atalho declara "Concord Premium".
        const nc = root._norm(clean);
        const byClass = apps.find(a => root._norm(a.startupClass) === nc)
            || apps.find(a => root._norm(String(a.name || "").replace(/\(.*?\)/g, "")) === nc);
        if (byClass) return byClass;
        // Atalho em formato de domínio ("io.github.hedge_dev.unleashedrecomp") e
        // janela só com o último trecho ("UnleashedRecomp"), sem StartupWMClass:
        // o Dock e o Super+Tab chamam sem título, então nada mais casava.
        const byTail = apps.find(a => {
            const id = String(a.id || "");
            const i = id.lastIndexOf(".");
            return i > 0 && root._norm(id.slice(i + 1)) === nc;
        });
        if (byTail) return byTail;
        // A heurística casaria "steam_app_…" com o próprio Steam.
        if (!steam) {
            e = DesktopEntries.heuristicLookup(clean);
            if (e && e.icon) return e;
        }
        if (title) {
            const t = String(title).toLowerCase();
            const byName = apps.find(a => a.name && a.name.toLowerCase() === t);
            if (byName) return byName;
        }
        return null;
    }
    function iconSource(name, appId) {
        const steam = String(appId || "").match(/^steam_app_(\d+)$/);
        // Reserva: nada de engrenagem (o application-x-executable e o
        // application-default-icon do Papirus são engrenagens, e pareciam
        // "configurações"). Jogo sem atalho vira controle; o resto, janela.
        const game = steam || /\.exe$/i.test(appId || "") || /^gamescope$/i.test(appId || "");
        const fb = game ? "applications-games" : "preferences-system-windows";
        if (!name && steam) {
            const cached = root.steamIcons[steam[1]];
            if (cached) return cached;
            Qt.callLater(() => root._askSteamIcon(steam[1]));
            return Quickshell.iconPath("steam_icon_" + steam[1], fb);
        }
        if (!name) return Quickshell.iconPath(fb);
        if (name.startsWith("file://")) return name;
        if (name.startsWith("/")) return "file://" + name;
        return Quickshell.iconPath(name, fb);
    }
    // Minecraft aberto por um launcher (Freesm, Prism, MultiMC...): a janela do
    // jogo se chama "Minecraft* 1.21.11" — versão no nome, sem atalho, e o
    // Papirus não tem ícone de Minecraft. Usa o ícone do launcher aberto (ou do
    // primeiro instalado). Só o ícone: o nome continua o título do jogo, e o
    // jogo não vira o item do launcher no dock.
    readonly property var _mcLaunchers: ["org.freesmlauncher.FreesmLauncher", "org.prismlauncher.PrismLauncher",
        "org.polymc.PolyMC", "org.multimc.MultiMC", "com.atlauncher.ATLauncher", "minecraft-launcher"]
    // Ícone da instância (rice-mc-icon: iconKey do instance.cfg), por pid do
    // jogo; enquanto não chega, o do launcher.
    property var mcIcons: ({})
    property var _mcAsked: ({})
    property Process mcIconProc: Process {
        property string pid: ""
        command: ["rice-mc-icon", pid]
        stdout: StdioCollector {
            onStreamFinished: {
                const path = text.trim();
                const m = Object.assign({}, root.mcIcons);
                m[root.mcIconProc.pid] = path ? "file://" + path : "";
                root.mcIcons = m;
            }
        }
    }
    function _instanceIcon(appId) {
        const t = Hyprland.toplevels.values.find(x => x.lastIpcObject && x.lastIpcObject.class === appId);
        const pid = t && t.lastIpcObject.pid ? String(t.lastIpcObject.pid) : "";
        if (!pid) return "";
        if (root.mcIcons[pid] !== undefined) return root.mcIcons[pid];
        if (!root._mcAsked[pid] && !root.mcIconProc.running) {
            root._mcAsked[pid] = true;
            root.mcIconProc.pid = pid;
            root.mcIconProc.running = true;
        }
        return "";
    }
    function _minecraftIcon() {
        const open = Hyprland.toplevels.values.map(t => (t.lastIpcObject && t.lastIpcObject.class) || "");
        const ids = root._mcLaunchers.filter(id => open.indexOf(id) >= 0).concat(root._mcLaunchers);
        for (const id of ids) {
            const e = DesktopEntries.byId(id);
            if (e && e.icon) return iconSource(e.icon, id);
        }
        return iconSource("applications-games", "");
    }

    // RPCS3: serial do jogo (ex.: BCES00791) e título limpo
    function rpcs3Serial(title) {
        if (!title) return "";
        const m = String(title).match(/\[([A-Z]{4}\d{5})\]/);
        return m ? m[1] : "";
    }
    function rpcs3GameTitle(title) {
        if (!title) return "";
        const str = String(title);
        const parts = str.split("|");
        let name = parts[parts.length - 1].trim();
        name = name.replace(/\s*\[[A-Z0-9_\-]+\]\s*$/, "").trim();
        return name || str;
    }
    // Ícones de jogos do RPCS3 por serial
    property var rpcs3Icons: ({})
    property var _rpcs3Asked: ({})
    property var _rpcs3Queue: []
    property Process rpcs3IconProc: Process {
        property string serial: ""
        command: ["rice-rpcs3-icon", serial]
        stdout: StdioCollector {
            onStreamFinished: {
                const path = text.trim();
                const m = Object.assign({}, root.rpcs3Icons);
                m[root.rpcs3IconProc.serial] = path ? ("file://" + path) : "";
                root.rpcs3Icons = m;
            }
        }
        onExited: {
            if (root._rpcs3Queue.length > 0) {
                serial = root._rpcs3Queue.shift();
                running = true;
            }
        }
    }
    function _rpcs3GameIcon(serial) {
        if (!serial) return iconSource("rpcs3", "rpcs3");
        if (root.rpcs3Icons[serial] !== undefined) {
            return root.rpcs3Icons[serial] || iconSource("rpcs3", "rpcs3");
        }
        if (!root._rpcs3Asked[serial]) {
            root._rpcs3Asked[serial] = true;
            if (!root.rpcs3IconProc.running) {
                root.rpcs3IconProc.serial = serial;
                root.rpcs3IconProc.running = true;
            } else {
                root._rpcs3Queue.push(serial);
            }
        }
        return iconSource("rpcs3", "rpcs3");
    }

    function iconForWindow(appId, title) {
        const ps3Serial = root.rpcs3Serial(title);
        if (ps3Serial) return root._rpcs3GameIcon(ps3Serial);
        if (appId === "AppRun" && (/^rpcs3/i.test(title || "") || !title)) {
            const r = DesktopEntries.byId("rpcs3");
            if (r && r.icon) return iconSource(r.icon, "rpcs3");
        }
        if (/^minecraft\*?\s+[\d.]+/i.test(appId || "")) return root._instanceIcon(appId) || root._minecraftIcon();
        const e = entryForWindow(appId, title);
        if (e) return iconSource(e.icon, appId);
        if (/^steam_app_/.test(appId || "")) return iconSource("", appId);
        // Jogo nativo aberto pelo Steam (ex.: "Sludgineers.x86_64"): o Steam
        // põe SteamAppId no ambiente do processo; com ele, o ícone do cache.
        const sid = root.classSteamId[appId];
        if (sid) return iconSource("", "steam_app_" + sid);
        if (appId && sid === undefined) Qt.callLater(() => root._askClassSteamId(appId));
        return iconSource(appId, appId);
    }

    // Nome para mostrar: o do atalho; sem atalho (jogo do Steam sem .desktop,
    // app solto), o título da janela — antes aparecia "steam_app_3069810".
    function nameForWindow(appId, title, entry) {
        const serial = root.rpcs3Serial(title);
        if (serial) return root.rpcs3GameTitle(title);
        if (appId === "AppRun" && (/^rpcs3/i.test(title || "") || !title)) return "RPCS3";
        const e = entry !== undefined ? entry : root.entryForWindow(appId, title);
        if (e && e.name) return e.name;
        if (title) return title;
        return appId || "";
    }

    function _norm(x) { return String(x || "").toLowerCase().replace(/[\s_.\-]+/g, ""); }

    // Jogo do Steam sem atalho (a maioria: o Steam só cria .desktop se pedir):
    // o ícone de cada jogo fica em appcache/librarycache/<id>/<sha1>.jpg.
    // Procurado uma vez por jogo, em segundo plano.
    property var steamIcons: ({})
    property var _steamAsked: ({})
    property var _steamQueue: []
    property Process steamIconProc: Process {
        property string wanted: ""
        property string found: ""
        command: ["sh", "-c", "for b in \"$HOME/.local/share/Steam\" \"$HOME/.steam/steam\" \"$HOME/.var/app/com.valvesoftware.Steam/data/Steam\"; do d=\"$b/appcache/librarycache/$1\"; [ -d \"$d\" ] || continue; f=$(find \"$d\" -maxdepth 2 -type f -regextype posix-extended -regex '.*/[0-9a-f]{40}\\.jpg' | head -n1); f=${f#$d/}; [ -n \"$f\" ] && { echo \"$d/$f\"; exit 0; }; done", "sh", wanted]
        stdout: StdioCollector { onStreamFinished: root.steamIconProc.found = text.trim() }
        onExited: {
            if (found !== "") {
                const m = Object.assign({}, root.steamIcons);
                m[wanted] = "file://" + found;
                root.steamIcons = m;
            }
            found = "";
            root._nextSteam();
        }
    }
    // classe da janela -> SteamAppId ("" = não veio do Steam)
    property var classSteamId: ({})
    property var _classQueue: []
    property Process classSteamProc: Process {
        property string wanted: ""
        property string found: ""
        command: ["sh", "-c", "for p in $(hyprctl clients -j | jq -r --arg c \"$1\" '.[] | select(.class == $c) | .pid'); do id=$(tr '\\0' '\\n' < /proc/$p/environ 2>/dev/null | sed -n 's/^SteamAppId=//p' | head -n1); [ -n \"$id\" ] && [ \"$id\" != 0 ] && { echo \"$id\"; exit 0; }; done", "sh", wanted]
        stdout: StdioCollector { onStreamFinished: root.classSteamProc.found = text.trim() }
        onExited: {
            const m = Object.assign({}, root.classSteamId);
            m[wanted] = /^\d+$/.test(found) ? found : "";
            root.classSteamId = m;
            if (m[wanted]) root._askSteamIcon(m[wanted]);
            else root._retryClass(wanted);
            found = "";
            if (root._classQueue.length) {
                wanted = root._classQueue.shift();
                running = true;
            }
        }
    }
    // "Não veio do Steam" não fica gravado de primeira: a consulta corre quando
    // a janela aparece e às vezes o Hyprland ainda não a lista (ou o jogo troca
    // de janela, como o SMAPI do Stardew). Tenta de novo algumas vezes.
    property var _classMiss: ({})
    property var _classRetry: []
    property Timer classRetryTimer: Timer {
        interval: 4000
        onTriggered: {
            const m = Object.assign({}, root.classSteamId);
            for (const c of root._classRetry) delete m[c];
            root._classRetry = [];
            root.classSteamId = m;   // as ligações pedem de novo
        }
    }
    function _retryClass(cls) {
        const n = (root._classMiss[cls] || 0) + 1;
        root._classMiss[cls] = n;
        if (n > 4 || root._classRetry.indexOf(cls) !== -1) return;
        root._classRetry = root._classRetry.concat([cls]);
        classRetryTimer.restart();
    }
    function _askClassSteamId(cls) {
        if (root.classSteamId[cls] !== undefined || root._classQueue.indexOf(cls) !== -1 || classSteamProc.wanted === cls && classSteamProc.running) return;
        if (classSteamProc.running) { root._classQueue.push(cls); return; }
        classSteamProc.wanted = cls;
        classSteamProc.running = true;
    }

    function _askSteamIcon(id) {
        if (root._steamAsked[id]) return;
        root._steamAsked[id] = true;
        root._steamQueue.push(id);
        if (!steamIconProc.running) root._nextSteam();
    }
    function _nextSteam() {
        if (!root._steamQueue.length) return;
        steamIconProc.wanted = root._steamQueue.shift();
        steamIconProc.running = true;
    }

    function isPinned(id) {
        if (!id) return false;
        const target = canonicalId(id);
        return pins.some(p => p === id || canonicalId(p) === target);
    }
    function isGame(id) {
        if (!id) return false;
        const target = canonicalId(id);
        return games.some(g => g === id || canonicalId(g) === target);
    }

    function togglePin(id) {
        if (!id) return;
        const target = canonicalId(id);
        if (isPinned(id)) {
            pins = pins.filter(p => p !== id && canonicalId(p) !== target);
        } else {
            pins = pins.concat([target || id]);
        }
        save();
    }
    function toggleGame(id) {
        if (!id) return;
        const target = canonicalId(id);
        if (isGame(id)) {
            games = games.filter(g => g !== id && canonicalId(g) !== target);
        } else {
            games = games.concat([target || id]);
        }
        save();
    }
    function move(list, from, to) {
        const a = list.slice();
        const [x] = a.splice(from, 1);
        a.splice(Math.max(0, Math.min(a.length, to)), 0, x);
        return a;
    }
    function movePin(from, to) {
        if (from === to) return;
        pins = move(pins, from, to);
        save();
    }
    function moveGame(from, to) {
        if (from === to) return;
        games = move(games, from, to);
        save();
    }

    // Reordena a partir da ordem visível sem duplicatas e com IDs canônicos.
    function setPinsOrder(ids) {
        if (!Array.isArray(ids)) return;
        const result = [];
        const seen = {};
        for (const raw of ids) {
            const c = canonicalId(raw);
            if (c && !seen[c]) {
                seen[c] = true;
                result.push(c);
            }
        }
        for (const p of pins) {
            const c = canonicalId(p);
            if (c && !seen[c]) {
                seen[c] = true;
                result.push(p);
            }
        }
        pins = result;
        save();
    }
    function setGamesOrder(ids) {
        if (!Array.isArray(ids)) return;
        const result = [];
        const seen = {};
        for (const raw of ids) {
            const c = canonicalId(raw);
            if (c && !seen[c]) {
                seen[c] = true;
                result.push(c);
            }
        }
        for (const g of games) {
            const c = canonicalId(g);
            if (c && !seen[c]) {
                seen[c] = true;
                result.push(g);
            }
        }
        games = result;
        save();
    }

    // Foca uma janela (Toplevel do Wayland) mesmo em outro workspace.
    // Toplevel.activate() só "pede" foco e o Hyprland ignora pra janelas fora
    // do workspace atual (misc.focus_on_activate=false), então usa o dispatch
    // de foco por endereço do Hyprland.
    function focusWindow(t) {
        const h = Hyprland.toplevels.values.find(x => x.wayland === t);
        if (!h) { t.activate(); return; }
        const addr = String(h.address).startsWith("0x") ? h.address : "0x" + h.address;
        // Janela minimizada (special:minimized, botão minimizar do modo
        // Windows): volta para a área de trabalho atual antes do foco, como
        // clicar no ícone da barra de tarefas no Windows.
        if (h.workspace && h.workspace.name === "special:minimized") {
            const ws = Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : 1;
            Hyprland.dispatch("hl.dsp.window.move({ workspace = " + ws + ", window = \"address:" + addr + "\" })");
        }
        Hyprland.dispatch("hl.dsp.focus({ window = \"address:" + addr + "\" })");
    }

    function launch(entry) {
        if (!entry) return;
        const id = entry.id || "";
        if (id !== "" && id !== "undefined") {
            const u = Object.assign({}, usage);
            delete u["undefined"];
            u[id] = (u[id] || 0) + 1;
            usage = u;
            save();
        }
        entry.execute();
    }
}
