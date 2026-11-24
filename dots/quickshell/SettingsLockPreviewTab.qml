import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import Quickshell.Bluetooth
import "."

// Aba de personalização ao vivo da Tela de Bloqueio & Login.
// Renderiza o LockView.qml real em escala (sem mockup falso), permite arrastar
// o cartão, o relógio e o bloco de senha direto na miniatura e salva tudo em
// LockConfig (~/.config/hollow-wired/lock-config.json).
Flickable {
    id: root

    contentHeight: col.implicitHeight + 36
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    // Qual alvo o arraste na miniatura move: "card" | "clock" | "login"
    property string dragTarget: "card"
    property bool previewAsGreeter: false

    // Controlador real (read-only/seguro) alimentando o LockView em modo preview
    QtObject {
        id: previewCtl
        readonly property bool isGreeter: root.previewAsGreeter
        readonly property var sessions: [
            { name: "Hyprland", cmd: "Hyprland" },
            { name: "KDE Plasma", cmd: "startplasma-wayland" }
        ]
        property int sessionIndex: 0
        function selectSession(i) { sessionIndex = i; }

        property string buffer: ""
        readonly property bool busy: false
        property int pamState: 0
        property bool capsLock: false
        property bool unlocking: false
        signal flash

        property string wallpaper: ""
        property string wallVideo: ""
        property string avatar: ""
        property bool avatarIsGif: false
        property string osName: "CachyOS"
        property string osLogo: ""
        property string userName: Quickshell.env("USER") || "user"
        property string firstName: userName ? (userName.charAt(0).toUpperCase() + userName.slice(1)) : ""
        property string note: ""

        readonly property var weather: WeatherService.ready ? {
            temp: parseFloat(WeatherService.temp) || 0,
            feels: parseFloat(WeatherService.feelsLike !== undefined ? WeatherService.feelsLike : WeatherService.temp) || 0,
            feelsLike: parseFloat(WeatherService.feelsLike !== undefined ? WeatherService.feelsLike : WeatherService.temp) || 0,
            min: parseFloat(WeatherService.minTemp !== undefined ? WeatherService.minTemp : ((parseFloat(WeatherService.temp) || 20) - 3)) || 0,
            max: parseFloat(WeatherService.maxTemp !== undefined ? WeatherService.maxTemp : ((parseFloat(WeatherService.temp) || 20) + 4)) || 0,
            desc: WeatherService.desc,
            city: WeatherService.city,
            code: WeatherService.code,
            isDay: WeatherService.isDay
        } : null
        function weatherIcon(code, isDay) { return WeatherService.icon || Theme.icons.partly; }

        readonly property var notifGroups: []
        readonly property int notifTotal: NotifService.unreadCount || 0
        property string expandedApp: ""
        property var pendingOpen: null
        readonly property int awayNotifs: 0
        readonly property var awayDownloads: []
        property int failCount: 0
        property string lockMessage: ""

        readonly property PwNode sink: Pipewire.defaultAudioSink
        readonly property var btAdapter: Bluetooth.defaultAdapter
        property real brightness: 0.85
        property bool wifiOn: true
        property bool hasWifi: true

        readonly property var players: Mpris.players.values
        readonly property var player: players.length > 0 ? players[0] : null
        property var cavaBars: [0.15, 0.35, 0.55, 0.42, 0.72, 0.48, 0.25, 0.62, 0.38, 0.2, 0.5, 0.3]
        property string lyricLine: ""

        function uptimeText() { return "2h 14m"; }
        function esc(s) { return String(s || ""); }
        function iconSource(ic) { return ""; }
        function handleKey(ev) {}
        function submit() {}
        function unlockFinished() {}
        function saveNote(t) { note = t; }
        function nextPlayer() {}
        function seek(v) {}
        function tickPosition() {}
        function setVolume(v) {}
        function toggleMute() {}
        function setBrightness(v) {}
        function toggleWifi() {}
        function toggleBluetooth() {}
        function toggleGroup(a) {}
        function dismiss(id) {}
        function clearAll() {}
        function markOpen(a) {}
        function sessionAction(act) {}
    }

    // Descobre wallpaper e avatar reais uma vez ao abrir a aba
    Process {
        id: wallProbe
        running: root.visible
        command: ["rice-wallpaper-current"]
        stdout: StdioCollector {
            onStreamFinished: {
                const p = text.trim();
                if (p !== "" && !p.endsWith(".mp4") && !p.endsWith(".webm")) previewCtl.wallpaper = p;
            }
        }
    }
    Process {
        id: avatarProbe
        running: root.visible
        command: ["sh", "-c", "for f in \"$HOME/.face.webp\" \"$HOME/.face.gif\" \"$HOME/.face\" \"$HOME/.face.icon\" \"$HOME/.config/hollow-wired/avatar.png\" \"$HOME/.config/hollow-wired/avatar.jpg\" \"$HOME/.config/hollow-wired/avatar.gif\"; do [ -f \"$f\" ] && echo \"$f\" && exit 0; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                const p = text.trim();
                previewCtl.avatar = "";
                Qt.callLater(() => {
                    previewCtl.avatar = p;
                    previewCtl.avatarIsGif = p.toLowerCase().endsWith(".gif");
                });
            }
        }
    }
    Process {
        id: setAvatarProc
        command: ["rice-set-avatar"]
        onExited: avatarProbe.running = true
    }

    // Helper slider compacto inline para controles numéricos
    component LockSliderRow: ColumnLayout {
        id: lsr
        property string title: ""
        property real value: 0
        property real minVal: 0
        property real maxVal: 1
        property string unit: "%"
        property real displayMul: 100
        signal moved(real v)
        Layout.fillWidth: true
        spacing: 4

        RowLayout {
            Layout.fillWidth: true
            Text {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignLeft
                text: lsr.title
                font.family: Theme.fontFamily
                font.pixelSize: 12
                color: Theme.textColor
            }
            Text {
                text: Math.round(lsr.value * lsr.displayMul) + lsr.unit
                font.family: Theme.monoFamily
                font.pixelSize: 11
                color: Theme.primary
            }
        }
        Item {
            id: trk
            Layout.fillWidth: true
            implicitHeight: 18
            readonly property real frac: Math.max(0, Math.min(1, (lsr.value - lsr.minVal) / Math.max(0.0001, lsr.maxVal - lsr.minVal)))

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                height: slMa.containsMouse || slMa.pressed ? 8 : 6
                radius: height / 2
                color: Theme.withAlpha(Theme.primary, 0.2)
                Behavior on height { NumberAnimation { duration: Theme.ms(100) } }
                Rectangle {
                    width: Math.max(height, parent.width * trk.frac)
                    height: parent.height
                    radius: parent.radius
                    color: Theme.primary
                }
            }
            Rectangle {
                x: (trk.width - width) * trk.frac
                anchors.verticalCenter: parent.verticalCenter
                width: slMa.pressed ? 16 : (slMa.containsMouse ? 14 : 11)
                height: width
                radius: width / 2
                color: Theme.textColor
                border.width: 2
                border.color: Theme.primary
                Behavior on width { NumberAnimation { duration: Theme.ms(90) } }
            }
            MouseArea {
                id: slMa
                anchors.fill: parent
                anchors.margins: -3
                hoverEnabled: true
                preventStealing: true
                cursorShape: Qt.PointingHandCursor
                function apply(mx) {
                    const f = Math.max(0, Math.min(1, (mx - 3) / Math.max(1, trk.width)));
                    lsr.moved(lsr.minVal + f * (lsr.maxVal - lsr.minVal));
                }
                onPressed: m => apply(m.x)
                onPositionChanged: m => { if (pressed) apply(m.x); }
            }
        }
    }

    ColumnLayout {
        id: col
        width: root.width
        spacing: 14

        // ---------- 1. Preview real em tempo real + arraste direto ----------
        UiCard {
            Layout.fillWidth: true
            padding: 14

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Text {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignLeft
                            text: Theme.t("lockcfg.preview_title", "Prévia ao vivo (arraste para reposicionar)")
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            color: Theme.textColor
                        }
                        Text {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignLeft
                            text: Theme.t("lockcfg.preview_desc", "Escolha o bloco abaixo e arraste direto sobre a miniatura. Tudo atualiza em tempo real.")
                            wrapMode: Text.WordWrap
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            color: Theme.subtext
                        }
                    }
                    Item { Layout.fillWidth: true }
                    UiButton {
                        Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                        icon: Theme.icons.lock
                        text: Theme.t("lockcfg.test_now", "Testar agora")
                        variant: "primary"
                        onClicked: Quickshell.execDetached(["qs", "ipc", "call", "lock", "preview"])
                    }
                }

                // Seletor do elemento arrastável + alternar prévia Bloqueio / Login
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Repeater {
                        model: [
                            { id: "card", label: Theme.t("lockcfg.drag_card", "Arrastar cartão") },
                            { id: "clock", label: Theme.t("lockcfg.drag_clock", "Arrastar relógio") },
                            { id: "login", label: Theme.t("lockcfg.drag_login", "Arrastar login") }
                        ]
                        delegate: UiButton {
                            required property var modelData
                            text: modelData.label
                            active: root.dragTarget === modelData.id
                            fontSize: 11
                            hPad: 10
                            vPad: 5
                            onClicked: root.dragTarget = modelData.id
                        }
                    }

                    Item { Layout.fillWidth: true }

                    UiButton {
                        icon: Theme.icons.restore
                        text: Theme.t("lockcfg.reset_pos", "Centralizar")
                        fontSize: 11
                        hPad: 10
                        vPad: 5
                        onClicked: LockConfig.resetPositions()
                    }
                    UiButton {
                        text: root.previewAsGreeter ? Theme.t("lockcfg.mode_login", "Modo Login") : Theme.t("lockcfg.mode_lock", "Modo Bloqueio")
                        fontSize: 11
                        hPad: 10
                        vPad: 5
                        onClicked: root.previewAsGreeter = !root.previewAsGreeter
                    }
                }

                // Miniatura 16:9 rodando o LockView real escalado
                Rectangle {
                    id: previewFrame
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.round(Math.min(340, width * 9 / 16))
                    radius: ShellCustomization.cardRadius
                    color: Theme.background
                    border.width: dragArea.pressed ? 2 : 1
                    border.color: dragArea.pressed ? Theme.primary : Theme.withAlpha(Theme.outline, 0.35)
                    clip: true
                    Behavior on border.color { ColorAnimation { duration: Theme.ms(110) } }

                    readonly property real virtualW: 1280
                    readonly property real virtualH: 720
                    readonly property real fitScale: Math.min(width / virtualW, height / virtualH)

                    Item {
                        width: previewFrame.virtualW
                        height: previewFrame.virtualH
                        anchors.centerIn: parent
                        scale: previewFrame.fitScale

                        LockView {
                            anchors.fill: parent
                            ctl: previewCtl
                            screenH: previewFrame.virtualH
                            previewMode: true
                        }
                    }

                    // Guias sutis de alinhamento central enquanto arrasta
                    Rectangle {
                        visible: dragArea.pressed
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: 1
                        color: Theme.withAlpha(Theme.primary, 0.45)
                    }
                    Rectangle {
                        visible: dragArea.pressed
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: 1
                        color: Theme.withAlpha(Theme.primary, 0.45)
                    }

                    // Etiqueta discreta no canto indicando o alvo do arraste
                    Rectangle {
                        anchors.left: parent.left
                        anchors.bottom: parent.bottom
                        anchors.margins: 10
                        width: dragBadge.implicitWidth + 16
                        height: 24
                        radius: 12
                        color: Theme.withAlpha(Theme.background, 0.82)
                        border.width: 1
                        border.color: Theme.withAlpha(Theme.primary, dragArea.containsMouse || dragArea.pressed ? 0.7 : 0.3)
                        Text {
                            id: dragBadge
                            anchors.centerIn: parent
                            text: root.dragTarget === "card"
                                ? Theme.t("lockcfg.hint_card", "Arraste para mover o cartão")
                                : (root.dragTarget === "clock"
                                   ? Theme.t("lockcfg.hint_clock", "Arraste para mover o relógio")
                                   : Theme.t("lockcfg.hint_login", "Arraste para mover foto e senha"))
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            color: Theme.textColor
                        }
                    }

                    MouseArea {
                        id: dragArea
                        anchors.fill: parent
                        hoverEnabled: true
                        preventStealing: true
                        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                        property real startX: 0
                        property real startY: 0
                        property real baseOx: 0
                        property real baseOy: 0

                        onPressed: m => {
                            startX = m.x;
                            startY = m.y;
                            if (root.dragTarget === "card") { baseOx = LockConfig.cardOffX; baseOy = LockConfig.cardOffY; }
                            else if (root.dragTarget === "clock") { baseOx = LockConfig.clockOffX; baseOy = LockConfig.clockOffY; }
                            else { baseOx = LockConfig.loginOffX; baseOy = LockConfig.loginOffY; }
                        }
                        onPositionChanged: m => {
                            if (!pressed) return;
                            const dx = (m.x - startX) / Math.max(1, previewFrame.width);
                            const dy = (m.y - startY) / Math.max(1, previewFrame.height);
                            let nx = Math.max(-0.30, Math.min(0.30, baseOx + dx));
                            let ny = Math.max(-0.30, Math.min(0.30, baseOy + dy));
                            // Snap suave no centro
                            if (Math.abs(nx) < 0.015) nx = 0;
                            if (Math.abs(ny) < 0.015) ny = 0;
                            if (root.dragTarget === "card") LockConfig.setMany({ cardOffX: nx, cardOffY: ny });
                            else if (root.dragTarget === "clock") LockConfig.setMany({ clockOffX: nx, clockOffY: ny });
                            else LockConfig.setMany({ loginOffX: nx, loginOffY: ny });
                        }
                    }
                }
            }
        }

        // ---------- 2. Layout e Relógio ----------
        UiCard {
            Layout.fillWidth: true
            padding: 14

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 10

                Text {
                    Layout.alignment: Qt.AlignLeft
                    text: Theme.t("lockcfg.sec_layout", "DISPOSIÇÃO E RELÓGIO")
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    font.letterSpacing: 1.1
                    color: Theme.withAlpha(Theme.subtext, 0.8)
                }

                UiOptionRow {
                    title: Theme.t("lockcfg.layout", "Estilo do layout")
                    desc: Theme.t("lockcfg.layout_desc", "Completo com widgets, dividido em duas colunas ou minimalista focado no relógio.")
                    Row {
                        spacing: 6
                        Repeater {
                            model: [
                                { id: "caelestia", label: Theme.t("lockcfg.lay_full", "Completo") },
                                { id: "split", label: Theme.t("lockcfg.lay_split", "Dividido") },
                                { id: "minimal", label: Theme.t("lockcfg.lay_min", "Minimalista") }
                            ]
                            delegate: UiButton {
                                required property var modelData
                                text: modelData.label
                                active: LockConfig.layout === modelData.id
                                fontSize: 11
                                hPad: 10
                                vPad: 5
                                onClicked: LockConfig.set("layout", modelData.id)
                            }
                        }
                    }
                }

                UiOptionRow {
                    title: Theme.t("lockcfg.clock_font", "Tipografia do relógio")
                    desc: Theme.t("lockcfg.clock_font_desc", "Muda o desenho dos dígitos grandes.")
                    Row {
                        spacing: 6
                        Repeater {
                            model: [
                                { id: "condensed", label: Theme.t("lockcfg.f_cond", "Condensada") },
                                { id: "bold", label: Theme.t("lockcfg.f_bold", "Moderna") },
                                { id: "mono", label: Theme.t("lockcfg.f_mono", "Monoespaçada") }
                            ]
                            delegate: UiButton {
                                required property var modelData
                                text: modelData.label
                                active: LockConfig.clockStyle === modelData.id
                                fontSize: 11
                                hPad: 10
                                vPad: 5
                                onClicked: LockConfig.set("clockStyle", modelData.id)
                            }
                        }
                    }
                }

                UiOptionRow {
                    title: Theme.t("lockcfg.format24", "Relógio em formato 24 horas")
                    clickable: true
                    onClicked: LockConfig.set("clockFormat24", !LockConfig.clockFormat24)
                    UiToggle {
                        checked: LockConfig.clockFormat24
                        onToggled: v => LockConfig.set("clockFormat24", v)
                    }
                }

                LockSliderRow {
                    title: Theme.t("lockcfg.clock_size", "Tamanho do relógio")
                    value: LockConfig.clockScale
                    minVal: 0.7
                    maxVal: 1.35
                    onMoved: v => LockConfig.set("clockScale", v)
                }
            }
        }

        // ---------- 3. Fundo e Cartão ----------
        UiCard {
            Layout.fillWidth: true
            padding: 14

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 12

                Text {
                    Layout.alignment: Qt.AlignLeft
                    text: Theme.t("lockcfg.sec_surface", "FUNDO E SUPERFÍCIE")
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    font.letterSpacing: 1.1
                    color: Theme.withAlpha(Theme.subtext, 0.8)
                }

                LockSliderRow {
                    title: Theme.t("lockcfg.bg_blur", "Desfoque do papel de parede")
                    value: LockConfig.bgBlur
                    minVal: 0.0
                    maxVal: 1.0
                    onMoved: v => LockConfig.set("bgBlur", v)
                }
                LockSliderRow {
                    title: Theme.t("lockcfg.bg_dim", "Escurecimento do fundo")
                    value: LockConfig.bgDim
                    minVal: 0.0
                    maxVal: 0.75
                    onMoved: v => LockConfig.set("bgDim", v)
                }
                LockSliderRow {
                    title: Theme.t("lockcfg.card_op", "Opacidade do cartão principal")
                    value: LockConfig.cardOpacity
                    minVal: 0.35
                    maxVal: 0.98
                    onMoved: v => LockConfig.set("cardOpacity", v)
                }
                LockSliderRow {
                    title: Theme.t("lockcfg.card_rad", "Arredondamento dos cantos")
                    value: LockConfig.cardRadius
                    minVal: 8
                    maxVal: 56
                    displayMul: 1
                    unit: " px"
                    onMoved: v => LockConfig.set("cardRadius", Math.round(v))
                }
            }
        }

        // ---------- 4. Blocos visíveis ----------
        UiCard {
            Layout.fillWidth: true
            padding: 14

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6

                Text {
                    Layout.alignment: Qt.AlignLeft
                    text: Theme.t("lockcfg.sec_widgets", "ELEMENTOS VISÍVEIS")
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    font.letterSpacing: 1.1
                    color: Theme.withAlpha(Theme.subtext, 0.8)
                }

                UiOptionRow {
                    title: Theme.t("lockcfg.w_greeting", "Saudação personalizada")
                    clickable: true
                    onClicked: LockConfig.set("showGreeting", !LockConfig.showGreeting)
                    UiToggle { checked: LockConfig.showGreeting; onToggled: v => LockConfig.set("showGreeting", v) }
                }
                UiOptionRow {
                    title: Theme.t("lockcfg.w_profile", "Foto de perfil do usuário")
                    desc: Theme.t("lockcfg.w_profile_desc", "Exibe seu avatar na tela de bloqueio e login. Suporta imagem ou GIF.")
                    Row {
                        spacing: 8
                        UiButton {
                            icon: Theme.icons.account
                            text: Theme.t("lockcfg.change_avatar", "Trocar foto")
                            fontSize: 11
                            hPad: 10
                            vPad: 5
                            onClicked: if (!setAvatarProc.running) setAvatarProc.running = true
                        }
                        UiToggle {
                            anchors.verticalCenter: parent.verticalCenter
                            checked: LockConfig.showProfile
                            onToggled: v => LockConfig.set("showProfile", v)
                        }
                    }
                }
                UiOptionRow {
                    title: Theme.t("lockcfg.w_weather", "Cartão de clima")
                    clickable: true
                    onClicked: LockConfig.set("showWeather", !LockConfig.showWeather)
                    UiToggle { checked: LockConfig.showWeather; onToggled: v => LockConfig.set("showWeather", v) }
                }
                UiOptionRow {
                    title: Theme.t("lockcfg.w_media", "Controle de música / mídia")
                    clickable: true
                    onClicked: LockConfig.set("showMedia", !LockConfig.showMedia)
                    UiToggle { checked: LockConfig.showMedia; onToggled: v => LockConfig.set("showMedia", v) }
                }
                UiOptionRow {
                    title: Theme.t("lockcfg.w_stats", "Monitor de CPU / RAM / Bateria")
                    clickable: true
                    onClicked: LockConfig.set("showStats", !LockConfig.showStats)
                    UiToggle { checked: LockConfig.showStats; onToggled: v => LockConfig.set("showStats", v) }
                }
                UiOptionRow {
                    title: Theme.t("lockcfg.w_notifs", "Notificações recentes")
                    clickable: true
                    onClicked: LockConfig.set("showNotifs", !LockConfig.showNotifs)
                    UiToggle { checked: LockConfig.showNotifs; onToggled: v => LockConfig.set("showNotifs", v) }
                }
                UiOptionRow {
                    title: Theme.t("lockcfg.w_parallax", "Movimento parallax do fundo ao mexer o mouse")
                    clickable: true
                    onClicked: LockConfig.set("parallax", !LockConfig.parallax)
                    UiToggle { checked: LockConfig.parallax; onToggled: v => LockConfig.set("parallax", v) }
                }
            }
        }

        // Rodapé: restaurar padrões
        RowLayout {
            Layout.fillWidth: true
            Text {
                Layout.fillWidth: true
                text: Theme.t("lockcfg.greeter_note", "As alterações aplicam na hora à tela de bloqueio (Super + L). A tela de login do sistema (greetd) compartilha a mesma base e pode ser sincronizada separadamente com segurança.")
                wrapMode: Text.WordWrap
                font.family: Theme.fontFamily
                font.pixelSize: 11
                color: Theme.subtext
            }
            UiButton {
                icon: Theme.icons.restore
                text: Theme.t("lockcfg.reset_all", "Restaurar padrão")
                onClicked: LockConfig.resetAll()
            }
        }
    }
}
