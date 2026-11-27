pragma Singleton
import QtQuick
import Quickshell
import "."

// Índice unificado do painel de configurações (Super+I):
// - `sections`: 7 seções enxutas na barra lateral (cada uma com sub-abas claras)
// - `options`: catálogo de ~70 opções individuais com palavras-chave PT-BR/EN
//   (permite buscar por qualquer termo específico e pular direto para ela)
// - `entries`: mantido para compatibilidade com a busca universal do Launcher
Singleton {
    id: idx

    function normalize(str) {
        return String(str || "")
            .normalize("NFD")
            .replace(/[\u0300-\u036f]/g, "")
            .toLowerCase()
            .trim();
    }

    // 7 seções principais limpas (substituem a lista longa de 20 categorias)
    readonly property var sections: [
        {
            id: "appearance",
            name: Theme.t("settings.sec_appearance", "Aparência & Estilo"),
            icon: Theme.icons.palette,
            desc: Theme.t("settings.sec_appearance_desc", "Estilo, Layout, Cores & Efeitos"),
            defaultTab: 20,
            subTabs: [
                { tabIndex: 20, label: Theme.t("settings.sub_style_layout", "Estilo & Layout"), icon: Theme.icons.dashboard },
                { tabIndex: 8,  label: Theme.t("settings.sub_colors", "Cores & Wallpaper"), icon: Theme.icons.palette },
                { tabIndex: 9,  label: Theme.t("settings.sub_effects", "Janelas & Efeitos"), icon: Theme.icons.laptop },
                { tabIndex: 18, label: Theme.t("settings.sub_shell", "Barra, Hub & Dock"), icon: Theme.icons.tune },
                { tabIndex: 2,  label: Theme.t("settings.sub_notifs", "Notificações"), icon: Theme.icons.bell }
            ]
        },
        {
            id: "lock",
            name: Theme.t("settings.sec_lock", "Bloqueio & Login"),
            icon: Theme.icons.lock,
            desc: Theme.t("settings.sec_lock_desc", "Preview ao vivo & Arraste"),
            defaultTab: 22,
            subTabs: [
                { tabIndex: 22, label: Theme.t("settings.sub_lock_editor", "Personalizar Bloqueio"), icon: Theme.icons.lock }
            ]
        },
        {
            id: "devices",
            name: Theme.t("settings.sec_devices", "Tela, Áudio & Rede"),
            icon: Theme.icons.monitor,
            desc: Theme.t("settings.sec_devices_desc", "Monitores, Som, Wi-Fi & BT"),
            defaultTab: 3,
            subTabs: [
                { tabIndex: 3,  label: Theme.t("settings.sub_monitors", "Monitores"), icon: Theme.icons.monitor },
                { tabIndex: 4,  label: Theme.t("settings.sub_audio", "Áudio"), icon: Theme.icons.volHigh },
                { tabIndex: 11, label: Theme.t("settings.sub_network", "Rede & Wi-Fi"), icon: Theme.icons.wifi4 },
                { tabIndex: 10, label: Theme.t("settings.sub_bluetooth", "Bluetooth"), icon: Theme.icons.bt }
            ]
        },
        {
            id: "shortcuts",
            name: Theme.t("settings.sec_shortcuts", "Teclado & Atalhos"),
            icon: Theme.icons.keyboard,
            desc: Theme.t("settings.sec_shortcuts_desc", "Atalhos, Mouse & Touchpad"),
            defaultTab: 23,
            subTabs: [
                { tabIndex: 23, label: Theme.t("settings.sub_shortcuts", "Atalhos"), icon: Theme.icons.keyboard },
                { tabIndex: 5,  label: Theme.t("settings.sub_input", "Teclado & Mouse"), icon: Theme.icons.cursor },
                { tabIndex: 21, label: Theme.t("settings.sub_discord_binds", "Discord & Lua"), icon: Theme.icons.pencil }
            ]
        },
        {
            id: "power",
            name: Theme.t("settings.sec_power", "Energia & Jogos"),
            icon: Theme.icons.gamepad,
            desc: Theme.t("settings.sec_power_desc", "Bateria, GPU & Desempenho"),
            defaultTab: 6,
            subTabs: [
                { tabIndex: 6,  label: Theme.t("settings.sub_power", "Energia & Bateria"), icon: Theme.icons.bat },
                { tabIndex: 13, label: Theme.t("settings.sub_gaming", "Jogos & GPU"), icon: Theme.icons.gamepad }
            ]
        },
        {
            id: "system",
            name: Theme.t("settings.sec_system", "Apps & Sistema"),
            icon: Theme.icons.health,
            desc: Theme.t("settings.sec_system_desc", "Updates, Disco & Reparo"),
            defaultTab: 16,
            subTabs: [
                { tabIndex: 16, label: Theme.t("settings.sub_repair", "Sistema & Reparo"), icon: Theme.icons.health },
                { tabIndex: 17, label: Theme.t("settings.sub_updates", "Programas & Updates"), icon: Theme.icons.packages },
                { tabIndex: 12, label: Theme.t("settings.sub_defaults", "Apps Padrão"), icon: Theme.icons.apps },
                { tabIndex: 7,  label: Theme.t("settings.sub_boot", "Inicialização"), icon: Theme.icons.speed },
                { tabIndex: 14, label: Theme.t("settings.sub_storage", "Armazenamento"), icon: Theme.icons.disk }
            ]
        },
        {
            id: "advanced",
            name: Theme.t("settings.sec_advanced", "Terminal & Extras"),
            icon: Theme.icons.console,
            desc: Theme.t("settings.sec_advanced_desc", "Kitty & Fastfetch"),
            defaultTab: 1,
            subTabs: [
                { tabIndex: 1, label: "Kitty Terminal", icon: Theme.icons.console },
                { tabIndex: 0, label: "Fastfetch", icon: Theme.icons.packages }
            ]
        }
    ]

    function sectionForTab(tabIdx) {
        if (tabIdx === 15) return sections[3]; // antigo guia de atalhos -> Teclado & Atalhos
        for (let i = 0; i < sections.length; i++) {
            const subs = sections[i].subTabs;
            for (let j = 0; j < subs.length; j++) {
                if (subs[j].tabIndex === tabIdx) return sections[i];
            }
        }
        return sections[0];
    }

    // Catálogo de opções individuais para busca inteligente por palavra-chave
    readonly property var options: [
        // Aparência & Estilo
        { title: Theme.t("opt.layout_presets", "Modo de interface (Clássico / Windows / KDE / Lateral)"), desc: Theme.t("settings.sec_appearance", "Aparência & Estilo"), tabIndex: 20, keywords: "estilo style visual windows kde plasma taskbar barra de tarefas layout organizacao preset lateral dock fixa iniciar" },
        { title: Theme.t("opt.bar_position", "Posição da barra e esconder automático"), desc: Theme.t("settings.sec_appearance", "Aparência & Estilo"), tabIndex: 20, keywords: "barra topbar vertical esquerda direita esconder auto hide autohide hover largura" },
        { title: Theme.t("opt.wallust_colors", "Cores automáticas do papel de parede (Wallust)"), desc: Theme.t("settings.sec_appearance", "Aparência & Estilo"), tabIndex: 8, keywords: "cor cores wallust paleta accent destaque tema escuro claro papel de parede wallpaper" },
        { title: Theme.t("opt.dolphin_theme", "Tema do Dolphin e apps KDE (HollowWired + Papirus-Dark)"), desc: Theme.t("settings.sec_appearance", "Aparência & Estilo"), tabIndex: 8, keywords: "dolphin kde qt tema cores icones papirus hollowwired gerenciador arquivos pastas" },
        { title: Theme.t("opt.wallpaper_trans", "Transição ao trocar papel de parede"), desc: Theme.t("settings.sec_appearance", "Aparência & Estilo"), tabIndex: 8, keywords: "transicao onda wave fade circulo waywallen wallpaper animacao troca" },
        { title: Theme.t("opt.blur", "Desfoque de janelas e painéis (Blur / Modo Leve)"), desc: Theme.t("settings.sec_appearance", "Aparência & Estilo"), tabIndex: 9, keywords: "blur desfoque transparencia vidro glass leve pc fraco desempenho gpu vram sombra" },
        { title: Theme.t("opt.ws_direction", "Áreas de trabalho na horizontal ou vertical (Workspaces)"), desc: Theme.t("settings.sec_appearance", "Aparência & Estilo"), tabIndex: 9, keywords: "workspace workspaces area areas de trabalho vertical horizontal direcao setas cima baixo esquerda direita" },
        { title: Theme.t("opt.gaps_borders", "Espaçamento, bordas e cantos arredondados (Gaps)"), desc: Theme.t("settings.sec_appearance", "Aparência & Estilo"), tabIndex: 9, keywords: "gaps espaco borda border arredondamento radius canto janela layout" },
        { title: Theme.t("opt.animations", "Velocidade e curvas de animação das janelas"), desc: Theme.t("settings.sec_appearance", "Aparência & Estilo"), tabIndex: 9, keywords: "animacao animacoes velocidade bezier curva suave rapido instantaneo" },
        { title: Theme.t("opt.nightlight", "Luz noturna / filtro de luz azul"), desc: Theme.t("settings.sec_appearance", "Aparência & Estilo"), tabIndex: 9, keywords: "luz noturna nightlight temperatura cor quente olho dormir horario" },
        { title: Theme.t("opt.shell_glass", "Opacidade, escala e estilo do Hub, Dock e Sidebar"), desc: Theme.t("settings.sec_appearance", "Aparência & Estilo"), tabIndex: 18, keywords: "hub sidebar dock transparencia opacidade escala tamanho glass solid glow borderless" },
        { title: Theme.t("opt.notifications", "Posição, tempo e som das notificações"), desc: Theme.t("settings.sec_appearance", "Aparência & Estilo"), tabIndex: 2, keywords: "notificacao notificacoes mako toast alerta banner som dnd nao perturbe" },
        { title: Theme.t("opt.tips", "Dicas de uso em notificação (ativar ou recomeçar)"), desc: Theme.t("settings.sec_appearance", "Aparência & Estilo"), tabIndex: 2, keywords: "dica dicas tips notificacao atalho aprender tutorial recomecar" },

        // Bloqueio & Login
        { title: Theme.t("opt.lock_preview", "Personalizar tela de bloqueio & login (Preview ao vivo)"), desc: Theme.t("settings.sec_lock", "Bloqueio & Login"), tabIndex: 22, keywords: "bloqueio lock login greetd sddm senha relogio arrastar mover customizar miniatura preview fundo" },
        { title: Theme.t("opt.lock_clock", "Formato 12h/24h, fonte e tamanho do relógio no bloqueio"), desc: Theme.t("settings.sec_lock", "Bloqueio & Login"), tabIndex: 22, keywords: "relogio hora 12h 24h fonte condensada mono tamanho bloqueio login" },
        { title: Theme.t("opt.lock_widgets", "Widgets da tela de bloqueio (clima, mídia, foto, stats)"), desc: Theme.t("settings.sec_lock", "Bloqueio & Login"), tabIndex: 22, keywords: "clima midia musica foto perfil avatar parallax bloqueio login" },

        // Tela, Áudio & Rede
        { title: Theme.t("opt.monitors_res", "Resolução, taxa de atualização (Hz) e rotação"), desc: Theme.t("settings.sec_devices", "Tela, Áudio & Rede"), tabIndex: 3, keywords: "monitor tela resolucao hz refresh rate taxa atualizacao 60 120 144 rotacao vertical" },
        { title: Theme.t("opt.monitors_scale_vrr", "Escala (Zoom HiDPI) e VRR / FreeSync / G-Sync"), desc: Theme.t("settings.sec_devices", "Tela, Áudio & Rede"), tabIndex: 3, keywords: "escala scale zoom hidpi vrr freesync gsync tearing brilho monitor externo hdmi" },
        { title: Theme.t("opt.audio_devices", "Dispositivos de saída, microfone e volume máximo"), desc: Theme.t("settings.sec_devices", "Tela, Áudio & Rede"), tabIndex: 4, keywords: "audio som volume microfone mic fone caixa hdmi pipewire equalizador boost 150" },
        { title: Theme.t("opt.wifi_net", "Redes Wi-Fi, cabo Ethernet, DNS e economia de energia"), desc: Theme.t("settings.sec_devices", "Tela, Áudio & Rede"), tabIndex: 11, keywords: "wifi wi-fi rede internet conexao senha ip dns ethernet cabo ping latencia vpn" },
        { title: Theme.t("opt.bluetooth", "Parear controles, fones e dispositivos Bluetooth"), desc: Theme.t("settings.sec_devices", "Tela, Áudio & Rede"), tabIndex: 10, keywords: "bluetooth bt fone headset controle xbox ps5 joystick parear conectar" },

        // Teclado & Atalhos
        { title: Theme.t("opt.shortcuts_all", "Ver, buscar e trocar atalhos do sistema e de apps"), desc: Theme.t("settings.sec_shortcuts", "Teclado & Atalhos"), tabIndex: 23, keywords: "atalho atalhos shortcut tecla keybind super gravar mudar trocar fechar captura print" },
        { title: Theme.t("opt.shortcuts_discord", "Atalhos do Discord (mutar/ensurdecer) e user-binds.lua"), desc: Theme.t("settings.sec_shortcuts", "Teclado & Atalhos"), tabIndex: 21, keywords: "discord mute deafen push to talk user-binds lua editar arquivo" },
        { title: Theme.t("opt.keyboard_mouse", "Layout do teclado (ABNT2), sensibilidade do mouse e touchpad"), desc: Theme.t("settings.sec_shortcuts", "Teclado & Atalhos"), tabIndex: 5, keywords: "teclado abnt2 br mouse sensibilidade velocidade aceleracao dpi touchpad scroll natural numlock" },
        { title: Theme.t("opt.cursor_theme", "Tema e tamanho do cursor do mouse (Bibata-Modern-Ice)"), desc: Theme.t("settings.sec_shortcuts", "Teclado & Atalhos"), tabIndex: 5, keywords: "cursor ponteiro seta mouse tema bibata modern ice tamanho size xcursor hyprcursor" },

        // Energia & Jogos
        { title: Theme.t("opt.power_profiles", "Perfis de energia, saúde da bateria e suspensão automática"), desc: Theme.t("settings.sec_power", "Energia & Jogos"), tabIndex: 6, keywords: "energia bateria perfil desempenho economia equilibrado suspender hibernar tela apagar ociosidade idle" },
        { title: Theme.t("opt.gaming_gpu", "GPU NVIDIA / Prime, GameMode, MangoHud e Proton (.exe)"), desc: Theme.t("settings.sec_power", "Energia & Jogos"), tabIndex: 13, keywords: "jogo jogos gaming gpu nvidia rtx intel prime-run gamemode mangohud fps steam proton exe wine" },

        // Apps & Sistema
        { title: Theme.t("opt.system_repair", "Auto-reparo (rice-doctor), Waywallen e Snapshots Btrfs"), desc: Theme.t("settings.sec_system", "Apps & Sistema"), tabIndex: 16, keywords: "reparo consertar doctor diagnostico snapshot btrfs backup restaurar waywallen tela preta" },
        { title: Theme.t("opt.updates_store", "Atualizar sistema, AUR, Flatpak e o próprio rice"), desc: Theme.t("settings.sec_system", "Apps & Sistema"), tabIndex: 17, keywords: "atualizar update programas loja pacotes pacman yay paru flatpak instalar remover desinstalar" },
        { title: Theme.t("opt.default_apps", "Aplicativos padrão (navegador, pastas, vídeo, editor)"), desc: Theme.t("settings.sec_system", "Apps & Sistema"), tabIndex: 12, keywords: "padrao default navegador browser firefox zen chrome pasta dolphin video mpv vlc editor" },
        { title: Theme.t("opt.startup_apps", "Aplicativos iniciados automaticamente com o PC"), desc: Theme.t("settings.sec_system", "Apps & Sistema"), tabIndex: 7, keywords: "inicializacao boot autostart iniciar ligar servicos" },
        { title: Theme.t("opt.storage_clean", "Limpeza de disco, cache do pacman e lixeira"), desc: Theme.t("settings.sec_system", "Apps & Sistema"), tabIndex: 14, keywords: "disco armazenamento espaco limpar limpeza cache lixeira ssd hd" },

        // Avançado
        { title: Theme.t("opt.kitty", "Terminal Kitty (fonte, opacidade e cursor)"), desc: Theme.t("settings.sec_advanced", "Terminal & Extras"), tabIndex: 1, keywords: "kitty terminal console fonte opacidade cursor padding" },
        { title: Theme.t("opt.fastfetch", "Fastfetch (logo e informações no terminal)"), desc: Theme.t("settings.sec_advanced", "Terminal & Extras"), tabIndex: 0, keywords: "fastfetch neofetch logo specs hardware terminal" }
    ]

    function searchOptions(rawQuery) {
        const q = normalize(rawQuery);
        if (!q) return [];
        const tokens = q.split(/\s+/).filter(t => t.length > 0);
        const hits = [];
        for (let i = 0; i < options.length; i++) {
            const o = options[i];
            const hay = normalize(o.title + " " + o.desc + " " + o.keywords);
            let ok = true;
            for (let t = 0; t < tokens.length; t++) {
                if (!hay.includes(tokens[t])) { ok = false; break; }
            }
            if (ok) hits.push(o);
        }
        return hits;
    }

    // Compatibilidade com Launcher.qml (busca universal de configurações)
    readonly property var entries: [
        { group: "look", tabIndex: 20, name: Theme.t("settings.cat_layout", "Estilo & Organização da Interface"), icon: Theme.icons.dashboard, desc: Theme.t("settings.desc_layout", "Estilo visual, Windows/KDE e barras"), keywords: "estilo visual modern wired pop sekaipop darkshadow serpentinum layout organizacao barra topbar dock windows kde" },
        { group: "look", tabIndex: 22, name: Theme.t("settings.sec_lock", "Tela de Bloqueio & Login"), icon: Theme.icons.lock, desc: Theme.t("settings.sec_lock_desc", "Preview ao vivo, relógio & arraste"), keywords: "bloqueio lock login greetd relogio senha arrastar preview customizar" },
        { group: "look", tabIndex: 9,  name: Theme.t("settings.cat_effects", "Efeitos & Janelas"), icon: Theme.icons.laptop, desc: Theme.t("settings.desc_effects", "Bordas, Blur & Animações"), keywords: "efeitos janelas blur desfoque bordas gaps sombras animacoes luz noturna" },
        { group: "look", tabIndex: 8,  name: Theme.t("settings.cat_wallust", "Cores & Papel de Parede"), icon: Theme.icons.palette, desc: Theme.t("settings.desc_wallust", "Cores da tela toda"), keywords: "cores wallust tema wallpaper papel de parede paleta accent transicao" },
        { group: "look", tabIndex: 18, name: Theme.t("settings.cat_shell_custom", "Barra, Hub & Dock"), icon: Theme.icons.tune, desc: Theme.t("settings.desc_shell_custom", "Transparência, escala & estilo"), keywords: "shell quickshell hub sidebar dock opacidade escala glass solid glow" },
        { group: "look", tabIndex: 2,  name: Theme.t("settings.cat_mako", "Notificações"), icon: Theme.icons.bell, desc: Theme.t("settings.desc_mako", "Posição & Estilo"), keywords: "notificacoes mako toast alerta som dnd" },
        { group: "hardware", tabIndex: 3,  name: Theme.t("settings.cat_monitors", "Tela & Monitores"), icon: Theme.icons.monitor, desc: Theme.t("settings.desc_monitors", "Resolução, Hz & Escala"), keywords: "tela monitor resolucao hz taxa escala zoom brilho vrr freesync" },
        { group: "hardware", tabIndex: 4,  name: Theme.t("settings.cat_audio", "Áudio & Som"), icon: Theme.icons.volHigh, desc: Theme.t("settings.desc_audio", "Saída & Microfone"), keywords: "audio som volume microfone fone pipewire" },
        { group: "hardware", tabIndex: 5,  name: Theme.t("settings.cat_input", "Teclado & Mouse"), icon: Theme.icons.cursor, desc: Theme.t("settings.desc_input", "Layout & Sensibilidade"), keywords: "teclado mouse abnt2 sensibilidade touchpad" },
        { group: "hardware", tabIndex: 6,  name: Theme.t("settings.cat_power", "Energia & Bateria"), icon: Theme.icons.bat, desc: Theme.t("settings.desc_power", "Perfis & Saúde"), keywords: "energia bateria perfis economia desempenho suspender" },
        { group: "hardware", tabIndex: 10, name: Theme.t("settings.cat_bluetooth", "Bluetooth"), icon: Theme.icons.bt, desc: Theme.t("settings.desc_bluetooth", "Controles & Fones"), keywords: "bluetooth fones controle joystick parear" },
        { group: "hardware", tabIndex: 11, name: Theme.t("settings.cat_network", "Rede & Wi-Fi"), icon: Theme.icons.wifi4, desc: Theme.t("settings.desc_network", "Conexões & Latência"), keywords: "rede wifi ethernet cabo dns internet" },
        { group: "hardware", tabIndex: 13, name: Theme.t("settings.cat_gaming", "Jogos & GPU"), icon: Theme.icons.gamepad, desc: Theme.t("settings.desc_gaming", "Placa de Vídeo & Proton"), keywords: "jogos gaming gpu nvidia prime gamemode steam proton exe" },
        { group: "system", tabIndex: 23, name: Theme.t("settings.sec_shortcuts", "Atalhos do Teclado"), icon: Theme.icons.keyboard, desc: Theme.t("settings.sec_shortcuts_desc", "Ver, buscar e trocar atalhos"), keywords: "atalhos shortcuts teclas binds gravar discord" },
        { group: "system", tabIndex: 16, name: Theme.t("settings.cat_system", "Sistema & Reparo"), icon: Theme.icons.health, desc: Theme.t("settings.desc_system", "Snapshots & Auto-Reparo"), keywords: "sistema reparo doctor snapshot btrfs waywallen" },
        { group: "system", tabIndex: 17, name: Theme.t("settings.cat_store", "Programas & Atualizações"), icon: Theme.icons.packages, desc: Theme.t("settings.desc_store", "Atualizar & Instalar"), keywords: "loja updates atualizacoes pacman aur flatpak" },
        { group: "system", tabIndex: 12, name: Theme.t("settings.cat_defaults", "Aplicativos Padrão"), icon: Theme.icons.apps, desc: Theme.t("settings.desc_defaults", "Navegador, Pastas & Vídeo"), keywords: "aplicativos padrao navegador pasta video" },
        { group: "system", tabIndex: 7,  name: Theme.t("settings.cat_boot", "Inicialização"), icon: Theme.icons.speed, desc: Theme.t("settings.desc_boot", "Apps ao Iniciar"), keywords: "boot inicializacao autostart" },
        { group: "system", tabIndex: 14, name: Theme.t("settings.cat_storage", "Armazenamento"), icon: Theme.icons.disk, desc: Theme.t("settings.desc_storage", "Limpeza de Disco"), keywords: "armazenamento disco limpeza cache lixeira" },
        { group: "look", tabIndex: 1,  name: "Kitty Terminal", icon: Theme.icons.console, desc: Theme.t("settings.desc_kitty", "Fonte & Opacidade"), keywords: "kitty terminal fonte opacidade" },
        { group: "look", tabIndex: 0,  name: "Fastfetch", icon: Theme.icons.packages, desc: Theme.t("settings.desc_fastfetch", "Logo & Módulos"), keywords: "fastfetch neofetch logo specs" }
    ]
}
