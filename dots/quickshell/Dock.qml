import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets
import Quickshell.Services.SystemTray
import "."

// Dock inferior, mesma linguagem da sidebar/top bar: sai de dentro da
// moldura de baixo com cantos invertidos, popups escorrem da borda de cima
// dela e deslizam entre ícones.
//
// APARECE: mouse na faixa central da moldura de baixo. SOME: mouse sai
// (com atraso).
//
// CONTEÚDO: apps fixados · apps abertos não fixados · botão Jogos.
// Clique: abre o app (sem janela) / foca (1 janela) / alterna entre as
// janelas (várias). Botão do meio: nova janela. Hover: popup com as janelas
// (clique foca, X fecha) e ações (nova janela, fixar/desafixar). Botão
// direito num app aberto: fecha a janela dele (a focada, senão a primeira).
// Um menu radial no segurar foi testado e retirado: difícil de cancelar.
//
// Fixados e jogos: DockConfig (~/.config/quickshell/dock.json). Arrastar um
// ícone fixado reordena; jogos se editam no popup (Editar) e se adicionam
// pelo launcher (botão direito → Adicionar aos jogos).
PanelWindow {
    id: dock

    anchors { bottom: true; left: true; right: true }
    implicitHeight: Theme.frameThickness + dockH + 12 + 420
    exclusionMode: dock.pinned ? ExclusionMode.Normal : ExclusionMode.Ignore
    exclusiveZone: dock.pinned ? Theme.frameThickness + dockH : 0
    color: "transparent"
    focusable: false

    WlrLayershell.namespace: "quickshell-dock"
    WlrLayershell.layer: launcherOpen ? WlrLayer.Overlay : WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    readonly property int dockH: 64
    readonly property int iconSize: 40
    readonly property real edgeY: height - Theme.frameThickness

    // ================= visibilidade =================
    property bool hovered: false
    property bool launcherOpen: false
    // A sidebar (EnergySidebar): estados/ações dos itens do lado direito
    // (updates, luz noturna, café, gravação, GPU). Ligada no shell.qml.
    property var energy: null
    // Várias telas: cada tela tem o seu dock; o estado (tela cheia, área
    // vazia) é o da workspace ativa *desta* tela. secondary = cópia numa tela
    // extra (o IPC "dock" fica só na principal).
    property bool secondary: false
    // Paleta desta tela (ThemePalette da tela extra, ou o Theme na principal).
    property var pal: Theme
    readonly property var hyprMonitor: Hyprland.monitorFor(dock.screen)
    readonly property var monWorkspace: dock.hyprMonitor ? dock.hyprMonitor.activeWorkspace : null
    readonly property bool hasFullscreen: (dock.monWorkspace && dock.monWorkspace.hasFullscreen) || false
    readonly property bool allowHover: !hasFullscreen || launcherOpen
    property bool gamesEdit: false
    property int dragFrom: -1
    property int dragTo: -1
    readonly property bool workspaceEmpty: dock.monWorkspace !== null
        && dock.monWorkspace.toplevels.values.length === 0
    // Some no hover (padrão) ou fica sempre à mostra, como a barra de tarefas
    // do Windows — nesse caso ela também reserva espaço para as janelas.
    readonly property bool pinned: ShellLayout.dockEnabled && !ShellLayout.dockAutohide
    readonly property bool shown: ShellLayout.dockEnabled
        && (ShellLayout.editing || pinned ? !hasFullscreen : (allowHover && (hovered || pop !== "" || dragFrom >= 0)))
    onPopChanged: if (pop !== "games") gamesEdit = false

    Timer { id: hideDelay; interval: 450; onTriggered: dock.hovered = false }
    Timer { id: showDelay; interval: 80; onTriggered: dock.hovered = true }

    onHasFullscreenChanged: {
        if (hasFullscreen && !launcherOpen) {
            showDelay.stop();
            dock.hovered = false;
        }
    }
    onLauncherOpenChanged: {
        if (hasFullscreen && !launcherOpen) {
            showDelay.stop();
            dock.hovered = false;
        }
    }

    mask: (allowHover || dock.shown) ? fullMask : emptyMask

    Region { id: emptyMask }
    Region {
        id: fullMask
        // gatilho: faixa central da moldura de baixo (largura da dock + folga)
        x: (dock.width - Math.max(root.dockTargetW, 300)) / 2 - 60
        y: dock.edgeY
        width: Math.max(root.dockTargetW, 300) + 120
        height: Theme.frameThickness
        Region { item: bodyArea }
        Region { item: popArea }
    }

    // ================= apps =================
    // Força reavaliação reativa quando DesktopEntries terminar de indexar os apps
    // Um rescan (Discord/Steam/guardian reescrevem .desktop) pode passar por um
    // estado transitório em que o atalho do sistema vence o do usuário; o
    // contador só avisa depois que a lista assentou, para o ícone ser relido.
    property int _appsRev: 0
    readonly property string _appsLoaded: DesktopEntries.applications.values.length + ":" + _appsRev
    Connections {
        target: DesktopEntries.applications
        function onValuesChanged() { appsSettle.restart(); }
    }
    Timer { id: appsSettle; interval: 600; onTriggered: dock._appsRev++ }

    function entryFor(appId, title) {
        if (!appId) return null;
        return DockConfig.entryForWindow(appId, title || "");
    }
    function itemKey(t) {
        if (!t) return "";
        const serial = DockConfig.rpcs3Serial(t.title);
        if (serial) return "rpcs3:" + serial;
        const e = dock.entryFor(t.appId, t.title);
        if (e) return e.id;
        if (t.appId === "AppRun" && t.title) return "AppRun:" + t.title;
        return t.appId || "";
    }
    function windowsOf(key) {
        return ToplevelManager.toplevels.values.filter(t => {
            if (t.appId === "dropterm") return false;
            return dock.itemKey(t) === key;
        });
    }
    // Lista de itens: fixados (na ordem) + abertos não fixados.
    readonly property var items: {
        const _ = dock._appsLoaded;
        const out = [];
        const seen = {};
        for (const id of DockConfig.pins) {
            const e = dock.entryFor(id, "");
            if (e && !seen[e.id]) {
                seen[e.id] = true;
                out.push({ key: e.id, eid: e.id, pinned: true });
            }
        }
        for (const t of ToplevelManager.toplevels.values) {
            if (t.appId === "dropterm" || t.appId === "") continue;
            const key = dock.itemKey(t);
            const serial = DockConfig.rpcs3Serial(t.title);
            const e = serial ? null : dock.entryFor(t.appId, t.title);
            if (!seen[key]) {
                seen[key] = true;
                out.push({ key: key, eid: e ? e.id : "", pinned: false, appId: t.appId, title: t.title });
            }
        }
        return out;
    }
    readonly property int pinnedCount: items.filter(i => i.pinned).length

    // O modelo do Repeater vira QVariantMap: guardar o DesktopEntry (QObject)
    // ali deixava ponteiro solto quando o DesktopEntries reescaneava — SIGSEGV
    // em QV4::ExecutionEngine::fromData. Guarda só o id e resolve na hora.
    function entryOf(item) {
        return item && item.eid ? DesktopEntries.byId(item.eid) : null;
    }
    function iconFor(item) {
        const _ = dock._appsLoaded;
        const serial = DockConfig.rpcs3Serial(item.title);
        if (serial) return DockConfig.iconForWindow(item.appId || "", item.title);
        const ent = dock.entryOf(item);
        if (ent) return DockConfig.iconSource(ent.icon, item.appId || "");
        return DockConfig.iconForWindow(item.appId || "", item.title);
    }
    function activateItem(item) {
        const wins = windowsOf(item.key);
        if (wins.length === 0) {
            const ent = dock.entryOf(item);
            if (ent) DockConfig.launch(ent);
            return;
        }
        // várias janelas: vai pra próxima depois da ativa
        const idx = wins.findIndex(w => w.activated);
        DockConfig.focusWindow(wins[(idx + 1) % wins.length]);
    }

    // ================= popup =================
    property string pop: ""          // "" | app | games | power | tray | tip
    property var popItem: null
    property real popAnchorX: 0
    Timer { id: popHide; interval: 260; onTriggered: dock.pop = "" }

    function showPop(kind, item, anchor) {
        popHide.stop();
        hideDelay.stop();
        popItem = item;
        popAnchorX = anchor.mapToItem(root, anchor.width / 2, 0).x;
        pop = kind;
    }
    function leavePop() { popHide.restart(); }

    // ================= conteúdo =================
    Item {
        id: root
        anchors.fill: parent

        HoverHandler {
            enabled: dock.allowHover
            onHoveredChanged: {
                if (!enabled) return;
                if (hovered) {
                    hideDelay.stop();
                    showDelay.restart();
                } else {
                    showDelay.stop();
                    hideDelay.restart();
                }
            }
        }

        // ---------- geometria ----------
        readonly property real radius: Theme.frameRadius
        // Em largura total a dock vai de ponta a ponta da moldura; senão ela
        // só ocupa o tamanho dos ícones, centralizada.
        readonly property real dockTargetW: ShellLayout.dockFullWidth
            ? Math.max(row.implicitWidth + 24, width - 2 * Theme.frameThickness)
            : row.implicitWidth + 24
        property real bodyH: dock.shown ? dock.dockH : 0
        property real bodyW: dockTargetW
        Behavior on bodyH { NumberAnimation { duration: Theme.ms(280); easing.type: Easing.OutCubic } }
        Behavior on bodyW { NumberAnimation { duration: Theme.ms(220); easing.type: Easing.OutCubic } }

        readonly property real popTargetW: dock.pop !== "" && dock.shown ? popContent.implicitWidth + 28 : 0
        readonly property real popTargetH: dock.pop !== "" && dock.shown ? popContent.implicitHeight + 24 : 0
        property real popW: popTargetW
        property real popH: popTargetH
        // Mantém o popup dentro da largura da dock quando cabe (aí os dois
        // lados ganham canto invertido); se for mais largo, centraliza na tela.
        readonly property real bodyL: (width - dockTargetW) / 2
        property real popX: {
            const w = popTargetW, m = radius * 1.8;   // canto da dock + canto invertido
            const fits = w <= dockTargetW - 2 * m;
            const lo = fits ? bodyL + m : Theme.frameThickness + radius;
            const hi = fits ? bodyL + dockTargetW - m - w : width - Theme.frameThickness - radius - w;
            return Math.max(lo, Math.min(hi, dock.popAnchorX - w / 2));
        }
        Behavior on popW { NumberAnimation { duration: Theme.ms(240); easing.type: Easing.OutCubic } }
        Behavior on popH { NumberAnimation { duration: Theme.ms(240); easing.type: Easing.OutCubic } }
        Behavior on popX { enabled: root.popH > 4; NumberAnimation { duration: Theme.ms(240); easing.type: Easing.OutCubic } }

        onBodyHChanged: shape.requestPaint()
        onBodyWChanged: shape.requestPaint()
        onPopWChanged: shape.requestPaint()
        onPopHChanged: shape.requestPaint()
        onPopXChanged: shape.requestPaint()
        onWidthChanged: shape.requestPaint()
        Connections {
            target: Theme
            function onBackgroundChanged() { shape.requestPaint(); }
        }
        Connections {
            target: ShellCustomization
            function onUpdated() { shape.requestPaint(); }
        }

        Canvas {
            id: shape
            anchors.fill: parent
            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                const bh = root.bodyH;
                if (bh < 0.5) return;
                const R = root.radius, B = dock.edgeY, T = B - bh;
                const L = (width - root.bodyW) / 2, Rx = L + root.bodyW;
                const f = Math.min(R, bh), c = Math.min(R, bh / 2);
                ctx.fillStyle = ShellCustomization.getBgColor("dock");
                ctx.beginPath();
                ctx.moveTo(L - f, B);
                ctx.arc(L - f, B - f, f, Math.PI / 2, 0, true);
                ctx.lineTo(L, T + c);
                ctx.arc(L + c, T + c, c, Math.PI, 3 * Math.PI / 2, false);
                ctx.lineTo(Rx - c, T);
                ctx.arc(Rx - c, T + c, c, 3 * Math.PI / 2, 2 * Math.PI, false);
                ctx.lineTo(Rx, B - f);
                ctx.arc(Rx + f, B - f, f, Math.PI, Math.PI / 2, true);
                ctx.closePath();

                // Popup como segundo contorno no mesmo fill (união): encosta
                // 1px dentro da dock; canto invertido onde a borda do popup
                // cai em cima da dock, canto convexo onde passa dela.
                const pw = root.popW, ph = root.popH;
                if (pw > 0.5 && ph > 0.5) {
                    const PL = root.popX + (root.popTargetW - pw) / 2, PR = PL + pw, PT = T - ph, PB = T;
                    const cp = Math.min(R, pw / 2, ph / 2), fp = Math.min(R * 0.8, ph);
                    const leftIn = PL - fp >= L + c, rightIn = PR + fp <= Rx - c;
                    ctx.moveTo(PL + cp, PT);
                    ctx.lineTo(PR - cp, PT);
                    ctx.arc(PR - cp, PT + cp, cp, 3 * Math.PI / 2, 2 * Math.PI, false);
                    if (rightIn) {
                        ctx.lineTo(PR, PB - fp);
                        ctx.arc(PR + fp, PB - fp, fp, Math.PI, Math.PI / 2, true);
                        ctx.lineTo(PR + fp, PB + 1);
                    } else {
                        ctx.lineTo(PR, PB - cp);
                        ctx.arc(PR - cp, PB - cp, cp, 0, Math.PI / 2, false);
                    }
                    if (leftIn) {
                        ctx.lineTo(PL - fp, PB + 1);
                        ctx.lineTo(PL - fp, PB);
                        ctx.arc(PL - fp, PB - fp, fp, Math.PI / 2, 0, true);
                    } else {
                        ctx.lineTo(PL + cp, PB);
                        ctx.arc(PL + cp, PB - cp, cp, Math.PI / 2, Math.PI, false);
                    }
                    ctx.lineTo(PL, PT + cp);
                    ctx.arc(PL + cp, PT + cp, cp, Math.PI, 3 * Math.PI / 2, false);
                    ctx.closePath();
                }
                ctx.fill();

                if (ShellCustomization.getStyle("dock") === "glow") {
                    ctx.strokeStyle = ShellCustomization.getAccent("dock");
                    ctx.lineWidth = 2;
                    ctx.stroke();
                } else if (ShellCustomization.getStyle("dock") === "solid") {
                    ctx.strokeStyle = Theme.withAlpha(dock.pal.outline, 0.25);
                    ctx.lineWidth = 1;
                    ctx.stroke();
                } else if (ShellCustomization.getStyle("dock") === "glass") {
                    ctx.strokeStyle = Theme.withAlpha(ShellCustomization.getAccent("dock"), 0.35);
                    ctx.lineWidth = 1;
                    ctx.stroke();
                }
            }
        }

        // ================= corpo da dock =================
        Item {
            id: bodyArea
            x: (parent.width - root.bodyW) / 2
            y: dock.edgeY - root.bodyH
            width: root.bodyW
            height: root.bodyH
            scale: ShellCustomization.getScale("dock")
            transformOrigin: Item.Bottom
            clip: true

            RowLayout {
                id: row
                anchors.horizontalCenter: parent.horizontalCenter
                // preso na base: a dock "revela" os ícones ao subir
                y: dock.dockH - root.bodyH + (dock.dockH - height) / 2
                spacing: 4
                opacity: root.bodyH / dock.dockH

                // ---------- launcher (fixo à esquerda) ----------
                Item {
                    id: launcherBtn
                    implicitWidth: dock.iconSize + 12
                    implicitHeight: dock.dockH - 8

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 2
                        radius: ShellCustomization.controlRadius
                        color: launcherArea.pressed ? Theme.withAlpha(dock.pal.primary, 0.28)
                             : (launcherArea.containsMouse ? dock.pal.tileHigh : "transparent")
                        border.width: launcherArea.containsMouse ? 1 : 0
                        border.color: Theme.withAlpha(dock.pal.primary, 0.5)
                        scale: launcherArea.pressed ? ShellCustomization.pressScale : (launcherArea.containsMouse ? 1.06 : 1)
                        Behavior on color { ColorAnimation { duration: Theme.ms(110) } }
                        Behavior on scale { NumberAnimation { duration: Theme.ms(100); easing.type: Easing.OutCubic } }
                    }

                    AnimatedImage {
                        id: launcherImg
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: -3
                        width: dock.iconSize
                        height: dock.iconSize
                        source: {
                            const p = DockConfig.launcherIcon;
                            if (!p) return "file:///usr/share/pixmaps/archlinux-logo.png";
                            return p.startsWith("/") ? "file://" + p : p;
                        }
                        fillMode: Image.PreserveAspectFit
                        mipmap: true
                        asynchronous: true
                    }

                    // Se a imagem do botão não carregar (ícone customizado
                    // apagado, ou distro sem /usr/share/pixmaps/archlinux-logo.png),
                    // desenha um glifo em vez de deixar um botão invisível.
                    Text {
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: -3
                        visible: launcherImg.status === Image.Error || launcherImg.status === Image.Null
                        text: Theme.icons.arch
                        font.family: Theme.iconFontFamily
                        font.pixelSize: dock.iconSize * 0.8
                        color: dock.pal.primary
                    }

                    MouseArea {
                        id: launcherArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            Quickshell.execDetached(["quickshell", "ipc", "call", "launcher", "toggle"]);
                        }
                    }
                }

                // Separador fixo entre launcher e apps
                Rectangle {
                    implicitWidth: 1
                    implicitHeight: 30
                    Layout.alignment: Qt.AlignVCenter
                    color: Theme.withAlpha(dock.pal.outline, 0.45)
                }

                Repeater {
                    model: dock.items
                    delegate: Item {
                        id: app
                        required property var modelData
                        required property int index
                        readonly property var wins: dock.windowsOf(modelData.key)
                        readonly property bool active: wins.some(w => w.activated)
                        // workspaces onde as janelas desse app estão (ordenados, sem repetir)
                        readonly property string wsLabel: {
                            const ids = [];
                            for (const w of wins) {
                                const h = Hyprland.toplevels.values.find(x => x.wayland === w);
                                if (!h || !h.workspace) continue;
                                const label = h.workspace.id > 0 ? String(h.workspace.id) : "✦";
                                if (!ids.includes(label)) ids.push(label);
                            }
                            return ids.sort((a, b) => (a === "✦") - (b === "✦") || Number(a) - Number(b)).join("·");
                        }

                        implicitWidth: dock.iconSize + 12
                        implicitHeight: dock.dockH - 8
                        z: dragging ? 10 : 0

                        // ----- arrastar pra reordenar (só fixados) -----
                        property bool dragging: false
                        property real dragX: 0
                        property bool justDragged: false
                        readonly property real shift: {
                            if (dock.dragFrom < 0 || dragging || !modelData.pinned) return 0;
                            if (dock.dragFrom < index && index <= dock.dragTo) return -width - 4;
                            if (dock.dragTo <= index && index < dock.dragFrom) return width + 4;
                            return 0;
                        }
                        transform: Translate {
                            x: app.dragging ? app.dragX : app.shift
                            Behavior on x {
                                enabled: !app.dragging
                                NumberAnimation { duration: Theme.ms(180); easing.type: Easing.OutCubic }
                            }
                        }

                        // separador entre fixados e abertos
                        Rectangle {
                            visible: app.index === dock.pinnedCount && dock.pinnedCount > 0
                            x: -3
                            anchors.verticalCenter: parent.verticalCenter
                            width: 1
                            height: 30
                            color: Theme.withAlpha(dock.pal.outline, 0.45)
                        }

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 2
                            radius: 14
                            color: appArea.containsMouse || (dock.pop === "app" && dock.popItem && dock.popItem.key === app.modelData.key)
                                ? dock.pal.tileHigh : "transparent"
                            Behavior on color { ColorAnimation { duration: Theme.ms(120) } }
                        }

                        IconImage {
                            anchors.centerIn: parent
                            anchors.verticalCenterOffset: -3
                            implicitSize: dock.iconSize
                            source: dock.iconFor(app.modelData)
                            scale: appArea.pressed ? 0.88 : appArea.containsMouse ? 1.08 : 1
                            Behavior on scale { NumberAnimation { duration: Theme.ms(140); easing.type: Easing.OutBack } }
                        }

                        // workspace do app (canto inferior esquerdo)
                        Rectangle {
                            visible: app.wsLabel !== ""
                            anchors.left: parent.left
                            anchors.bottom: parent.bottom
                            anchors.leftMargin: 3
                            anchors.bottomMargin: 7
                            width: Math.max(16, wsBadge.implicitWidth + 8)
                            height: 16
                            radius: 8
                            color: app.active ? dock.pal.primary : dock.pal.tileHigh
                            border.width: 1
                            border.color: Theme.withAlpha(dock.pal.background, 0.6)
                            Text {
                                id: wsBadge
                                anchors.centerIn: parent
                                text: app.wsLabel
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                font.bold: true
                                color: app.active ? dock.pal.background : dock.pal.textColor
                            }
                        }

                        // indicador de janelas abertas
                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 2
                            spacing: 3
                            Repeater {
                                model: Math.min(app.wins.length, 3)
                                Rectangle {
                                    width: app.active && index === 0 ? 12 : 4
                                    height: 4
                                    radius: 2
                                    color: app.active ? dock.pal.primary : dock.pal.subtext
                                    Behavior on width { NumberAnimation { duration: Theme.ms(180) } }
                                }
                            }
                        }

                        MouseArea {
                            id: appArea
                            anchors.fill: parent
                            hoverEnabled: true
                            preventStealing: true
                            cursorShape: app.dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                            acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                            property real startX: 0
                            onEntered: if (dock.dragFrom < 0) dock.showPop("app", app.modelData, app)
                            onExited: dock.leavePop()
                            onPressed: mouse => {
                                startX = mapToItem(row, mouse.x, 0).x;
                                app.justDragged = false;
                            }
                            onPositionChanged: mouse => {
                                if (!pressed || !app.modelData.pinned || mouse.buttons !== Qt.LeftButton) return;
                                const dx = mapToItem(row, mouse.x, 0).x - startX;
                                if (!app.dragging && Math.abs(dx) > 8) {
                                    app.dragging = true;
                                    dock.dragFrom = app.index;
                                    dock.dragTo = app.index;
                                    dock.pop = "";
                                }
                                if (app.dragging) {
                                    app.dragX = dx;
                                    dock.dragTo = Math.max(0, Math.min(dock.pinnedCount - 1,
                                        app.index + Math.round(dx / (app.width + 4))));
                                }
                            }
                            // arraste interrompido (ex.: foco roubado): não deixa a dock presa aberta
                            onCanceled: {
                                app.dragging = false;
                                app.dragX = 0;
                                dock.dragFrom = -1;
                                dock.dragTo = -1;
                            }
                            onReleased: {
                                if (!app.dragging) return;
                                const keys = dock.items.filter(i => i.pinned).map(i => i.key);
                                const [k] = keys.splice(dock.dragFrom, 1);
                                keys.splice(dock.dragTo, 0, k);
                                app.dragging = false;
                                app.dragX = 0;
                                app.justDragged = true;
                                dock.dragFrom = -1;
                                dock.dragTo = -1;
                                DockConfig.setPinsOrder(keys);
                            }
                            onClicked: mouse => {
                                if (app.justDragged) return;
                                if (mouse.button === Qt.RightButton) {
                                    const wins = dock.windowsOf(app.modelData.key);
                                    const w = wins.find(t => t.activated) || wins[0];
                                    if (w) w.close();
                                } else if (mouse.button === Qt.MiddleButton) {
                                    DockConfig.launch(dock.entryOf(app.modelData));
                                } else {
                                    dock.activateItem(app.modelData);
                                }
                            }
                        }
                    }
                }

                // ---------- jogos ----------
                Rectangle {
                    Layout.leftMargin: 6
                    implicitWidth: 1
                    implicitHeight: 30
                    color: Theme.withAlpha(dock.pal.outline, 0.45)
                }
                Item {
                    id: gamesBtn
                    implicitWidth: dock.iconSize + 12
                    implicitHeight: dock.dockH - 8
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 2
                        radius: 14
                        color: gamesArea.containsMouse || dock.pop === "games" ? dock.pal.tileHigh : "transparent"
                        Behavior on color { ColorAnimation { duration: Theme.ms(120) } }
                    }
                    Text {
                        anchors.centerIn: parent
                        text: Theme.icons.gamepad
                        font.family: Theme.iconFontFamily
                        font.pixelSize: 30
                        color: dock.pal.primary
                        scale: gamesArea.containsMouse ? 1.08 : 1
                        Behavior on scale { NumberAnimation { duration: Theme.ms(140); easing.type: Easing.OutBack } }
                    }
                    MouseArea {
                        id: gamesArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: dock.showPop("games", null, gamesBtn)
                        onExited: dock.leavePop()
                    }
                }
            }

            // ---------- lado direito (dock de ponta a ponta) ----------
            // A "área de notificação" do estilo Windows: bandeja de apps e os
            // atalhos que ficariam na sidebar (ShellLayout.dockItems, escolhidos
            // no modo edição). Só com a dock de ponta a ponta.
            RowLayout {
                id: rightRow
                visible: ShellLayout.dockFullWidth && ShellLayout.dockItems.length > 0
                anchors.right: parent.right
                anchors.rightMargin: 14
                y: dock.dockH - root.bodyH + (dock.dockH - height) / 2
                spacing: 2
                opacity: root.bodyH / dock.dockH

                component TrayBtn: Rectangle {
                    id: tb
                    property string icon: ""
                    property color tint: Theme.textColor
                    property string badge: ""
                    // Popup do hover: nome e estado (como os rótulos da sidebar).
                    property string tipTitle: ""
                    property string tipText: ""
                    property string popKind: "tip"
                    signal activated()
                    implicitWidth: 38
                    implicitHeight: 38
                    radius: 10
                    color: tbArea.containsMouse ? Theme.tileHigh : "transparent"
                    Text {
                        anchors.centerIn: parent
                        text: tb.icon
                        font.family: Theme.iconFontFamily
                        font.pixelSize: 18
                        color: tb.tint
                    }
                    Rectangle {
                        visible: tb.badge !== ""
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 2
                        width: Math.max(14, tbBadge.implicitWidth + 6)
                        height: 14
                        radius: 7
                        color: Theme.primary
                        Text {
                            id: tbBadge
                            anchors.centerIn: parent
                            text: tb.badge
                            font.family: Theme.fontFamily
                            font.pixelSize: 9
                            font.weight: Font.Bold
                            color: Theme.background
                        }
                    }
                    MouseArea {
                        id: tbArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: {
                            if (tb.popKind === "tip" && tb.tipTitle === "") return;
                            dock.showPop(tb.popKind, { title: tb.tipTitle, text: tb.tipText }, tb);
                        }
                        onExited: dock.leavePop()
                        onClicked: tb.activated()
                    }
                }

                // bandeja de apps
                Repeater {
                    model: ShellLayout.dockHas("tray") ? SystemTray.items : []
                    delegate: Item {
                        id: trayIt
                        required property SystemTrayItem modelData
                        implicitWidth: 30
                        implicitHeight: 38
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 2
                            radius: 8
                            color: trayItArea.containsMouse ? dock.pal.tileHigh : "transparent"
                        }
                        TrayIcon {
                            anchors.centerIn: parent
                            item: trayIt.modelData
                            size: 18
                            opacity: trayIt.modelData.status === Status.Passive ? 0.6 : 1
                        }
                        MouseArea {
                            id: trayItArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                            // Hover abre o menu do app no popup da dock (TrayMenu,
                            // o mesmo da sidebar e da barra lateral).
                            onEntered: dock.showPop("tray", trayIt.modelData, trayIt)
                            onExited: dock.leavePop()
                            onClicked: mouse => {
                                const it = trayIt.modelData;
                                // Botão direito fecha o app: o menu já abre no hover.
                                if (mouse.button === Qt.RightButton) Quickshell.execDetached(["rice-tray-quit", it.id]);
                                else if (mouse.button === Qt.MiddleButton) it.secondaryActivate();
                                else if (it.onlyMenu) dock.showPop("tray", it, trayIt);
                                else it.activate();
                            }
                            onWheel: w => trayIt.modelData.scroll(w.angleDelta.y, false)
                        }
                    }
                }
                Rectangle {
                    visible: ShellLayout.dockHas("tray") && SystemTray.items.values.length > 0
                        && ShellLayout.dockItems.length > 1
                    Layout.leftMargin: 4
                    Layout.rightMargin: 4
                    implicitWidth: 1
                    implicitHeight: 26
                    color: Theme.withAlpha(dock.pal.outline, 0.45)
                }
                TrayBtn {
                    visible: ShellLayout.dockHas("updates")
                    icon: Theme.icons.update
                    tipTitle: Theme.t("side.item_update", "Atualizações")
                    tipText: !dock.energy || dock.energy.updateCount === 0 ? Theme.t("dock.tip_uptodate", "Tudo em dia.")
                        : Theme.t("dock.tip_updates", "%1 pendentes. Clique para atualizar.").replace("%1", dock.energy.updateCount)
                    tint: dock.energy && dock.energy.updateCount > 0 ? dock.pal.primary : dock.pal.textColor
                    badge: dock.energy && dock.energy.updateCount > 0
                        ? (dock.energy.updateCount > 99 ? "99+" : String(dock.energy.updateCount)) : ""
                    onActivated: if (dock.energy) dock.energy.runUpdate()
                }
                TrayBtn {
                    visible: ShellLayout.dockHas("record")
                    icon: Theme.icons.record
                    tipTitle: Theme.t("bar.item_record", "Gravar tela")
                    tipText: dock.energy && dock.energy.recording ? Theme.t("dock.tip_rec_stop", "Gravando. Clique para parar.")
                        : Theme.t("dock.tip_rec_start", "Clique para gravar a tela inteira.")
                    tint: dock.energy && dock.energy.recording ? dock.pal.critical : dock.pal.textColor
                    onActivated: {
                        if (dock.energy && dock.energy.recording) dock.energy.stopRecording();
                        else Quickshell.execDetached(["rice-record", "full"]);
                    }
                }
                TrayBtn {
                    visible: ShellLayout.dockHas("night")
                    icon: Theme.icons.night
                    tipTitle: Theme.t("side.item_night", "Luz noturna")
                    tipText: dock.energy && dock.energy.nightLight ? Theme.t("dock.tip_on", "Ligada. Clique para desligar.") : Theme.t("dock.tip_off", "Desligada. Clique para ligar.")
                    tint: dock.energy && dock.energy.nightLight ? dock.pal.primary : dock.pal.textColor
                    onActivated: if (dock.energy) dock.energy.toggleNight()
                }
                TrayBtn {
                    visible: ShellLayout.dockHas("caffeine")
                    icon: dock.energy && dock.energy.caffeine ? Theme.icons.coffee : Theme.icons.coffeeOff
                    tipTitle: Theme.t("side.item_caffeine", "Manter acordado")
                    tipText: dock.energy && dock.energy.caffeine ? Theme.t("dock.tip_caf_on", "A tela não apaga sozinha. Clique para desligar.")
                        : Theme.t("dock.tip_caf_off", "Clique para a tela não apagar sozinha.")
                    tint: dock.energy && dock.energy.caffeine ? dock.pal.primary : dock.pal.textColor
                    onActivated: if (dock.energy) dock.energy.toggleCaffeine()
                }
                TrayBtn {
                    visible: ShellLayout.dockHas("gpu")
                    icon: Theme.icons.gpu
                    tipTitle: Theme.t("side.item_gpu", "GPU NVIDIA")
                    tipText: dock.energy && dock.energy.nvidiaState === "active" ? Theme.t("dock.tip_gpu_on", "Ligada (algum app está usando).")
                        : Theme.t("dock.tip_gpu_off", "Dormindo, sem gastar bateria.")
                    tint: dock.energy && dock.energy.nvidiaState === "active" ? dock.pal.primary : dock.pal.subtext
                }
                TrayBtn {
                    visible: ShellLayout.dockHas("lock")
                    icon: Theme.icons.lock
                    tipTitle: Theme.t("dock.lock", "Bloquear")
                    tipText: "Super + L"
                    onActivated: Quickshell.execDetached(["rice-session-action", "lock"])
                }
                TrayBtn {
                    id: powerBtn
                    visible: ShellLayout.dockHas("power")
                    icon: Theme.icons.power
                    tint: dock.pal.secondary
                    popKind: "power"
                    onActivated: dock.showPop("power", null, powerBtn)
                }

                // Modo Windows 11 / KDE: controles rápidos + relógio/data no canto
                // direito da barra inferior, permitindo usar sem a barra superior.
                Rectangle {
                    visible: ShellLayout.dockFullWidth || ShellLayout.preset === "kde"
                    Layout.leftMargin: 4
                    Layout.rightMargin: 4
                    implicitWidth: 1
                    implicitHeight: 26
                    color: Theme.withAlpha(dock.pal.outline, 0.45)
                }
                TrayBtn {
                    visible: ShellLayout.dockFullWidth || ShellLayout.preset === "kde"
                    icon: Theme.icons.tune
                    tipTitle: Theme.t("dock.control_center", "Central de controle")
                    tipText: Theme.t("dock.control_center_tip", "Wi-Fi, Bluetooth, som e brilho")
                    tint: dock.pal.textColor
                    onActivated: Quickshell.execDetached(["qs", "ipc", "call", "control", "toggle"])
                }
                Rectangle {
                    id: dockClock
                    visible: ShellLayout.dockFullWidth || ShellLayout.preset === "kde"
                    property date now: new Date()
                    Timer {
                        interval: 15000
                        running: dockClock.visible
                        repeat: true
                        triggeredOnStart: true
                        onTriggered: dockClock.now = new Date()
                    }
                    implicitWidth: dockClockCol.implicitWidth + 16
                    implicitHeight: 40
                    radius: ShellCustomization.controlRadius
                    color: dockClockMa.pressed ? Theme.withAlpha(dock.pal.primary, 0.28)
                         : (dockClockMa.containsMouse ? dock.pal.tileHigh : "transparent")
                    border.width: dockClockMa.containsMouse ? 1 : 0
                    border.color: Theme.withAlpha(dock.pal.primary, 0.55)
                    scale: dockClockMa.pressed ? ShellCustomization.pressScale : 1
                    Behavior on color { ColorAnimation { duration: Theme.ms(110) } }
                    Behavior on scale { NumberAnimation { duration: Theme.ms(85) } }

                    Column {
                        id: dockClockCol
                        anchors.centerIn: parent
                        spacing: 0
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: Qt.formatDateTime(dockClock.now, "HH:mm")
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                            color: dock.pal.textColor
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: Qt.formatDateTime(dockClock.now, "dd/MM/yyyy")
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            color: dock.pal.subtext
                        }
                    }
                    MouseArea {
                        id: dockClockMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Quickshell.execDetached(["qs", "ipc", "call", "hub", "toggle"])
                    }
                }
            }
        }

        // ================= popup =================
        Item {
            id: popArea
            x: root.popX + (root.popTargetW - root.popW) / 2
            y: dock.edgeY - root.bodyH - root.popH
            width: root.popW
            height: root.popH
            clip: true

            HoverHandler {
                onHoveredChanged: hovered ? popHide.stop() : dock.leavePop()
            }

            Item {
                id: popContent
                x: 14 - (root.popTargetW - root.popW) / 2
                y: 12 - (root.popTargetH - root.popH)
                implicitWidth: current ? Math.max(current.width, current.implicitWidth) : 0
                implicitHeight: current ? current.implicitHeight : 0
                width: implicitWidth
                height: implicitHeight
                readonly property Item current: dock.pop === "app" ? appPop : dock.pop === "games" ? gamesPop
                    : dock.pop === "power" ? powerPop : dock.pop === "tray" ? trayPop
                    : dock.pop === "tip" ? tipPop : null
                opacity: root.popTargetW > 0 && Math.abs(root.popW - root.popTargetW) < 30
                    && Math.abs(root.popH - root.popTargetH) < 30 ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.ms(130) } }

                // ---------- app ----------
                ColumnLayout {
                    id: appPop
                    visible: popContent.current === appPop
                    width: 260
                    spacing: 4
                    readonly property var item: dock.popItem
                    readonly property var wins: item ? dock.windowsOf(item.key) : []

                    PopTitle {
                        Layout.fillWidth: true
                        text: appPop.item ? DockConfig.nameForWindow(appPop.item.appId || "", appPop.item.title || "", dock.entryOf(appPop.item)) : ""
                        elide: Text.ElideRight
                    }
                    PopText {
                        visible: appPop.wins.length === 0
                        text: appPop.item && appPop.item.pinned ? Theme.t("dock.hint_pinned", "Clique para abrir · arraste para reordenar") : Theme.t("dock.hint", "Clique para abrir")
                    }

                    Repeater {
                        model: appPop.wins
                        delegate: Rectangle {
                            id: winRow
                            required property var modelData
                            Layout.fillWidth: true
                            implicitHeight: 32
                            radius: 9
                            color: winArea.containsMouse ? dock.pal.tileHigh : modelData.activated ? Theme.withAlpha(dock.pal.primary, 0.22) : dock.pal.tile
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 4
                                spacing: 6
                                Text {
                                    Layout.fillWidth: true
                                    text: winRow.modelData.title
                                    elide: Text.ElideRight
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    color: dock.pal.textColor
                                }
                                Rectangle {
                                    implicitWidth: 24
                                    implicitHeight: 24
                                    radius: 12
                                    color: closeArea.containsMouse ? Theme.withAlpha(dock.pal.critical, 0.6) : "transparent"
                                    Text {
                                        anchors.centerIn: parent
                                        text: Theme.icons.close
                                        font.family: Theme.iconFontFamily
                                        font.pixelSize: 14
                                        color: dock.pal.subtext
                                    }
                                    MouseArea {
                                        id: closeArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: winRow.modelData.close()
                                    }
                                }
                            }
                            MouseArea {
                                id: winArea
                                anchors.fill: parent
                                anchors.rightMargin: 30
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: DockConfig.focusWindow(winRow.modelData)
                            }
                        }
                    }

                    PopAction {
                        Layout.topMargin: 4
                        visible: appPop.item && dock.entryOf(appPop.item) && appPop.wins.length > 0
                        icon: Theme.icons.plus
                        label: Theme.t("dock.new_window", "Nova janela")
                        onActivated: DockConfig.launch(dock.entryOf(appPop.item))
                    }
                    PopAction {
                        visible: appPop.item && dock.entryOf(appPop.item)
                        icon: Theme.icons.pin
                        selected: appPop.item && appPop.item.pinned
                        label: appPop.item && appPop.item.pinned ? Theme.t("launcher.unpin_dock", "Desafixar da dock") : Theme.t("launcher.pin_dock", "Fixar na dock")
                        onActivated: DockConfig.togglePin(appPop.item.key)
                    }
                }

                // ---------- bandeja: menu do app ----------
                TrayMenu {
                    id: trayPop
                    visible: popContent.current === trayPop
                    width: 268
                    item: dock.pop === "tray" ? dock.popItem : null
                    onTriggered: dock.pop = ""
                }

                // ---------- rótulo (botões da direita) ----------
                ColumnLayout {
                    id: tipPop
                    visible: popContent.current === tipPop
                    width: Math.min(260, Math.max(tipTitleText.implicitWidth, tipBody.implicitWidth))
                    spacing: 2
                    PopTitle {
                        id: tipTitleText
                        text: dock.popItem && dock.popItem.title ? dock.popItem.title : ""
                    }
                    PopText {
                        id: tipBody
                        Layout.maximumWidth: 260
                        visible: text !== ""
                        text: dock.popItem && dock.popItem.text ? dock.popItem.text : ""
                    }
                }

                // ---------- energia (botão da direita) ----------
                ColumnLayout {
                    id: powerPop
                    visible: popContent.current === powerPop
                    width: 220
                    spacing: 4
                    PopTitle { text: Theme.t("dock.power", "Energia") }
                    Repeater {
                        model: [
                            { icon: Theme.icons.lock, label: Theme.t("dock.lock", "Bloquear"), act: "lock", confirm: false },
                            { icon: Theme.icons.sleep, label: Theme.t("dock.suspend", "Suspender"), act: "suspend", confirm: false },
                            { icon: Theme.icons.logout, label: Theme.t("dock.logout", "Sair da sessão"), act: "logout", confirm: true },
                            { icon: Theme.icons.restart, label: Theme.t("dock.reboot", "Reiniciar"), act: "reboot", confirm: true },
                            { icon: Theme.icons.power, label: Theme.t("dock.poweroff", "Desligar"), act: "poweroff", confirm: true }
                        ]
                        delegate: PopAction {
                            required property var modelData
                            icon: modelData.icon
                            label: modelData.label
                            needsConfirm: modelData.confirm
                            onActivated: {
                                dock.pop = "";
                                Quickshell.execDetached(["rice-session-action", modelData.act]);
                            }
                        }
                    }
                }

                // ---------- jogos ----------
                ColumnLayout {
                    id: gamesPop
                    visible: popContent.current === gamesPop
                    width: 290
                    spacing: 6
                    readonly property var entries: {
                        const _ = dock._appsLoaded;
                        const seen = {};
                        const res = [];
                        for (const id of DockConfig.games) {
                            const e = dock.entryFor(id);
                            if (e && !seen[e.id]) {
                                seen[e.id] = true;
                                res.push(e);
                            }
                        }
                        return res;
                    }
                    readonly property int cols: 3
                    property int dragFrom: -1
                    property int dragTo: -1

                    RowLayout {
                        Layout.fillWidth: true
                        PopTitle { text: Theme.t("dock.games", "Jogos"); Layout.fillWidth: true }
                        PopAction {
                            Layout.fillWidth: false
                            implicitHeight: 26
                            icon: dock.gamesEdit ? Theme.icons.confirm : Theme.icons.pencil
                            label: dock.gamesEdit ? Theme.t("common.done", "Pronto") : Theme.t("common.edit", "Editar")
                            selected: dock.gamesEdit
                            onActivated: dock.gamesEdit = !dock.gamesEdit
                        }
                    }
                    PopText {
                        visible: dock.gamesEdit || gamesPop.entries.length === 0
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        font.pixelSize: 11
                        text: (dock.gamesEdit ? Theme.t("dock.games_edit_hint", "Arraste para reordenar · X remove · ") : "")
                            + Theme.t("dock.games_add_hint", "Adicione pelo launcher: botão direito → Adicionar aos jogos")
                    }

                    GridLayout {
                        id: gamesGrid
                        Layout.fillWidth: true
                        columns: gamesPop.cols
                        rowSpacing: 6
                        columnSpacing: 6
                        Repeater {
                            model: gamesPop.entries
                            delegate: Rectangle {
                                id: game
                                required property var modelData
                                required property int index
                                property bool dragging: false
                                property real dx: 0
                                property real dy: 0
                                Layout.fillWidth: true
                                implicitHeight: 80
                                radius: 12
                                z: dragging ? 10 : 0
                                color: gameArea.containsMouse || dragging ? dock.pal.tileHigh : dock.pal.tile
                                border.width: gamesPop.dragFrom >= 0 && gamesPop.dragTo === index && !dragging ? 2 : 0
                                border.color: dock.pal.primary
                                Behavior on color { ColorAnimation { duration: Theme.ms(120) } }
                                transform: Translate { x: game.dx; y: game.dy }

                                // balança de leve no modo edição
                                rotation: dock.gamesEdit && !dragging ? wobble.value : 0
                                QtObject { id: wobble; property real value: 0 }
                                SequentialAnimation {
                                    running: dock.gamesEdit && !game.dragging
                                    loops: Animation.Infinite
                                    NumberAnimation { target: wobble; property: "value"; to: 1.2; duration: 140 }
                                    NumberAnimation { target: wobble; property: "value"; to: -1.2; duration: 140 }
                                    onStopped: wobble.value = 0
                                }

                                ColumnLayout {
                                    anchors.centerIn: parent
                                    width: parent.width - 10
                                    spacing: 4
                                    IconImage {
                                        Layout.alignment: Qt.AlignHCenter
                                        implicitSize: 40
                                        source: Quickshell.iconPath(game.modelData.icon, "applications-games")
                                        scale: gameArea.containsMouse && !dock.gamesEdit ? 1.08 : 1
                                        Behavior on scale { NumberAnimation { duration: Theme.ms(140); easing.type: Easing.OutBack } }
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        horizontalAlignment: Text.AlignHCenter
                                        text: game.modelData.name
                                        elide: Text.ElideRight
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        color: dock.pal.textColor
                                    }
                                }

                                MouseArea {
                                    id: gameArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    preventStealing: true
                                    cursorShape: dock.gamesEdit ? (game.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor) : Qt.PointingHandCursor
                                    property point start
                                    onPressed: mouse => start = mapToItem(gamesGrid, mouse.x, mouse.y)
                                    onPositionChanged: mouse => {
                                        if (!pressed || !dock.gamesEdit) return;
                                        const p = mapToItem(gamesGrid, mouse.x, mouse.y);
                                        const dx = p.x - start.x, dy = p.y - start.y;
                                        if (!game.dragging && Math.hypot(dx, dy) > 6) {
                                            game.dragging = true;
                                            gamesPop.dragFrom = game.index;
                                        }
                                        if (game.dragging) {
                                            game.dx = dx;
                                            game.dy = dy;
                                            const cellW = gamesGrid.width / gamesPop.cols, cellH = game.height + gamesGrid.rowSpacing;
                                            const cx = game.x + game.width / 2 + dx, cy = game.y + game.height / 2 + dy;
                                            const col = Math.max(0, Math.min(gamesPop.cols - 1, Math.floor(cx / cellW)));
                                            const r = Math.max(0, Math.floor(cy / cellH));
                                            gamesPop.dragTo = Math.max(0, Math.min(gamesPop.entries.length - 1, r * gamesPop.cols + col));
                                        }
                                    }
                                    onReleased: {
                                        if (!game.dragging) return;
                                        const ids = gamesPop.entries.map(e => e.id);
                                        const [k] = ids.splice(gamesPop.dragFrom, 1);
                                        ids.splice(gamesPop.dragTo, 0, k);
                                        game.dragging = false;
                                        game.dx = 0;
                                        game.dy = 0;
                                        gamesPop.dragFrom = -1;
                                        gamesPop.dragTo = -1;
                                        DockConfig.setGamesOrder(ids);
                                    }
                                    onClicked: {
                                        if (dock.gamesEdit) return;
                                        DockConfig.launch(game.modelData);
                                        dock.pop = "";
                                    }
                                }

                                // remover (modo edição)
                                Rectangle {
                                    visible: dock.gamesEdit && !game.dragging
                                    width: 22
                                    height: 22
                                    radius: 11
                                    anchors.top: parent.top
                                    anchors.right: parent.right
                                    anchors.margins: 4
                                    color: removeArea.containsMouse ? dock.pal.critical : Theme.withAlpha(dock.pal.critical, 0.75)
                                    Text {
                                        anchors.centerIn: parent
                                        text: Theme.icons.close
                                        font.family: Theme.iconFontFamily
                                        font.pixelSize: 13
                                        color: dock.pal.textColor
                                    }
                                    MouseArea {
                                        id: removeArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: DockConfig.toggleGame(game.modelData.id)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    IpcHandler {
        enabled: !dock.secondary
        target: "dock"
        function toggle(): void { dock.hovered = !dock.hovered; }
        function games(): void { dock.hovered = true; dock.showPop("games", null, gamesBtn); }
        function hide(): void { dock.pop = ""; dock.hovered = false; }
        function state(): string {
            return "shown=" + dock.shown + " hovered=" + dock.hovered + " workspaceEmpty=" + dock.workspaceEmpty
                + " pop=" + dock.pop + " dragFrom=" + dock.dragFrom + " launcherOpen=" + dock.launcherOpen
                + " ws=" + (Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id + " hasFullscreen=" + Hyprland.focusedWorkspace.hasFullscreen + " toplevels=" + Hyprland.focusedWorkspace.toplevels.values.length : "null");
        }
        function debug(): string {
            return "appsLoaded=" + dock._appsLoaded + " pinsCount=" + DockConfig.pins.length + " gamesCount=" + DockConfig.games.length
                + " itemsCount=" + dock.items.length + " gamesEntries=" + (gamesPop ? gamesPop.entries.length : -1);
        }
    }
}
