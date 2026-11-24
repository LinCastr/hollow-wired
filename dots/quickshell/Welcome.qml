import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "."

// Tela de boas-vindas do primeiro login.
//
// Pensada para quem está vindo do Windows e abre o computador pela primeira vez
// sem barra de tarefas, sem botão Iniciar e sem ícones na área de trabalho.
//
// Ela tem cara própria de propósito: fundo mais escuro que o resto do shell,
// marca desenhada e navegação lateral por assuntos, em vez de uma lista só que
// rolava sem fim. As cores continuam saindo do wallust, então ela acompanha o
// papel de parede como todo o resto.
//
// Aparece uma única vez (marca ~/.config/quickshell/.welcome-done) e pode ser
// reaberta com `qs ipc call welcome open` ou pelo Painel Rice.
PanelWindow {
    id: welcomeWindow

    // Paleta fixa da tela de boas-vindas (a do wallpaper "Ultraviolence"):
    // vermelho apagado sobre quase preto. Não segue o wallust de propósito — é
    // a identidade do guia, igual em qualquer máquina e com qualquer wallpaper.
    readonly property color uvPrimary: "#b55a65"
    readonly property color uvSecondary: "#9f4f59"
    readonly property color uvText: "#e6dbdc"
    readonly property color uvSub: "#c1a2a5"
    readonly property color uvOutline: "#6d373d"
    readonly property color uvTile: "#1a0f10"
    readonly property color uvTileHigh: "#261416"
    readonly property color uvBg: "#070505"

    property bool open: false
    property bool checked: false
    property int page: 0

    // Micro-glitch temático do Wired na transição entre páginas
    // Desfoque (página Aparência): estado real, lido ao abrir.
    property bool blurOn: true
    Process {
        id: blurCheckProc
        command: ["rice-blur-toggle", "status"]
        stdout: StdioCollector { onStreamFinished: welcomeWindow.blurOn = text.trim() === "1" }
    }
    Process {
        id: blurToggleProc
        command: ["rice-blur-toggle"]
        onExited: blurCheckProc.running = true
    }
    property bool glitchActive: false
    property real glitchOffset: 0
    property int glitchTick: 0

    Timer {
        id: pageGlitchTimer
        interval: 32
        repeat: true
        onTriggered: {
            welcomeWindow.glitchTick++;
            if (welcomeWindow.glitchTick === 1) {
                welcomeWindow.glitchOffset = -3.0;
            } else if (welcomeWindow.glitchTick === 2) {
                welcomeWindow.glitchOffset = 2.0;
            } else if (welcomeWindow.glitchTick === 3) {
                welcomeWindow.glitchOffset = -0.8;
            } else {
                welcomeWindow.glitchOffset = 0;
                welcomeWindow.glitchActive = false;
                pageGlitchTimer.stop();
            }
        }
    }

    onPageChanged: {
        if (welcomeWindow.open) {
            welcomeWindow.glitchTick = 0;
            welcomeWindow.glitchActive = true;
            pageGlitchTimer.restart();
        }
    }

    // Cada passo é um "e no Windows era assim" → "aqui é assim".
    property string wpPickerStyle: "classic"
    FileView {
        id: welcomePickerFile
        path: Quickshell.env("HOME") + "/.config/hollow-wired/wallpaper-picker.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { try { welcomeWindow.wpPickerStyle = (JSON.parse(text()) || {}).style === "skew" ? "skew" : "classic"; } catch (e) {} }
    }

    readonly property var steps: [
        {
            icon: Theme.icons.arch,
            keys: ["Super"],
            title: Theme.t("welcome.step_launcher_title", "A tecla Windows abre o menu de aplicativos"),
            desc: Theme.t("welcome.step_launcher_desc", "É o seu Menu Iniciar. Aperte e comece a digitar o nome do programa.")
        },
        {
            icon: Theme.icons.console,
            keys: ["Super", "Q"],
            title: Theme.t("welcome.step_terminal_title", "Terminal"),
            desc: Theme.t("welcome.step_terminal_desc", "Abre o terminal Kitty. Super + ' abre um terminal suspenso por cima de tudo.")
        },
        {
            icon: Theme.icons.disk,
            keys: ["Super", "E"],
            title: Theme.t("welcome.step_files_title", "Gerenciador de arquivos"),
            desc: Theme.t("welcome.step_files_desc", "O mesmo Super + E do Windows abre a pasta pessoal no Dolphin.")
        },
        {
            icon: Theme.icons.close,
            keys: ["Super", "C"],
            title: Theme.t("welcome.step_close_title", "Fechar a janela atual"),
            desc: Theme.t("welcome.step_close_desc", "Alt + F4 também funciona. As janelas se organizam sozinhas na tela, sem precisar arrastar.")
        },
        {
            icon: Theme.icons.workspaces,
            keys: ["Super", "1..9"],
            title: Theme.t("welcome.step_workspaces_title", "Áreas de trabalho"),
            desc: Theme.t("welcome.step_workspaces_desc", "Cada número é uma área separada. A roda do mouse com Super pressionado também troca.")
        },
        {
            icon: Theme.icons.history,
            keys: ["Super", "V"],
            title: Theme.t("welcome.step_clipboard_title", "Tudo que você copiou"),
            desc: Theme.t("welcome.step_clipboard_desc", "Histórico da área de transferência, com busca e favoritos (Super + Ctrl + V).")
        },
        {
            icon: Theme.icons.camera,
            keys: ["Print"],
            title: Theme.t("welcome.step_screenshot_title", "Captura de tela"),
            desc: Theme.t("welcome.step_screenshot_desc", "Selecione uma área com o mouse. Ela é salva e copiada. Esc cancela.")
        },
        {
            icon: Theme.icons.workspaces,
            keys: ["Super", "Tab"],
            title: Theme.t("welcome.step_overview_title", "Ver tudo que está aberto"),
            desc: Theme.t("welcome.step_overview_desc", "Mostra as áreas de trabalho num carrossel, com os apps de cada uma. Clique numa janela para ir até ela.")
        },
        {
            icon: Theme.icons.performance,
            keys: ["Super", "Esc"],
            title: Theme.t("welcome.step_taskmgr_title", "Gerenciador de tarefas"),
            desc: Theme.t("welcome.step_taskmgr_desc", "Algum programa travou? Abre o monitor do sistema para fechá-lo. Ctrl + Shift + Esc também funciona.")
        },
        {
            icon: Theme.icons.cursor,
            keys: [Theme.t("welcome.key_rightclick", "Botão direito")],
            title: Theme.t("welcome.step_rightclick_title", "Clique direito na área de trabalho"),
            desc: Theme.t("welcome.step_rightclick_desc", "Atalhos para configurações, tela, terminal, papel de parede e widgets.")
        },
        {
            icon: Theme.icons.power,
            keys: ["Ctrl", "Alt", "Del"],
            title: Theme.t("welcome.step_power_title", "Desligar, reiniciar, suspender"),
            desc: Theme.t("welcome.step_power_desc", "Abre a barra lateral de energia. Encostar o mouse na borda direita faz o mesmo.")
        }
    ]

    readonly property var pages: [
        { icon: Theme.icons.arch, name: Theme.t("welcome.nav_start", "Início") },
        { icon: Theme.icons.dashboard, name: Theme.t("welcome.nav_layout", "Interface") },
        { icon: Theme.icons.laptop, name: Theme.t("welcome.nav_windows", "Janelas") },
        { icon: Theme.icons.magnify, name: Theme.t("welcome.nav_keys", "Atalhos") },
        { icon: Theme.icons.lock, name: Theme.t("welcome.nav_login", "Tela de login") },
        { icon: Theme.icons.palette, name: Theme.t("welcome.nav_extras", "Aparência") }
    ]

    property string windowMode: "hyprland"
    Process {
        id: modeStatus
        command: ["rice-window-mode", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { welcomeWindow.windowMode = JSON.parse(text).mode || "hyprland"; } catch (e) {}
            }
        }
    }

    property bool tipsOn: true
    // Tela de login do rice (greetd): active | installed | off
    property string greeterState: "off"
    Process {
        id: greeterStatus
        command: ["rice-greeter", "state"]
        stdout: StdioCollector { onStreamFinished: welcomeWindow.greeterState = text.trim() || "off" }
    }
    Process {
        id: greeterSetup
        command: ["kitty", "--title", "Tela de login do rice", "bash", "-c",
                  "rice-greeter setup; echo; read -n 1 -s -r -p 'Pressione qualquer tecla para fechar...'"]
        onExited: greeterStatus.running = true
    }
    Process {
        id: tipsStatus
        command: ["rice-tips", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { welcomeWindow.tipsOn = JSON.parse(text).enabled !== false; } catch (e) {}
            }
        }
    }

    function markDone() {
        doneFile.setText("1\n");
    }

    FileView {
        id: doneFile
        path: Quickshell.env("HOME") + "/.config/quickshell/.welcome-done"
        onLoaded: welcomeWindow.checked = true
        onLoadFailed: {
            // Arquivo não existe = primeiro login desta instalação.
            welcomeWindow.checked = true;
            welcomeWindow.open = true;
        }
    }

    // Só mapeada aberta (e durante a animação de saída). Sempre mapeada, a
    // camada de tela inteira fechada gastava RAM no shell e composição no
    // Hyprland a cada frame.
    property bool _closing: false
    visible: open || _closing
    Connections {
        target: welcomeWindow
        function onOpenChanged() {
            if (!welcomeWindow.open) { welcomeWindow._closing = true; unmapTimer.restart(); }
        }
    }
    Timer { id: unmapTimer; interval: 300; onTriggered: welcomeWindow._closing = false }
    color: "transparent"
    focusable: true

    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore

    mask: Region {
        width: welcomeWindow.open ? welcomeWindow.width : 0
        height: welcomeWindow.open ? welcomeWindow.height : 0
    }

    WlrLayershell.namespace: "quickshell-welcome"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: welcomeWindow.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    // OnDemand (não Exclusive): com Exclusive a outra tela ficava sem clique
    // até fechar. Abre na tela com foco, escolhida no momento de abrir.
    property var targetScreen: null
    screen: targetScreen || Theme.primaryScreen
    readonly property bool _openForScreen: welcomeWindow.open
    on_OpenForScreenChanged: if (_openForScreen) targetScreen = Theme.focusedScreen()

    onOpenChanged: {
        if (open) blurCheckProc.running = true;
        if (open) {
            welcomeWindow.page = 0;
            tipsStatus.running = true;
            modeStatus.running = true;
            greeterStatus.running = true;
        }
        if (!open) welcomeWindow.markDone();
    }

    // ---------------------------------------------------------- componentes
    component NavItem: Rectangle {
        id: nav
        property int pageIndex: 0
        property string icon: ""
        property string label: ""
        readonly property bool active: welcomeWindow.page === nav.pageIndex

        Layout.fillWidth: true
        implicitHeight: 40
        radius: 12
        color: nav.active ? Theme.withAlpha(welcomeWindow.uvPrimary, 0.20)
             : (navArea.containsMouse ? Theme.withAlpha(welcomeWindow.uvOutline, 0.18) : "transparent")
        Behavior on color { ColorAnimation { duration: 130 } }

        // Marca da página atual, como um marcador de livro na borda.
        Rectangle {
            visible: nav.active
            anchors.left: parent.left
            anchors.leftMargin: 3
            anchors.verticalCenter: parent.verticalCenter
            width: 3
            height: 18
            radius: 1.5
            color: welcomeWindow.uvPrimary
        }

        Row {
            anchors.left: parent.left
            anchors.leftMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            spacing: 10

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: nav.icon
                font.family: Theme.iconFontFamily
                font.pixelSize: 15
                color: nav.active ? welcomeWindow.uvPrimary : welcomeWindow.uvSub
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: nav.label
                font.family: Theme.fontFamily
                font.pixelSize: 13
                font.weight: nav.active ? Font.DemiBold : Font.Normal
                color: nav.active ? welcomeWindow.uvText : welcomeWindow.uvSub
            }
        }

        MouseArea {
            id: navArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: welcomeWindow.page = nav.pageIndex
        }
    }

    component PageTitle: ColumnLayout {
        property string title: ""
        property string subtitle: ""
        Layout.fillWidth: true
        spacing: 4

        Text {
            text: parent.title
            font.family: Theme.fontFamily
            font.pixelSize: 21
            font.weight: Font.Bold
            color: welcomeWindow.uvText
        }
        Text {
            Layout.fillWidth: true
            visible: parent.subtitle !== ""
            text: parent.subtitle
            wrapMode: Text.WordWrap
            font.family: Theme.fontFamily
            font.pixelSize: 13
            color: welcomeWindow.uvSub
        }
    }

    // Janela em miniatura (página Janelas).
    component MiniWin: Rectangle {
        property bool focused: false
        radius: 3
        color: focused ? Theme.withAlpha(welcomeWindow.uvPrimary, 0.16) : Theme.withAlpha(welcomeWindow.uvOutline, 0.14)
        border.width: 1
        border.color: focused ? welcomeWindow.uvPrimary : Theme.withAlpha(welcomeWindow.uvOutline, 0.5)
        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: 1
            height: 7
            radius: 2
            color: parent.focused ? Theme.withAlpha(welcomeWindow.uvPrimary, 0.35) : Theme.withAlpha(welcomeWindow.uvOutline, 0.25)
        }
    }

    // Tecla desenhada (Super, F1, L...).
    component KeyCap: Rectangle {
        property string k: ""
        implicitWidth: Math.max(26, kcText.implicitWidth + 16)
        implicitHeight: 22
        radius: 6
        color: welcomeWindow.uvTileHigh
        border.width: 1
        border.color: Theme.withAlpha(welcomeWindow.uvOutline, 0.45)
        Text {
            id: kcText
            anchors.centerIn: parent
            text: parent.k
            font.family: Theme.fontFamily
            font.pixelSize: 11
            font.weight: Font.DemiBold
            color: welcomeWindow.uvPrimary
        }
    }

    component ChoiceCard: Rectangle {
        id: cc
        property string title: ""
        property string desc: ""
        property bool active: false
        property bool showPreview: false
        property string previewType: "layout" // "layout" ou "window"
        property string windowModeType: ""    // "windows" ou "hyprland"
        property bool pvBar: true
        property bool pvDock: true
        property bool pvDockFull: false
        property bool pvSide: false
        property bool pvVertical: false
        signal picked()

        Layout.fillWidth: true
        Layout.preferredHeight: Math.max(ccCol.implicitHeight + 26, cc.showPreview ? 96 : 0)
        radius: 14
        color: cc.active ? Theme.withAlpha(welcomeWindow.uvPrimary, 0.14) : (ccArea.containsMouse ? welcomeWindow.uvTileHigh : welcomeWindow.uvTile)
        border.width: cc.active ? 2 : 1
        border.color: cc.active ? welcomeWindow.uvPrimary : Theme.withAlpha(welcomeWindow.uvOutline, 0.25)
        Behavior on color { ColorAnimation { duration: 140 } }

        RowLayout {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 14

            // Miniatura de arranjo da interface (LayoutPreview)
            LayoutPreview {
                accent: welcomeWindow.uvPrimary
                accent2: welcomeWindow.uvSecondary
                surfaceColor: welcomeWindow.uvTileHigh
                visible: cc.showPreview && cc.previewType === "layout"
                Layout.preferredWidth: 118
                Layout.preferredHeight: 68
                bar: cc.pvBar
                dock: cc.pvDock
                dockFull: cc.pvDockFull
                side: cc.pvSide
                vertical: cc.pvVertical
            }

            // Miniatura dos modos de janela, no mesmo traço das miniaturas de
            // arranjo (LayoutPreview): só contorno e tom do tema, sem as bolinhas
            // coloridas de macOS. Janela ativa com o destaque; a outra apagada.
            Rectangle {
                visible: cc.showPreview && cc.previewType === "window"
                Layout.preferredWidth: 118
                Layout.preferredHeight: 68
                radius: 8
                color: welcomeWindow.uvTileHigh
                border.width: 1
                border.color: Theme.withAlpha(welcomeWindow.uvOutline, 0.45)
                clip: true

                // Hyprland: a tela dividida em duas, com o espaço entre elas.
                Item {
                    anchors.fill: parent
                    anchors.margins: 6
                    visible: cc.windowModeType === "hyprland"
                    MiniWin { x: 0; y: 0; width: parent.width / 2 - 2; height: parent.height; focused: true }
                    MiniWin { x: parent.width / 2 + 2; y: 0; width: parent.width / 2 - 2; height: parent.height }
                }
                // Windows: janelas soltas, uma por cima da outra.
                Item {
                    anchors.fill: parent
                    visible: cc.windowModeType === "windows"
                    MiniWin { x: 8; y: 7; width: 62; height: 38 }
                    MiniWin { x: 38; y: 20; width: 70; height: 40; focused: true }
                }
            }

            ColumnLayout {
                id: ccCol
                Layout.fillWidth: true
                spacing: 3

                Text {
                    Layout.fillWidth: true
                    text: cc.title
                    font.family: Theme.fontFamily
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                    color: welcomeWindow.uvText
                }
                Text {
                    Layout.fillWidth: true
                    visible: cc.desc !== ""
                    text: cc.desc
                    wrapMode: Text.WordWrap
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                    color: welcomeWindow.uvSub
                }
            }
        }

        MouseArea {
            id: ccArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: cc.picked()
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.72)
        opacity: welcomeWindow.open ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 220 } }

        MouseArea {
            anchors.fill: parent
            onClicked: welcomeWindow.open = false
        }
    }

    Rectangle {
        id: card
        anchors.centerIn: parent
        width: Math.min(1040, welcomeWindow.width - 80)
        height: Math.min(660, welcomeWindow.height - 80)
        radius: 24
        // Mais escuro que o resto do shell: é o que dá a ela um ar de
        // "primeira tela", separada do desktop que está por baixo.
        color: Theme.mix(welcomeWindow.uvBg, "#000000", 0.35)
        border.color: Theme.withAlpha(welcomeWindow.uvPrimary, 0.30)
        border.width: 1
        clip: true

        scale: welcomeWindow.open ? 1 : 0.94
        opacity: welcomeWindow.open ? 1 : 0
        visible: opacity > 0

        Behavior on scale { NumberAnimation { duration: 280; easing.type: Easing.OutBack; easing.overshoot: 0.6 } }
        Behavior on opacity { NumberAnimation { duration: 200 } }

        MouseArea { anchors.fill: parent }

        RowLayout {
            anchors.fill: parent
            spacing: 0

            // ------------------------------------------------ navegação
            Rectangle {
                Layout.preferredWidth: 228
                Layout.fillHeight: true
                color: Theme.withAlpha("#000000", 0.25)

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.bottomMargin: 10
                        spacing: 10

                        Item {
                            Layout.preferredWidth: 34
                            Layout.preferredHeight: 34
                            WelcomeMark { accent: welcomeWindow.uvPrimary; anchors.fill: parent; alive: false }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Text {
                                text: "hollow-wired"
                                font.family: Theme.fontFamily
                                font.pixelSize: 14
                                font.weight: Font.Bold
                                color: welcomeWindow.uvText
                            }
                            Text {
                                text: Theme.t("welcome.brand_sub", "guia de primeiros passos")
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                color: welcomeWindow.uvSub
                            }
                        }
                    }

                    Repeater {
                        model: welcomeWindow.pages
                        delegate: NavItem {
                            required property var modelData
                            required property int index
                            icon: modelData.icon
                            label: modelData.name
                            pageIndex: index
                        }
                    }

                    Item { Layout.fillHeight: true }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Row {
                            spacing: 4
                            Rectangle {
                                width: 44
                                height: 22
                                radius: 6
                                color: welcomeWindow.uvTileHigh
                                border.width: 1
                                border.color: Theme.withAlpha(welcomeWindow.uvOutline, 0.45)
                                Text {
                                    anchors.centerIn: parent
                                    text: "Super"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    color: welcomeWindow.uvPrimary
                                }
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "+"
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                color: welcomeWindow.uvSub
                            }
                            Rectangle {
                                width: 28
                                height: 22
                                radius: 6
                                color: welcomeWindow.uvTileHigh
                                border.width: 1
                                border.color: Theme.withAlpha(welcomeWindow.uvOutline, 0.45)
                                Text {
                                    anchors.centerIn: parent
                                    text: "F1"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    color: welcomeWindow.uvPrimary
                                }
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            text: Theme.t("welcome.nav_footer_short", "Mostra este guia de novo, quando quiser.")
                            wrapMode: Text.WordWrap
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            color: Theme.withAlpha(welcomeWindow.uvSub, 0.85)
                        }
                    }
                }
            }

            // ------------------------------------------------ conteúdo
            Item {
                id: pageContentContainer
                Layout.fillWidth: true
                Layout.fillHeight: true
                transform: Translate { x: welcomeWindow.glitchOffset }

                // Overlay de micro-glitch temático do Wired na troca de abas
                Rectangle {
                    anchors.fill: parent
                    z: 15
                    visible: welcomeWindow.glitchActive
                    color: "transparent"

                    Rectangle {
                        anchors.fill: parent
                        color: Theme.withAlpha(welcomeWindow.uvPrimary, 0.04)
                    }

                    Rectangle {
                        y: (welcomeWindow.page * 90 + welcomeWindow.glitchTick * 50) % Math.max(1, parent.height)
                        width: parent.width
                        height: 2
                        color: Theme.withAlpha(welcomeWindow.uvPrimary, 0.45)
                    }
                }

                // Botão fechar, sempre no canto de cima.
                Rectangle {
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 14
                    z: 20
                    width: 32
                    height: 32
                    radius: 16
                    color: closeArea.containsMouse ? Theme.withAlpha(Theme.critical, 0.22) : "transparent"

                    Text {
                        anchors.centerIn: parent
                        text: Theme.icons.close
                        font.family: Theme.iconFontFamily
                        font.pixelSize: 15
                        color: closeArea.containsMouse ? Theme.critical : welcomeWindow.uvSub
                    }
                    MouseArea {
                        id: closeArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: welcomeWindow.open = false
                    }
                }

                // ---------------- página 0: início ----------------
                Item {
                    id: heroPage
                    anchors.fill: parent
                    visible: welcomeWindow.page === 0
                    clip: true

                    readonly property bool live: welcomeWindow.open && welcomeWindow.page === 0
                    property real mouseNormX: 0
                    property real mouseNormY: 0

                    // Onde o olho está dentro desta página — é para cá que os
                    // cabos físicos e a chuva da frente convergem.
                    readonly property real eyeX: markHolder.x + markHolder.width / 2
                    readonly property real eyeY: markHolder.y + markHolder.height / 2
                        - markHolder.height * 0.06

                    // Rastreia posição do mouse sem roubar cliques para parallax de profundidade
                    HoverHandler {
                        id: heroHover
                        onPointChanged: {
                            heroPage.mouseNormX = (point.position.x / Math.max(1, heroPage.width)) - 0.5;
                            heroPage.mouseNormY = (point.position.y / Math.max(1, heroPage.height)) - 0.5;
                        }
                    }

                    // Cabos físicos de fundo (postes/prédios tortos fora da tela em 2 planos)
                    PhysicsCables {
                        anchors.fill: parent
                        z: 0
                        mode: "bg"
                        accent: welcomeWindow.uvPrimary
                        linkColor: eyeMark.stateColor
                        running: heroPage.live
                        mouseNormX: heroPage.mouseNormX
                        mouseNormY: heroPage.mouseNormY
                    }

                    // Planos de trás da chuva de glifos: passam por baixo do olho.
                    WiredRain {
                        accent: welcomeWindow.uvPrimary
                        anchors.fill: parent
                        z: 0
                        planes: [0, 1]
                        perPlane: 6
                        running: heroPage.live
                    }

                    // Fiação exposta do cenário, em três tamanhos.
                    CutCable {
                        accent: welcomeWindow.uvPrimary
                        x: 26
                        y: -8
                        z: 0
                        drop: 96
                        sway: 22
                        alive: heroPage.live
                    }
                    CutCable {
                        accent: welcomeWindow.uvPrimary
                        x: parent.width - 96
                        y: -6
                        z: 0
                        drop: 150
                        sway: -34
                        alive: heroPage.live
                    }
                    CutCable {
                        accent: welcomeWindow.uvPrimary
                        x: parent.width * 0.62
                        y: -4
                        z: 3
                        drop: 62
                        sway: 18
                        alive: heroPage.live
                    }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 34
                    z: 3
                    spacing: 0

                    Item { Layout.fillHeight: true }

                    Item {
                        id: markHolder
                        Layout.alignment: Qt.AlignHCenter
                        Layout.preferredWidth: 190
                        Layout.preferredHeight: 190
                        WelcomeMark {
                            accent: welcomeWindow.uvPrimary
                            id: eyeMark
                            anchors.fill: parent
                            alive: heroPage.live
                        }
                    }

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.topMargin: 18
                        text: Theme.t("welcome.hero_title", "hollow-wired")
                        font.family: Theme.fontFamily
                        font.pixelSize: 34
                        font.weight: Font.Bold
                        font.letterSpacing: 1
                        color: welcomeWindow.uvText
                    }
                    // As frases do meio são as do símbolo (Lain / the Wired, de
                    // onde vem o nome do rice) e trocam sozinhas; a de baixo é a
                    // parte prática, que fica parada.
                    GlitchText {
                        accent: welcomeWindow.uvPrimary
                        Layout.alignment: Qt.AlignHCenter
                        Layout.topMargin: 8
                        Layout.preferredWidth: 540
                        Layout.preferredHeight: 22
                        fontSize: 13
                        running: welcomeWindow.open && welcomeWindow.page === 0
                        baseColor: Theme.withAlpha(welcomeWindow.uvPrimary, 0.9)
                        phrases: [
                            Theme.t("welcome.motto_1", "Existe uma rede sob o vazio."),
                            Theme.t("welcome.motto_2", "Vazio por dentro. Conectado por fora."),
                            Theme.t("welcome.motto_3", "Sinal encontrado. Presença não confirmada."),
                            Theme.t("welcome.motto_4", "Você não está sozinho aqui. Só está sozinho."),
                            Theme.t("welcome.motto_5", "Nem tudo aqui está pronto. Nada aqui precisa estar."),
                            Theme.t("welcome.motto_6", "Ainda carregando. Sempre carregando."),
                            Theme.t("welcome.motto_7", "Isso aqui também é real."),
                            Theme.t("welcome.motto_8", "O vazio também transmite sinal.")
                        ]
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.topMargin: 10
                        Layout.maximumWidth: 430
                        horizontalAlignment: Text.AlignHCenter
                        text: Theme.t("welcome.hero_sub", "Sem barra de tarefas e sem Menu Iniciar. Em dois minutos aqui você já sabe usar tudo.")
                        wrapMode: Text.WordWrap
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        color: welcomeWindow.uvSub
                    }

                    Rectangle {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.topMargin: 26
                        width: 224
                        height: 46
                        radius: 23
                        color: heroArea.pressed ? Theme.mix(welcomeWindow.uvPrimary, welcomeWindow.uvBg, 0.15)
                             : (heroArea.containsMouse ? welcomeWindow.uvPrimary : Theme.withAlpha(welcomeWindow.uvPrimary, 0.9))
                        border.width: 1
                        border.color: heroArea.containsMouse ? welcomeWindow.uvText : Theme.withAlpha(welcomeWindow.uvText, 0.25)
                        scale: heroArea.pressed ? 0.96 : (heroArea.containsMouse ? 1.03 : 1)
                        Behavior on color { ColorAnimation { duration: 120 } }
                        Behavior on border.color { ColorAnimation { duration: 120 } }
                        Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

                        Text {
                            anchors.centerIn: parent
                            text: Theme.t("welcome.hero_btn", "Começar a configurar")
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            font.weight: Font.Bold
                            color: welcomeWindow.uvBg
                        }
                        MouseArea {
                            id: heroArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: welcomeWindow.page = 1
                        }
                    }

                    Item { Layout.fillHeight: true }
                }

                    // Cabos físicos de caracteres (z: 1, atrás das letras/botão em z: 3)
                    PhysicsCables {
                        anchors.fill: parent
                        z: 1
                        mode: "eye"
                        accent: welcomeWindow.uvPrimary
                        linkColor: eyeMark.stateColor
                        running: heroPage.live
                        eyeX: heroPage.eyeX
                        eyeY: heroPage.eyeY - markHolder.height * 0.08
                        eyeHalfW: markHolder.width * 0.40
                        eyeHalfH: markHolder.width * 0.17
                        mouseNormX: heroPage.mouseNormX
                        mouseNormY: heroPage.mouseNormY
                    }

                    // Plano da frente da chuva: sutil e sem cobrir o texto.
                    WiredRain {
                        accent: welcomeWindow.uvPrimary
                        anchors.fill: parent
                        z: 1
                        planes: [2]
                        perPlane: 4
                        running: heroPage.live
                        connects: true
                        eyeX: heroPage.eyeX
                        eyeY: heroPage.eyeY - markHolder.height * 0.08
                        eyeHalfW: markHolder.width * 0.40
                        eyeHalfH: markHolder.width * 0.17
                        linkColor: eyeMark.stateColor
                    }
                }

                // ---------------- página 1: interface ----------------
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 34
                    // Espaço do rodapé (Voltar / bolinhas / Continuar), que fica
                    // por cima da página: sem isso o fim da lista passava por baixo.
                    anchors.bottomMargin: 34 + 38 + 18
                    visible: welcomeWindow.page === 1
                    spacing: 14

                    PageTitle {
                        title: Theme.t("welcome.layout_title", "Como você quer a tela?")
                        subtitle: Theme.t("welcome.layout_sub", "Dá para trocar quando quiser, e ajustar cada peça depois em Configurações → Personalização.")
                    }

                    Repeater {
                        model: [
                            { key: "topbar", name: Theme.t("layout.preset_topbar", "Clássico"),
                              desc: Theme.t("welcome.layout_topbar_desc", "Barra fina em cima com relógio e status; a fileira de aplicativos aparece quando o mouse chega na borda de baixo."),
                              bar: true, dock: false, dockFull: false, side: false },
                            { key: "taskbar", name: Theme.t("layout.preset_taskbar", "Estilo Windows"),
                              desc: Theme.t("welcome.layout_taskbar_desc", "A fileira de aplicativos fica sempre à mostra, de ponta a ponta, e a central de ações fica aberta na direita."),
                              bar: true, dock: true, dockFull: true, side: true },
                            { key: "sidebar", name: Theme.t("layout.preset_sidebar", "Barra lateral"),
                              desc: Theme.t("welcome.layout_sidebar_desc", "A barra fica de pé na lateral esquerda, estreita, com as áreas de trabalho e os indicadores — é como a maioria dos rices de Hyprland se organiza."),
                              bar: true, dock: false, dockFull: false, side: false, vertical: true },
                            { key: "clean", name: Theme.t("layout.preset_clean", "Tela limpa"),
                              desc: Theme.t("welcome.layout_clean_desc", "Só as suas janelas. Tudo do sistema aparece ao encostar o mouse na borda da tela."),
                              bar: false, dock: false, dockFull: false, side: false }
                        ]
                        delegate: ChoiceCard {
                            required property var modelData
                            title: modelData.name
                            desc: modelData.desc
                            showPreview: true
                            pvBar: modelData.bar
                            pvDock: modelData.dock
                            pvDockFull: modelData.dockFull
                            pvSide: modelData.side
                            pvVertical: modelData.vertical === true
                            active: ShellLayout.preset === modelData.key
                            onPicked: ShellLayout.applyPreset(modelData.key)
                        }
                    }

                    Item { Layout.fillHeight: true }
                }

                // ---------------- página 2: janelas ----------------
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 34
                    // Espaço do rodapé (Voltar / bolinhas / Continuar), que fica
                    // por cima da página: sem isso o fim da lista passava por baixo.
                    anchors.bottomMargin: 34 + 38 + 18
                    visible: welcomeWindow.page === 2
                    spacing: 14

                    PageTitle {
                        title: Theme.t("welcome.mode_title", "Como as janelas devem abrir?")
                        subtitle: Theme.t("welcome.mode_sub", "O jeito do Hyprland é dividir a tela sozinho. O estilo Windows ainda é experimental.")
                    }

                    Repeater {
                        model: [
                            { mode: "windows", label: Theme.t("welcome.mode_windows", "Estilo Windows (experimental)"),
                              desc: Theme.t("welcome.mode_windows_desc", "Soltas no meio da tela, como no Windows. Minimizar e maximizar ainda falham em alguns apps.") },
                            { mode: "hyprland", label: Theme.t("welcome.mode_hyprland", "Estilo Hyprland"),
                              desc: Theme.t("welcome.mode_hyprland_desc", "Lado a lado, dividindo a tela sozinhas.") }
                        ]
                        delegate: ChoiceCard {
                            required property var modelData
                            title: modelData.label
                            desc: modelData.desc
                            showPreview: true
                            previewType: "window"
                            windowModeType: modelData.mode
                            active: welcomeWindow.windowMode === modelData.mode
                            onPicked: {
                                welcomeWindow.windowMode = modelData.mode;
                                Quickshell.execDetached(["rice-window-mode", modelData.mode]);
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        Layout.topMargin: 2
                        text: Theme.t("welcome.window_hint", "Super + Shift + V solta ou prende a janela atual. Com Super segurado, dá para arrastar qualquer janela com o botão esquerdo.")
                        wrapMode: Text.WordWrap
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        color: welcomeWindow.uvSub
                    }

                    Item { Layout.fillHeight: true }
                }

                // ---------------- página 3: atalhos ----------------
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 34
                    // Espaço do rodapé (Voltar / bolinhas / Continuar), que fica
                    // por cima da página: sem isso o fim da lista passava por baixo.
                    anchors.bottomMargin: 34 + 38 + 18
                    visible: welcomeWindow.page === 3
                    spacing: 12

                    PageTitle {
                        title: Theme.t("welcome.keys_title", "O que substitui cada coisa")
                        subtitle: Theme.t("welcome.keys_sub", "A tecla Windows aqui se chama Super e é o centro de quase tudo.")
                    }

                    ListView {
                        id: stepList
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        spacing: 8
                        model: welcomeWindow.steps
                        boundsBehavior: Flickable.StopAtBounds

                        ScrollBar.vertical: ScrollBar {
                            id: stepScroll
                            policy: stepList.contentHeight > stepList.height ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
                            width: 8
                            contentItem: Rectangle {
                                implicitWidth: 6
                                radius: 3
                                color: stepScroll.pressed ? welcomeWindow.uvPrimary : Theme.withAlpha(welcomeWindow.uvOutline, 0.55)
                            }
                        }

                        delegate: Rectangle {
                            id: stepCard
                            required property var modelData
                            required property int index

                            width: stepList.width - (stepScroll.visible ? 16 : 4)
                            height: 70
                            radius: 12
                            color: welcomeWindow.uvTile
                            border.width: 1
                            border.color: Theme.withAlpha(welcomeWindow.uvOutline, 0.18)

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 16
                                anchors.rightMargin: 16
                                spacing: 14

                                Text {
                                    text: stepCard.modelData.icon
                                    font.family: Theme.iconFontFamily
                                    font.pixelSize: 22
                                    color: welcomeWindow.uvPrimary
                                    Layout.preferredWidth: 26
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        Layout.fillWidth: true
                                        text: stepCard.modelData.title
                                        elide: Text.ElideRight
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 13
                                        font.weight: Font.DemiBold
                                        color: welcomeWindow.uvText
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: stepCard.modelData.desc
                                        wrapMode: Text.WordWrap
                                        maximumLineCount: 2
                                        elide: Text.ElideRight
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 12
                                        color: welcomeWindow.uvSub
                                    }
                                }

                                Row {
                                    spacing: 5
                                    Repeater {
                                        model: stepCard.modelData.keys
                                        delegate: Rectangle {
                                            required property var modelData
                                            height: 24
                                            width: keyText.implicitWidth + 16
                                            radius: 7
                                            color: Theme.withAlpha(welcomeWindow.uvPrimary, 0.16)
                                            border.width: 1
                                            border.color: Theme.withAlpha(welcomeWindow.uvPrimary, 0.35)

                                            Text {
                                                id: keyText
                                                anchors.centerIn: parent
                                                text: modelData
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 11
                                                font.weight: Font.DemiBold
                                                color: welcomeWindow.uvPrimary
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ---------------- página 4: tela de login ----------------
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 34
                    // Espaço do rodapé (Voltar / bolinhas / Continuar), que fica
                    // por cima da página: sem isso o fim da lista passava por baixo.
                    anchors.bottomMargin: 34 + 38 + 18
                    visible: welcomeWindow.page === 4
                    spacing: 14

                    PageTitle {
                        title: Theme.t("welcome.greeter_title", "Tela de login com a cara do rice (opcional)")
                        subtitle: welcomeWindow.greeterState === "active"
                            ? Theme.t("welcome.greeter_active", "Já ativa: o computador abre na mesma tela da tela de bloqueio.")
                            : Theme.t("welcome.greeter_desc", "Igual à tela de bloqueio, com a lista de sessões. Um assistente explica e pergunta antes de trocar.")
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: greeterCol.implicitHeight + 28
                        radius: 14
                        color: welcomeWindow.uvTile
                        border.width: 1
                        border.color: Theme.withAlpha(welcomeWindow.uvOutline, 0.22)

                        ColumnLayout {
                            id: greeterCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.margins: 16
                            spacing: 10

                            Text {
                                Layout.fillWidth: true
                                text: Theme.t("welcome.greeter_warn", "Trocar a tela de login mexe no que aparece antes da sessão abrir. O assistente faz um teste ao vivo antes de valer no boot, e dá para voltar atrás a qualquer momento.")
                                wrapMode: Text.WordWrap
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                color: welcomeWindow.uvSub
                            }

                            Rectangle {
                                Layout.preferredWidth: 190
                                Layout.preferredHeight: 38
                                radius: 19
                                color: greeterArea.containsMouse ? Theme.withAlpha(welcomeWindow.uvPrimary, 0.3) : Theme.withAlpha(welcomeWindow.uvPrimary, 0.18)
                                border.width: 1
                                border.color: Theme.withAlpha(welcomeWindow.uvPrimary, 0.45)

                                Text {
                                    anchors.centerIn: parent
                                    text: welcomeWindow.greeterState === "active"
                                        ? Theme.t("welcome.greeter_btn_open", "Abrir o assistente")
                                        : Theme.t("welcome.greeter_btn", "Configurar")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    color: welcomeWindow.uvPrimary
                                }
                                MouseArea {
                                    id: greeterArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: greeterSetup.running = true
                                }
                            }
                        }
                    }

                    // Testar a tela de bloqueio de verdade, em vez de uma imitação dela.
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: lockRow.implicitHeight + 26
                        radius: 14
                        color: welcomeWindow.uvTile
                        border.width: 1
                        border.color: Theme.withAlpha(welcomeWindow.uvOutline, 0.22)

                        RowLayout {
                            id: lockRow
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.margins: 16
                            spacing: 12

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text {
                                    Layout.fillWidth: true
                                    text: Theme.t("welcome.lock_title", "Tela de bloqueio")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    color: welcomeWindow.uvText
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: Theme.t("welcome.lock_desc", "Aparece ao bloquear e quando o PC volta da suspensão. Para sair, é só digitar a senha.")
                                    wrapMode: Text.WordWrap
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    color: welcomeWindow.uvSub
                                }
                            }
                            Row {
                                spacing: 4
                                KeyCap { k: "Super" }
                                Text { anchors.verticalCenter: parent.verticalCenter; text: "+"; font.pixelSize: 11; color: welcomeWindow.uvSub }
                                KeyCap { k: "L" }
                            }
                            Rectangle {
                                Layout.preferredWidth: lockBtnText.implicitWidth + 32
                                Layout.preferredHeight: 34
                                radius: 17
                                color: lockBtnArea.containsMouse ? Theme.withAlpha(welcomeWindow.uvPrimary, 0.3) : Theme.withAlpha(welcomeWindow.uvPrimary, 0.18)
                                border.width: 1
                                border.color: Theme.withAlpha(welcomeWindow.uvPrimary, 0.45)
                                Text {
                                    id: lockBtnText
                                    anchors.centerIn: parent
                                    text: Theme.t("welcome.lock_try", "Testar")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    color: welcomeWindow.uvPrimary
                                }
                                MouseArea {
                                    id: lockBtnArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        welcomeWindow.open = false;
                                        Quickshell.execDetached(["rice-lock"]);
                                    }
                                }
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }
                }

                // ---------------- página 5: aparência e extras ----------------
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 34
                    // Espaço do rodapé (Voltar / bolinhas / Continuar), que fica
                    // por cima da página: sem isso o fim da lista passava por baixo.
                    anchors.bottomMargin: 34 + 38 + 18
                    visible: welcomeWindow.page === 5
                    spacing: 14

                    PageTitle {
                        title: Theme.t("welcome.extras_title", "A cara do sistema é a do seu papel de parede")
                        subtitle: Theme.t("welcome.extras_sub", "As cores de tudo saem da imagem de fundo. Troque o papel de parede e o resto acompanha.")
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Repeater {
                            model: [
                                { label: Theme.t("welcome.btn_wallpaper", "Papel de parede"), icon: Theme.icons.palette, action: "wallpaper" },
                                { label: Theme.t("welcome.btn_settings", "Configurações"), icon: Theme.icons.tune, action: "settings" },
                                { label: Theme.t("welcome.btn_shortcuts", "Ver todos os atalhos"), icon: Theme.icons.info, action: "cheatsheet" }
                            ]

                            delegate: Rectangle {
                                id: actBtn
                                required property var modelData

                                Layout.fillWidth: true
                                Layout.preferredHeight: 40
                                radius: 20
                                color: actArea.containsMouse ? welcomeWindow.uvTileHigh : welcomeWindow.uvTile
                                border.width: 1
                                border.color: Theme.withAlpha(welcomeWindow.uvOutline, 0.22)
                                Behavior on color { ColorAnimation { duration: 130 } }

                                Row {
                                    anchors.centerIn: parent
                                    spacing: 8

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: actBtn.modelData.icon
                                        font.family: Theme.iconFontFamily
                                        font.pixelSize: 14
                                        color: welcomeWindow.uvPrimary
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: actBtn.modelData.label
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 12
                                        color: welcomeWindow.uvText
                                    }
                                }

                                MouseArea {
                                    id: actArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        welcomeWindow.open = false;
                                        if (actBtn.modelData.action === "cheatsheet")
                                            Quickshell.execDetached(["quickshell", "ipc", "call", "cheatsheet", "toggle"]);
                                        else if (actBtn.modelData.action === "settings")
                                            Quickshell.execDetached(["quickshell", "ipc", "call", "visualconfig", "toggle"]);
                                        else if (actBtn.modelData.action === "wallpaper")
                                            Quickshell.execDetached(["sh", "-c", "if flatpak info org.waywallen.waywallen >/dev/null 2>&1; then exec waywallen-switcher; else exec rice-wallpaper-set; fi"]);
                                    }
                                }
                            }
                        }
                    }

                    // Estilo do seletor de papel de parede (o mesmo do painel).
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Text {
                            Layout.fillWidth: true
                            text: Theme.t("wp.style_title", "Estilo do seletor de papel de parede")
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            color: welcomeWindow.uvText
                        }
                        Repeater {
                            model: [
                                { value: "classic", label: Theme.t("wp.style_classic", "Clássico") },
                                { value: "skew", label: Theme.t("wp.style_skew", "Inclinado") }
                            ]
                            delegate: Rectangle {
                                id: wsBtn
                                required property var modelData
                                readonly property bool on: welcomeWindow.wpPickerStyle === modelData.value
                                implicitWidth: wsTxt.implicitWidth + 24
                                implicitHeight: 30
                                radius: 8
                                color: on ? welcomeWindow.uvPrimary : (wsArea.containsMouse ? welcomeWindow.uvTileHigh : welcomeWindow.uvTile)
                                Text {
                                    id: wsTxt
                                    anchors.centerIn: parent
                                    text: wsBtn.modelData.label
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    color: wsBtn.on ? Theme.background : welcomeWindow.uvText
                                }
                                MouseArea {
                                    id: wsArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        welcomeWindow.wpPickerStyle = wsBtn.modelData.value;
                                        welcomePickerFile.setText(JSON.stringify({ style: wsBtn.modelData.value }) + "\n");
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: tipsRow.implicitHeight + 26
                        radius: 14
                        color: welcomeWindow.uvTile
                        border.width: 1
                        border.color: Theme.withAlpha(welcomeWindow.uvOutline, 0.22)

                        RowLayout {
                            id: tipsRow
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.margins: 16
                            spacing: 12

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text {
                                    Layout.fillWidth: true
                                    text: Theme.t("welcome.tips_title", "Dicas enquanto você usa")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    color: welcomeWindow.uvText
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: Theme.t("welcome.tips_desc", "De vez em quando uma notificação ensina um atalho. Cada dica aparece no máximo 2 vezes.")
                                    wrapMode: Text.WordWrap
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    color: welcomeWindow.uvSub
                                }
                            }

                            Rectangle {
                                implicitWidth: 43
                                implicitHeight: 20
                                radius: 10
                                color: welcomeWindow.tipsOn ? welcomeWindow.uvPrimary : welcomeWindow.uvTileHigh

                                Rectangle {
                                    width: 14; height: 14; radius: 7
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: welcomeWindow.tipsOn ? parent.width - width - 3 : 3
                                    color: welcomeWindow.uvText
                                    Behavior on x { NumberAnimation { duration: 140 } }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        welcomeWindow.tipsOn = !welcomeWindow.tipsOn;
                                        Quickshell.execDetached(["rice-tips", welcomeWindow.tipsOn ? "on" : "off"]);
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: blurRow.implicitHeight + 26
                        radius: 14
                        color: welcomeWindow.uvTile
                        border.width: 1
                        border.color: Theme.withAlpha(welcomeWindow.uvOutline, 0.22)

                        RowLayout {
                            id: blurRow
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.margins: 16
                            spacing: 12

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text {
                                    Layout.fillWidth: true
                                    text: Theme.t("welcome.blur_title", "Desfoque atrás das janelas")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    color: welcomeWindow.uvText
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: Theme.t("welcome.blur_desc", "Fica bonito, mas pesa em placa integrada. Super + B liga e desliga a qualquer hora.")
                                    wrapMode: Text.WordWrap
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    color: welcomeWindow.uvSub
                                }
                            }

                            Rectangle {
                                implicitWidth: 43
                                implicitHeight: 20
                                radius: 10
                                color: welcomeWindow.blurOn ? welcomeWindow.uvPrimary : welcomeWindow.uvTileHigh
                                Rectangle {
                                    width: 14; height: 14; radius: 7
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: welcomeWindow.blurOn ? parent.width - width - 3 : 3
                                    color: welcomeWindow.uvText
                                    Behavior on x { NumberAnimation { duration: 140 } }
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        welcomeWindow.blurOn = !welcomeWindow.blurOn;
                                        if (!blurToggleProc.running) blurToggleProc.running = true;
                                    }
                                }
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }
                }

                // ---------------- rodapé de navegação ----------------
                RowLayout {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: 34
                    visible: welcomeWindow.page > 0
                    spacing: 10

                    Rectangle {
                        Layout.preferredWidth: 110
                        Layout.preferredHeight: 38
                        radius: 19
                        color: prevArea.containsMouse ? welcomeWindow.uvTileHigh : "transparent"
                        border.width: 1
                        border.color: Theme.withAlpha(welcomeWindow.uvOutline, 0.3)

                        Text {
                            anchors.centerIn: parent
                            text: Theme.t("welcome.prev", "Voltar")
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            color: welcomeWindow.uvSub
                        }
                        MouseArea {
                            id: prevArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: welcomeWindow.page = Math.max(0, welcomeWindow.page - 1)
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // Bolinhas de progresso, para saber quanto falta.
                    Row {
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 6
                        Repeater {
                            model: welcomeWindow.pages.length
                            delegate: Rectangle {
                                required property int index
                                anchors.verticalCenter: parent.verticalCenter
                                width: welcomeWindow.page === index ? 18 : 7
                                height: 7
                                radius: 3.5
                                color: welcomeWindow.page === index ? welcomeWindow.uvPrimary : Theme.withAlpha(welcomeWindow.uvSub, 0.35)
                                Behavior on width { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                            }
                        }
                    }

                    Item { Layout.fillWidth: true }

                    Rectangle {
                        Layout.preferredWidth: 150
                        Layout.preferredHeight: 38
                        radius: 19
                        color: nextArea.containsMouse ? welcomeWindow.uvPrimary : Theme.withAlpha(welcomeWindow.uvPrimary, 0.85)
                        Behavior on color { ColorAnimation { duration: 130 } }

                        Text {
                            anchors.centerIn: parent
                            text: welcomeWindow.page >= welcomeWindow.pages.length - 1
                                ? Theme.t("welcome.btn_start", "Começar a usar")
                                : Theme.t("welcome.next", "Continuar")
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            font.weight: Font.Bold
                            color: welcomeWindow.uvBg
                        }
                        MouseArea {
                            id: nextArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (welcomeWindow.page >= welcomeWindow.pages.length - 1) welcomeWindow.open = false;
                                else welcomeWindow.page++;
                            }
                        }
                    }
                }
            }
        }

        Keys.onEscapePressed: welcomeWindow.open = false
    }

    // API pública (IPC gerenciado por shell.qml via LazyLoader).
    function resetDone() {
        doneFile.setText("");
        welcomeWindow.open = true;
    }
}
