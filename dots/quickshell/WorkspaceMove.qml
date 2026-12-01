import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets
import "."

// Seletor visual de destino para mover a janela ativa para outra tela e
// workspace (Super + Alt + X). Cada tela tem sua faixa de 10 workspaces
// (1–10, 11–20...); apenas a janela ativa vai para o destino e o foco acompanha.
PanelWindow {
    id: picker

    property bool open: false
    property var monOrder: []
    property bool perMonitor: true

    property int srcWsId: 1
    property string srcMonName: ""
    property int srcMonIdx: 0
    property int srcSlot: 1
    property string srcWinAddr: ""
    property string srcWinTitle: ""
    property string srcWinIcon: ""
    property int selectedMon: 0
    property int selectedSlot: 1

    property string pendingWinAddr: ""
    property int pendingDstWs: 0

    // Só mapeada aberta (e durante a animação de saída), como o Cheatsheet.
    property bool _closing: false
    visible: open || _closing
    Connections {
        target: picker
        function onOpenChanged() {
            if (!picker.open) {
                picker._closing = true;
                unmapTimer.restart();
            } else {
                unmapTimer.stop();
                picker._closing = false;
            }
        }
    }
    Timer { id: unmapTimer; interval: 220; onTriggered: picker._closing = false }

    color: "transparent"
    focusable: true
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore

    mask: Region {
        width: picker.open ? picker.width : 0
        height: picker.open ? picker.height : 0
    }

    WlrLayershell.namespace: "quickshell-workspacemove"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: picker.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    property var targetScreen: null
    screen: targetScreen || Theme.primaryScreen

    // Lista efetiva de monitores com seus offsets (espelhando rice-monitors order).
    readonly property var effectiveMonitors: {
        if (picker.perMonitor && picker.monOrder && picker.monOrder.length > 0) {
            return picker.monOrder;
        }
        if (picker.monOrder && picker.monOrder.length > 0) {
            return [{
                name: picker.monOrder[0].name,
                offset: 0,
                primary: true,
                shared: true
            }];
        }
        const out = [];
        const list = Quickshell.screens;
        for (let i = 0; i < list.length; i++) {
            out.push({
                name: list[i].name,
                offset: picker.perMonitor ? i * 10 : 0,
                primary: i === 0,
                shared: !picker.perMonitor
            });
        }
        return out;
    }

    // Mapa id -> objeto workspace do Hyprland para leitura rápida nos 10 slots.
    readonly property var wsById: {
        const map = {};
        for (const ws of Hyprland.workspaces.values) {
            if (ws.id > 0) map[ws.id] = ws;
        }
        return map;
    }

    function wsWindowCount(wsId) {
        const ws = picker.wsById[wsId];
        return ws ? ws.toplevels.values.length : 0;
    }

    function wsAppIcon(wsId) {
        const ws = picker.wsById[wsId];
        if (!ws) return "";
        const tops = ws.toplevels.values;
        if (!tops.length) return "";
        const at = Hyprland.activeToplevel;
        const t = at && tops.includes(at) ? at : tops[0];
        const appId = (t.wayland && t.wayland.appId) || (t.lastIpcObject && t.lastIpcObject.class) || "";
        if (!appId) return "";
        return DockConfig.iconForWindow(appId, t.title);
    }

    function monitorActiveWsId(monName) {
        for (const m of Hyprland.monitors.values) {
            if (m.name === monName && m.activeWorkspace) return m.activeWorkspace.id;
        }
        return -1;
    }

    function monTitle(idx, mon) {
        if (mon && mon.shared) return Theme.t("wsmove.all_screens", "Todas as telas");
        return Theme.t("wsmove.screen_n", "Tela %1").replace("%1", String(idx + 1));
    }

    function dstWsFor(monIdx, slot) {
        const mons = picker.effectiveMonitors;
        if (!mons.length) return slot;
        const clamped = Math.max(0, Math.min(mons.length - 1, monIdx));
        return (mons[clamped].offset || 0) + slot;
    }

    function confirm(monIdx, slot) {
        const dstWs = picker.dstWsFor(monIdx, slot);
        const addr = picker.srcWinAddr;
        picker.open = false;
        if (!addr || dstWs <= 0 || dstWs === picker.srcWsId) return;
        picker.pendingWinAddr = addr;
        picker.pendingDstWs = dstWs;
        dispatchTimer.restart();
    }

    // Espera o overlay soltar o foco exclusivo de teclado antes do Hyprland
    // focar a tela e a janela de destino.
    Timer {
        id: dispatchTimer
        interval: 35
        onTriggered: {
            if (!picker.pendingWinAddr || picker.pendingDstWs <= 0) return;
            const expr = 'rice_move_window_to_ws(' + picker.pendingDstWs + ', "' + picker.pendingWinAddr + '", true)';
            picker.pendingWinAddr = "";
            picker.pendingDstWs = 0;
            Quickshell.execDetached(["hyprctl", "eval", expr]);
        }
    }

    Timer {
        id: focusTimer
        interval: 1
        onTriggered: card.forceActiveFocus()
    }

    onOpenChanged: {
        if (!picker.open) return;
        picker.targetScreen = Theme.focusedScreen();
        Hyprland.refreshToplevels();

        const fw = Hyprland.focusedWorkspace;
        const fm = Hyprland.focusedMonitor;
        picker.srcWsId = (fw && fw.id > 0) ? fw.id : 1;
        picker.srcMonName = fm ? fm.name : "";

        // Captura a janela ativa na workspace atual (ou a primeira da workspace).
        const at = Hyprland.activeToplevel;
        let win = (at && fw && at.workspace && at.workspace.id === fw.id) ? at : null;
        if (!win && fw && fw.toplevels && fw.toplevels.values.length > 0) {
            win = fw.toplevels.values[0];
        }
        if (win) {
            const raw = String(win.address || "");
            picker.srcWinAddr = raw ? (raw.startsWith("0x") ? raw : "0x" + raw) : "";
            const appId = (win.wayland && win.wayland.appId) || (win.lastIpcObject && win.lastIpcObject.class) || "";
            picker.srcWinTitle = win.title || appId || Theme.t("wsmove.window_fallback", "Janela");
            picker.srcWinIcon = appId ? DockConfig.iconForWindow(appId, win.title) : "";
        } else {
            picker.srcWinAddr = "";
            picker.srcWinTitle = "";
            picker.srcWinIcon = "";
        }

        const mons = picker.effectiveMonitors;
        let foundIdx = 0;
        for (let i = 0; i < mons.length; i++) {
            if (mons[i].name === picker.srcMonName) {
                foundIdx = i;
                break;
            }
        }
        picker.srcMonIdx = foundIdx;
        picker.srcSlot = ((picker.srcWsId - 1) % 10) + 1;

        if (mons.length >= 2) {
            picker.selectedMon = (foundIdx + 1) % mons.length;
            picker.selectedSlot = picker.srcSlot;
        } else {
            picker.selectedMon = 0;
            picker.selectedSlot = (picker.srcSlot % 10) + 1;
        }
        focusTimer.restart();
    }

    // Fundo escurecido clicável para cancelar
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.5)
        opacity: picker.open ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.ms(160) } }

        MouseArea {
            anchors.fill: parent
            onClicked: picker.open = false
        }
    }

    // Card central
    Rectangle {
        id: card
        anchors.centerIn: parent
        readonly property bool compactCols: parent.width < 680
        width: Math.min(parent.width - 40, compactCols ? 420 : 640)
        height: Math.min(parent.height - 48, cardCol.implicitHeight + 44)
        radius: 18
        color: Theme.background
        border.width: 1
        border.color: Theme.withAlpha(Theme.outline, 0.35)
        focus: true

        scale: picker.open ? 1 : 0.95
        opacity: picker.open ? 1 : 0
        Behavior on scale { NumberAnimation { duration: Theme.ms(180); easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: Theme.ms(150) } }

        MouseArea { anchors.fill: parent }

        Keys.onPressed: ev => {
            const monCount = Math.max(1, picker.effectiveMonitors.length);
            if (ev.key === Qt.Key_Escape) {
                picker.open = false;
            } else if (ev.key === Qt.Key_Up || ev.key === Qt.Key_K || ev.key === Qt.Key_Backtab) {
                picker.selectedMon = (picker.selectedMon - 1 + monCount) % monCount;
            } else if (ev.key === Qt.Key_Down || ev.key === Qt.Key_J || ev.key === Qt.Key_Tab) {
                picker.selectedMon = (picker.selectedMon + 1) % monCount;
            } else if (ev.key === Qt.Key_Left || ev.key === Qt.Key_H) {
                picker.selectedSlot = picker.selectedSlot > 1 ? picker.selectedSlot - 1 : 10;
            } else if (ev.key === Qt.Key_Right || ev.key === Qt.Key_L) {
                picker.selectedSlot = picker.selectedSlot < 10 ? picker.selectedSlot + 1 : 1;
            } else if (ev.key >= Qt.Key_1 && ev.key <= Qt.Key_9) {
                picker.confirm(picker.selectedMon, ev.key - Qt.Key_0);
            } else if (ev.key === Qt.Key_0) {
                picker.confirm(picker.selectedMon, 10);
            } else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter || ev.key === Qt.Key_Space) {
                picker.confirm(picker.selectedMon, picker.selectedSlot);
            } else {
                return;
            }
            ev.accepted = true;
        }

        ColumnLayout {
            id: cardCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: 24
            anchors.rightMargin: 24
            spacing: 14

            // Cabeçalho: título + origem atual
            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Text {
                    text: Theme.icons.workspaces
                    font.family: Theme.iconFontFamily
                    font.pixelSize: 20
                    color: Theme.primary
                }

                Text {
                    text: Theme.t("wsmove.title", "Mover janela")
                    font.family: Theme.fontFamily
                    font.pixelSize: 17
                    font.weight: Font.Bold
                    color: Theme.textColor
                }

                Item { Layout.fillWidth: true }

                Rectangle {
                    implicitHeight: 26
                    implicitWidth: Math.min(280, srcBadgeRow.implicitWidth + 18)
                    radius: 13
                    color: Theme.withAlpha(Theme.primary, 0.16)
                    border.width: 1
                    border.color: Theme.withAlpha(Theme.primary, 0.38)

                    RowLayout {
                        id: srcBadgeRow
                        anchors.centerIn: parent
                        width: Math.min(implicitWidth, parent.width - 14)
                        spacing: 6
                        IconImage {
                            visible: picker.srcWinIcon !== ""
                            implicitSize: 13
                            source: picker.srcWinIcon
                        }
                        Text {
                            visible: picker.srcWinIcon === ""
                            text: Theme.icons.monitor
                            font.family: Theme.iconFontFamily
                            font.pixelSize: 12
                            color: Theme.primary
                        }
                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: picker.srcWinAddr !== ""
                                ? (picker.srcWinTitle + " · " + picker.monTitle(picker.srcMonIdx, picker.effectiveMonitors[picker.srcMonIdx]) + " #" + picker.srcSlot)
                                : (picker.monTitle(picker.srcMonIdx, picker.effectiveMonitors[picker.srcMonIdx]) + " · #" + picker.srcSlot)
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                            color: Theme.textColor
                        }
                    }
                }
            }

            // Lista de monitores e seus 10 slots (1–10)
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 10

                Repeater {
                    model: picker.effectiveMonitors
                    delegate: Rectangle {
                        id: monRow
                        required property var modelData
                        required property int index
                        readonly property bool isSelected: picker.selectedMon === index
                        readonly property bool isSourceMon: picker.srcMonIdx === index
                        readonly property int activeWsOnMon: picker.monitorActiveWsId(modelData.name)

                        Layout.fillWidth: true
                        implicitHeight: monCol.implicitHeight + 22
                        radius: 13
                        color: monRow.isSelected
                            ? Theme.withAlpha(Theme.tileHigh, 0.85)
                            : Theme.withAlpha(Theme.tile, 0.55)
                        border.width: monRow.isSelected ? 1.5 : 1
                        border.color: monRow.isSelected
                            ? Theme.withAlpha(Theme.primary, 0.7)
                            : Theme.withAlpha(Theme.outline, 0.18)

                        Behavior on color { ColorAnimation { duration: Theme.ms(120) } }
                        Behavior on border.color { ColorAnimation { duration: Theme.ms(120) } }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: picker.selectedMon = monRow.index
                        }

                        ColumnLayout {
                            id: monCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            spacing: 10

                            // Cabeçalho do monitor
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                Text {
                                    text: Theme.icons.monitor
                                    font.family: Theme.iconFontFamily
                                    font.pixelSize: 14
                                    color: monRow.isSelected ? Theme.primary : Theme.subtext
                                }

                                Text {
                                    text: picker.monTitle(monRow.index, monRow.modelData)
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    color: monRow.isSelected ? Theme.textColor : Theme.subtext
                                }

                                Text {
                                    visible: !monRow.modelData.shared && !!monRow.modelData.name
                                    text: monRow.modelData.name
                                    font.family: Theme.monoFamily
                                    font.pixelSize: 11
                                    color: Theme.withAlpha(Theme.subtext, 0.75)
                                }

                                Rectangle {
                                    visible: monRow.isSourceMon
                                    implicitHeight: 18
                                    implicitWidth: curTag.implicitWidth + 10
                                    radius: 9
                                    color: Theme.withAlpha(Theme.outline, 0.22)
                                    Text {
                                        id: curTag
                                        anchors.centerIn: parent
                                        text: Theme.t("wsmove.current_screen", "atual")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        color: Theme.subtext
                                    }
                                }

                                Item { Layout.fillWidth: true }

                                Text {
                                    visible: monRow.isSelected
                                    text: Theme.t("wsmove.keys_ready", "Teclas 1–9, 0")
                                    font.family: Theme.monoFamily
                                    font.pixelSize: 10
                                    color: Theme.primary
                                }
                            }

                            // 10 slots de workspace (10x1 ou 5x2 em telas estreitas)
                            GridLayout {
                                Layout.fillWidth: true
                                columns: card.compactCols ? 5 : 10
                                columnSpacing: 6
                                rowSpacing: 6

                                Repeater {
                                    model: 10
                                    delegate: Rectangle {
                                        id: slotBtn
                                        required property int index
                                        readonly property int slotNum: index + 1
                                        readonly property int wsId: (monRow.modelData.offset || 0) + slotNum
                                        readonly property bool isSource: wsId === picker.srcWsId
                                        readonly property bool isFocused: monRow.isSelected && picker.selectedSlot === slotNum
                                        readonly property int winCount: picker.wsWindowCount(wsId)
                                        readonly property bool occupied: winCount > 0
                                        readonly property bool activeHere: monRow.activeWsOnMon === wsId
                                        readonly property string appIcon: picker.wsAppIcon(wsId)

                                        Layout.fillWidth: true
                                        implicitHeight: 52
                                        radius: 10
                                        color: slotBtn.isSource
                                            ? Theme.withAlpha(Theme.primary, 0.24)
                                            : slotBtn.isFocused
                                                ? Theme.withAlpha(Theme.primary, 0.18)
                                                : slotArea.containsMouse
                                                    ? Theme.tileHigh
                                                    : slotBtn.occupied
                                                        ? Theme.tile
                                                        : Theme.withAlpha(Theme.surface, 0.65)
                                        border.width: (slotBtn.isFocused || slotBtn.isSource) ? 1.5 : 1
                                        border.color: slotBtn.isSource
                                            ? Theme.primary
                                            : slotBtn.isFocused
                                                ? Theme.withAlpha(Theme.primary, 0.85)
                                                : slotBtn.occupied
                                                    ? Theme.withAlpha(Theme.outline, 0.35)
                                                    : Theme.withAlpha(Theme.outline, 0.14)

                                        scale: slotArea.pressed ? 0.94 : 1.0
                                        Behavior on scale { NumberAnimation { duration: Theme.ms(80) } }
                                        Behavior on color { ColorAnimation { duration: Theme.ms(110) } }

                                        ColumnLayout {
                                            anchors.centerIn: parent
                                            spacing: 3

                                            Text {
                                                Layout.alignment: Qt.AlignHCenter
                                                text: String(slotBtn.slotNum)
                                                font.family: Theme.monoFamily
                                                font.pixelSize: 13
                                                font.weight: (slotBtn.isFocused || slotBtn.isSource || slotBtn.occupied) ? Font.Bold : Font.Medium
                                                color: (slotBtn.isFocused || slotBtn.isSource)
                                                    ? Theme.primary
                                                    : slotBtn.occupied
                                                        ? Theme.textColor
                                                        : Theme.withAlpha(Theme.subtext, 0.65)
                                            }

                                            // Indicador de conteúdo: ícone do app, ponto ou contagem
                                            Row {
                                                Layout.alignment: Qt.AlignHCenter
                                                spacing: 3
                                                visible: slotBtn.occupied || slotBtn.isSource || slotBtn.activeHere

                                                IconImage {
                                                    visible: slotBtn.appIcon !== ""
                                                    implicitSize: 13
                                                    source: slotBtn.appIcon
                                                    anchors.verticalCenter: parent.verticalCenter
                                                }

                                                Rectangle {
                                                    visible: slotBtn.appIcon === "" && (slotBtn.occupied || slotBtn.isSource || slotBtn.activeHere)
                                                    width: 6
                                                    height: 6
                                                    radius: 3
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    color: slotBtn.isSource
                                                        ? Theme.primary
                                                        : slotBtn.occupied
                                                            ? Theme.textColor
                                                            : Theme.withAlpha(Theme.primary, 0.55)
                                                }

                                                Text {
                                                    visible: slotBtn.winCount > 1
                                                    text: String(slotBtn.winCount)
                                                    font.family: Theme.monoFamily
                                                    font.pixelSize: 9
                                                    font.weight: Font.Bold
                                                    color: Theme.subtext
                                                    anchors.verticalCenter: parent.verticalCenter
                                                }
                                            }
                                        }

                                        MouseArea {
                                            id: slotArea
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: slotBtn.isSource ? Qt.ArrowCursor : Qt.PointingHandCursor
                                            onEntered: {
                                                picker.selectedMon = monRow.index;
                                                picker.selectedSlot = slotBtn.slotNum;
                                            }
                                            onClicked: picker.confirm(monRow.index, slotBtn.slotNum)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Prévia viva da ação
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 34
                radius: 10
                color: Theme.withAlpha(Theme.tile, 0.7)
                border.width: 1
                border.color: Theme.withAlpha(Theme.outline, 0.16)

                readonly property int dstWsId: picker.dstWsFor(picker.selectedMon, picker.selectedSlot)
                readonly property int dstCount: picker.wsWindowCount(dstWsId)
                readonly property bool isSame: dstWsId === picker.srcWsId
                readonly property string srcLabel: picker.monTitle(picker.srcMonIdx, picker.effectiveMonitors[picker.srcMonIdx]) + " · #" + picker.srcSlot
                readonly property string dstLabel: picker.monTitle(picker.selectedMon, picker.effectiveMonitors[picker.selectedMon]) + " · #" + picker.selectedSlot

                Text {
                    anchors.centerIn: parent
                    width: parent.width - 20
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: parent.isSame ? Theme.subtext : Theme.textColor
                    text: {
                        if (picker.srcWinAddr === "")
                            return Theme.t("wsmove.no_window", "Nenhuma janela ativa nesta área para mover");
                        if (parent.isSame)
                            return Theme.t("wsmove.same_slot", "Área de trabalho atual — escolha outro número ou tela");
                        if (parent.dstCount > 0) {
                            const wLabel = parent.dstCount === 1
                                ? Theme.t("wsmove.win_one", "1 janela")
                                : Theme.t("wsmove.win_many", "%1 janelas").replace("%1", String(parent.dstCount));
                            return Theme.t("wsmove.preview_merge", "Mover janela → %1 (junta com %2)")
                                .replace("%1", parent.dstLabel)
                                .replace("%2", wLabel);
                        }
                        return Theme.t("wsmove.preview_move", "Mover janela → %1")
                            .replace("%1", parent.dstLabel);
                    }
                }
            }

            // Dica de teclado no rodapé
            Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: Theme.t("wsmove.hint", "1–9, 0: enviar na hora  ·  ↑↓ / Tab: trocar tela  ·  ←→ + Enter: escolher  ·  Esc: fechar")
                font.family: Theme.fontFamily
                font.pixelSize: 11
                color: Theme.withAlpha(Theme.subtext, 0.72)
            }
        }
    }
}
