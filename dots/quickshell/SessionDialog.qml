import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import "."

// Tela de gerenciamento de sessão e confirmação de desligamento (Ctrl + Alt + Del).
// Layout minimalista e centralizado inspirado na tela de segurança / power dialog.
PanelWindow {
    id: sessionDialog

    property bool open: false
    property string selectedAction: "logout"
    property int countdown: 10
    property bool countdownActive: false

    visible: open
    color: "transparent"
    focusable: true

    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore

    WlrLayershell.namespace: "quickshell-session"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    // OnDemand (não Exclusive): com Exclusive a outra tela ficava sem clique
    // até fechar. Abre na tela com foco, escolhida no momento de abrir.
    property var targetScreen: null
    screen: targetScreen || Theme.primaryScreen
    readonly property bool _openForScreen: open
    on_OpenForScreenChanged: if (_openForScreen) targetScreen = Theme.focusedScreen()

    readonly property var actions: [
        { key: "suspend",  icon: "󰒲", label: Theme.t("session.suspend", "Suspender"),  desc: Theme.t("session.desc_suspend", "Dormir") },
        { key: "reboot",   icon: "󰜉", label: Theme.t("session.reboot", "Reiniciar"),   desc: Theme.t("session.desc_reboot", "Reiniciar sistema") },
        { key: "poweroff", icon: "󰐥", label: Theme.t("session.shutdown", "Desligar"),  desc: Theme.t("session.desc_shutdown", "Desligar o PC") },
        { key: "logout",   icon: "󰍃", label: Theme.t("session.logout", "Sair"),        desc: Theme.t("session.desc_logout", "Encerrar sessão") }
    ]

    // Abrir não arma nada: antes abria com "Sair" já contando, e quem apertasse
    // Ctrl+Alt+Del e saísse de perto perdia a sessão em 10 s. A contagem só
    // começa ao escolher (clique ou Enter); pelos atalhos de IPC com ação
    // (suspend, reboot...) ela já vem armada, porque o pedido foi explícito.
    function openDialog(defaultAction, armed) {
        selectedAction = defaultAction || "suspend";
        countdown = 10;
        countdownActive = !!armed;
        open = true;
        sessionScope.forceActiveFocus();
    }

    function closeDialog() {
        countdownTimer.stop();
        countdownActive = false;
        open = false;
    }

    function executeAction() {
        const act = selectedAction;
        closeDialog();
        // Dispara o script seguro do rice que já trata término limpo da sessão e bloqueio pré-suspend
        Quickshell.execDetached(["rice-session-action", act]);
    }

    function selectByIndex(delta) {
        let idx = 0;
        for (let i = 0; i < actions.length; i++) {
            if (actions[i].key === selectedAction) { idx = i; break; }
        }
        idx = (idx + delta + actions.length) % actions.length;
        selectedAction = actions[idx].key;
        countdown = 10;
        countdownActive = false;
    }

    function confirmOrArm() {
        if (countdownActive) executeAction();
        else { countdown = 10; countdownActive = true; }
    }

    Timer {
        id: countdownTimer
        interval: 1000
        repeat: true
        running: sessionDialog.open && sessionDialog.countdownActive
        onTriggered: {
            if (sessionDialog.countdown > 1) {
                sessionDialog.countdown--;
            } else {
                stop();
                sessionDialog.executeAction();
            }
        }
    }

    Item {
        id: sessionScope
        anchors.fill: parent
        focus: true

        Keys.onEscapePressed: sessionDialog.closeDialog()
        Keys.onLeftPressed: sessionDialog.selectByIndex(-1)
        Keys.onRightPressed: sessionDialog.selectByIndex(1)
        Keys.onReturnPressed: sessionDialog.confirmOrArm()
        Keys.onEnterPressed: sessionDialog.confirmOrArm()

        // Fundo escuro com desfoque condicional (respeita o perfil de desempenho leve)
        Rectangle {
            anchors.fill: parent
            color: Theme.withAlpha(Theme.background, 0.88)

            // Clicar fora do card fecha/cancela a tela
            MouseArea {
                anchors.fill: parent
                onClicked: sessionDialog.closeDialog()
            }
        }

        // Card Central de Controle
        MouseArea {
            // Impede cliques no modal de fecharem o diálogo
            anchors.centerIn: parent
            width: 460
            height: 380
            onClicked: {}

            ColumnLayout {
                anchors.fill: parent
                spacing: 16

                // ---------------- Avatar do Usuário ----------------
                Item {
                    Layout.preferredWidth: 84
                    Layout.preferredHeight: 84
                    Layout.alignment: Qt.AlignHCenter

                    ClippingRectangle {
                        anchors.fill: parent
                        radius: 42
                        color: Theme.tile
                        border.width: 2
                        border.color: Theme.withAlpha(Theme.primary, 0.80)

                        AnimatedImage {
                            id: face
                            anchors.fill: parent
                            source: "file://" + Quickshell.env("HOME") + "/.face.webp"
                            playing: sessionDialog.open
                            fillMode: Image.PreserveAspectCrop
                            visible: status === Image.Ready
                        }

                        Image {
                            anchors.fill: parent
                            source: "file://" + Quickshell.env("HOME") + "/.face"
                            fillMode: Image.PreserveAspectCrop
                            visible: face.status !== Image.Ready && status === Image.Ready
                        }

                        Text {
                            anchors.centerIn: parent
                            visible: face.status !== Image.Ready
                            text: Theme.icons.account
                            font.family: Theme.iconFontFamily
                            font.pixelSize: 38
                            color: Theme.textColor
                        }
                    }
                }

                // Nome do usuário
                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: Quickshell.env("USER") || Theme.t("common.user", "Usuário")
                    font.family: Theme.fontFamily
                    font.pixelSize: 16
                    font.weight: Font.DemiBold
                    color: Theme.textColor
                }

                Item { Layout.preferredHeight: 8 }

                // ---------------- 4 Ações Circulares ----------------
                RowLayout {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 24

                    Repeater {
                        model: sessionDialog.actions

                        Item {
                            Layout.preferredWidth: 64
                            Layout.preferredHeight: 82

                            readonly property bool isSelected: sessionDialog.selectedAction === modelData.key

                            ColumnLayout {
                                anchors.fill: parent
                                spacing: 8

                                Rectangle {
                                    Layout.preferredWidth: 54
                                    Layout.preferredHeight: 54
                                    Layout.alignment: Qt.AlignHCenter
                                    radius: ShellCustomization.cardRadius
                                    color: isSelected
                                        ? Theme.withAlpha(Theme.primary, 0.28)
                                        : (btnArea.pressed ? Theme.withAlpha(Theme.primary, 0.22)
                                           : (btnArea.containsMouse ? Theme.tileHigh : Theme.tile))
                                    border.width: ShellCustomization.cardBorderW
                                    border.color: isSelected || btnArea.containsMouse
                                        ? Theme.primary
                                        : Theme.withAlpha(Theme.primary, 0.35)
                                    scale: btnArea.pressed ? 0.92 : (btnArea.containsMouse ? 1.06 : 1)

                                    Behavior on color { ColorAnimation { duration: Theme.ms(110) } }
                                    Behavior on border.color { ColorAnimation { duration: Theme.ms(110) } }
                                    Behavior on scale { NumberAnimation { duration: Theme.ms(100); easing.type: Easing.OutBack } }

                                    Text {
                                        anchors.centerIn: parent
                                        text: modelData.icon
                                        font.family: Theme.iconFontFamily
                                        font.pixelSize: 22
                                        color: isSelected ? Theme.primary : Theme.textColor
                                    }
                                }

                                Text {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: modelData.label
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    font.weight: isSelected ? Font.DemiBold : Font.Normal
                                    color: isSelected ? Theme.primary : Theme.subtext
                                }
                            }

                            MouseArea {
                                id: btnArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (sessionDialog.selectedAction === modelData.key && sessionDialog.countdownActive) {
                                        sessionDialog.executeAction();
                                    } else {
                                        sessionDialog.selectedAction = modelData.key;
                                        sessionDialog.countdown = 10;
                                        sessionDialog.countdownActive = true;
                                    }
                                }
                            }
                        }
                    }
                }

                Item { Layout.preferredHeight: 12 }

                // ---------------- Texto de Contagem Regressiva ----------------
                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: {
                        let actName = "";
                        for (let i = 0; i < sessionDialog.actions.length; i++) {
                            if (sessionDialog.actions[i].key === sessionDialog.selectedAction) {
                                actName = sessionDialog.actions[i].label;
                                break;
                            }
                        }
                        if (!sessionDialog.countdownActive)
                            return Theme.t("session.pick", "Escolha uma ação (Enter confirma, Esc fecha)");
                        return Theme.t("session.in_seconds", "%1 em %2 s (Esc cancela)").arg(actName).arg(sessionDialog.countdown);
                    }
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                    color: Theme.subtext
                }

                // ---------------- Botões OK e Cancelar ----------------
                RowLayout {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 16

                    // Botão Confirmar (só com uma ação escolhida)
                    Rectangle {
                        visible: sessionDialog.countdownActive
                        Layout.preferredWidth: 90
                        Layout.preferredHeight: 32
                        radius: 16
                        color: okArea.containsMouse ? Theme.primary : Theme.withAlpha(Theme.primary, 0.85)

                        Text {
                            anchors.centerIn: parent
                            text: Theme.t("session.ok", "OK")
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                            color: Theme.background
                        }

                        MouseArea {
                            id: okArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: sessionDialog.executeAction()
                        }
                    }

                    // Botão Cancelar
                    Rectangle {
                        Layout.preferredWidth: 90
                        Layout.preferredHeight: 32
                        radius: 16
                        color: cancelArea.containsMouse ? Theme.withAlpha(Theme.tileHigh, 0.9) : Theme.withAlpha(Theme.tile, 0.6)
                        border.width: 1
                        border.color: Theme.withAlpha(Theme.outline, 0.3)

                        Text {
                            anchors.centerIn: parent
                            text: Theme.t("session.cancel", "Cancelar")
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            color: Theme.textColor
                        }

                        MouseArea {
                            id: cancelArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: sessionDialog.closeDialog()
                        }
                    }
                }
            }
        }
    }

    // Painel → Sistema → Ctrl + Alt + Del: tela central ou barra lateral.
    property string ctrlAltDelMode: "dialog"
    FileView {
        path: Quickshell.env("HOME") + "/.config/hollow-wired/session.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try { sessionDialog.ctrlAltDelMode = (JSON.parse(text()) || {}).ctrl_alt_del === "sidebar" ? "sidebar" : "dialog"; }
            catch (e) { sessionDialog.ctrlAltDelMode = "dialog"; }
        }
        onLoadFailed: sessionDialog.ctrlAltDelMode = "dialog"
    }

    IpcHandler {
        target: "session"

        function open(): void {
            if (sessionDialog.ctrlAltDelMode === "sidebar") {
                Quickshell.execDetached(["qs", "ipc", "call", "sidebar", "toggle"]);
                return;
            }
            sessionDialog.openDialog("suspend", false);
        }

        function suspend(): void {
            sessionDialog.openDialog("suspend", true);
        }

        function reboot(): void {
            sessionDialog.openDialog("reboot", true);
        }

        function poweroff(): void {
            sessionDialog.openDialog("poweroff", true);
        }

        function logout(): void {
            sessionDialog.openDialog("logout", true);
        }

        function hide(): void {
            sessionDialog.closeDialog();
        }

        function toggle(): void {
            if (sessionDialog.open) sessionDialog.closeDialog();
            else sessionDialog.openDialog("suspend", false);
        }
    }
}
