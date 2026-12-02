-------------------------------------------------------------------------
-- hyprland.lua
-- Migrado de hyprland.conf (hyprlang) em 2026-09-15.
-- hyprlang some no Hyprland 0.57 (você está na 0.56.2) — esse arquivo
-- passa a ser lido no lugar do .conf automaticamente. O .conf antigo
-- foi mantido no diretório só como referência/backup, não é mais usado.
--
-- Sessão isolada do Plasma. Não referencia nem altera nada do KDE.
-- Valores de input/aparência traduzidos do Plasma/Konsole em 2026-09-14.
-------------------------------------------------------------------------

local home = os.getenv("HOME")

-----------------------------------------------------------------------
---- CORES (geradas pelo wallust) --------------------------------------
-- O template do wallust (~/.config/wallust/templates/hyprland-colors.conf)
-- ainda gera ~/.config/hypr/colors.conf no formato antigo ($nome = valor),
-- porque outras ferramentas (kitty, waybar, etc.) também consomem esse
-- arquivo. A config Lua não tem "source" para hyprlang, então lemos e
-- parseamos essas linhas manualmente aqui. Editar o wallpaper via
-- waywallen continua regenerando colors.conf normalmente.
-----------------------------------------------------------------------

-- Áreas de trabalho na vertical ou na horizontal (rice-workspace-layout grava
-- ~/.config/hypr/workspace-layout). Muda as setas e a animação de troca.
local wsVertical = false
do
    local f = io.open(home .. "/.config/hypr/workspace-layout", "r")
    if f then
        wsVertical = (f:read("*l") or ""):match("^%s*vertical") ~= nil
        f:close()
    end
end

-- A animação das áreas de trabalho vem do animations.lua (rice-anim), que só
-- conhece estilos horizontais. Em vez de duplicar isso lá, todo hl.animation
-- das áreas de trabalho passa por aqui e ganha o "vert" no modo vertical.
do
    local origAnimation = hl.animation
    hl.animation = function(t)
        if wsVertical and type(t) == "table" and type(t.style) == "string"
            and (t.leaf == "workspaces" or t.leaf == "workspacesIn" or t.leaf == "workspacesOut") then
            t.style = t.style:gsub("^slidefade(%s)", "slidefadevert%1"):gsub("^slidefade$", "slidefadevert")
            if t.style == "slide" then t.style = "slidevert" end
        end
        return origAnimation(t)
    end
end

local function loadWallustColors(path)
    local colors = {}
    local f = io.open(path, "r")
    if not f then return colors end
    for line in f:lines() do
        local name, value = line:match("^%$([%w_]+)%s*=%s*(.-)%s*$")
        if name then
            colors[name] = value
        end
    end
    f:close()
    return colors
end

-- "rgba(...) rgba(...) 45deg" -> { colors = {"rgba(...)", "rgba(...)"}, angle = 45 }
local function parseGradient(value)
    local stops, angle = {}, 0
    for token in value:gmatch("%S+") do
        local deg = token:match("^(%d+)deg$")
        if deg then
            angle = tonumber(deg)
        else
            table.insert(stops, token)
        end
    end
    return { colors = stops, angle = angle }
end

local wallust = loadWallustColors(home .. "/.config/hypr/colors.conf")

-- Valores de emergência: numa instalação nova o wallust ainda não rodou (ou o
-- usuário não tem wallpaper nenhum), e o colors.conf pode não existir. Sem isso
-- o parseGradient recebia nil e a configuração INTEIRA do Hyprland quebrava —
-- o usuário caía numa sessão sem bordas, sem binds e sem autostart.
local wallustDefaults = {
    wallust_background      = "#12100F",
    wallust_foreground      = "#C2A6A5",
    wallust_accent1         = "#5D1D1D",
    wallust_accent2         = "#64231F",
    wallust_active_border   = "rgba(5D1D1Dee) rgba(64231Fee) 45deg",
    wallust_inactive_border = "rgba(12100F88)",
    wallust_shadow_color    = "rgba(12100Fee)",
}
for key, value in pairs(wallustDefaults) do
    if not wallust[key] or wallust[key] == "" then
        wallust[key] = value
    end
end

-----------------
---- MONITORES --
-----------------
-- Escala, resolução e rotação salvas pelo painel (user-prefs.json) são lidas
-- aqui, e não só aplicadas depois pelo `rice-hypr-prefs apply`. Antes, toda
-- recarga (a do rice-update, por exemplo) voltava por um instante para
-- "preferred" e escala 1, e só então o apply recolocava o salvo: a tela
-- trocava de modo duas vezes e o wallpaper se perdia.
local prefsFile = home .. "/.config/hypr/user-prefs.json"
local globalScale = "1"
do
    local p = io.popen("jq -r '.monitor_scale // 1' '" .. prefsFile .. "' 2>/dev/null")
    if p then
        local v = p:read("*l")
        p:close()
        if v and v:match("^%d+%.?%d*$") then globalScale = v end
    end
end
hl.monitor({
    output   = "",
    mode     = "preferred",
    position = "auto",
    scale    = globalScale,
})
-- Modo das telas (Super + P, rice-display-mode): extend | mirror | internal |
-- external. Só vale com tela interna E externa conectadas; senão é "extend"
-- (sem tela externa, "external" apagaria tudo).
local riceDisplayMode = "extend"
local riceInternalName = ""
do
    local p = io.popen("jq -r '.display_mode // \"extend\"' '" .. prefsFile .. "' 2>/dev/null")
    if p then riceDisplayMode = p:read("*l") or "extend"; p:close() end
    local hasExt = false
    local q = io.popen([[sh -c 'for c in /sys/class/drm/card[0-9]*-*; do [ "$(cat "$c/status" 2>/dev/null)" = connected ] && echo "${c##*/}"; done']])
    if q then
        for line in q:lines() do
            local name = line:gsub("^card%d+%-", "")
            if name:match("^eDP") or name:match("^LVDS") or name:match("^DSI") then riceInternalName = name else hasExt = true end
        end
        q:close()
    end
    if riceInternalName == "" or not hasExt then riceDisplayMode = "extend" end
end
local function riceIsInternal(name) return name:match("^eDP") or name:match("^LVDS") or name:match("^DSI") end

do
    -- position: "auto" ou "auto-left/right/up/down" (relativa às outras telas),
    -- escolhida no painel (rice-monitors position).
    local p = io.popen("jq -r '(.monitors // {}) | to_entries[] | [.key, (.value.mode // \"preferred\"), ((.value.scale // 1) | tostring), ((.value.transform // 0) | tostring), (.value.position // \"auto\")] | join(\"\\t\")' '"
        .. prefsFile .. "' 2>/dev/null")
    if p then
        for line in p:lines() do
            local name, mode, scale, tr, pos = line:match("^([^\t]+)\t([^\t]+)\t([^\t]+)\t([^\t]+)\t([^\t]+)$")
            if name and scale:match("^%d+%.?%d*$") then
                if not pos:match("^auto") then pos = "auto" end
                local internal = riceIsInternal(name)
                hl.monitor({
                    output    = name,
                    mode      = mode,
                    position  = pos,
                    scale     = scale,
                    transform = tonumber(tr) or 0,
                    disabled  = (riceDisplayMode == "internal" and not internal)
                        or (riceDisplayMode == "external" and internal) and true or false,
                    mirror    = (riceDisplayMode == "mirror" and not internal) and riceInternalName or "",
                })
            end
        end
        p:close()
    end
end

--------------------------
---- PROGRAMAS BASE ------
--------------------------
-- Layout de teclado: lê o do próprio sistema (/etc/vconsole.conf, escrito pelo
-- localectl/instalador da distro). Antes era "br" fixo, o que dava acentos e
-- símbolos errados pra quem instalasse o rice com teclado de outro país.
-- Lê uma preferência booleana salva pelo painel em user-prefs.json.
--
-- Sem isso, o blur voltava sozinho a ligado a cada `hyprctl reload`: o valor
-- estava fixo em `true` aqui, e a preferência do usuário só era aplicada uma
-- vez, no autostart (`rice-hypr-prefs apply`). Quem desligava o blur via
-- sidebar o via reaparecer em qualquer recarga da configuração.
local function prefBool(key, default)
    local f = io.open(home .. "/.config/hypr/user-prefs.json", "r")
    if not f then return default end
    local txt = f:read("*a")
    f:close()
    local v = txt:match('"' .. key .. '"%s*:%s*(%a+)')
    if v == "true" then return true end
    if v == "false" then return false end
    return default
end

-- Qualidade do desfoque: "leve" (integradas fracas), "padrao" ou "forte".
local function prefStr(key, default)
    local f = io.open(home .. "/.config/hypr/user-prefs.json", "r")
    if not f then return default end
    local txt = f:read("*a")
    f:close()
    return txt:match('"' .. key .. '"%s*:%s*"([^"]*)"') or default
end
local blurQuality = prefStr("blur_quality", "padrao")

-- Número salvo pelo painel (gaps, por exemplo).
local function prefNum(key, default)
    local f = io.open(home .. "/.config/hypr/user-prefs.json", "r")
    if not f then return default end
    local txt = f:read("*a")
    f:close()
    return tonumber(txt:match('"' .. key .. '"%s*:%s*(%-?[%d.]+)')) or default
end
-- size/passes custam GPU; xray = desfocar só o fundo (não reprocessa por
-- janela) e ignore_opacity = false evita desfocar atrás do que é opaco.
local function prefNum(key, default)
    local f = io.open(home .. "/.config/hypr/user-prefs.json", "r")
    if not f then return default end
    local txt = f:read("*a")
    f:close()
    return tonumber(txt:match('"' .. key .. '"%s*:%s*([%d%.]+)')) or default
end
local blurCfg = ({
    leve   = { size = 2, passes = 1, xray = true,  ignore_opacity = false, vibrancy = 0.10 },
    padrao = { size = 3, passes = 1, xray = false, ignore_opacity = true,  vibrancy = 0.20 },
    forte  = { size = 6, passes = 3, xray = false, ignore_opacity = true,  vibrancy = 0.25 },
})[blurQuality] or { size = 3, passes = 1, xray = false, ignore_opacity = true, vibrancy = 0.20 }
-- "manual": o usuário mexeu nos controles finos do painel.
if blurQuality == "manual" then
    blurCfg = {
        size           = prefNum("blur_size", 3),
        passes         = prefNum("blur_passes", 1),
        vibrancy       = prefNum("blur_vibrancy", 0.20),
        xray           = prefBool("blur_xray", false),
        ignore_opacity = prefBool("blur_ignore_opacity", true),
    }
end
-- No modo leve os painéis que cobrem a tela inteira ficam sem desfoque: são
-- eles que derrubam o desempenho em iGPU (desfocar 1920x1080 a cada quadro).
local blurBigPanels = blurQuality ~= "leve"
    and not (blurQuality == "manual" and prefBool("blur_xray", false))

local function systemKbLayout()
    local f = io.open("/etc/vconsole.conf", "r")
    if f then
        for line in f:lines() do
            local layout = line:match("^XKBLAYOUT=\"?([%w_,%-]+)\"?")
            if layout and layout ~= "" then
                f:close()
                return layout
            end
        end
        f:close()
    end
    return "br"
end
local kbLayout = systemKbLayout()

local terminal = "kitty"
local fileManager = "dolphin"
-- Launcher em Quickshell (Launcher.qml). O rofi antigo continua instalado
-- (rofi-app-launcher.py) e segue sendo usado pelo Super+V (clipboard).
local menu = "qs ipc call launcher toggle"
local mainMod = "SUPER"

-----------------------------------------------------------------------
---- VARIÁVEIS DE AMBIENTE (escopo de sessão) --------------------------
-- Nunca colocadas em fish/bash/zsh rc.
-----------------------------------------------------------------------

-- Sessão Wayland
hl.env("XDG_CURRENT_DESKTOP", "Hyprland")
hl.env("XDG_SESSION_TYPE", "wayland")
hl.env("XDG_SESSION_DESKTOP", "Hyprland")

-- Tema dos apps Qt (e dos ícones do Quickshell): sem esta variável o Qt cai no
-- tema genérico, os ícones de apps e notificações somem (quadrado magenta) e
-- as cores do wallpaper não chegam aos apps KDE. Na máquina do autor ela vinha
-- de um ~/.profile pessoal; quem instalava do zero ficava sem.
if io.open("/usr/lib/qt6/plugins/platformthemes/KDEPlasmaPlatformTheme6.so", "r") then
    hl.env("QT_QPA_PLATFORMTHEME", "kde")
end

-- Detecção dinâmica de GPU (NVIDIA dedicada, Intel, AMD Radeon e Laptops Híbridos)
local hasNvidia = false
local hasIgpu = false

local pciDevices = io.popen("ls -d /sys/bus/pci/devices/* 2>/dev/null")
if pciDevices then
    for dev in pciDevices:lines() do
        local cf = io.open(dev .. "/class", "r")
        if cf then
            local class = cf:read("*line") or ""
            cf:close()
            if class:sub(1, 4) == "0x03" then
                local vf = io.open(dev .. "/vendor", "r")
                if vf then
                    local vendor = vf:read("*line") or ""
                    vf:close()
                    if vendor == "0x10de" then
                        hasNvidia = true
                    elseif vendor == "0x8086" or vendor == "0x1002" then
                        hasIgpu = true
                    end
                end
            end
        end
    end
    pciDevices:close()
end

if hasNvidia and hasIgpu then
    -- Laptop híbrido (Optimus / PRIME): compositor roda liso na iGPU (Intel ou AMD),
    -- eliminando overhead de cópia inter-GPU. Jogos usam dGPU via game-run / prime-run.
    -- AQ_DRM_DEVICES coloca a iGPU como 1ª placa (renderização do compositor) e a
    -- NVIDIA como 2ª (necessária para saídas HDMI/DP soldadas na dGPU).
    local drmPipe = io.popen([[sh -c '
        igpu=""; dgpu=""
        for c in /sys/class/drm/card[0-9]*; do
            case "$c" in *-*) continue ;; esac
            [ -f "$c/device/vendor" ] || continue
            v=$(cat "$c/device/vendor" 2>/dev/null)
            dev="/dev/dri/${c##*/}"
            pci=$(basename "$(readlink -f "$c/device")" 2>/dev/null)
            [ -e "/dev/dri/by-path/pci-${pci}-card" ] && dev="/dev/dri/by-path/pci-${pci}-card"
            case "$v" in
                0x8086|0x1002) igpu="${igpu:+$igpu:}$dev" ;;
                0x10de)        dgpu="${dgpu:+$dgpu:}$dev" ;;
            esac
        done
        if [ -n "$igpu" ] && [ -n "$dgpu" ]; then echo "$igpu:$dgpu"; fi
    ']])
    if drmPipe then
        local drmOrder = drmPipe:read("*l")
        drmPipe:close()
        if drmOrder and drmOrder ~= "" then
            hl.env("AQ_DRM_DEVICES", drmOrder)
        end
    end
    hl.env("__NV_PRIME_RENDER_OFFLOAD", "0")
    hl.env("__GLX_VENDOR_LIBRARY_NAME", "mesa")
    -- Aqui já houve um `hl.env("DRI_PRIME", "0")`, posto junto do conserto do
    -- Discord que não abria. Ele era inválido: o Mesa aceita DRI_PRIME a partir
    -- de 1 (ou "vendor:device") e reclama de "Invalid value (0)" em todo
    -- programa gráfico, porque a iGPU já é o padrão quando a variável não
    -- existe. Testado sem ela: o Discord abre igual — quem resolvia era a
    -- outra metade do conserto, a flag de ozone duplicada no settings.json.
elseif hasNvidia and not hasIgpu then
    -- PC Desktop com NVIDIA exclusiva (sem iGPU): aceleração direta por hardware
    -- NOTA: GBM_BACKEND=nvidia-drm NUNCA deve ser definido no Hyprland moderno pois causa flickering severo
    hl.env("LIBVA_DRIVER_NAME", "nvidia")
    hl.env("__GLX_VENDOR_LIBRARY_NAME", "nvidia")
    hl.env("NVD_BACKEND", "direct")
    hl.env("ELECTRON_OZONE_PLATFORM_HINT", "auto")
end
-- Sistemas puramente AMD ou Intel usam drivers Mesa nativos sem flags extras.

-- Cursor: prioriza user-prefs.json (rice-cursor), depois kcminputrc, depois Bibata-Modern-Ice se instalado
local cursor_theme = prefStr("cursor_theme", "")
local cursor_size = tostring(math.floor(prefNum("cursor_size", 24)))
if cursor_theme == "" then
    local kcminput = io.open(home .. "/.config/kcminputrc", "r")
    if kcminput then
        for line in kcminput:lines() do
            local match = line:match("^cursorTheme=(.+)")
            if match and match ~= "" then
                cursor_theme = match:gsub("%s+$", "")
                break
            end
        end
        kcminput:close()
    end
end
if cursor_theme == "" then
    local bibata = io.open("/usr/share/icons/Bibata-Modern-Ice/index.theme", "r")
        or io.open(home .. "/.icons/Bibata-Modern-Ice/index.theme", "r")
    if bibata then
        bibata:close()
        cursor_theme = "Bibata-Modern-Ice"
    else
        cursor_theme = "default"
    end
end

hl.env("XCURSOR_THEME", cursor_theme)
hl.env("XCURSOR_SIZE", cursor_size)
hl.env("HYPRCURSOR_THEME", cursor_theme)
hl.env("HYPRCURSOR_SIZE", cursor_size)


-- Apps padrão de sessão (nunca em shell rc, apenas aqui)
hl.env("TERMINAL", "kitty")
-- micro não vem em toda instalação; sem ele o nano (que vem no base).
hl.env("EDITOR", io.open("/usr/bin/micro", "r") and "micro" or "nano")
hl.env("VISUAL", "kate")
-- Navegador padrão: detecta o navegador realmente instalado em vez de fixar Zen
do
    local browser = "xdg-open"
    local candidates = {
        { "/opt/zen-browser-bin/zen-bin", "zen-browser" },
        { "/usr/bin/zen-browser",         "zen-browser" },
        { "/usr/bin/cachy-browser",       "cachy-browser" },
        { "/usr/bin/firefox",             "firefox" },
        { "/usr/bin/chromium",            "chromium" },
        { "/usr/bin/brave",               "brave" },
    }
    for _, c in ipairs(candidates) do
        local f = io.open(c[1], "r")
        if f then f:close(); browser = c[2]; break end
    end
    hl.env("BROWSER", browser)
end

-- Loaders de mod (BepInEx, MelonLoader) entram por uma DLL "proxy" na pasta do jogo
-- (winhttp.dll, version.dll). O Proton usa a DLL do Wine no lugar dela, então o mod
-- nunca carregava sem a opção de inicialização por jogo. Com "n,b" ele tenta a da
-- pasta primeiro e cai na do Wine; jogo sem a DLL não muda nada.
hl.env("WINEDLLOVERRIDES", "winhttp=n,b;version=n,b")

-----------------
---- AUTOSTART --
-----------------
hl.on("hyprland.start", function()
    -- apps abertos via D-Bus/systemd também não herdam o offload global em laptops híbridos
    if hasNvidia and hasIgpu then
        hl.exec_cmd("systemctl --user unset-environment __NV_PRIME_RENDER_OFFLOAD __GLX_VENDOR_LIBRARY_NAME")
    end

    -- Atualiza variáveis Wayland para o DBus/systemd e inicia portais limpos (elimina delay crônico de 25s em apps)
    hl.exec_cmd("dbus-update-activation-environment --systemd WAYLAND_DISPLAY DISPLAY XDG_CURRENT_DESKTOP=Hyprland XDG_SESSION_TYPE=wayland QT_QPA_PLATFORMTHEME")
    hl.exec_cmd("systemctl --user import-environment WAYLAND_DISPLAY DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE QT_QPA_PLATFORMTHEME")
    hl.exec_cmd(home .. "/.local/bin/rice-portals")
    hl.exec_cmd(home .. "/.local/bin/rice-fix-xwayland-socket")

    -- Desativa blur automaticamente quando a janela ativa está em tela cheia;
    -- reativa ao sair. Evita gastar ~70% da Intel UHD com blur inútil em jogo.
    -- (os.execute com & porque hl.exec_cmd não mantém scripts de longa duração)
    os.execute(home .. "/.config/hypr/scripts/blur-fullscreen-toggle.sh &")
    -- rice-polkit-daemon ensure: sobe o polkit-kde-agent, a não ser que o
    -- agente do Quickshell esteja ligado no painel (ele volta ao KDE sozinho
    -- se o do Quickshell não registrar).
    hl.exec_cmd("sh -c 'command -v rice-polkit-daemon >/dev/null && exec rice-polkit-daemon ensure || exec /usr/lib/polkit-kde-authentication-agent-1'")
    -- Notificações: o servidor do Quickshell por padrão; o mako só sobe se a
    -- preferência for ele ou se o Quickshell não assumir (rice-notif-daemon).
    hl.exec_cmd("sh -c 'command -v rice-notif-daemon >/dev/null && exec rice-notif-daemon boot || exec mako'")
    hl.exec_cmd("hypridle")
    -- waybar substituída pela barra do Quickshell (TopBar.qml) em 2026-09-15;
    -- config dela continua em ~/.config/waybar pra voltar se precisar.
    -- swayosd substituído pelo OSD nativo Quickshell (OSD.qml)
    -- hl.exec_cmd("swayosd-server")

    -- Hub do relógio (novo, em Quickshell — a versão em eww foi aposentada).
    hl.exec_cmd("bash -c 'if [ -f /usr/share/glvnd/egl_vendor.d/50_mesa.json ] && grep -qE \"0x8086|0x1002\" /sys/class/drm/card*/device/vendor 2>/dev/null; then exec env __EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json quickshell; else exec quickshell; fi'")

    -- Histórico de clipboard (cliphist): guarda texto e imagem copiados.
    -- Picker no Super+V (ver KEYBINDINGS).
    hl.exec_cmd("wl-paste --type text --watch cliphist store")
    hl.exec_cmd("wl-paste --type image --watch cliphist store")

    -- No Wayland quem copiou é "dono" do conteúdo: ao fechar o programa de
    -- origem, o que estava copiado some e o Ctrl+V não cola mais nada. O
    -- wl-clip-persist segura o conteúdo na sessão mesmo depois do app fechar.
    -- O -e (ignore-event-on-error) é o que faz ele NÃO assumir uma seleção que
    -- leu pela metade: sem isso, copiar do navegador (que oferece text/html
    -- junto do texto) deixava o clipboard com conteúdo vazio e o Ctrl+V colava
    -- nada depois de fechar a janela.
    hl.exec_cmd("wl-clip-persist --clipboard regular -e")

    -- Rede de segurança pro caso acima: se mesmo assim a seleção ficar órfã,
    -- devolve o último item do cliphist pro clipboard (ver rice-clipboard-guard).
    hl.exec_cmd(home .. "/.local/bin/rice-clipboard-guard")

    -- Luz noturna: controlada pela sidebar/painel do Quickshell via rice-nightlight
    -- (hyprsunset). O autostart do wlsunset foi removido: ele vinha com as
    -- coordenadas da cidade do autor fixas no código (luz noturna no horário
    -- errado pra qualquer outra pessoa) e ainda brigava pelo gamma com o
    -- hyprsunset que a interface liga e desliga.

    -- Aplica preferências de aparência salvas pelo Hub do Quickshell
    hl.exec_cmd(home .. "/.local/bin/rice-hypr-prefs apply")
    -- Garante tema e tamanho de cursor aplicados ao vivo na sessão
    hl.exec_cmd(home .. "/.local/bin/rice-cursor apply")

    -- Equalizador (rice-eq): sobe o filtro do PipeWire se ficou ligado.
    hl.exec_cmd(home .. "/.local/bin/rice-eq restore")

    -- Remove modificador Mod2 do Num_Lock no XWayland (evita que Discord/jogos detectem NumLock indevidamente)
    hl.exec_cmd(home .. "/.local/bin/rice-fix-xwayland-numlock")

    -- Tela de login (greetd): atualiza cores, foto e wallpaper que ela mostra.
    -- Espera o wallpaper subir; sem o greeter instalado não faz nada.
    hl.exec_cmd("sh -c 'sleep 20; command -v rice-greeter >/dev/null && rice-greeter sync'")

    -- Autostarts genéricos (só o que existe na máquina: o arch-update é opcional)
    hl.exec_cmd("sh -c 'command -v arch-update >/dev/null 2>&1 && arch-update --tray'")
    if io.open("/usr/local/bin/limitar_cpu.sh", "r") then
        hl.exec_cmd("/usr/local/bin/limitar_cpu.sh")
    end

    -- waywallen: o daemon roda em Flatpak e não enxerga o protocolo
    -- layer-shell de dentro do sandbox, então precisa do binário nativo
    -- waywallen-layer-shell (instalado em ~/.local/bin, baixado de
    -- github.com/waywallen/waywallen-display) rodando fora do Flatpak e
    -- falando com o daemon via socket unix.
    -- Sem o Wallpaper Engine instalado (ele é pago, na Steam), o Waywallen não
    -- sobe e a área de trabalho ficava simplesmente preta — e sem wallpaper o
    -- wallust também não gera paleta nenhuma. Agora, quando o Waywallen não
    -- está presente, o rice aplica um wallpaper estático com o hyprpaper.
    -- Com o Waywallen instalado mas nenhum wallpaper escolhido nele ainda, o
    -- --ensure também põe o estático (senão a tela ficava preta).
    hl.exec_cmd([[sh -c 'if flatpak info org.waywallen.waywallen >/dev/null 2>&1; then
    flatpak run org.waywallen.waywallen --no-ui >/dev/null 2>&1 &
    "$HOME/.local/bin/rice-wallpaper-set" --ensure >/dev/null 2>&1 &
    for i in $(seq 1 30); do
        [ -S "$XDG_RUNTIME_DIR/waywallen/display.sock" ] && exec "$HOME/.local/bin/waywallen-layer-shell" --socket "$XDG_RUNTIME_DIR/waywallen/display.sock"
        sleep 0.5
    done
else
    "$HOME/.local/bin/rice-wallpaper-set" --ensure >/dev/null 2>&1
fi']])
    -- Perfil "mínimo": papel de parede animado congelado. O Waywallen sobe
    -- retomando o último wallpaper; depois de uns segundos, pausa (se o perfil pede).
    hl.exec_cmd("sh -c 'command -v rice-wallpaper-freeze >/dev/null && setsid -f rice-wallpaper-freeze auto 25 >/dev/null 2>&1'")
    -- Botão Xbox do controle: toque abre o Big Picture, segurar desconecta
    -- (rice-gamepad-guide; preferências em ~/.config/hollow-wired/gamepad.json).
    hl.exec_cmd("sh -c 'command -v rice-gamepad-guide >/dev/null && setsid -f rice-gamepad-guide >/dev/null 2>&1'")
end)

-----------------------------
---- LOOK AND FEEL ----------
-----------------------------
hl.config({
    general = {
        -- Lidos do user-prefs.json (painel → rice-hypr-prefs): fixos aqui,
        -- toda recarga desfazia a escolha. gaps_out em cima; nos outros lados
        -- gaps_out + 10 da moldura (Frame.qml), igual ao rice-hypr-prefs.
        gaps_in  = prefNum("gaps_in", 4),
        gaps_out = {
            top    = prefNum("gaps_out", 8),
            right  = prefNum("gaps_out", 8) + 10,
            bottom = prefNum("gaps_out", 8) + 10,
            left   = prefNum("gaps_out", 8) + 10,
        },

        border_size = 2,

        col = {
            active_border   = parseGradient(wallust.wallust_active_border),
            inactive_border = wallust.wallust_inactive_border,
        },

        resize_on_border = false,
        allow_tearing    = true, -- Permite tearing/entrega imediata de frames em jogos sem buffer queue
        layout           = "dwindle",
    },

    decoration = {
        rounding = 6,

        active_opacity   = 1.0,
        inactive_opacity = 1.0,

        shadow = {
            -- Desligado por padrão: economiza fillrate e latência pesada na Intel
            -- UHD a 144Hz. O perfil "pesado" (rice-perf-profile) grava shadows=true.
            enabled      = prefBool("shadows", false),
            range        = 4,
            render_power = 3,
            color        = wallust.wallust_shadow_color,
        },

        blur = {
            -- Respeita o que ficou salvo no painel; desativado automaticamente
            -- em tela cheia pelo blur-fullscreen-toggle.sh (ver AUTOSTART).
            enabled           = prefBool("blur", true),
            -- Valores por qualidade (ver blurCfg, acima): o painel e o
            -- rice-hypr-prefs trocam isso ao vivo.
            size              = blurCfg.size,
            passes            = blurCfg.passes,
            vibrancy          = blurCfg.vibrancy,
            xray              = blurCfg.xray,
            ignore_opacity    = blurCfg.ignore_opacity,
            new_optimizations = true,
        },
    },

    animations = {
        enabled = true,
    },
})

-- Blur nas layer-shell surfaces. Apenas as menores/intermitentes têm blur;
-- frame (1920x1046) e alttab (1920x1080) são grandes demais pra Intel UHD.
hl.layer_rule({ match = { namespace = "waybar" }, blur = true })
hl.layer_rule({ match = { namespace = "rofi" }, blur = true })
hl.layer_rule({ match = { namespace = "notifications" }, blur = true })
hl.layer_rule({ match = { namespace = "eww-hub" }, blur = true })
hl.layer_rule({ match = { namespace = "quickshell-hub" }, blur = true, ignore_alpha = 0.3 })
hl.layer_rule({ match = { namespace = "quickshell-sidebar" }, blur = true, ignore_alpha = 0.3 })
-- frame e alttab: sem blur (cobrem a tela quase toda, custo absurdo na iGPU)
-- hl.layer_rule({ match = { namespace = "quickshell-frame" }, blur = true, ignore_alpha = 0.3 })
hl.layer_rule({ match = { namespace = "quickshell-bar" }, blur = true, ignore_alpha = 0.3 })
hl.layer_rule({ match = { namespace = "quickshell-sysinfo" }, blur = true, ignore_alpha = 0.3 })
hl.layer_rule({ match = { namespace = "quickshell-dock" }, blur = true, ignore_alpha = 0.3 })
hl.layer_rule({ match = { namespace = "quickshell-launcher" }, blur = blurBigPanels, ignore_alpha = 0.3 })
hl.layer_rule({ match = { namespace = "quickshell-visualconfig" }, blur = blurBigPanels, ignore_alpha = 0.3 })
hl.layer_rule({ match = { namespace = "quickshell-clipboard" }, blur = blurBigPanels, ignore_alpha = 0.3 })
hl.layer_rule({ match = { namespace = "quickshell-cheatsheet" }, blur = blurBigPanels, ignore_alpha = 0.3 })
hl.layer_rule({ match = { namespace = "quickshell-overview" }, blur = blurBigPanels, ignore_alpha = 0.3 })
hl.layer_rule({ match = { namespace = "quickshell-workspacemove" }, blur = blurBigPanels, ignore_alpha = 0.3 })
-- Tela de sessão (Ctrl+Alt+Del) e senha do polkit: tela inteira, então seguem
-- o nível de desfoque dos painéis grandes (sem blur no perfil leve).
hl.layer_rule({ match = { namespace = "quickshell-session" }, blur = blurBigPanels, ignore_alpha = 0.3 })
hl.layer_rule({ match = { namespace = "quickshell-polkit" }, blur = blurBigPanels, ignore_alpha = 0.3 })
hl.layer_rule({ match = { namespace = "quickshell-notifications" }, blur = true, ignore_alpha = 0.3 })
hl.layer_rule({ match = { namespace = "quickshell-ai" }, blur = true, ignore_alpha = 0.3 })
hl.layer_rule({ match = { namespace = "quickshell-desktop-widgets" }, blur = false })

-- Beziers customizados (não usa só os presets padrão)
hl.curve("wallustOvershoot", { type = "bezier", points = { {0.34, 1.56}, {0.64, 1} } })
hl.curve("wallustSnap",      { type = "bezier", points = { {0.16, 1},    {0.3, 1} } })
hl.curve("wallustSmooth",    { type = "bezier", points = { {0.25, 0.1},  {0.25, 1} } })

-- Abrir/fechar janela: popin (escala) + fade (opacidade) combinados
hl.animation({ leaf = "windows",          enabled = true, speed = 4,  bezier = "wallustOvershoot", style = "popin 85%" })
hl.animation({ leaf = "windowsOut",       enabled = true, speed = 3,  bezier = "wallustSnap",      style = "popin 85%" })
hl.animation({ leaf = "windowsMove",      enabled = true, speed = 4,  bezier = "wallustSmooth" })
hl.animation({ leaf = "fade",             enabled = true, speed = 4,  bezier = "wallustSmooth" })
hl.animation({ leaf = "fadeDim",          enabled = true, speed = 4,  bezier = "wallustSmooth" })

-- Troca de workspace
hl.animation({ leaf = "workspaces",       enabled = true, speed = 5,  bezier = "wallustSmooth", style = "slidefade 15%" })
hl.animation({ leaf = "specialWorkspace", enabled = true, speed = 5,  bezier = "wallustSmooth", style = "slidevert" })

-- Borda ativa: gradiente (definido em col.active_border) girando
hl.animation({ leaf = "border",           enabled = true, speed = 10, bezier = "wallustSmooth" })
-- borderangle loop desativado: força o compositor a redesenhar TODO frame
-- mesmo sem nenhuma mudança na tela — gasta GPU de graça na Intel UHD.
-- hl.animation({ leaf = "borderangle", enabled = true, speed = 30, bezier = "wallustSmooth", style = "loop" })

-- Curvas escolhidas no painel Rice (presets ou personalizadas), geradas pelo
-- rice-anim. Vêm depois das de cima e têm prioridade; sem o arquivo (instalação
-- nova) valem as de cima. Carregar aqui é o que faz a escolha sobreviver a um
-- `hyprctl reload` — antes ela era aplicada só com `hyprctl eval` e se perdia.
do
    local animFile = home .. "/.config/hypr/animations.lua"
    local f = io.open(animFile, "r")
    if f then
        f:close()
        local ok, err = pcall(dofile, animFile)
        if not ok then print("Erro ao carregar animations.lua: " .. tostring(err)) end
    end
end

hl.config({
    dwindle = {
        preserve_split = true,
    },

    master = {
        new_status = "master",
    },

    misc = {
        force_default_wallpaper = 0,
        disable_hyprland_logo   = true,
        disable_splash_rendering = true,
        background_color        = "rgba(000000ff)",
        vrr                     = 0, -- VRR desativado (elimina flickering/piscamento na tela quando ocioso)
        -- Se o hyprlock morrer segurando o bloqueio (travou, foi morto, a GPU
        -- engasgou), o Hyprland mantém a sessão travada e mostra um aviso. Com
        -- esta opção desligada, que é o padrão, ele também RECUSA um hyprlock
        -- novo — e a única saída vira um TTY ou reiniciar o computador. Com ela
        -- ligada, basta abrir o hyprlock de novo (Super + L, abaixo) e digitar
        -- a senha. Não destrava nada sozinha: só permite bloquear outra vez.
        allow_session_lock_restore = true,
    },

    render = {
        direct_scanout = 0, -- Desativado para evitar instabilidades e flickering com layer-shell/quickshell
    },

    xwayland = {
        force_zero_scaling = true,
    },
})

-----------------
---- INPUT ------
-----------------
-- Traduzido de ~/.config/kcminputrc em 2026-09-14:
--   [Libinput][...][USB Gaming Mouse] PointerAccelerationProfile=1 (libinput FLAT)
--   sem PointerAcceleration explícito -> velocidade neutra (0)
--   touchpad ELAN0521:01 04F3:31B1: Enabled=false (desabilitado no Plasma)
-- Alguma tela conectada está numa GPU NVIDIA enquanto o Hyprland desenha na
-- integrada? (saída cardN-* conectada cujo driver é nvidia, com i915/amdgpu
-- presente). Reavaliado quando um monitor entra ou sai.
function riceNvidiaOutput()
    local p = io.popen([[sh -c 'igpu=0; nv=0; for c in /sys/class/drm/card[0-9]*-*; do [ "$(cat "$c/status" 2>/dev/null)" = connected ] || continue; card=${c##*/}; card=${card%%-*}; d=$(basename "$(readlink -f /sys/class/drm/$card/device/driver)"); [ "$d" = nvidia ] && nv=1; done; for d in /sys/class/drm/card[0-9]*; do case "$(basename "$(readlink -f $d/device/driver)")" in i915|xe|amdgpu) igpu=1;; esac; done; [ $nv = 1 ] && [ $igpu = 1 ] && echo yes']])
    if not p then return false end
    local v = p:read("*l")
    p:close()
    return v == "yes"
end
hl.on("monitor.added", function() hl.config({ cursor = { no_hardware_cursors = (hasNvidia and not hasIgpu) or riceNvidiaOutput() } }) end)
hl.on("monitor.removed", function() hl.config({ cursor = { no_hardware_cursors = (hasNvidia and not hasIgpu) or riceNvidiaOutput() } }) end)

hl.config({
    input = {
        kb_layout = kbLayout,

        numlock_by_default = true,
        follow_mouse       = 1,
        accel_profile      = "flat",
        sensitivity        = 0,

        touchpad = {
            disable_while_typing = false,
        },
    },

    cursor = {
        -- Em desktops com NVIDIA exclusiva (ex: GTX 950/1060), software cursors evita sumiço ou lag de ponteiro.
        -- Notebook híbrido com tela ligada na NVIDIA (HDMI do dGPU): o cursor de
        -- hardware falha a cópia entre GPUs a cada movimento ("cursor blit
        -- failed", ~150 erros/s no log) e o mouse engasga. Ver riceNvidiaOutput().
        no_hardware_cursors = (hasNvidia and not hasIgpu) or riceNvidiaOutput(),
        -- Não teleporta o mouse pro centro da janela ao focar (dock, launcher,
        -- Super+setas). Pedido do usuário.
        no_warps = true,
    },
})

-- Mouse principal: perfil flat = sem curva de aceleração (equivalente ao Plasma)
hl.device({
    name          = "usb-gaming-mouse",
    accel_profile = "flat",
    sensitivity   = 0,
})

-- Regras de um aparelho específico (ex.: desligar o touchpad de um notebook)
-- ficam no ~/.config/hypr/user-binds.lua de cada um, não aqui: este arquivo
-- vale para todo mundo que instala o rice.

-----------------------
---- KEYBINDINGS ------
-----------------------
hl.bind(mainMod .. " + Q", hl.dsp.exec_cmd(terminal))
hl.bind(mainMod .. " + T", hl.dsp.exec_cmd(terminal))
hl.bind(mainMod .. " + C", hl.dsp.window.close())
-- Alt+F4 fecha como no Windows e, nas primeiras vezes, avisa do Super+C (rice-tips).
hl.bind("ALT + F4", function()
    hl.dispatch(hl.dsp.window.close())
    hl.exec_cmd("rice-tips show close_super_c")
end)
hl.bind(mainMod .. " + M", hl.dsp.exit())
hl.bind(mainMod .. " + E", hl.dsp.exec_cmd(fileManager))
-- Super+F1 abre o guia de boas-vindas (é o que a própria tela promete quando
-- diz "Super + F1 mostra tudo isso de novo"); a lista seca de atalhos ficou no
-- Shift, e continua a um clique dentro do guia e do painel.
hl.bind(mainMod .. " + F1", hl.dsp.exec_cmd("quickshell ipc call welcome toggle"))
hl.bind(mainMod .. " + SHIFT + F1", hl.dsp.exec_cmd("quickshell ipc call cheatsheet toggle"))
-- Gerenciador de tarefas: Super+Esc e o Ctrl+Shift+Esc de quem vem do Windows.
hl.bind(mainMod .. " + Escape", hl.dsp.exec_cmd("rice-task-manager"))
hl.bind("CTRL + SHIFT + Escape", hl.dsp.exec_cmd("rice-task-manager"))
-- Super+I = Painel de Configurações Visuais do Rice (VisualConfigPanel.qml)
hl.bind(mainMod .. " + I", hl.dsp.global("quickshell:visualconfig"))
-- Super+V = histórico do clipboard nativo no Quickshell (Clipboard.qml)
hl.bind(mainMod .. " + V", hl.dsp.exec_cmd("quickshell ipc call clipboard toggle"))
-- Super+Ctrl+V = abre direto na aba de Favoritos da área de transferência
hl.bind(mainMod .. " + CTRL + V", hl.dsp.exec_cmd("quickshell ipc call clipboard favoritesTab"))
-- Super+W = Editor de Widgets no desktop por workspace (DesktopWidgets.qml)
hl.bind(mainMod .. " + W", hl.dsp.exec_cmd("quickshell ipc call desktopwidgets toggleEdit"))
-- Super+G = Bloco de Notas Rápido flutuante com auto-save (QuickNotes.qml)
hl.bind(mainMod .. " + G", hl.dsp.exec_cmd("quickshell ipc call quicknotes toggle"))
-- Super+Ctrl+A = Assistente de IA (conversa e tradução; AiSidebar.qml + rice-ai)
hl.bind(mainMod .. " + CTRL + A", hl.dsp.exec_cmd("quickshell ipc call ai toggle"))
-- Super+N = Notificações / Super+Shift+N = Alternar Não Perturbe (DND)
hl.bind(mainMod .. " + N", hl.dsp.exec_cmd("quickshell ipc call notif open"))
hl.bind(mainMod .. " + SHIFT + N", hl.dsp.exec_cmd("quickshell ipc call notif toggleDnd"))
hl.bind(mainMod .. " + SHIFT + V", hl.dsp.window.float({ action = "toggle" }))
hl.bind(mainMod .. " + R", hl.dsp.global("quickshell:launcher"))
-- Tecla Super sozinha no release não dispara onPressed do GlobalShortcut:
-- usa exec_cmd(menu) diretamente para abrir/fechar o launcher com confiabilidade.
hl.bind(mainMod .. " + SUPER_L", hl.dsp.exec_cmd(menu), { release = true })
-- Super + P: modo das telas (só notebook, duplicar, estender, só a externa),
-- como o Win + P. O pseudo-tiling que morava aqui foi para Super + Shift + P.
hl.bind(mainMod .. " + P", hl.dsp.exec_cmd("quickshell ipc call displaymode toggle"))
hl.bind(mainMod .. " + SHIFT + P", hl.dsp.window.pseudo())
hl.bind(mainMod .. " + J", hl.dsp.layout("togglesplit"))
hl.bind(mainMod .. " + F", hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" }))
-- Tela de bloqueio do shell (LockScreen.qml); o rice-lock cai no hyprlock se
-- o Quickshell não estiver de pé. `locked = true` faz o atalho funcionar com a
-- sessão bloqueada: é a saída sem TTY quando a tela de bloqueio morre e sobra
-- só o aviso do Hyprland (allow_session_lock_restore, acima, permite retomar).
hl.bind(mainMod .. " + L", hl.dsp.exec_cmd("rice-lock"), { locked = true })

-----------------------------------------------
---- WORKSPACES POR TELA (várias telas) -------
-----------------------------------------------
-- Cada monitor tem a sua série 1–10. Por baixo são números globais em faixas
-- de 10: a tela principal usa 1–10, a segunda 11–20, e assim por diante. Os
-- atalhos (Super+N, Super+Shift+N, setas, roda) agem na tela com foco, e a
-- barra de cada tela mostra só as dela, renumeradas 1–10 (Workspaces.qml lê a
-- mesma ordem pelo `rice-monitors order`).
-- Com uma tela só a faixa é 1–10: nada muda para quem não tem monitor extra.
-- A ordem vem de user-prefs.json: "primary_monitor" primeiro, depois as outras
-- da esquerda para a direita. "per_monitor_workspaces": false volta à
-- numeração única de antes.
local function prefsValue(filter, fallback)
    local p = io.popen("jq -r '" .. filter .. "' '" .. prefsFile .. "' 2>/dev/null")
    if not p then return fallback end
    local v = p:read("*l")
    p:close()
    if v == nil or v == "" or v == "null" then return fallback end
    return v
end

rice_ws_per_monitor = prefsValue(".per_monitor_workspaces // true", "true") ~= "false"
rice_primary_monitor = prefsValue(".primary_monitor // empty", "")

function rice_monitor_order()
    local list = {}
    for _, m in ipairs(hl.get_monitors()) do list[#list + 1] = { name = m.name, x = m.x or 0, y = m.y or 0 } end
    local primary = rice_primary_monitor
    if primary == "" then
        -- Sem escolha salva: a tela interna do notebook é a principal.
        for _, m in ipairs(list) do if m.name:match("^eDP") then primary = m.name break end end
    end
    table.sort(list, function(a, b)
        if a.name == primary then return true end
        if b.name == primary then return false end
        if a.x ~= b.x then return a.x < b.x end
        return a.y < b.y
    end)
    local names = {}
    for i, m in ipairs(list) do names[i] = m.name end
    return names
end

local function wsOffset(monName)
    if not rice_ws_per_monitor then return 0 end
    for i, n in ipairs(rice_monitor_order()) do
        if n == monName then return (i - 1) * 10 end
    end
    return 0
end

local function activeOffset()
    local m = hl.get_active_monitor()
    return m and wsOffset(m.name) or 0
end

-- Workspace N da tela com foco.
local function wsTarget(n) return activeOffset() + n end

-- Vizinha (±1) dentro da faixa da tela com foco, sem pular para outra tela.
local function wsNeighbor(step)
    local off = activeOffset()
    local w = hl.get_active_workspace()
    local cur = (w and w.id or off + 1) - off
    if cur < 1 or cur > 10 then cur = 1 end
    local n = math.max(1, math.min(10, cur + step))
    return off + n
end

-- Prende cada faixa ao seu monitor (a primeira workspace é a padrão dele).
-- Monitor conectado depois do boot entra pelo evento monitor.added.
-- "Metade da tela por janela" (monitors[nome].half_window = fração, 0 = desligado):
-- nas workspaces daquele monitor, quando há uma janela lado a lado só, ela
-- ocupa a fração de cima e o resto fica livre (margem inferior via regra
-- `w[tv1]`). A partir da segunda janela a divisão volta ao normal, e Super+F
-- deixa qualquer uma em tela cheia. O layout master com always_keep_position
-- parecia o caminho, mas no 0.56 ele ignora orientation=top com uma janela só.
local riceWsRuled = {}
local function riceHalfFraction(monName)
    local v = tonumber(prefsValue('.monitors["' .. monName .. '"].half_window // 0', "0")) or 0
    if v <= 0 or v >= 1 then return 0 end
    return v
end
-- Margens externas atuais (podem ser diferentes por lado).
local function riceGapsOut()
    local ok, v = pcall(hl.get_config, "general:gaps_out")
    if ok and type(v) == "table" then
        return { top = v.top or 0, right = v.right or 0, bottom = v.bottom or 0, left = v.left or 0 }
    end
    local n = (ok and tonumber(v)) or 9
    return { top = n, right = n, bottom = n, left = n }
end
-- Altura lógica do monitor (rotação de 90°/270° troca largura e altura).
local function riceMonHeight(monName)
    for _, m in ipairs(hl.get_monitors()) do
        if m.name == monName then
            local h = m.height
            if (m.transform or 0) % 2 == 1 then h = m.width end
            return math.floor(h / (m.scale or 1))
        end
    end
    return 0
end
function rice_register_ws_rules()
    if not rice_ws_per_monitor then return end
    for i, name in ipairs(rice_monitor_order()) do
        if not riceWsRuled[name] then
            riceWsRuled[name] = true
            local off = (i - 1) * 10
            for n = 1, 10 do
                hl.workspace_rule({ workspace = tostring(off + n), monitor = name, default = (n == 1) })
            end
            local half = riceHalfFraction(name)
            local h = riceMonHeight(name)
            if half > 0 and h > 0 then
                local g = riceGapsOut()
                hl.workspace_rule({
                    workspace = "r[" .. (off + 1) .. "-" .. (off + 10) .. "] w[tv1]",
                    gaps_out = { top = g.top, right = g.right, left = g.left, bottom = g.bottom + math.floor(h * (1 - half)) },
                })
            end
        end
    end
end
rice_register_ws_rules()
hl.on("monitor.added", function() rice_register_ws_rules(); hl.exec_cmd("rice-display-mode apply") end)
hl.on("monitor.removed", function() hl.exec_cmd("rice-display-mode apply") end)
-- Globais para scripts e testes via `hyprctl eval`.
rice_ws_target, rice_ws_neighbor = wsTarget, wsNeighbor

-- Super + esquerda/direita troca de área de trabalho. Antes as quatro setas
-- moviam só o foco entre janelas — algo que quem vem do Windows não procura,
-- enquanto trocar de workspace é a ação do dia a dia (e já existia escondida
-- na roda do mouse). Mover o foco continua disponível em Super + Alt + setas.
-- No modo vertical as áreas ficam uma embaixo da outra: quem troca são as
-- setas para cima/baixo, e esquerda/direita passam a mover o foco.
local wsPrev, wsNext = "left", "right"
local focusA, focusB = "up", "down"
if wsVertical then
    wsPrev, wsNext = "up", "down"
    focusA, focusB = "left", "right"
end
hl.bind(mainMod .. " + " .. wsPrev, function() hl.dispatch(hl.dsp.focus({ workspace = wsNeighbor(-1) })) end)
hl.bind(mainMod .. " + " .. wsNext, function() hl.dispatch(hl.dsp.focus({ workspace = wsNeighbor(1) })) end)
hl.bind(mainMod .. " + " .. focusA, hl.dsp.focus({ direction = focusA }))
hl.bind(mainMod .. " + " .. focusB, hl.dsp.focus({ direction = focusB }))

-- Levar a janela atual junto para a área de trabalho vizinha.
hl.bind(mainMod .. " + SHIFT + " .. wsPrev, function() hl.dispatch(hl.dsp.window.move({ workspace = wsNeighbor(-1) })) end)
hl.bind(mainMod .. " + SHIFT + " .. wsNext, function() hl.dispatch(hl.dsp.window.move({ workspace = wsNeighbor(1) })) end)

-- Foco entre janelas, que era o papel antigo do Super + setas.
hl.bind(mainMod .. " + ALT + left",  hl.dsp.focus({ direction = "left" }))
hl.bind(mainMod .. " + ALT + right", hl.dsp.focus({ direction = "right" }))
hl.bind(mainMod .. " + ALT + up",    hl.dsp.focus({ direction = "up" }))
hl.bind(mainMod .. " + ALT + down",  hl.dsp.focus({ direction = "down" }))

local function focusMonitorCenter(monName)
    for _, m in ipairs(hl.get_monitors()) do
        if m.name == monName then
            local w, h = m.width, m.height
            if (m.transform or 0) % 2 == 1 then w, h = h, w end
            local sc = m.scale or 1
            hl.dispatch(hl.dsp.cursor.move({ x = math.floor(m.x + w / sc / 2), y = math.floor(m.y + h / sc / 2) }))
            hl.dispatch(hl.dsp.focus({ monitor = monName }))
            return true
        end
    end
    return false
end

local function monitorForWs(wsId)
    if not rice_ws_per_monitor or not wsId or wsId <= 0 then return nil end
    local order = rice_monitor_order()
    local idx = math.floor((wsId - 1) / 10) + 1
    return order[idx]
end

-- Move apenas a janela ativa (ou a janela indicada por winAddr) para a
-- workspace dstWs (ex.: de ws 1 da tela 2 = 11 para ws 9 da tela 1 = 9) —
-- igual ao Super + Shift + número, só que entre monitores. Janelas fixadas
-- (pinned) não se movem. Com follow ~= false, o foco e o cursor acompanham.
function rice_move_window_to_ws(dstWs, winAddr, follow)
    dstWs = tonumber(dstWs)
    if not dstWs or dstWs <= 0 then return end

    local curMon = hl.get_active_monitor()
    local addr, srcWs
    if type(winAddr) == "string" and winAddr ~= "" then
        if not winAddr:match("^0x") then winAddr = "0x" .. winAddr end
        if not winAddr:match("^0x[0-9a-fA-F]+$") then return end
        for _, w in ipairs(hl.get_windows()) do
            if w.address == winAddr then
                if not w.mapped or w.pinned then return end
                srcWs = w.workspace and w.workspace.id or nil
                addr = w.address
                break
            end
        end
    else
        local aw = hl.get_active_window()
        if not aw or not aw.mapped or aw.pinned then return end
        addr = aw.address
        srcWs = aw.workspace and aw.workspace.id or nil
    end

    if not addr or srcWs == dstWs then return end

    hl.dispatch(hl.dsp.window.move({ workspace = dstWs, window = "address:" .. addr, silent = true }))

    if follow ~= false then
        local dstMon = monitorForWs(dstWs)
        hl.dispatch(hl.dsp.focus({ workspace = dstWs }))
        if dstMon and (not curMon or curMon.name ~= dstMon) then
            focusMonitorCenter(dstMon)
            hl.dispatch(hl.dsp.focus({ workspace = dstWs }))
        end
        hl.dispatch(hl.dsp.focus({ window = "address:" .. addr }))
    end
end

-- Envia a janela ativa para a posição `slot` (1..10) da próxima tela
-- (ou da própria tela se só houver uma).
function rice_move_ws_next_monitor(slot)
    slot = tonumber(slot)
    if not slot or slot < 1 or slot > 10 then return end
    local order = rice_monitor_order()
    local dstWs
    if rice_ws_per_monitor and #order >= 2 then
        local cur = hl.get_active_monitor()
        local idx = 1
        for i, n in ipairs(order) do if cur and n == cur.name then idx = i end end
        local nextIdx = (idx % #order) + 1
        dstWs = (nextIdx - 1) * 10 + slot
    else
        dstWs = activeOffset() + slot
    end
    rice_move_window_to_ws(dstWs, nil, true)
end

for i = 1, 10 do
    local key = i % 10 -- 10 mapeia pra tecla 0
    hl.bind(mainMod .. " + " .. key,         function() hl.dispatch(hl.dsp.focus({ workspace = wsTarget(i) })) end)
    hl.bind(mainMod .. " + SHIFT + " .. key, function() hl.dispatch(hl.dsp.window.move({ workspace = wsTarget(i) })) end)
    hl.bind(mainMod .. " + ALT + " .. key,   function() rice_move_ws_next_monitor(i) end)
end

-- Super + X: leva o mouse (e o foco) para o centro da próxima tela. Com uma
-- tela em pé ao lado do notebook, a borda em comum só cobre a altura do
-- notebook: abaixo dela o cursor não tem para onde passar.
hl.bind(mainMod .. " + X", function()
    local order = rice_monitor_order()
    if #order < 2 then return end
    local cur = hl.get_active_monitor()
    local idx = 1
    for i, n in ipairs(order) do if cur and n == cur.name then idx = i end end
    focusMonitorCenter(order[(idx % #order) + 1])
end)

-- Super + Alt + X: seletor visual para mover a janela ativa para qualquer
-- tela e workspace (1–10), útil principalmente com 2+ monitores.
hl.bind(mainMod .. " + ALT + X", hl.dsp.exec_cmd("quickshell ipc call workspacemove toggle"))

hl.bind(mainMod .. " + A",         hl.dsp.workspace.toggle_special("magic"))
hl.bind(mainMod .. " + SHIFT + A", hl.dsp.window.move({ workspace = "special:magic" }))

-- Atalhos pessoais trazidos do kglobalshortcutsrc do KDE (Plasma + Krohnkite).
-- Só são registrados quando o programa existe: numa máquina sem eles, o atalho
-- ficava ocupado e não fazia nada (e o usuário achava que estava quebrado).
-- os.execute não é confiável dentro do interpretador Lua do Hyprland (devolve
-- nil e os binds sumiam sem aviso); io.popen funciona e já é usado aqui em cima
-- pra detecção de GPU.
local function hasCommand(cmd)
    local pipe = io.popen("command -v " .. cmd .. " 2>/dev/null")
    if not pipe then return false end
    local out = pipe:read("*l")
    pipe:close()
    return out ~= nil and out ~= ""
end

-- Super+S: seletor de wallpaper. Com o Wallpaper Engine instalado abre o
-- carrossel do Waywallen; sem ele, abre o seletor de imagem estática.
hl.bind(mainMod .. " + S", hl.dsp.exec_cmd([[sh -c 'if flatpak info org.waywallen.waywallen >/dev/null 2>&1; then exec "$HOME/.local/bin/waywallen-switcher"; else exec "$HOME/.local/bin/rice-wallpaper-set"; fi']]))
if hasCommand("claude-desktop") then
    hl.bind("CTRL + slash", hl.dsp.exec_cmd("claude-desktop"))
end
if hasCommand("zapzap") then
    hl.bind("CTRL + bracketright", hl.dsp.exec_cmd("zapzap"))
end
-- Ctrl + Alt + Delete = Menu de Sessão / Desligar / Suspender
hl.bind("CTRL + ALT + Delete", hl.dsp.exec_cmd("quickshell ipc call session open"))
hl.bind("CTRL + ALT + delete", hl.dsp.exec_cmd("quickshell ipc call session open"))

-- "e+1"/"e-1" são aceitos sem erro mas não movem nada neste provider Lua:
-- o Super + roda do mouse estava quebrado em silêncio. O relativo que funciona
-- é "+1"/"-1" (confirmado por teste).
hl.bind(mainMod .. " + mouse_down", function() hl.dispatch(hl.dsp.focus({ workspace = wsNeighbor(1) })) end)
hl.bind(mainMod .. " + mouse_up",   function() hl.dispatch(hl.dsp.focus({ workspace = wsNeighbor(-1) })) end)

hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

-- OSD nativo Quickshell (Caelestia / Dynamic Island pill em OSD.qml)
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("quickshell ipc call osd volumeUp"),   { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("quickshell ipc call osd volumeDown"), { locked = true, repeating = true })
hl.bind("XF86AudioMute",        hl.dsp.exec_cmd("quickshell ipc call osd volumeMute"), { locked = true, repeating = true })

-- Toggle de mute do microfone via tecla multimídia (mostra OSD do microfone no PipeWire)
hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd("quickshell ipc call osd micMute"), { locked = true, repeating = true })

-- Num_Lock: Desativa/ativa o áudio (Deafen) do Discord nativamente em segundo plano com debounce e liberação segura de teclas
-- ==============================================================================
-- ATALHOS GLOBAIS DO DISCORD / VESKTOP (MUTE & DEAFEN)
-- ==============================================================================
-- Relato: "a primeira vez que uso depois de um tempo conta duas vezes; depois
-- fica normal por um tempo e volta a fazer isso". O debounce de 200ms era curto
-- demais para pegar um repique que chega mais tarde, e o timer que rearmava o
-- estado não tinha proteção contra timers sobrepostos: um timer velho podia
-- liberar a trava antes da hora e deixar o segundo evento passar.
--
-- Agora são 500ms e cada disparo carrega uma "geração"; só o timer da geração
-- mais recente pode reabrir a trava. O log em /tmp/rice-discord-binds.log diz se
-- um toggle duplicado veio de dois disparos do atalho (duas linhas ENVIADO) ou
-- da entrega ao Discord (uma linha ENVIADO só) — sem isso é chute.
local DISCORD_DEBOUNCE_MS = 500

local function discord_log(tag)
    local f = io.open("/tmp/rice-discord-binds.log", "a")
    if f then
        f:write(os.date("%H:%M:%S"), " ", tag, "\n")
        f:close()
    end
end

local discord_deafen_ready = true
local discord_deafen_gen = 0
local function toggle_discord_deafen()
    if not discord_deafen_ready then
        discord_log("deafen IGNORADO (repique dentro de " .. DISCORD_DEBOUNCE_MS .. "ms)")
        return
    end
    discord_deafen_ready = false
    discord_deafen_gen = discord_deafen_gen + 1
    local gen = discord_deafen_gen

    hl.timer(function()
        if gen == discord_deafen_gen then
            discord_deafen_ready = true
        end
    end, { timeout = DISCORD_DEBOUNCE_MS, type = "oneshot" })

    discord_log("deafen ENVIADO")

    -- Por que o Ctrl+D antes (medido dentro do Discord, via depuração remota):
    -- o Discord usa Ctrl+D (ou Meta+D) para ligar o "modo de teclado" do
    -- arrastar-e-soltar (react-dnd). Quando esse modo está desligado — logo
    -- depois de abrir e depois de qualquer clique na janela — ele troca de
    -- backend e REENVIA a mesma tecla, uma segunda vez (evento com
    -- isTrusted=false). O ensurdecer (Ctrl+Shift+D) cai na regra e o Discord o
    -- recebia duas vezes: ensurdecia e desensurdecia 0,2 s depois, só "na
    -- primeira vez" e "de novo depois de um tempo". O mutar (Ctrl+Shift+M) não
    -- tem a letra D e nunca teve o problema. Um Ctrl+D inofensivo antes faz a
    -- troca de backend com a tecla de preparo; a seguinte chega uma vez só.
    local discord_win = "class:^(discord|vesktop)$"
    -- Dispatch inside oneshot timers so invokeBind has already restored
    -- CActionState::m_passPressed to -1 (dynamic press+release) and never
    -- arms m_requestBindRelease on the Lua keybind callback.
    hl.timer(function()
        hl.dispatch(hl.dsp.send_shortcut({ mods = "CTRL", key = "d", window = discord_win }))
    end, { timeout = 1, type = "oneshot" })
    hl.timer(function()
        -- Envia Ctrl + Shift + d (minúsculo) para o Discord / Vesktop
        hl.dispatch(hl.dsp.send_shortcut({ mods = "CTRL + SHIFT", key = "d", window = discord_win }))
        -- Força liberação imediata do 'd' e modificadores para nunca travar a tecla repetindo no chat
        hl.dispatch(hl.dsp.send_key_state({ mods = "", key = "d", state = "up", window = discord_win }))
        hl.dispatch(hl.dsp.send_key_state({ mods = "", key = "Control_L", state = "up", window = discord_win }))
        hl.dispatch(hl.dsp.send_key_state({ mods = "", key = "Shift_L", state = "up", window = discord_win }))
    end, { timeout = 65, type = "oneshot" })
end

local discord_mute_ready = true
local discord_mute_gen = 0
local function toggle_discord_mute()
    if not discord_mute_ready then
        discord_log("mute IGNORADO (repique dentro de " .. DISCORD_DEBOUNCE_MS .. "ms)")
        return
    end
    discord_mute_ready = false
    discord_mute_gen = discord_mute_gen + 1
    local gen = discord_mute_gen

    hl.timer(function()
        if gen == discord_mute_gen then
            discord_mute_ready = true
        end
    end, { timeout = DISCORD_DEBOUNCE_MS, type = "oneshot" })

    discord_log("mute ENVIADO")

    -- Run outside invokeBind so send_shortcut emits both press and release
    -- (m_passPressed = -1) without arming m_requestBindRelease on the bind.
    hl.timer(function()
        -- Envia Ctrl + Shift + m (minúsculo) para o Discord / Vesktop
        hl.dispatch(hl.dsp.send_shortcut({ mods = "CTRL + SHIFT", key = "m", window = "class:^(discord|vesktop)$" }))
        hl.dispatch(hl.dsp.send_key_state({ mods = "", key = "m", state = "up", window = "class:^(discord|vesktop)$" }))
        hl.dispatch(hl.dsp.send_key_state({ mods = "", key = "Control_L", state = "up", window = "class:^(discord|vesktop)$" }))
        hl.dispatch(hl.dsp.send_key_state({ mods = "", key = "Shift_L", state = "up", window = "class:^(discord|vesktop)$" }))
    end, { timeout = 1, type = "oneshot" })
end

-- Teclas de mute/ensurdecer escolhidas no painel (rice-discord-binds), em
-- ~/.config/hypr/discord-binds.conf ("mute=..." e "deafen=..."). Antes o
-- script reescrevia estas linhas do hyprland.lua, e toda atualização do rice
-- devolvia as teclas ao padrão.
local discordKeys = { mute = "CTRL + SHIFT + M", deafen = "Num_Lock" }
do
    local f = io.open(home .. "/.config/hypr/discord-binds.conf", "r")
    if f then
        for line in f:lines() do
            local k, v = line:match("^%s*(%w+)%s*=%s*(.-)%s*$")
            if (k == "mute" or k == "deafen") and v ~= "" then discordKeys[k] = v end
        end
        f:close()
    end
end
-- Hyprland 0.57.2 Lua:
-- 1) Route through toggle_discord_deafen/mute (which defer send_shortcut via
--    hl.timer so m_passPressed resets to -1) to keep the Ctrl+D react-dnd
--    warmup, debounce, and logging.
-- 2) With numlock_by_default=true, modmask includes MOD2 (16), so register both
--    the plain bind and the MOD2+ variant.
for _, spec in ipairs({
    { discordKeys.deafen, toggle_discord_deafen },
    { discordKeys.mute,   toggle_discord_mute },
}) do
    hl.bind(spec[1], spec[2], { locked = true })
    hl.bind("MOD2 + " .. spec[1], spec[2], { locked = true })
end
-- Para o `rice-discord-binds toggle-mute|toggle-deafen` (via hyprctl eval).
rice_discord_mute = toggle_discord_mute
rice_discord_deafen = toggle_discord_deafen

-- OSD de brilho via Quickshell
hl.bind("XF86MonBrightnessUp",   hl.dsp.exec_cmd("quickshell ipc call osd brightnessUp"),   { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("quickshell ipc call osd brightnessDown"), { locked = true, repeating = true })

-- Controle de mídia (playerctl) — keycodes confirmados via wev: anterior=173, pause=172, próximo=171
hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("playerctl previous"),   { locked = true })
hl.bind("XF86AudioNext", hl.dsp.exec_cmd("playerctl next"),       { locked = true })

-----------------
---- SCREENSHOT -
-----------------
-- Sistema unificado de captura via rice-screenshot (hyprshot + swappy seguro)
-- Print e Super+Shift+S: Captura de região (salva em ~/Imagens/Capturas de tela, copia pro clipboard e notifica)
-- Super+Alt+S: Captura de região com editor de anotações (Swappy)
hl.bind("Print",                         hl.dsp.exec_cmd("rice-screenshot region"))
hl.bind(mainMod .. " + SHIFT + S",       hl.dsp.exec_cmd("rice-screenshot region"))
hl.bind(mainMod .. " + ALT + S",         hl.dsp.exec_cmd("rice-screenshot edit"))
hl.bind("SHIFT + Print",                 hl.dsp.exec_cmd("rice-screenshot output"))
hl.bind("CTRL + Print",                  hl.dsp.exec_cmd("rice-screenshot window"))
-- OCR: seleciona uma área da tela e extrai o texto direto para o clipboard (estilo end-4)
hl.bind(mainMod .. " + SHIFT + T",       hl.dsp.exec_cmd("rice-ocr"))

-----------------------
---- QoL (backlog) ----
-----------------------
-- Gravar a tela inteira (Super+Shift+R); de novo para parar. Sem seleção de
-- região: o atalho começa a gravar na hora. Gravar só uma região ou uma janela
-- continua possível pela aba Gravação do hub. Script em ~/.local/bin/rice-record.
hl.bind(mainMod .. " + SHIFT + R", hl.dsp.exec_cmd("rice-record full"))
-- Conta-gotas: clica num pixel e a cor (hex) vai pro clipboard.
hl.bind(mainMod .. " + SHIFT + C", hl.dsp.exec_cmd([[sh -c 'c=$(hyprpicker -a -f hex) && notify-send -a "Conta-gotas" -t 2500 "Cor copiada" "$c"']]))
-- Matar janela travada: o cursor vira "mira", clique na janela pra matar.
hl.bind(mainMod .. " + SHIFT + X", hl.dsp.exec_cmd("hyprctl kill"))
-- Terminal drop-down (estilo Quake), abre/fecha de qualquer workspace.
-- Tecla à esquerda do 1 (no ABNT2 é aspas; "grave" nunca dispara nesse
-- teclado porque a crase é tecla morta com Shift).
hl.bind(mainMod .. " + apostrophe", hl.dsp.exec_cmd("rice-dropterm"))
-- Monitor do sistema do rice descendo do topo; apertar de novo fecha por completo.
hl.bind(mainMod .. " + SHIFT + apostrophe", hl.dsp.exec_cmd("rice-task-manager drop"))
-- Emergência: reinicia quickshell/barra sem abrir terminal.
hl.bind(mainMod .. " + CTRL + R", hl.dsp.exec_cmd("rice-restart"))
-- Toggle manual de blur (também acessível pelo botão da sidebar do Quickshell)
hl.bind(mainMod .. " + B", hl.dsp.exec_cmd("rice-blur-toggle"))
-- Modo ultra-desempenho (desliga blur E animações para liberar 100% da iGPU para jogos)
hl.bind(mainMod .. " + SHIFT + B", hl.dsp.exec_cmd("rice-perf-mode"))
-- Alt+Tab com miniaturas ao vivo (AltTab.qml). Soltar o Alt troca.
hl.bind("ALT + Tab",         hl.dsp.global("quickshell:alttab-next"))
hl.bind("ALT + SHIFT + Tab", hl.dsp.global("quickshell:alttab-prev"))
-- Visão geral das áreas de trabalho em carrossel (Visão de Tarefas do Windows).
hl.bind(mainMod .. " + Tab", hl.dsp.global("quickshell:overview"))

--------------------------------
---- MOSTRAR DESKTOP / VAZIA --
--------------------------------
-- Super + D alterna para a workspace sem nada mais próxima (estilo Win + D).
-- Apertar de novo estando na workspace vazia retorna para a workspace anterior com app.
hl.bind(mainMod .. " + D", hl.dsp.exec_cmd("rice-toggle-desktop"))

-----------------
---- MINIMIZAR --
-----------------
-- O botão "minimizar" dos próprios apps (Firefox, Discord, apps GNOME...) manda um
-- pedido que o Hyprland ignora nativamente. O rice-minimize-listener escuta esse
-- pedido no socket de eventos e manda a janela para special:minimized.
hl.on("hyprland.start", function() hl.exec_cmd("rice-minimize-listener") end)

--------------------
---- WINDOW RULES --
--------------------
rice_suppress_max_rule = hl.window_rule({
    name  = "suppress-maximize-events",
    match = { class = ".*" },

    suppress_event = "maximize",
})

----------------------------------------------------------------
---- MODO DE JANELAS: "hyprland" (lado a lado) ou "windows" ----
----------------------------------------------------------------
-- No modo Windows toda janela nova abre flutuando e centralizada, do tamanho
-- que o app pede, e pode ser redimensionada pela borda. O botão maximizar
-- dos próprios apps volta a funcionar (no modo lado a lado ele é ignorado
-- pela regra "suppress-maximize-events"). Os atalhos não mudam.
--
-- A escolha fica em ~/.config/hypr/window-mode (preferência do usuário) e é
-- trocada ao vivo pelo `rice-window-mode`, que chama rice_set_window_mode()
-- via `hyprctl eval`: as regras têm nome e são ligadas/desligadas sem reload.
local windowModeFile = home .. "/.config/hypr/window-mode"
rice_window_mode = "hyprland"
do
    local f = io.open(windowModeFile, "r")
    if f then
        local m = (f:read("*l") or ""):gsub("%s+", "")
        f:close()
        if m == "windows" then rice_window_mode = "windows" end
    end
end

rice_windows_rule = hl.window_rule({
    name    = "windows-mode",
    enabled = rice_window_mode == "windows",
    match   = { class = ".*" },

    float  = true,
    center = true,
})

-- Definida antes das regras do dropterm e do PiP para que elas, vindo
-- depois, continuem valendo sobre o "centralizar".
-- Janelas com regra própria de posição: não mexer ao trocar de modo.
local keepAsIs = { dropterm = true, ["org.quickshell"] = true }

-- Barra de título (plugin hyprbars, opcional: pacote
-- hyprland-plugin-hyprbars). Só no modo Windows, e só nas janelas que não
-- desenham a própria barra (navegadores, Electron e apps GNOME já têm; ficaria
-- dupla). Botões: minimizar (vai para a área escondida do Super+A),
-- maximizar e fechar. Duplo clique na barra maximiza.
local hyprbarsLib = "/usr/lib/libhyprbars.so"
-- Recomeça a cada leitura do config: o reload apaga os botões do plugin.
rice_hyprbars_ready = false
-- Só os apps Electron que desenham os próprios botões à mão ficam sem a barra
-- do rice. Navegadores e apps GTK/GNOME ganham a barra: no modo Windows o
-- rice-window-mode esconde os botões próprios deles (button-layout vazio), e
-- os botões deles não funcionavam direito — o minimizar é descartado pelo
-- Hyprland (medido: nenhum evento) e o maximizar chega com estado errado (o
-- app abre achando que já está maximizado).
-- (O app do Claude respeita o button-layout e ficava sem botão nenhum: ganha a barra.)
local ownTitlebar = "^(discord|vesktop|youtube-music-desktop-app|spotify|code|code-oss|Code|steam|"
    .. "dropterm|xdg-desktop-portal-gtk)$"

local function hex(c, alpha)
    c = tostring(c or ""):gsub("#", "")
    if #c ~= 6 then c = "1e1e2e" end
    return alpha and ("rgba(" .. c .. alpha .. ")") or ("rgb(" .. c .. ")")
end

local function hyprbars_setup()
    if rice_hyprbars_ready then return true end
    if not hl.plugin.hyprbars then
        local f = io.open(hyprbarsLib, "r")
        if not f then return false end
        f:close()
        local ok = pcall(hl.plugin.load, hyprbarsLib)
        if not ok or not hl.plugin.hyprbars then
            -- Medido: pelo Lua o plugin não fica carregado nesta mesma chamada
            -- ("no plugins loaded", hl.plugin.hyprbars nil), e o modo Windows
            -- ficava sem barra nenhuma — só os apps com barra própria tinham
            -- botões. Pelo hyprctl ele carrega; aí o setup é refeito.
            if not rice_hyprbars_retry then
                rice_hyprbars_retry = true
                hl.exec_cmd("sh -c 'hyprctl plugin load " .. hyprbarsLib
                    .. " >/dev/null 2>&1; sleep 0.3; hyprctl eval \"rice_set_window_mode(rice_window_mode, false)\" >/dev/null 2>&1'")
            end
            return false
        end
    end
    local bg = wallust.wallust_background or "#1e1e2e"
    local fg = wallust.wallust_foreground or "#ffffff"
    hl.config({ plugin = { hyprbars = {
        bar_height = 28,
        bar_color = hex(bg, "e6"),
        ["col.text"] = hex(fg),
        bar_text_font = "JetBrainsMono Nerd Font",
        bar_text_size = 10,
        bar_text_align = "left",
        bar_padding = 12,
        bar_button_padding = 8,
        bar_part_of_window = true,
        bar_precedence_over_border = true,
        -- rice-maximize: ocupa a área livre (a dock continua); o maximizado do
        -- Hyprland é tela cheia e escondia a dock.
        on_double_click = [[rice-maximize]],
    } } })
    -- Da direita para a esquerda: fechar, maximizar, minimizar.
    hl.plugin.hyprbars.add_button({
        bg_color = "rgb(e06c75)", fg_color = hex(bg), size = 16, icon = "󰖭",
        action = [[hyprctl dispatch 'hl.dsp.window.close()']],
    })
    hl.plugin.hyprbars.add_button({
        bg_color = hex(wallust.wallust_accent2 or fg), fg_color = hex(bg), size = 16, icon = "󰖯",
        action = [[rice-maximize]],
    })
    hl.plugin.hyprbars.add_button({
        bg_color = hex(wallust.wallust_accent1 or fg), fg_color = hex(bg), size = 16, icon = "󰖰",
        -- Área escondida própria (não a do Super+A): a janela volta clicando
        -- no ícone dela na dock (DockConfig.focusWindow).
        -- rice-minimize: move e passa o foco para a janela anterior (mover
        -- sozinho deixava o teclado na janela escondida).
        action = [[rice-minimize]],
    })
    -- Com o plugin carregado a regra passa a existir.
    rice_nobar_rule = hl.window_rule({
        name  = "hyprbars-own-titlebar",
        match = { class = ownTitlebar },
        ["hyprbars:no_bar"] = true,
    })
    hl.window_rule({
        name  = "hyprbars-pinned",
        match = { pin = true },
        ["hyprbars:no_bar"] = true,
    })
    rice_hyprbars_ready = true
    rice_hyprbars_retry = false
    return true
end

function rice_set_window_mode(mode, convert)
    local on = mode == "windows"
    rice_window_mode = on and "windows" or "hyprland"
    rice_windows_rule:set_enabled(on)
    rice_suppress_max_rule:set_enabled(not on)
    hl.config({ general = { resize_on_border = on } })
    if on then
        if hyprbars_setup() then hl.config({ plugin = { hyprbars = { enabled = true } } }) end
    elseif hl.plugin.hyprbars then
        -- Só desligar (enabled = false) não basta: carregado, o plugin ainda
        -- segurava o clique no topo das janelas e virava arrasto. Descarrega.
        hl.config({ plugin = { hyprbars = { enabled = false } } })
        rice_hyprbars_ready = false
        hl.exec_cmd("hyprctl plugin unload " .. hyprbarsLib)
    end
    if not convert then return end
    -- As janelas já abertas acompanham a troca: soltas num tamanho
    -- confortável e centralizadas, ou de volta para o lado a lado.
    for _, w in ipairs(hl.get_windows()) do
        if w.mapped and not keepAsIs[w.class] and not w.pinned and w.fullscreen == 0 then
            local sel = "address:" .. w.address
            if on and not w.floating then
                hl.dispatch(hl.dsp.window.float({ action = "enable", window = sel }))
                rice_window_comfy(w)
            elseif not on and w.floating then
                hl.dispatch(hl.dsp.window.float({ action = "disable", window = sel }))
            end
        end
    end
end

-- Apps que lembram o último tamanho (o kitty, por exemplo) abriam quase do
-- tamanho da tela, com a barra de título escondida atrás da barra do topo.
-- No modo Windows, janela nova maior que 90% da tela volta a um tamanho
-- confortável, centralizada.
local function comfy(w)
    local m = w.monitor
    if not m then return end
    local sel = "address:" .. w.address
    local mw, mh = m.width / m.scale, m.height / m.scale
    hl.dispatch(hl.dsp.window.resize({
        exact = true, window = sel,
        x = math.floor(math.min(1400, mw * 0.62)),
        y = math.floor(math.min(900, mh * 0.72)),
    }))
    hl.dispatch(hl.dsp.window.center({ window = sel }))
end
rice_window_comfy = comfy

hl.on("window.open", function(w)
    if rice_window_mode ~= "windows" or not w or not w.floating or w.pinned or keepAsIs[w.class] then return end
    local m = w.monitor
    if not m or type(w.size) ~= "table" then return end
    local sw = w.size.x or w.size[1] or 0
    local sh = w.size.y or w.size[2] or 0
    if sw > m.width / m.scale * 0.9 or sh > m.height / m.scale * 0.85 then comfy(w) end
end)

-- Proteção: na leitura da config o plugin pode ainda não estar pronto para o
-- setup (pelo Lua ele não carrega na mesma chamada). Um timer de 400 ms refaz
-- o setup logo depois de cada leitura (login e `hyprctl reload`, que o perfil
-- de desempenho e o desfoque usam). Assinatura: hl.timer(fn, { timeout = ms,
-- type = "oneshot" | "repeat" }).
if rice_window_mode == "windows" then
    hl.timer(function()
        rice_hyprbars_ready = false
        rice_set_window_mode("windows", false)
    end, { timeout = 400, type = "oneshot" })
end

if rice_window_mode == "windows" then
    rice_set_window_mode("windows", false)
elseif hl.plugin.hyprbars then
    -- Plugin continua carregado depois de voltar ao modo Hyprland: descarrega
    -- (desligado, ainda segurava o clique no topo das janelas).
    hl.config({ plugin = { hyprbars = { enabled = false } } })
    hl.exec_cmd("hyprctl plugin unload " .. hyprbarsLib)
end

-- Terminal drop-down (rice-dropterm): mora no workspace especial "dropterm",
-- flutuante, centralizado no topo, 70% x 55% da tela.
hl.window_rule({
    name  = "dropterm",
    match = { class = "^dropterm$" },

    workspace = "special:dropterm",
    float     = true,
    size      = "monitor_w*0.7 monitor_h*0.55",
    move      = "monitor_w*0.15 50",
})

-- Gerenciador de Tarefas do rice (TaskManager.qml, janela de aplicativo do
-- Quickshell): flutuante e centralizado em qualquer modo. A classe é a do
-- próprio Quickshell, então a regra casa também pelo título.
hl.window_rule({
    name  = "taskmanager",
    match = { class = "^org\\.quickshell$", title = "^(Gerenciador de Tarefas|Task Manager)$" },

    float  = true,
    size   = "1280 760",
    center = true,
})

-- Picture-in-picture do navegador: flutua, fica por cima de tudo (pin) e
-- vai pro canto inferior direito, sem roubar o foco.
hl.window_rule({
    name  = "pip",
    match = { title = "^(Picture-in-Picture|Picture in picture|Imagem sobre imagem|Picture-in-picture)$" },

    float             = true,
    pin               = true,
    keep_aspect_ratio = true,
    no_initial_focus  = true,
    size              = "480 270",
    move              = "monitor_w-510 monitor_h-300",
})

-- Sem windowrule de opacidade pro kitty de propósito: opacity do Hyprland
-- se aplica na janela INTEIRA (texto incluso), deixando a fonte apagada. O
-- background_opacity do próprio kitty.conf já deixa só o fundo da célula
-- transparente e mantém o texto 100% opaco — o Hyprland ainda detecta a
-- transparência nativa do kitty e borra atrás normalmente.

-----------------------------------------------------------------------
---- ATALHOS CUSTOMIZADOS DO USUÁRIO (~/.config/hypr/user-binds.lua) --
-----------------------------------------------------------------------
local userBindsFile = home .. "/.config/hypr/user-binds.lua"
local uf = io.open(userBindsFile, "r")
if uf then
    uf:close()
    -- `dofile` roda num escopo novo: as locais daqui (home, mainMod) não chegam
    -- lá dentro. Quem escrevia um atalho usando `home` via o bind sumir sem
    -- explicação, porque o erro era engolido pelo pcall abaixo. Exportar as
    -- duas como globais deixa o arquivo pessoal se parecer com este aqui.
    _G.home = home
    _G.mainMod = mainMod
    local ok, err = pcall(dofile, userBindsFile)
    if not ok then
        print("Erro ao carregar user-binds.lua: " .. tostring(err))
        hl.exec_cmd("notify-send -a 'Hyprland' -i dialog-error 'Erro nos seus atalhos personalizados' "
            .. "'Veja ~/.config/hypr/user-binds.lua'")
    end
end

