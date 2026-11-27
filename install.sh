#!/usr/bin/env bash
# ==============================================================================
#  _   _  ___  _     _     _____        __ __        _____ ____  _____ ____  
# | | | |/ _ \| |   | |   / _ \ \      / / \ \      / /_ _|  _ \| ____|  _ \ 
# | |_| | | | | |   | |  | | | \ \ /\ / /   \ \ /\ / / | || |_) |  _| | | | |
# |  _  | |_| | |___| |__| |_| |\ V  V /     \ V  V /  | ||  _ <| |___| |_| |
# |_| |_|\___/|_____|_____\___/  \_/\_/       \_/\_/  |___|_| \_\_____|____/ 
# ==============================================================================
# HOLLOW-WIRED // Hyprland + Quickshell Universal Rice Installer
# ==============================================================================
set -euo pipefail

# ------------------------------------------------------------------------------
# PALETA DE CORES CYBERPUNK / HOLLOW-WIRED
# ------------------------------------------------------------------------------
CYAN='\033[38;2;34;211;238m'     # #22d3ee - Destaque principal
PINK='\033[38;2;244;114;182m'    # #f472b6 - Acento magenta
GREEN='\033[38;2;52;211;153m'    # #34d399 - Sucesso
RED='\033[38;2;248;113;113m'     # #f87171 - Alerta / Erro
AMBER='\033[38;2;251;191;36m'    # #fbbf24 - Atenção
YELLOW="$AMBER"
PURPLE='\033[38;2;192;132;252m'  # #c084fc - Wired / Lain
GRAY='\033[38;2;100;116;139m'    # #64748b - Texto secundário
WHITE='\033[1;37m'
BOLD='\033[1m'
DIM='\033[2m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd || echo "")"
BACKUP_DIR="$HOME/.config/rice-backup-$(date +%Y%m%d_%H%M%S)"

# Suporte à execução via curl / pipe (ex: curl -sS https://... | bash)
# Se o script estiver sendo executado via stdin ou fora da pasta clonada, clona automaticamente.
#
# O repositório vai para ~/.local/share/hollow-wired (o lugar padrão de dados de
# programa no Linux), e não para uma pasta de projetos na home: quem instala
# pelo curl não é desenvolvedor e não precisa ver nem mexer nesses arquivos. As
# configurações continuam em ~/.config. O `rice-update` puxa as novidades daqui.
if [ -z "$SCRIPT_DIR" ] || [ ! -d "$SCRIPT_DIR/dots" ]; then
    TARGET_REPO="${XDG_DATA_HOME:-$HOME/.local/share}/hollow-wired"
    OLD_REPO="$HOME/projetos/hollow-wired"
    echo -e "\033[38;2;34;211;238m[*] Execução remota detectada. Clonando repositório hollow-wired...\033[0m"
    if ! command -v git >/dev/null 2>&1; then
        echo -e "\033[38;2;248;113;113m[!] Git não encontrado. Instalando git...\033[0m"
        # Em ISOs antigas o banco local pode estar desatualizado (404 nos mirrors);
        # tenta direto primeiro e, se falhar, atualiza o sistema junto para evitar partial upgrade.
        sudo pacman -S --needed --noconfirm git 2>/dev/null || {
            sudo pacman -Sy --needed --noconfirm archlinux-keyring 2>/dev/null || true
            grep -qi "cachyos" /etc/os-release 2>/dev/null && sudo pacman -Sy --needed --noconfirm cachyos-keyring 2>/dev/null || true
            sudo pacman -Syu --needed --noconfirm git
        }
    fi
    mkdir -p "$(dirname "$TARGET_REPO")"
    # Instalações antigas clonavam em ~/projetos/hollow-wired. Se aquele clone
    # estiver limpo (sem mudanças locais nem commits próprios), é movido para o
    # lugar novo; se tiver algo do usuário, fica onde está e um clone novo é
    # feito, para não perder nada.
    if [ ! -d "$TARGET_REPO/.git" ] && [ -d "$OLD_REPO/.git" ] \
        && [ -z "$(git -C "$OLD_REPO" status --porcelain 2>/dev/null)" ] \
        && [ "$(git -C "$OLD_REPO" rev-list --count origin/main..HEAD 2>/dev/null || echo 1)" = "0" ]; then
        echo -e "\033[38;2;52;211;153m[*] Movendo o repositório de $OLD_REPO para $TARGET_REPO...\033[0m"
        mv "$OLD_REPO" "$TARGET_REPO"
        rmdir "$HOME/projetos" 2>/dev/null || true
    fi
    if [ -d "$TARGET_REPO/.git" ]; then
        echo -e "\033[38;2;52;211;153m[*] Repositório existente em $TARGET_REPO. Atualizando...\033[0m"
        git -C "$TARGET_REPO" pull --ff-only origin main || true
    else
        git clone https://github.com/LinCastr/hollow-wired.git "$TARGET_REPO"
    fi
    # Reexecuta com terminal interativo (/dev/tty) para suportar animações e prompts
    exec bash "$TARGET_REPO/install.sh" "$@" </dev/tty
fi

# ------------------------------------------------------------------------------
# FUNÇÕES DE INTERFACE DO TERMINAL
# ------------------------------------------------------------------------------
box_msg() {
    local color="$1"
    local title="$2"
    local line="──────────────────────────────────────────────────────────────"
    echo -e "${color}╭─${line}─╮${NC}"
    echo -e "${color}│${NC}  ${BOLD}${title}${NC}"
    echo -e "${color}╰─${line}─╯${NC}"
}

step_banner() {
    local step="$1"
    local title="$2"
    local desc="$3"
    echo -e "\n${CYAN}┌── ${BOLD}[$step] ${WHITE}${title}${NC}"
    echo -e "${CYAN}│   ${GRAY}$desc${NC}"
    echo -e "${CYAN}└───┄┄${NC}"
}

info_msg()    { echo -e "  ${CYAN}◈${NC} ${BOLD}[INFO]${NC} $1"; }
ok_msg()      { echo -e "  ${GREEN}✓${NC} ${BOLD}[OK]${NC}   $1"; }
warn_msg()    { echo -e "  ${AMBER}▲${NC} ${BOLD}[WARN]${NC} $1"; }
gear_msg()    { echo -e "  ${PURPLE}⬢${NC} ${BOLD}[GEAR]${NC} $1"; }
lain_msg()    { echo -e "  ${PINK}♥${NC} ${BOLD}[LAIN]${NC} $1"; }

# Exibição de GIFs animados da Lain com fallback gracioso
show_lain_gif() {
    local gif_file="$1"
    local duration="${2:-2.5}"
    local title="${3:-LAIN.SYS // WIRED PROTOCOL}"
    local subtitle="${4:-Conectando à rede...}"
    local size="${5:-36x18}"

    echo -e "\n${PURPLE}╭──────────────────────────────────────────────────────────────╮${NC}"
    echo -e "${PURPLE}│${NC}  ${PINK}♥${NC} ${BOLD}${WHITE}$title${NC}"
    echo -e "${PURPLE}│${NC}  ${GRAY}$subtitle${NC}"
    echo -e "${PURPLE}╰──────────────────────────────────────────────────────────────╯${NC}"

    if [ -f "$gif_file" ] && command -v chafa >/dev/null 2>&1; then
        # Terminal interativo ou /dev/tty disponível: anima o GIF com máxima performance
        if [ -w /dev/tty ] || [ -t 1 ]; then
            chafa --probe=off --duration "$duration" --speed 1.2 --size "$size" --symbols vhalf+quad --color-space rgb "$gif_file" 2>/dev/null || \
            chafa --probe=off --size "$size" "$gif_file" 2>/dev/null || true
        else
            # Saída não-interativa / log: renderiza frame estático
            chafa --probe=off --animate=off --size "$size" "$gif_file" 2>/dev/null || true
        fi
    else
        # Fallback ASCII estético caso gif ou chafa não estejam disponíveis
        echo -e "${PURPLE}"
        cat << "EOF"
         .-.
       .-| |-.     [ CLOSE THE WORLD ]
       | | | |     [   OPEN THE NEXT ]
       | | | |     [   LAIN IS HERE  ]
       '-'-'-'
EOF
        echo -e "${NC}"
        sleep 1
    fi
    echo ""
}

# ------------------------------------------------------------------------------
# APRESENTAÇÃO & FASE 1: LAIN GIF 1 (lain4.gif)
# ------------------------------------------------------------------------------
clear 2>/dev/null || true

LAIN_GIF_1="$SCRIPT_DIR/dots/fastfetch/logos/lain4.gif"
LAIN_GIF_2="$SCRIPT_DIR/dots/fastfetch/logos/lain5.gif"

# Se não estiverem em dots/fastfetch/logos, busca no sistema
_pics_dir="$(xdg-user-dir PICTURES 2>/dev/null || echo "$HOME/Imagens")"
[ ! -f "$LAIN_GIF_1" ] && [ -f "$_pics_dir/FastFetch/lain4.gif" ] && LAIN_GIF_1="$_pics_dir/FastFetch/lain4.gif"
[ ! -f "$LAIN_GIF_2" ] && [ -f "$_pics_dir/FastFetch/lain5.gif" ] && LAIN_GIF_2="$_pics_dir/FastFetch/lain5.gif"

echo -e "${CYAN}${BOLD}"
cat << "BANNER"
  ╦ ╦╔═╗╦  ╦  ╔═╗╦ ╦   ╦ ╦╦╦═╗╔═╗╔╦╗
  ╠═╣║ ║║  ║  ║ ║║║║───║║║║╠╦╝║╣  ║║
  ╩ ╩╚═╝╩═╝╩═╝╚═╝╚╩╝   ╚╩╝╩╩╚═╚═╝═╩╝
BANNER
echo -e "${NC}"
echo -e "${GRAY}  Cyberpunk Desktop Environment • Hyprland (Lua) + Quickshell${NC}"
echo -e "${GRAY}  Versão 2.0 • Totalmente Automatizado & Customizável${NC}\n"

# Exibe o primeiro GIF da Lain (inicialização)
show_lain_gif "$LAIN_GIF_1" 2.5 "LAIN.SYS // PROTOCOLO WIRED INICIALIZADO" "Acessando a rede... Preparando o ambiente do rice."

# ------------------------------------------------------------------------------
# ETAPA 1: DETECÇÃO DE SISTEMA & HARDWARE
# ------------------------------------------------------------------------------
step_banner "01/04" "Sistema & Detecção de Ambiente" "Verificando distribuição Linux, arquitetura e periféricos"

if [ ! -f /etc/arch-release ]; then
    echo -e "${RED}[!] Este instalador é destinado ao CachyOS ou Arch Linux.${NC}"
    exit 1
fi

IS_CACHYOS=false
if grep -qi "cachyos" /etc/os-release 2>/dev/null; then
    IS_CACHYOS=true
    ok_msg "Distribuição: ${GREEN}CachyOS detectado!${NC} (Repositórios otimizados x86-64-v3/v4)"
else
    info_msg "Distribuição: ${CYAN}Arch Linux detectado${NC}"
fi

CPU_MODEL=$(LC_ALL=C lscpu | grep "Model name:" | sed 's/Model name:[ \t]*//' || echo "Processador Compatível")
info_msg "Processador: ${WHITE}$CPU_MODEL${NC}"

# Detecção informativa de GPU & Verificação de Séries Legadas da NVIDIA (900 / 1000)
# Não chama pacman aqui (antes do -Su): em ISOs antigas daria 404/partial upgrade.
# Se pciutils faltar numa instalação mínima, o lspci volta a rodar após o pacman -Su.
GPU_INFO=$(lspci 2>/dev/null | grep -Ei "vga|3d|display" | sed 's/.*: //g' | paste -sd '|' - | sed 's/|/ | /g' || true)
GPU_INFO="${GPU_INFO:-Gráficos Genéricos}"
info_msg "Placa(s) de Vídeo: ${WHITE}$GPU_INFO${NC}"

# Geração pelo chip que o lspci mostra ("NVIDIA Corporation GM206 [GeForce
# GTX 960]"): GM = Maxwell, GP = Pascal, GK = Kepler. Pelo número do modelo
# escapavam a GTX 745/750/750 Ti e as 830M–860M (Maxwell, mesmo driver da
# série 900) — o nome fica só de reserva, para lspci sem o código do chip.
IS_LEGACY_NVIDIA=false
IS_KEPLER_NVIDIA=false
LEGACY_NVIDIA_NAME=""
NV_CHIP=$(echo "$GPU_INFO" | grep -Eio "NVIDIA[^|]*\bG[KMP][0-9]{3}" | grep -Eio "G[KMP][0-9]{3}" | head -n1 | tr '[:lower:]' '[:upper:]' || true)
NV_MODEL=$(echo "$GPU_INFO" | grep -Eio "NVIDIA[^|]*" | grep -Eo "\[[^]]*\]" | head -n1 | tr -d '[]' || true)
case "$NV_CHIP" in
    GM*) IS_LEGACY_NVIDIA=true; LEGACY_NVIDIA_NAME="${NV_MODEL:-Maxwell} (Maxwell)" ;;
    GP*) IS_LEGACY_NVIDIA=true; LEGACY_NVIDIA_NAME="${NV_MODEL:-Pascal} (Pascal)" ;;
    GK*) IS_KEPLER_NVIDIA=true ;;
    *)
        if echo "$GPU_INFO" | grep -Eiq "(GeForce|GTX|GT)[^]]*\b9[0-9]{2}"; then
            IS_LEGACY_NVIDIA=true
            LEGACY_NVIDIA_NAME="Série 900 (Maxwell - ex: GTX 950/960/970/980)"
        elif echo "$GPU_INFO" | grep -Eiq "(GeForce|GTX|GT)[^]]*\b10[0-9]{2}"; then
            IS_LEGACY_NVIDIA=true
            LEGACY_NVIDIA_NAME="Série 1000 (Pascal - ex: GTX 1050/1060/1070/1080)"
        fi
        ;;
esac

if [ "$IS_LEGACY_NVIDIA" = true ]; then
    warn_msg "NVIDIA ${WHITE}$LEGACY_NVIDIA_NAME${AMBER} detectada!"
    info_msg "Drivers de GPU: ${CYAN}Opção de instalação do driver legado proprietário (580xx) será oferecida na Etapa 4.${NC}"
elif [ "$IS_KEPLER_NVIDIA" = true ]; then
    # Kepler (GTX 600/700, 870M/880M): o único driver proprietário (470xx) não
    # tem GBM, que o Hyprland exige para desenhar na NVIDIA. Fica o nouveau.
    warn_msg "NVIDIA ${WHITE}${NV_MODEL:-Kepler} (Kepler)${AMBER} detectada."
    info_msg "Drivers de GPU: ${CYAN}o driver aberto (nouveau) é o que funciona com o Hyprland nessa geração;${NC}"
    info_msg "o proprietário (470xx) não tem o suporte que o Hyprland exige. Em notebook com Intel, a tela roda na Intel."
else
    info_msg "Drivers de GPU: ${GREEN}Gerenciamento delegado ao CachyOS/Hardware Detection (chwd)${NC}"
fi

CHASSIS="Desktop"
if [ -d /sys/class/power_supply/BAT0 ] || [ -d /sys/class/power_supply/BAT1 ]; then
    CHASSIS="Notebook"
fi
info_msg "Chassi detectado: ${WHITE}$CHASSIS${NC}"

# ------------------------------------------------------------------------------
# ETAPA 2: INSTALAÇÃO DE DEPENDÊNCIAS DO RICE
# ------------------------------------------------------------------------------
step_banner "02/04" "Dependências Essenciais do Rice" "Instalando Hyprland, Quickshell, Wallust, áudio PipeWire e utilitários"

# Lista focada 100% no ricing e interface (SEM drivers proprietários de GPU e SEM pacotes de jogos)
# Lista em packages.txt (a mesma que o rice-update usa para instalar o que
# entrar de novo em quem já tem o rice).
# Módulos opcionais: pacotes marcados com "@modulo" no packages.txt. Os
# recusados ficam em ~/.config/hollow-wired/skip-modules (o rice-update
# também respeita, para não instalá-los numa atualização).
SKIP_FILE="$HOME/.config/hollow-wired/skip-modules"
mkdir -p "$(dirname "$SKIP_FILE")"
touch "$SKIP_FILE"
if [ -t 0 ]; then
    echo -e "  ${BOLD}Módulos opcionais${NC} ${GRAY}(Enter = sim)${NC}"
    ask_module() {
        local mod="$1" desc="$2" ans
        read -rp "  $desc [S/n]: " ans || ans=s
        if [[ "${ans:-s}" =~ ^[Nn]$ ]]; then
            grep -qx "$mod" "$SKIP_FILE" || echo "$mod" >> "$SKIP_FILE"
        else
            sed -i "/^${mod}\$/d" "$SKIP_FILE"
        fi
    }
    ask_module gravacao "Gravação de tela (gpu-screen-recorder, wf-recorder)"
    ask_module apps "Programas para quem vem do Windows (compactados, PDF, imagens, pendrives NTFS)"
fi

RICE_PACKAGES=()
while IFS= read -r raw || [ -n "$raw" ]; do
    line="${raw%%#*}"
    line="${line//[[:space:]]/}"
    [ -n "$line" ] || continue
    if [[ "$raw" =~ @([a-z]+) ]] && grep -qx "${BASH_REMATCH[1]}" "$SKIP_FILE" 2>/dev/null; then
        continue
    fi
    RICE_PACKAGES+=("$line")
done < "$SCRIPT_DIR/packages.txt"

info_msg "Sincronizando chaveiros de segurança e banco do pacman..."
sudo pacman -Sy --needed --noconfirm archlinux-keyring 2>/dev/null || true
if [ "$IS_CACHYOS" = true ]; then
    sudo pacman -Sy --needed --noconfirm cachyos-keyring 2>/dev/null || true
fi
# Atualiza o sistema inteiro antes de instalar. Instalar pacotes novos sobre
# um banco sincronizado sem atualizar o resto é a "atualização parcial" do
# Arch: num CachyOS instalado de uma ISO antiga, o Quickshell vinha compilado
# contra um Qt mais novo que o do sistema e simplesmente não abria (sessão
# sem barra nenhuma).
KERNEL_BEFORE="$(uname -r)"
info_msg "Atualizando o sistema antes de instalar o rice (pode demorar na primeira vez)..."
if ! sudo pacman -Su --noconfirm; then
    warn_msg "A atualização do sistema falhou. Rode ${WHITE}sudo pacman -Syu${NC} num terminal, resolva o que ele pedir e rode o instalador de novo."
    exit 1
fi

# Se pciutils não existia na Etapa 1 (instalação mínima), instala agora após -Su e refaz GPU_INFO.
if ! command -v lspci >/dev/null 2>&1; then
    sudo pacman -S --needed --noconfirm pciutils >/dev/null 2>&1 || true
    GPU_INFO=$(lspci 2>/dev/null | grep -Ei "vga|3d|display" | sed 's/.*: //g' | paste -sd '|' - | sed 's/|/ | /g' || true)
    GPU_INFO="${GPU_INFO:-Gráficos Genéricos}"
fi

# Detecção e instalação do AUR Helper — só depois do pacman -Su para evitar 404
# e partial upgrade (libalpm) em instalações vindas de ISOs antigas.
# yay é o principal; paru só é usado quando já está instalado e o yay não.
AUR_HELPER=""
if command -v yay >/dev/null 2>&1; then
    AUR_HELPER="yay"
elif command -v paru >/dev/null 2>&1; then
    AUR_HELPER="paru"
else
    warn_msg "Nenhum AUR helper encontrado (yay/paru). Instalando yay..."
    sudo pacman -S --needed --noconfirm base-devel git
    if pacman -Si yay >/dev/null 2>&1; then
        # CachyOS (e outros) trazem o yay no repositório: sem compilar nada.
        sudo pacman -S --needed --noconfirm yay
    else
        # Sobra de uma tentativa anterior faria o clone falhar e, com set -e, abortaria tudo.
        rm -rf /tmp/yay-bin
        git clone https://aur.archlinux.org/yay-bin.git /tmp/yay-bin
        (cd /tmp/yay-bin && makepkg -si --noconfirm)
    fi
    AUR_HELPER="yay"
fi
ok_msg "AUR Helper ativo: ${GREEN}$AUR_HELPER${NC}"

# Primeiro wallpaper do rice: um dos que vêm com o CachyOS (rice-wallpaper-set).
if [ "$IS_CACHYOS" = true ]; then
    RICE_PACKAGES+=(cachyos-wallpapers)
fi

# Drivers Vulkan e de decodificação de vídeo da placa que desenha a tela.
# (NVIDIA fica com o chwd/driver do sistema; a série legada tem etapa própria.)
if echo "$GPU_INFO" | grep -qi "intel"; then
    RICE_PACKAGES+=(vulkan-intel intel-media-driver)
fi
if echo "$GPU_INFO" | grep -Eqi "amd|ati|radeon"; then
    RICE_PACKAGES+=(vulkan-radeon)
fi
# Notebook híbrido com NVIDIA: prime-run manda jogos para a placa dedicada.
if echo "$GPU_INFO" | grep -qi "nvidia" && [ "$(echo "$GPU_INFO" | grep -o '|' | wc -l)" -ge 1 ]; then
    RICE_PACKAGES+=(nvidia-prime)
fi

info_msg "Verificando dependências já presentes no sistema..."
MISSING_PKGS=()
for pkg in "${RICE_PACKAGES[@]}"; do
    if [ "$pkg" = "wallust-git" ] && (pacman -T wallust >/dev/null 2>&1 || pacman -T wallust-git >/dev/null 2>&1 || command -v wallust >/dev/null 2>&1); then
        continue
    fi
    if ! pacman -T "$pkg" >/dev/null 2>&1; then
        MISSING_PKGS+=("$pkg")
    fi
done

if [ ${#MISSING_PKGS[@]} -eq 0 ]; then
    ok_msg "Todas as dependências do rice já estão instaladas e satisfeitas!"
else
    info_msg "Identificados ${#MISSING_PKGS[@]} pacote(s) pendente(s) para instalação."
    
    # Separa pacotes de repositórios oficiais e pacotes exclusivos do AUR
    REPO_MISSING=()
    AUR_MISSING=()
    for pkg in "${MISSING_PKGS[@]}"; do
        if pacman -Si "$pkg" >/dev/null 2>&1; then
            REPO_MISSING+=("$pkg")
        else
            AUR_MISSING+=("$pkg")
        fi
    done

    if [ ${#REPO_MISSING[@]} -gt 0 ]; then
        gear_msg "Instalando pacotes dos repositórios oficiais (${#REPO_MISSING[@]}): ${REPO_MISSING[*]}..."
        # Um conflito (ex.: tuned-ppd x power-profiles-daemon) derrubava a
        # transação inteira e nada era instalado. Plano B: um por vez.
        if ! sudo pacman -S --needed --noconfirm "${REPO_MISSING[@]}"; then
            warn_pkgs=()
            for pkg in "${REPO_MISSING[@]}"; do
                sudo pacman -S --needed --noconfirm "$pkg" >/dev/null 2>&1 || warn_pkgs+=("$pkg")
            done
            [ ${#warn_pkgs[@]} -gt 0 ] && echo -e "  ${GRAY}Não instalados (conflito ou indisponíveis): ${warn_pkgs[*]}${NC}"
        fi
    fi

    if [ ${#AUR_MISSING[@]} -gt 0 ]; then
        gear_msg "Instalando pacotes do AUR (${#AUR_MISSING[@]}) via $AUR_HELPER: ${AUR_MISSING[*]}..."
        # Um pacote do AUR que não compila (acontece) abortava o instalador
        # inteiro pelo `set -e`, antes de copiar o rice: a pessoa ficava com
        # pacotes instalados e nenhuma configuração. Agora tenta todos juntos,
        # depois um por um, e segue avisando o que ficou de fora.
        aur_cmd=("$AUR_HELPER" -S --needed --noconfirm)
        [ "$AUR_HELPER" = "paru" ] && aur_cmd+=(--skipreview)
        if ! "${aur_cmd[@]}" "${AUR_MISSING[@]}"; then
            AUR_FAILED=()
            for pkg in "${AUR_MISSING[@]}"; do
                pacman -T "$pkg" >/dev/null 2>&1 && continue
                "${aur_cmd[@]}" "$pkg" || AUR_FAILED+=("$pkg")
            done
            [ ${#AUR_FAILED[@]} -gt 0 ] && warn_msg "Não consegui instalar do AUR: ${WHITE}${AUR_FAILED[*]}${NC} (o resto do rice segue normalmente)."
        fi
    fi
    ok_msg "Dependências do rice instaladas!"
fi

# ------------------------------------------------------------------------------
# ETAPA 3: A TROCA! LAIN GIF 2 (lain5.gif) & DEPLOY DOS DOTFILES
# ------------------------------------------------------------------------------
# Aqui ocorre a troca de GIF da Lain para a fase de sincronização e ricing!
show_lain_gif "$LAIN_GIF_2" 3.0 "LAIN.SYS // FASE 2: TRANSMITINDO O RICE PARA A WIRED" "Sincronizando Quickshell, Hyprland Lua, Wallust e utilitários..."

step_banner "03/04" "Sincronização de Dotfiles & Configurações" "Aplicando temas, barras, menus e scripts em ~/.config e ~/.local/bin"

# 1. Backup de segurança de configurações existentes
mkdir -p "$BACKUP_DIR"
for dir in hypr quickshell kitty wallust xdg-desktop-portal fastfetch swappy gtk-3.0 gtk-4.0; do
    if [ -d "$HOME/.config/$dir" ]; then
        info_msg "Criando backup preventivo de ~/.config/$dir em $BACKUP_DIR/"
        cp -a "$HOME/.config/$dir" "$BACKUP_DIR/" 2>/dev/null || true
    fi
done
ok_msg "Backup salvo em: ${WHITE}$BACKUP_DIR${NC}"

# 2. Criação das pastas de destino
# Gera/atualiza ~/.config/user-dirs.dirs pro idioma/locale atual do usuário
# (essencial pra quem instala em inglês ou outro idioma diferente do pt-BR do
# autor: sem isso, "Vídeos"/"Imagens" ficariam hardcoded em português mesmo em
# sistemas onde a pasta real do usuário é "Videos"/"Pictures").
command -v xdg-user-dirs-update >/dev/null 2>&1 && xdg-user-dirs-update 2>/dev/null || true
PICTURES_DIR="$(xdg-user-dir PICTURES 2>/dev/null || echo "$HOME/Imagens")"
VIDEOS_DIR="$(xdg-user-dir VIDEOS 2>/dev/null || echo "$HOME/Vídeos")"

mkdir -p "$HOME/.config" \
         "$HOME/.local/bin" \
         "$HOME/.local/share/applications" \
         "$VIDEOS_DIR/Gravações" \
         "$PICTURES_DIR/Capturas de tela" \
         "$PICTURES_DIR/FastFetch"

# 3. Cópia dos dotfiles para o usuário (preservando preferências pessoais se já existirem)
gear_msg "Copiando configurações do Quickshell, Hyprland Lua, Kitty e Temas..."

# Estado do usuário (mesma lista do rice-update): numa reinstalação, a cópia
# dos dots passava por cima de layout, equalizador, tempos de ociosidade,
# atalhos do Discord etc. — só alguns arquivos eram guardados.
USER_STATE="quickshell/dock.json quickshell/desktop-widgets.json quickshell/shell-customization.json
quickshell/shell-layout.json quickshell/locale.json quickshell/eq.json quickshell/clipboard-prefs.json
quickshell/clipboard-favorites.json quickshell/todo.json hypr/user-prefs.json hypr/user-binds.lua
hypr/animations.lua hypr/color-overrides.json hypr/colors-base.json hypr/hypridle.conf hypr/idle.json
hypr/discord-binds.conf hypr/window-mode hypr/workspace-layout hypr/colors.conf hypr/hyprlock-colors.conf
kitty/kitty.conf"
STATE_TMP="$(mktemp -d)"
for f in $USER_STATE; do
    if [ -f "$HOME/.config/$f" ]; then
        mkdir -p "$STATE_TMP/$(dirname "$f")"
        cp -a "$HOME/.config/$f" "$STATE_TMP/$f"
    fi
done
saved_locale=""
[ -f "$STATE_TMP/quickshell/locale.json" ] && saved_locale=1
# Instalação nova (sem preferências anteriores): serve para escolher o perfil de
# desempenho abaixo, sem mexer em quem reinstala.
had_prefs=""
[ -f "$STATE_TMP/hypr/user-prefs.json" ] && had_prefs=1

cp -a "$SCRIPT_DIR/dots/hypr" "$HOME/.config/"
cp -a "$SCRIPT_DIR/dots/quickshell" "$HOME/.config/"
cp -a "$SCRIPT_DIR/dots/kitty" "$HOME/.config/"
[ -d "$SCRIPT_DIR/dots/wallust" ] && cp -a "$SCRIPT_DIR/dots/wallust" "$HOME/.config/"
[ -d "$SCRIPT_DIR/dots/xdg-desktop-portal" ] && cp -a "$SCRIPT_DIR/dots/xdg-desktop-portal" "$HOME/.config/"
[ -d "$SCRIPT_DIR/dots/fastfetch" ] && cp -a "$SCRIPT_DIR/dots/fastfetch" "$HOME/.config/"
[ -d "$SCRIPT_DIR/dots/swappy" ] && cp -a "$SCRIPT_DIR/dots/swappy" "$HOME/.config/"
# Sem este arquivo o mako caía no visual padrão (caixa branca, sem bordas
# arredondadas e sem as cores do wallust), destoando de todo o resto do rice.
[ -d "$SCRIPT_DIR/dots/mako" ] && cp -a "$SCRIPT_DIR/dots/mako" "$HOME/.config/"
[ -d "$SCRIPT_DIR/dots/gtk-3.0" ] && cp -a "$SCRIPT_DIR/dots/gtk-3.0" "$HOME/.config/"
[ -d "$SCRIPT_DIR/dots/gtk-4.0" ] && cp -a "$SCRIPT_DIR/dots/gtk-4.0" "$HOME/.config/"

# Devolve o estado do usuário (a paleta do wallust, colors.conf, também: ela
# pertence ao wallpaper dele; a do repositório só serve de ponto de partida).
( cd "$STATE_TMP" && find . -type f ) | while read -r f; do
    mkdir -p "$HOME/.config/$(dirname "${f#./}")"
    cp -a "$STATE_TMP/$f" "$HOME/.config/${f#./}"
done
rm -rf "$STATE_TMP"
# Instalação nova: idioma da interface pelo idioma do sistema. Antes vinha
# sempre o do repositório (inglês), mesmo num sistema em português.
if [ -z "$saved_locale" ]; then
    case "${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}" in
        pt*) echo '{"locale": "pt-BR"}' > "$HOME/.config/quickshell/locale.json" ;;
        *)   echo '{"locale": "en"}' > "$HOME/.config/quickshell/locale.json" ;;
    esac
fi

# 4. Cópia dos atalhos .desktop e binários
gear_msg "Instalando utilitários do rice em ~/.local/bin/..."
[ -d "$SCRIPT_DIR/dots/applications" ] && cp -a "$SCRIPT_DIR/dots/applications/"* "$HOME/.local/share/applications/" 2>/dev/null || true
# Serviços D-Bus ativados sob demanda (rice-jobs: progresso de cópias e
# extrações dos apps KDE, no lugar do servidor do Plasma).
if [ -d "$SCRIPT_DIR/dots/dbus-services" ]; then
    mkdir -p "$HOME/.local/share/dbus-1/services"
    cp -a "$SCRIPT_DIR/dots/dbus-services/"*.service "$HOME/.local/share/dbus-1/services/" 2>/dev/null || true
fi
# Menu de contexto do Dolphin "Adicionar aos aplicativos" (AppImage, executável, .exe).
if [ -d "$SCRIPT_DIR/dots/servicemenus" ]; then
    mkdir -p "$HOME/.local/share/kio/servicemenus"
    cp -a "$SCRIPT_DIR/dots/servicemenus/rice-add-app.desktop" "$HOME/.local/share/kio/servicemenus/" 2>/dev/null || true
    chmod +x "$HOME/.local/share/kio/servicemenus/rice-add-app.desktop" 2>/dev/null || true
fi
for src in "$SCRIPT_DIR/dots/bin/"*; do
    [ -f "$src" ] || continue
    install -m755 "$src" "$HOME/.local/bin/$(basename "$src")"
done
# Garante ~/.local/bin no PATH desta própria execução do instalador (os scripts
# chamados abaixo, como rice-wallpaper-set e rice-greeter, dependem disso).
case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) export PATH="$HOME/.local/bin:$PATH" ;;
esac

# Perfil inicial automático em instalações novas (quem reinstala mantém o que escolheu):
# - <= 2 threads (Celeron/Pentium antigos): perfil "mínimo"
# - <= 4 threads com CPU antiga (ex.: Intel Core 2ª–5ª gen, sem AVX2) ou Atom/Celeron: perfil "leve"
if [ -z "$had_prefs" ]; then
    CPU_THREADS="$(nproc 2>/dev/null || echo 4)"
    AUTO_PROFILE=""
    if [ "$CPU_THREADS" -le 2 ]; then
        AUTO_PROFILE="minimo"
    elif [ "$CPU_THREADS" -le 4 ] && { ! grep -q " avx2 " /proc/cpuinfo 2>/dev/null || echo "$CPU_MODEL" | grep -Eiq "i[357]-[2345][0-9]{3}|celeron|pentium|athlon|fx-"; }; then
        AUTO_PROFILE="leve"
    fi
    if [ -n "$AUTO_PROFILE" ]; then
        # `get` cria o user-prefs.json com os valores padrão; o perfil só sobrescreve os dele.
        PATH="$HOME/.local/bin:$PATH" rice-hypr-prefs get >/dev/null 2>&1 || true
        if PATH="$HOME/.local/bin:$PATH" rice-perf-profile set "$AUTO_PROFILE" >/dev/null 2>&1; then
            info_msg "Hardware detectado (${CPU_THREADS} threads): perfil de desempenho ${WHITE}${AUTO_PROFILE}${NC} ativado (muda em Configurações → Janelas & Efeitos)."
        fi
    fi
fi

# 5. Cópia dos Logos e GIFs da Lain para ~/Imagens/FastFetch
gear_msg "Copiando GIFs da Lain e logos para $PICTURES_DIR/FastFetch/..."
if [ -d "$SCRIPT_DIR/dots/fastfetch/logos" ]; then
    cp -a "$SCRIPT_DIR/dots/fastfetch/logos/"* "$PICTURES_DIR/FastFetch/" 2>/dev/null || true
fi

# 6. Atualização dinâmica do caminho no Fastfetch e Swappy config para o usuário atual
if [ -f "$HOME/.config/fastfetch/config.jsonc" ]; then
    # Cobre tanto o caminho do autor (~/Imagens/FastFetch) quanto qualquer outro
    # já gravado, apontando pra pasta de imagens real deste usuário.
    # Delimitador "#": com "|" o sed quebrava na alternância do padrão
    # (Imagens|Pictures|...) e, pelo `set -e`, a instalação inteira parava aqui.
    sed -i -E "s#/home/[^/\"]*/(Imagens|Pictures|Bilder|Images)/FastFetch#$PICTURES_DIR/FastFetch#g" "$HOME/.config/fastfetch/config.jsonc"
fi
if [ -f "$HOME/.config/swappy/config" ]; then
    sed -i "s|save_dir=.*|save_dir=$PICTURES_DIR/Capturas de tela|g" "$HOME/.config/swappy/config"
fi

# 7. Registra repositório para o atualizador automático (rice-update)
echo "$SCRIPT_DIR" > "$HOME/.config/hollow-wired-repo"
echo "$SCRIPT_DIR" > "$HOME/.config/hyprland-setup-repo"

# 8. Garantir ~/.local/bin no PATH persistente dos shells do usuário
if [ -f "$HOME/.bashrc" ] && ! grep -q '\.local/bin' "$HOME/.bashrc" 2>/dev/null; then
    echo 'export PATH="$HOME/.local/bin:$PATH"' >> "$HOME/.bashrc"
    info_msg "Adicionado ~/.local/bin ao PATH em ~/.bashrc"
fi
if [ -f "$HOME/.zshrc" ] && ! grep -q '\.local/bin' "$HOME/.zshrc" 2>/dev/null; then
    echo 'export PATH="$HOME/.local/bin:$PATH"' >> "$HOME/.zshrc"
    info_msg "Adicionado ~/.local/bin ao PATH em ~/.zshrc"
fi
if command -v fish >/dev/null 2>&1 && [ -f "$HOME/.config/fish/config.fish" ] \
    && ! grep -q '\.local/bin' "$HOME/.config/fish/config.fish" 2>/dev/null \
    && ! grep -q '\.local/bin' /usr/share/cachyos-fish-config/cachyos-config.fish 2>/dev/null; then
    echo 'fish_add_path ~/.local/bin' >> "$HOME/.config/fish/config.fish"
    info_msg "Adicionado ~/.local/bin ao PATH em ~/.config/fish/config.fish"
fi

# 9. Configuração de Temas de Ícones e Aparência GTK
if command -v gsettings >/dev/null 2>&1; then
    gsettings set org.gnome.desktop.interface icon-theme "Papirus-Dark" 2>/dev/null || true
    gsettings set org.gnome.desktop.interface gtk-theme "cachyos-nord" 2>/dev/null || true
    gsettings set org.gnome.desktop.interface color-scheme "prefer-dark" 2>/dev/null || true
fi
sudo ln -sf /usr/share/icons/*.png /usr/share/pixmaps/ 2>/dev/null || true

# 10. Avatar Inicial se não existir
if [ ! -f "$HOME/.face.webp" ] && [ ! -f "$HOME/.face" ]; then
    touch "$HOME/.face"
fi

# Só aplica portais do Hyprland ao vivo se já estivermos dentro do Hyprland;
# rodar isso dentro do KDE Plasma sobrescrevia XDG_CURRENT_DESKTOP da sessão ativa.
if [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
    "$HOME/.local/bin/rice-portals" 2>/dev/null || true
fi
ok_msg "Dotfiles, scripts e assets aplicados com perfeição!"

# ------------------------------------------------------------------------------
# ETAPA 4: SERVIÇOS, ZRAM & OPÇÕES DO SISTEMA
# ------------------------------------------------------------------------------
step_banner "04/04" "Serviços, zRAM & Opções Adicionais" "Configurações de memória ultrarrápida e recursos opcionais"

# Configuração inteligente de zRAM (ZSTD), escalada pela RAM física instalada.
# Nunca configura mais zRAM do que a RAM total da máquina: como o zram guarda
# dados comprimidos dentro da própria RAM, um valor fixo alto (ex: 16GB) numa
# máquina com pouca RAM (notebooks de 4-8GB de amigos, por exemplo) compete
# pela mesma memória que deveria estar aliviando e pode causar pressão/OOM.
# Teto de 16GB em máquinas com RAM suficiente (comportamento anterior preservado).
TOTAL_RAM_MB=$(($(grep MemTotal /proc/meminfo | awk '{print $2}') / 1024))
if [ "$TOTAL_RAM_MB" -lt 16384 ]; then
    TARGET_ZRAM_MB=$TOTAL_RAM_MB
else
    TARGET_ZRAM_MB=16384
fi
TARGET_ZRAM_BYTES=$((TARGET_ZRAM_MB * 1024 * 1024))

CURRENT_ZRAM_BYTES=$(zramctl -b -n -o DISKSIZE /dev/zram0 2>/dev/null | head -n1 || echo 0)
[ -z "$CURRENT_ZRAM_BYTES" ] && CURRENT_ZRAM_BYTES=0

if [ "$CURRENT_ZRAM_BYTES" -ge "$TARGET_ZRAM_BYTES" ] 2>/dev/null; then
    ok_msg "zRAM já configurado com ${TARGET_ZRAM_MB}MB ou mais ($((CURRENT_ZRAM_BYTES / 1024 / 1024))MB). Nenhuma alteração necessária."
else
    if [ "$CURRENT_ZRAM_BYTES" -gt 0 ] 2>/dev/null; then
        warn_msg "zRAM atual detectado abaixo do ideal ($((CURRENT_ZRAM_BYTES / 1024 / 1024))MB). Redefinindo para ${TARGET_ZRAM_MB}MB ZSTD..."
    else
        gear_msg "zRAM não detectado ou inativo. Configurando ${TARGET_ZRAM_MB}MB de zRAM com compressão ZSTD (RAM detectada: ${TOTAL_RAM_MB}MB)..."
    fi

    sudo bash -c "cat << ZRAM_EOF > /etc/systemd/zram-generator.conf
[zram0]
zram-size = ${TARGET_ZRAM_MB}
compression-algorithm = zstd
swap-priority = 100
fs-type = swap
ZRAM_EOF"

    sudo systemctl daemon-reload
    sudo swapoff /dev/zram0 2>/dev/null || true
    sudo systemctl restart /dev/zram0 2>/dev/null || sudo systemctl restart systemd-zram-setup@zram0.service 2>/dev/null || true
    ok_msg "zRAM configurado para ${TARGET_ZRAM_MB}MB (ZSTD) com sucesso!"
fi

# Flathub sempre: a loja de apps (Shelly) e o Waywallen instalam por ele, e
# antes ele só era configurado se a pessoa aceitasse o Waywallen.
# Instalação do sistema (a mesma que o `flatpak install flathub ...` usa por padrão).
sudo flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo 2>/dev/null || true

# Navegador: numa instalação mínima não há nenhum, e o rice abre links,
# o clima e a loja pelo navegador padrão.
# O Zen é checado pela instalação real: o rice põe um atalho `zen-browser`
# em ~/.local/bin (para rodar na placa dedicada) que existe mesmo sem o Zen.
zen_installed() {
    local c
    for c in /opt/zen-browser-bin/zen-bin /opt/zen-browser/zen-bin /usr/lib/zen-browser/zen-bin /usr/bin/zen-browser /usr/bin/zen; do
        [ -x "$c" ] && return 0
    done
    flatpak info app.zen_browser.zen >/dev/null 2>&1
}
HAS_BROWSER=false
zen_installed && HAS_BROWSER=true
for b in cachy-browser firefox chromium google-chrome-stable brave vivaldi-stable librewolf microsoft-edge-stable; do
    command -v "$b" >/dev/null 2>&1 && HAS_BROWSER=true && break
done
if [ "$HAS_BROWSER" = false ]; then
    echo -e "\n${CYAN}◈ [RECOMENDADO] Nenhum navegador encontrado.${NC}"
    echo -e "  ${WHITE}1${NC}) Firefox   ${WHITE}2${NC}) Zen Browser   ${WHITE}3${NC}) Chromium   ${WHITE}4${NC}) Brave   ${WHITE}0${NC}) Nenhum"
    read -rp "  Qual instalar? [1]: " BROWSER_CHOICE || true
    case "${BROWSER_CHOICE:-1}" in
        1) sudo pacman -S --needed --noconfirm firefox firefox-i18n-pt-br || true ;;
        2) [ -n "${AUR_HELPER:-}" ] && $AUR_HELPER -S --needed --noconfirm zen-browser-bin || true ;;
        3) sudo pacman -S --needed --noconfirm chromium || true ;;
        4) [ -n "${AUR_HELPER:-}" ] && $AUR_HELPER -S --needed --noconfirm brave-bin || true ;;
    esac
fi

# A dock vem com o Zen fixado. Sem ele, fixa o navegador padrão que existir
# (senão a dock ficava sem navegador nenhum).
if ! zen_installed && [ -f "$HOME/.config/quickshell/dock.json" ] && command -v jq >/dev/null 2>&1; then
    BROWSER_ID=$(xdg-settings get default-web-browser 2>/dev/null | sed 's/\.desktop$//' || true)
    if [ -z "$BROWSER_ID" ]; then
        for b in cachy-browser firefox chromium brave-browser google-chrome vivaldi-stable librewolf; do
            [ -f "/usr/share/applications/$b.desktop" ] && BROWSER_ID=$b && break
        done
    fi
    if [ -n "$BROWSER_ID" ]; then
        tmp_dock=$(jq --arg b "$BROWSER_ID" '.pins = [.pins[] | if . == "zen" then $b else . end]' "$HOME/.config/quickshell/dock.json" 2>/dev/null || true)
        [ -n "$tmp_dock" ] && printf '%s\n' "$tmp_dock" > "$HOME/.config/quickshell/dock.json"
    fi
fi

# Opcional: Wallpaper Engine (Waywallen via Flatpak)
echo -e "\n${CYAN}◈ [OPCIONAL] Deseja instalar o suporte a Wallpaper Engine (Waywallen via Flatpak)?${NC}"
echo -e "  ${GRAY}Wallpapers animados: os do Wallpaper Engine (comprado na Steam) e vídeos de uma pasta sua.${NC}"
echo -e "  ${GRAY}Sem ele o rice usa imagens comuns; o primeiro wallpaper é um dos que vêm com o CachyOS.${NC}"
read -rp "  Instalar Waywallen? [S/n]: " INSTALL_WAYWALLEN || true
INSTALL_WAYWALLEN=${INSTALL_WAYWALLEN:-S}
if [[ "$INSTALL_WAYWALLEN" =~ ^[Ss]$ ]]; then
    gear_msg "Instalando Waywallen..."
    flatpak install -y flathub org.waywallen.waywallen 2>/dev/null || true
    ok_msg "Waywallen instalado! Atalho Super + S configurado."
fi

# Opcional: loja de programas (Shelly)
# O rice abre a "loja" pelo painel e pela sidebar; sem nenhuma, esses botões só
# conseguem oferecer a instalação na hora. O Shelly instala e atualiza pacotes
# do repositório, AUR, Flatpak e AppImage num lugar só, e no CachyOS vem do
# repositório oficial (recompilado junto com o pacman — o Pamac, do AUR,
# quebra a cada atualização da libalpm).
if command -v shelly-ui >/dev/null 2>&1 || command -v shelly >/dev/null 2>&1; then
    ok_msg "Shelly (loja de programas) já está instalado."
else
    echo -e "\n${CYAN}◈ [RECOMENDADO] O Shelly não está instalado.${NC}"
    echo -e "  ${GRAY}É a loja de programas do rice: instala e atualiza pacotes do repositório, AUR, Flatpak e AppImage.${NC}"
    if pacman -Q pamac-aur >/dev/null 2>&1 || pacman -Q pamac-gtk >/dev/null 2>&1; then
        echo -e "  ${GRAY}O Pamac que você tem continua funcionando; o Shelly passa a ser o preferido.${NC}"
    fi
    read -rp "  Instalar o Shelly agora? [S/n]: " INSTALL_SHELLY || true
    INSTALL_SHELLY=${INSTALL_SHELLY:-s}
    if [[ "$INSTALL_SHELLY" =~ ^[Ss]$ ]]; then
        gear_msg "Instalando Shelly..."
        if pacman -Si shelly >/dev/null 2>&1; then
            sudo pacman -S --needed --noconfirm shelly || true
        elif [ -n "${AUR_HELPER:-}" ]; then
            $AUR_HELPER -S --needed --noconfirm shelly || true
        fi
        if command -v shelly-ui >/dev/null 2>&1 || command -v shelly >/dev/null 2>&1; then
            ok_msg "Shelly instalado!"
        else
            echo -e "  ${GRAY}Não consegui instalar o Shelly agora — dá para instalar depois pelo painel (Super + I).${NC}"
        fi
    fi
fi

# Garante um wallpaper estático + paleta wallust ANTES de configurar SDDM/Limine/Greeter
# (assim a tela de login já nasce com fundo e cores corretos). O próprio --ensure
# pula sozinho se o Waywallen já tiver um wallpaper configurado, e não sobe o
# daemon hyprpaper quando o instalador roda fora do Hyprland (ex.: no KDE Plasma).
gear_msg "Preparando papel de parede inicial e paleta de cores..."
"$HOME/.local/bin/rice-wallpaper-set" --ensure >/dev/null 2>&1 || true
ok_msg "Papel de parede inicial e paleta prontos (troque quando quiser com Super + S)."

# Opcional: Tela de Login SDDM & Bootloader Limine
echo -e "\n${CYAN}◈ [OPCIONAL] Deseja configurar o SDDM (SilentSDDM) e o Bootloader Limine com tema do rice?${NC}"
read -rp "  Configurar Login e Boot agora? [s/N]: " APPLY_BOOT || true
APPLY_BOOT=${APPLY_BOOT:-n}
if [[ "$APPLY_BOOT" =~ ^[Ss]$ ]]; then
    gear_msg "Executando rice-apply-boot-login..."
    if sudo "$HOME/.local/bin/rice-apply-boot-login"; then
        ok_msg "SDDM e bootloader configurados com sucesso!"
    else
        warn_msg "Houve um aviso ao configurar SDDM/Limine (verifique a saída acima; o resto do rice segue normalmente)."
    fi
fi

# Opcional: tela de login do rice (greetd) no lugar do SDDM
echo -e "\n${CYAN}◈ [OPCIONAL] Usar a tela de login do rice no lugar do SDDM?${NC}"
echo -e "  ${GRAY}A mesma cara da tela de bloqueio (relógio, clima, foto, wallpaper) com a${NC}"
echo -e "  ${GRAY}lista de sessões para escolher. Um assistente explica cada passo e só troca${NC}"
echo -e "  ${GRAY}no boot se você confirmar. Também dá para fazer depois pelo painel (Super + I).${NC}"
read -rp "  Configurar a tela de login do rice agora? [s/N]: " APPLY_GREETER || true
APPLY_GREETER=${APPLY_GREETER:-n}
if [[ "$APPLY_GREETER" =~ ^[Ss]$ ]]; then
    gear_msg "Abrindo o assistente da tela de login..."
    "$SCRIPT_DIR/dots/bin/rice-greeter" setup || \
        echo -e "  ${GRAY}O assistente não terminou — dá para rodar de novo com: rice-greeter setup${NC}"
fi

# Opcional: Driver Proprietário Legado NVIDIA para Séries 900 / 1000 (Maxwell / Pascal)
if [ "$IS_LEGACY_NVIDIA" = true ]; then
    echo -e "\n${CYAN}◈ [OPCIONAL] Placa NVIDIA ${WHITE}$LEGACY_NVIDIA_NAME${CYAN} detectada!${NC}"
    if pacman -Q nvidia-580xx-dkms >/dev/null 2>&1 || pacman -Q nvidia-550xx-dkms >/dev/null 2>&1 || pacman -Q nvidia-dkms >/dev/null 2>&1 || pacman -Q linux-cachyos-nvidia >/dev/null 2>&1; then
        ok_msg "Driver proprietário NVIDIA já está instalado no sistema."
    else
        echo -e "  ${GRAY}Os drivers abertos (nouveau) travam GPUs dessa série em clock mínimo de repouso (~135 MHz).${NC}"
        echo -e "  ${GRAY}Instalar o driver proprietário legado (nvidia-580xx-dkms) libera 100% de clock, FPS e aceleração por hardware.${NC}"
        read -rp "  Deseja instalar o driver legado nvidia-580xx agora? [s/N]: " INSTALL_LEGACY_NV || true
        INSTALL_LEGACY_NV=${INSTALL_LEGACY_NV:-n}
        if [[ "$INSTALL_LEGACY_NV" =~ ^[Ss]$ ]]; then
            gear_msg "Instalando driver proprietário nvidia-580xx..."
            NV_OK=false
            # Tenta via chwd se disponível, senão via pacman direto (repo cachyos), senão via AUR helper
            if command -v chwd >/dev/null 2>&1 && sudo chwd -i nvidia-dkms-580xx 2>/dev/null; then
                ok_msg "Perfil nvidia-dkms-580xx aplicado com sucesso via chwd!"
                NV_OK=true
            elif pacman -Si nvidia-580xx-dkms >/dev/null 2>&1; then
                if sudo pacman -S --needed --noconfirm nvidia-580xx-dkms nvidia-580xx-utils lib32-nvidia-580xx-utils \
                    || sudo pacman -S --needed --noconfirm nvidia-580xx-dkms nvidia-580xx-utils; then
                    NV_OK=true
                fi
            else
                if $AUR_HELPER -S --needed --noconfirm nvidia-580xx-dkms nvidia-580xx-utils lib32-nvidia-580xx-utils 2>/dev/null \
                    || $AUR_HELPER -S --needed --noconfirm nvidia-580xx-dkms nvidia-580xx-utils 2>/dev/null \
                    || $AUR_HELPER -S --needed --noconfirm nvidia-550xx-dkms nvidia-550xx-utils; then
                    NV_OK=true
                fi
            fi

            if [ "$NV_OK" = true ]; then
                gear_msg "Configurando nvidia-drm.modeset=1 e preservação de VRAM em /etc/modprobe.d/nvidia.conf..."
                sudo bash -c 'cat << "EOF" > /etc/modprobe.d/nvidia.conf
options nvidia-drm modeset=1 fbdev=1
options nvidia NVreg_PreserveVideoMemoryAllocations=1
EOF'
                sudo systemctl enable nvidia-suspend.service nvidia-hibernate.service nvidia-resume.service 2>/dev/null || true
                ok_msg "Driver legado nvidia-580xx e serviços de kernel configurados com sucesso!"
            else
                warn_msg "Não foi possível instalar o driver legado NVIDIA automaticamente (o resto do rice segue normalmente)."
            fi
        fi
    fi
fi

# ------------------------------------------------------------------------------
# SERVIÇOS DO SISTEMA
# ------------------------------------------------------------------------------
# Instalar não liga: numa instalação mínima o Wi-Fi e o Bluetooth ficavam
# desligados até alguém descobrir o systemctl.
for svc in NetworkManager bluetooth power-profiles-daemon; do
    if systemctl list-unit-files "$svc.service" 2>/dev/null | grep -q "^$svc.service" \
        && ! systemctl is-enabled --quiet "$svc.service" 2>/dev/null; then
        sudo systemctl enable --now "$svc.service" >/dev/null 2>&1 && ok_msg "Serviço $svc ativado."
    fi
done

# Dual boot com Windows: o Windows guarda a hora local no relógio do PC e o
# Linux guarda UTC, então a hora fica errada (umas 3 h no Brasil) a cada troca
# de sistema. Com o Windows detectado, o Linux passa a usar a hora local também.
has_windows() {
    command -v efibootmgr >/dev/null 2>&1 && efibootmgr 2>/dev/null | grep -qi "Windows Boot Manager" && return 0
    local d
    for d in /boot /efi /boot/efi; do
        [ -d "$d/EFI" ] && find "$d/EFI" -maxdepth 1 -iname microsoft 2>/dev/null | grep -q . && return 0
    done
    return 1
}
if has_windows && [ "$(timedatectl show -p LocalRTC --value 2>/dev/null)" = "no" ]; then
    echo -e "\n${CYAN}◈ [RECOMENDADO] Windows detectado neste computador (dual boot).${NC}"
    echo -e "  ${GRAY}Sem este ajuste, a hora do Windows fica errada toda vez que você volta do Linux.${NC}"
    read -rp "  Ajustar o relógio para os dois sistemas concordarem? [S/n]: " FIX_RTC || true
    if [[ "${FIX_RTC:-s}" =~ ^[Ss]$ ]]; then
        sudo timedatectl set-local-rtc 1 --adjust-system-clock 2>/dev/null \
            && ok_msg "Relógio ajustado para o dual boot com o Windows."
    fi
fi

if has_windows; then
    # Windows no menu do Limine. O CachyOS já o acha sozinho quando os dois
    # estão na mesma partição EFI (FIND_BOOTLOADERS=yes); se o Windows ficou
    # numa partição EFI separada, ele não aparece e só dava para entrar pelo
    # menu de boot da BIOS. O limine-scan (do próprio CachyOS) procura em
    # todas as partições e pergunta qual adicionar.
    # `|| true`: com set -e + pipefail, o find sem /efi abortaria o instalador.
    LIMINE_CONF="$(sudo find /boot /efi /boot/efi -maxdepth 4 -name limine.conf 2>/dev/null | head -n1 || true)"
    if [ -n "$LIMINE_CONF" ] && command -v limine-scan >/dev/null 2>&1 \
        && ! sudo grep -qiE "bootmgfw|windows" "$LIMINE_CONF" 2>/dev/null; then
        echo -e "\n${CYAN}◈ [RECOMENDADO] O Windows não está no menu de boot (Limine).${NC}"
        echo -e "  ${GRAY}O limine-scan procura o Windows nas outras partições e pergunta qual adicionar${NC}"
        echo -e "  ${GRAY}(escolha a entrada \"Windows Boot Manager\"). Não mexe no Windows em si.${NC}"
        read -rp "  Procurar e adicionar o Windows ao menu? [S/n]: " ADD_WIN || true
        if [[ "${ADD_WIN:-s}" =~ ^[Ss]$ ]]; then
            sudo limine-scan || echo -e "  ${GRAY}Dá para rodar de novo depois com: sudo limine-scan${NC}"
        fi
    fi

    # Inicialização Rápida do Windows: com ela ligada, o disco do Windows fica
    # "hibernado" e o Dolphin só mostra um erro genérico ao tentar abri-lo.
    if command -v ntfs-3g.probe >/dev/null 2>&1; then
        while read -r dev fstype; do
            [ "$fstype" = "ntfs" ] || continue
            probe_rc=0
            sudo ntfs-3g.probe --readwrite "$dev" >/dev/null 2>&1 || probe_rc=$?
            if [ "$probe_rc" -eq 14 ]; then
                echo -e "\n${AMBER}▲ A partição do Windows ($dev) está travada pela Inicialização Rápida.${NC}"
                echo -e "  ${GRAY}Para abrir seus arquivos do Windows pelo Linux: no Windows, Painel de Controle →${NC}"
                echo -e "  ${GRAY}Opções de Energia → \"Escolher a função dos botões de energia\" → desmarque${NC}"
                echo -e "  ${GRAY}\"Ligar inicialização rápida\" e desligue o Windows pelo menu (não reiniciar).${NC}"
                break
            fi
        done < <(lsblk -rno PATH,FSTYPE 2>/dev/null)
    fi
fi

# Economia de energia do Wi-Fi desligada por padrão: ligada, a placa "cochila"
# entre pacotes e a velocidade cai e oscila (medido: ~400 → ~460 Mbit/s ao
# desligar). Quem já escolheu (arquivo existe) não é tocado; muda no painel.
PS_CONF=/etc/NetworkManager/conf.d/99-hollow-wired-wifi-powersave.conf
if [ -d /etc/NetworkManager ] && [ ! -f "$PS_CONF" ]; then
    sudo mkdir -p /etc/NetworkManager/conf.d
    printf '[connection]\n# hollow-wired: economia de energia do Wi-Fi (2 = desligada, 3 = ligada)\nwifi.powersave = 2\n' \
        | sudo tee "$PS_CONF" >/dev/null && ok_msg "Economia de energia do Wi-Fi desligada (mais velocidade)."
fi

# ------------------------------------------------------------------------------
# FINALIZAÇÃO & STATUS
# ------------------------------------------------------------------------------
echo -e "\n${GREEN}╔══════════════════════════════════════════════════════════════╗"
echo "║          ✓ INSTALAÇÃO CONCLUÍDA COM SUCESSO!                 ║"
echo "║             Bem-vindo à Wired // Hollow-Wired                ║"
echo -e "╚══════════════════════════════════════════════════════════════╝${NC}\n"

echo -e "  ${WHITE}${BOLD}Resumo do Sistema Configurado:${NC}"
echo -e "  • ${CYAN}Compositor:${NC}     Hyprland 0.56+ (Configurado em ~/.config/hypr/hyprland.lua)"
echo -e "  • ${CYAN}Interface:${NC}      Quickshell (TopBar, Hub Central, Dock, OSD, Widgets)"
echo -e "  • ${CYAN}Utilitários:${NC}    ~/.local/bin (Doctor, Wallust, Gravação, Wallpaper, Presets)"
echo -e "  • ${CYAN}Discord Binds:${NC}  Gravação de tecla ativa (Mute/Deafen via Super + I)"
echo -e "  • ${CYAN}Lain Fastfetch:${NC} $PICTURES_DIR/FastFetch (Gifs e logos da Lain prontos)"
echo -e "  • ${YELLOW}Backup:${NC}         $BACKUP_DIR\n"

echo -e "  ${WHITE}${BOLD}Primeiros passos:${NC}"
echo -e "  • Ao entrar na sessão, uma tela de ${CYAN}boas-vindas${NC} mostra os atalhos essenciais."
echo -e "  • ${CYAN}Tecla Windows${NC} abre o menu de aplicativos · ${CYAN}Super + F1${NC} lista todos os atalhos."
echo -e "  • ${CYAN}Super + I${NC} abre o painel de configurações · ${CYAN}Rice Doctor${NC} conserta problemas comuns.\n"

echo -e "${PURPLE}  \"No matter where you go, everyone's always connected.\"${NC}"
if [ ! -d "/usr/lib/modules/${KERNEL_BEFORE:-$(uname -r)}" ]; then
    # A atualização trocou o kernel: sem reiniciar, módulos (Wi-Fi, vídeo,
    # pendrive) podem não carregar na sessão nova.
    echo -e "  O sistema foi atualizado com um kernel novo: ${BOLD}reinicie o computador${NC} e escolha a sessão ${BOLD}${CYAN}Hyprland${NC} na tela de login.\n"
else
    echo -e "  Faça logout da sua sessão atual e inicie a sessão ${BOLD}${CYAN}Hyprland${NC} pelo gerenciador de login!\n"
fi
