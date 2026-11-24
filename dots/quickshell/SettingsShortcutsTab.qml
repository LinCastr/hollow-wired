import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "."

// Tela de Atalhos simplificada e intuitiva:
// - Busca instantânea (sem precisar de acento) por ação ou por tecla
// - Filtro rápido por categoria
// - Troca de qualquer atalho customizável em 1 clique (gravador ao vivo)
// - Criação/remoção rápida de atalhos próprios para apps ou comandos
Item {
    id: root

    property var catalog: []
    signal openDiscordTab()
    signal toast(string msg)

    property string searchQuery: ""
    property string activeCat: "all" // all | win | apps | cap | media | mine
    property var systemBinds: []
    property var appBinds: []
    property bool capturing: false
    property string captureTargetCombo: ""
    property string captureTargetLabel: ""
    property string captureMode: "" // "sys" | "new"
    property bool addingNew: false
    property string newAppName: ""
    property string newAppCmd: ""
    property string newAppCombo: ""

    function stripAccents(s) {
        return String(s || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();
    }
    function normCombo(t) {
        return String(t || "").split("+").map(p => p.trim().toUpperCase()).filter(p => p !== "").join(" + ");
    }
    function sysInfo(key) {
        const want = normCombo(key);
        for (let i = 0; i < systemBinds.length; i++) {
            if (normCombo(systemBinds[i].combo) === want) return systemBinds[i];
        }
        return null;
    }

    function reloadAll() {
        if (!sysListProc.running) sysListProc.running = true;
        if (!appListProc.running) appListProc.running = true;
    }

    onVisibleChanged: if (visible) reloadAll()

    Process {
        id: sysListProc
        command: ["rice-app-binds", "system-list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.systemBinds = JSON.parse(text).binds || []; } catch (e) {}
            }
        }
    }
    Process {
        id: appListProc
        command: ["rice-app-binds", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.appBinds = JSON.parse(text).binds || []; } catch (e) {}
            }
        }
    }
    Process {
        id: actionProc
        onExited: root.reloadAll()
    }
    Process {
        id: recProc
        command: ["rice-app-binds", "record", "--timeout", "12"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.capturing = false;
                const combo = text.trim();
                if (!combo) return;
                if (root.captureMode === "sys" && root.captureTargetCombo !== "") {
                    actionProc.command = ["rice-app-binds", "override", root.captureTargetCombo, combo];
                    actionProc.running = true;
                    root.toast(Theme.t("binds.saved_toast", "Atalho atualizado para ") + combo);
                } else if (root.captureMode === "new") {
                    root.newAppCombo = combo;
                }
            }
        }
        onExited: root.capturing = false
    }

    function startSysCapture(oldCombo, label) {
        root.captureMode = "sys";
        root.captureTargetCombo = oldCombo;
        root.captureTargetLabel = label;
        root.capturing = true;
        recProc.running = true;
    }
    function resetSysBind(oldCombo) {
        actionProc.command = ["rice-app-binds", "override-reset", oldCombo];
        actionProc.running = true;
        root.toast(Theme.t("binds.reset_toast", "Atalho restaurado para o padrão"));
    }
    function startNewCapture() {
        root.captureMode = "new";
        root.captureTargetLabel = root.newAppName || Theme.t("binds.new_shortcut", "Novo atalho");
        root.capturing = true;
        recProc.running = true;
    }
    function saveNewBind() {
        const combo = root.newAppCombo.trim();
        const cmd = root.newAppCmd.trim();
        const name = root.newAppName.trim() || cmd;
        if (!combo || !cmd) return;
        actionProc.command = ["rice-app-binds", "add", combo, cmd, name];
        actionProc.running = true;
        root.addingNew = false;
        root.newAppName = "";
        root.newAppCmd = "";
        root.newAppCombo = "";
        root.toast(Theme.t("binds.added_toast", "Atalho criado: ") + combo);
    }
    function removeUserBind(combo) {
        actionProc.command = ["rice-app-binds", "remove", combo];
        actionProc.running = true;
        root.toast(Theme.t("binds.removed_toast", "Atalho removido"));
    }

    readonly property var catIds: ["win", "apps", "cap", "media"]

    readonly property var filteredGroups: {
        const q = stripAccents(root.searchQuery.trim());
        const out = [];
        const src = root.catalog || [];
        for (let i = 0; i < src.length; i++) {
            const cid = root.catIds[i] || "win";
            if (root.activeCat !== "all" && root.activeCat !== cid) continue;
            const list = [];
            for (const b of (src[i].binds || [])) {
                const info = root.sysInfo(b.key);
                const shownKey = info && info.current ? info.current : b.key;
                if (q === "" || stripAccents(b.action).includes(q) || stripAccents(shownKey).includes(q) || stripAccents(b.key).includes(q)) {
                    list.push({
                        origKey: b.key,
                        shownKey: shownKey,
                        action: b.action,
                        customizable: !!(info && info.customizable),
                        overridden: !!(info && info.overridden),
                        isUser: false
                    });
                }
            }
            if (list.length > 0) out.push({ title: src[i].cat, items: list });
        }
        if (root.activeCat === "all" || root.activeCat === "mine") {
            const mine = [];
            for (const u of (root.appBinds || [])) {
                const act = u.name || u.command || "";
                if (q === "" || stripAccents(act).includes(q) || stripAccents(u.combo).includes(q) || stripAccents(u.command).includes(q)) {
                    mine.push({
                        origKey: u.combo,
                        shownKey: u.combo,
                        action: act,
                        cmd: u.command || "",
                        isUser: true,
                        removable: u.source === "user"
                    });
                }
            }
            if (mine.length > 0) out.push({ title: Theme.t("binds.cat_mine", "Meus atalhos de aplicativos"), items: mine });
        }
        return out;
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 12

        // ---------- Barra de busca + ações rápidas ----------
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 38
                radius: ShellCustomization.controlRadius
                color: searchIn.activeFocus ? Theme.tileHigh : Theme.tile
                border.width: 1
                border.color: searchIn.activeFocus ? Theme.primary : Theme.withAlpha(Theme.outline, 0.28)
                Behavior on border.color { ColorAnimation { duration: Theme.ms(110) } }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.IBeamCursor
                    onClicked: searchIn.forceActiveFocus()
                }
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 10
                    spacing: 8
                    Text {
                        text: Theme.icons.magnify
                        font.family: Theme.iconFontFamily
                        font.pixelSize: 16
                        color: searchIn.activeFocus ? Theme.primary : Theme.subtext
                    }
                    TextInput {
                        id: searchIn
                        Layout.fillWidth: true
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        color: Theme.textColor
                        selectByMouse: true
                        clip: true
                        onTextChanged: root.searchQuery = text
                        Text {
                            visible: searchIn.text === ""
                            anchors.verticalCenter: parent.verticalCenter
                            text: Theme.t("binds.search_simple", "Buscar por ação ou tecla (ex: captura, fechar, Super + Q)...")
                            font: searchIn.font
                            color: Theme.withAlpha(Theme.subtext, 0.65)
                        }
                    }
                    Text {
                        visible: searchIn.text !== ""
                        text: Theme.icons.close
                        font.family: Theme.iconFontFamily
                        font.pixelSize: 14
                        color: Theme.subtext
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: searchIn.text = ""
                        }
                    }
                }
            }

            UiButton {
                icon: Theme.icons.plus
                text: Theme.t("binds.add_btn", "Novo atalho")
                variant: "primary"
                onClicked: root.addingNew = !root.addingNew
            }
            UiButton {
                icon: Theme.icons.pencil
                text: Theme.t("binds.discord_btn", "Discord / Lua")
                onClicked: root.openDiscordTab()
            }
        }

        // ---------- Chips de categoria ----------
        Flow {
            Layout.fillWidth: true
            spacing: 6
            Repeater {
                model: [
                    { id: "all", label: Theme.t("binds.f_all", "Todos") },
                    { id: "win", label: Theme.t("binds.f_win", "Janelas") },
                    { id: "apps", label: Theme.t("binds.f_apps", "Apps & Rice") },
                    { id: "cap", label: Theme.t("binds.f_cap", "Captura & Tela") },
                    { id: "media", label: Theme.t("binds.f_media", "Mídia") },
                    { id: "mine", label: Theme.t("binds.f_mine", "Meus Apps") }
                ]
                delegate: UiButton {
                    required property var modelData
                    text: modelData.label
                    active: root.activeCat === modelData.id
                    fontSize: 11
                    hPad: 11
                    vPad: 5
                    onClicked: root.activeCat = modelData.id
                }
            }
        }

        // ---------- Formulário compacto: Novo atalho ----------
        UiCard {
            visible: root.addingNew
            Layout.fillWidth: true
            padding: 14
            highlighted: true

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 10
                Text {
                    Layout.alignment: Qt.AlignLeft
                    text: Theme.t("binds.new_title", "Criar atalho para abrir um aplicativo ou comando")
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    color: Theme.textColor
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 34
                        radius: ShellCustomization.controlRadius
                        color: Theme.background
                        border.width: 1
                        border.color: nameIn.activeFocus ? Theme.primary : Theme.withAlpha(Theme.outline, 0.3)
                        TextInput {
                            id: nameIn
                            anchors.fill: parent
                            anchors.margins: 8
                            verticalAlignment: TextInput.AlignVCenter
                            text: root.newAppName
                            onTextChanged: root.newAppName = text
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            color: Theme.textColor
                            Text {
                                visible: nameIn.text === ""
                                anchors.verticalCenter: parent.verticalCenter
                                text: Theme.t("binds.ph_name", "Nome (ex: Navegador)")
                                font: nameIn.font
                                color: Theme.withAlpha(Theme.subtext, 0.6)
                            }
                        }
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 34
                        radius: ShellCustomization.controlRadius
                        color: Theme.background
                        border.width: 1
                        border.color: cmdIn.activeFocus ? Theme.primary : Theme.withAlpha(Theme.outline, 0.3)
                        TextInput {
                            id: cmdIn
                            anchors.fill: parent
                            anchors.margins: 8
                            verticalAlignment: TextInput.AlignVCenter
                            text: root.newAppCmd
                            onTextChanged: root.newAppCmd = text
                            font.family: Theme.monoFamily
                            font.pixelSize: 12
                            color: Theme.textColor
                            Text {
                                visible: cmdIn.text === ""
                                anchors.verticalCenter: parent.verticalCenter
                                text: Theme.t("binds.ph_cmd", "Comando (ex: firefox, spotify)")
                                font: cmdIn.font
                                color: Theme.withAlpha(Theme.subtext, 0.6)
                            }
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    UiButton {
                        icon: Theme.icons.keyboard
                        text: root.newAppCombo !== "" ? root.newAppCombo : Theme.t("binds.record_key", "Gravar teclas...")
                        active: root.newAppCombo !== ""
                        onClicked: root.startNewCapture()
                    }
                    Item { Layout.fillWidth: true }
                    UiButton {
                        text: Theme.t("common.cancel", "Cancelar")
                        variant: "ghost"
                        onClicked: root.addingNew = false
                    }
                    UiButton {
                        icon: Theme.icons.check
                        text: Theme.t("common.save", "Salvar")
                        variant: "primary"
                        enabledBtn: root.newAppCombo.trim() !== "" && root.newAppCmd.trim() !== ""
                        onClicked: root.saveNewBind()
                    }
                }
            }
        }

        // ---------- Lista limpa em cards arredondados ----------
        Flickable {
            id: listScroll
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentHeight: groupsCol.implicitHeight + 24
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: groupsCol
                width: listScroll.width
                spacing: 14

                Repeater {
                    model: root.filteredGroups
                    delegate: ColumnLayout {
                        id: grp
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 6

                        Text {
                            Layout.alignment: Qt.AlignLeft
                            Layout.leftMargin: 4
                            text: grp.modelData.title
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                            font.letterSpacing: 1.0
                            font.capitalization: Font.AllUppercase
                            color: Theme.withAlpha(Theme.subtext, 0.85)
                        }

                        UiCard {
                            Layout.fillWidth: true
                            padding: 6

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                Repeater {
                                    model: grp.modelData.items
                                    delegate: Rectangle {
                                        id: rowItem
                                        required property var modelData
                                        Layout.fillWidth: true
                                        implicitHeight: 44
                                        radius: ShellCustomization.controlRadius
                                        color: rowHover.hovered ? Theme.withAlpha(Theme.tileHigh, 0.78) : "transparent"
                                        Behavior on color { ColorAnimation { duration: Theme.ms(100) } }
                                        HoverHandler { id: rowHover }

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 10
                                            anchors.rightMargin: 8
                                            spacing: 10

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 1
                                                Text {
                                                    Layout.fillWidth: true
                                                    Layout.alignment: Qt.AlignLeft
                                                    text: rowItem.modelData.action
                                                    elide: Text.ElideRight
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 13
                                                    color: Theme.textColor
                                                }
                                                Text {
                                                    visible: !!rowItem.modelData.cmd
                                                    Layout.fillWidth: true
                                                    Layout.alignment: Qt.AlignLeft
                                                    text: rowItem.modelData.cmd || ""
                                                    elide: Text.ElideRight
                                                    font.family: Theme.monoFamily
                                                    font.pixelSize: 10
                                                    color: Theme.subtext
                                                }
                                            }

                                            // Teclas estilizadas
                                            KeyCombo {
                                                combo: rowItem.modelData.shownKey
                                                Layout.alignment: Qt.AlignVCenter
                                            }

                                            UiButton {
                                                visible: !rowItem.modelData.isUser && rowItem.modelData.customizable
                                                text: Theme.t("binds.change_btn", "Trocar")
                                                fontSize: 11
                                                hPad: 9
                                                vPad: 4
                                                onClicked: root.startSysCapture(rowItem.modelData.origKey, rowItem.modelData.action)
                                            }
                                            UiButton {
                                                visible: !rowItem.modelData.isUser && rowItem.modelData.overridden
                                                icon: Theme.icons.restore
                                                fontSize: 11
                                                hPad: 7
                                                vPad: 4
                                                onClicked: root.resetSysBind(rowItem.modelData.origKey)
                                            }
                                            UiButton {
                                                visible: !!rowItem.modelData.isUser && !!rowItem.modelData.removable
                                                icon: Theme.icons.trash
                                                variant: "danger"
                                                fontSize: 11
                                                hPad: 7
                                                vPad: 4
                                                onClicked: root.removeUserBind(rowItem.modelData.origKey)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Vazio
                Item {
                    visible: root.filteredGroups.length === 0
                    Layout.fillWidth: true
                    implicitHeight: 90
                    Text {
                        anchors.centerIn: parent
                        text: Theme.t("binds.none_found", "Nenhum atalho encontrado para essa busca.")
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        color: Theme.subtext
                    }
                }
            }
        }
    }

    // ---------- Overlay de gravação de tecla ----------
    Rectangle {
        visible: root.capturing
        anchors.fill: parent
        radius: ShellCustomization.cardRadius
        color: Theme.withAlpha(Theme.background, 0.88)
        z: 50

        MouseArea { anchors.fill: parent }

        UiCard {
            anchors.centerIn: parent
            width: Math.min(420, parent.width - 40)
            padding: 20
            highlighted: true

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 12
                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: Theme.icons.keyboard
                    font.family: Theme.iconFontFamily
                    font.pixelSize: 32
                    color: Theme.primary
                }
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: Theme.t("binds.press_combo", "Pressione a nova combinação de teclas")
                    font.family: Theme.fontFamily
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                    color: Theme.textColor
                }
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: root.captureTargetLabel
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                    color: Theme.subtext
                }
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: Theme.t("binds.esc_cancel", "Aguardando teclas (até 12 s) · Esc cancela")
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    color: Theme.withAlpha(Theme.subtext, 0.75)
                }
            }
        }
    }
}
